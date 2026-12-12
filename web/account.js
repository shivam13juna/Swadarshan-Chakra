import { initializeApp } from "firebase/app";
import { getAuth, GoogleAuthProvider, onAuthStateChanged, signInWithPopup, signInWithRedirect,
  getRedirectResult, signOut, deleteUser, reauthenticateWithPopup } from "firebase/auth";
import { initializeFirestore, memoryLocalCache, doc, collection, getDocFromServer,
  runTransaction, serverTimestamp, onSnapshot, getDocsFromServer, writeBatch } from "firebase/firestore";
import { PracticeHistory, recordFromJSON, overlap, recordJSON } from "./history.js";
import { AccountStorage, blankProfile, changeProfile, acceptRemote, profileHistory, documentKey } from "./sync-state.js";

function withoutTimestamp(data) { const { updatedAt, ...op } = data; return op; }
const pendingCount = p => Object.keys(p?.pending ?? {}).length;
const download = (text, name) => {
  const url = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  const a = document.createElement("a"); a.href = url; a.download = name; a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

export async function startAccount(config, hooks, configureClients = () => {}) {
  const app = initializeApp(config.firebase);
  const auth = getAuth(app);
  const db = initializeFirestore(app, { localCache: memoryLocalCache() });
  configureClients({ auth, db });
  const storage = await AccountStorage.open();
  let installation = localStorage.getItem("chakra-installation");
  if (!installation) { installation = crypto.randomUUID(); localStorage.setItem("chakra-installation", installation); }
  const provider = new GoogleAuthProvider(); provider.setCustomParameters({ prompt: "select_account" });
  let user = null, profile = null, generation = 0, detach = null, detachRoot = null, uploading = false, deleted = false;
  const locks = new Set();
  const lock = (key, on) => { if (on) locks.add(key); else locks.delete(key); hooks.lock(locks.size > 0); };
  let status = "Practice stays on this device until you sign in.", busy = false, receivedServer = false;
  let deferred = undefined;
  let migrationShown = false;
  const channel = new BroadcastChannel("chakra-account-changes");
  const button = document.getElementById("account-button");
  const dialog = document.getElementById("account-dialog");
  const body = document.getElementById("account-body");
  button.hidden = false;

  function show() {
    button.textContent = user ? (status === "Synced" ? "Synced · Account" : pendingCount(profile) ? "Syncing practice" : "Your account") : "Sign in to sync";
    body.replaceChildren();
    const add = (tag, text, className = "") => {
      const node = document.createElement(tag); node.textContent = text; node.className = className; body.append(node); return node;
    };
    add("h2", user?.email ?? "Keep your practice together", "setup-title");
    add("p", status, "account-status").setAttribute("role", "status");
    const action = (label, work, className = "quiet-button") => {
      const b = add("button", label, className); b.type = "button"; b.disabled = busy || !hooks.canChange();
      if (className === "google-button") {
        const img = document.createElement("img"); img.src = "images/google-sign-in.png"; img.alt = "Sign in with Google";
        b.replaceChildren(img); b.setAttribute("aria-label", label);
      }
      b.addEventListener("click", () => run(work)); return b;
    };
    if (!user) {
      add("p", "Sign in with Google to sync practice history between your Mac and this website. Guest practice stays local. No Analytics or advertising tracking is added.");
      action("Sign in with Google", () => signInWithPopup(auth, provider), "google-button");
      action("Continue in this tab", () => signInWithRedirect(auth, provider));
    } else {
      if (!profile?.migration && receivedServer) {
        const guest = hooks.guest();
        add("p", "Add this device’s existing practices to this account? A recovery backup is downloaded first. Overlapping practices are left unchecked for you to review; matching IDs keep the cloud copy.");
        const choices = new Map();
        const list = add("div", "", "account-history-choices");
        const current = profileHistory(profile);
        for (const r of guest.records) {
          if (profile.documents[documentKey(r.id)]) continue;
          const possibleDuplicate = current.records.some(kept => overlap(kept, r) > 60);
          const label = document.createElement("label"), input = document.createElement("input");
          input.type = "checkbox"; input.checked = !possibleDuplicate; label.append(input);
          label.append(document.createTextNode(`${r.start.slice(0, 16).replace("T", " ")} · ${r.cycles} cycles${possibleDuplicate ? " · possible duplicate" : ""}`));
          list.append(label); choices.set(r.id, input);
        }
        action("Add selected practices", async () => {
          download(guest.document(), "Swadarshan Chakra before sync.json");
          await change(history => guest.records.filter(r => choices.get(r.id)?.checked).forEach(r => history.upsert(r)));
          await decision("added");
        }, "gold-button");
        action("Keep guest history on this device", () => decision("kept"));
      }
      if (Object.keys(profile?.conflicts ?? {}).length) {
        add("p", "Some local copies differ from the cloud history. They have been kept separately for review.");
        action("Export local copies for review", () => download(new PracticeHistory(Object.values(profile.conflicts)
          .map(op => recordFromJSON(op.record)).filter(Boolean)).document(), "Swadarshan Chakra copies for review.json"));
      }
      action("Sign in again", () => signInWithPopup(auth, provider), "google-button");
      action("Sync now", () => connect(user, false));
      action("Export history", () => download(profileHistory(profile).document(), "Swadarshan Chakra backup.json"));
      action("Sign out", async () => { await signOut(auth); });
      action("Sign out and remove this account’s local cache", async () => {
        if (!confirm(pendingCount(profile) ? "This removes unsynced practices from this browser. Export a backup first. Continue?" : "Remove this account’s cached history from this browser?")) return;
        const uid = user.uid;
        await signOut(auth); await storage.remove(uid);
      });
      action("Delete account and cloud history", removeAccount);
    }
    action("Close", () => dialog.close());
  }

  async function run(work) {
    busy = true; lock("action", true); show();
    try { await work(); }
    catch (error) {
      status = error.code === "auth/popup-blocked" ? "Your browser blocked the popup. Choose Continue in this tab."
        : error.code === "auth/popup-closed-by-user" ? "Sign-in cancelled. Your history is unchanged."
        : error.code === "auth/requires-recent-login" ? "Sign in again before deleting your account."
        : "Could not finish. Your saved practices remain on this device. Please try again.";
    } finally { busy = false; lock("action", false); show(); }
  }
  async function decision(value) {
    const uid = user.uid, epoch = generation;
    const saved = await storage.update(uid, p => { p.migration = value; });
    if (epoch !== generation) return;
    profile = saved.profile; show();
  }
  function publish() { hooks.history(profile ? profileHistory(profile) : hooks.guest()); show(); }
  async function change(work) {
    if (!user || !profile || deleted) throw new Error("Account is not ready.");
    const uid = user.uid, epoch = generation;
    const saved = await storage.update(uid, p => changeProfile(p, installation, work));
    if (epoch === generation) { profile = saved.profile; status = "Saved on this device · syncing"; publish(); void flush(); }
    channel.postMessage(uid); return saved.result;
  }
  async function connect(next, switchProfile = true) {
    if (switchProfile) {
      lock("profile", true);
      generation += 1; detach?.(); detachRoot?.(); detach = null; detachRoot = null; receivedServer = false; deleted = false;
      migrationShown = false;
      user = next; profile = null;
      if (!user) { status = "Signed out. Guest practice stays on this device."; publish(); lock("profile", false); return; }
    }
    const epoch = generation, uid = next.uid;
    try {
      const saved = await storage.update(uid);
      if (epoch !== generation) return;
      profile = saved.profile; publish();
      lock("profile", false);
      const root = doc(db, "users", uid);
      detachRoot?.();
      detachRoot = onSnapshot(root, async snapshot => {
        if (epoch !== generation || !snapshot.exists() || snapshot.data().state !== "deleted") return;
        deleted = true; receivedServer = false; detach?.(); detach = null;
        hooks.deleted?.(uid);
        await storage.remove(uid);
        if (epoch !== generation) return;
        profile = blankProfile(uid); status = "This account was deleted. Sign out or finish deleting its cloud data."; publish();
      }, () => { /* Auth revocation is handled by onAuthStateChanged and sync status. */ });
      await runTransaction(db, async tx => {
        const control = await tx.get(root);
        if (!control.exists()) tx.set(root, { state: "active" });
        else if (control.data().state !== "active") throw new Error("deleted");
      });
      if (epoch !== generation || deleted) return;
      detach?.();
      detach = onSnapshot(collection(root, "practices"), { includeMetadataChanges: true }, async snapshot => {
        if (epoch !== generation || deleted || snapshot.metadata.fromCache || snapshot.metadata.hasPendingWrites) return;
        try {
          const updates = receivedServer ? snapshot.docChanges().filter(c => c.type !== "removed").map(c => withoutTimestamp(c.doc.data()))
            : snapshot.docs.map(d => withoutTimestamp(d.data()));
          const saved = await storage.update(uid, p => updates.forEach(op => acceptRemote(p, op)));
          if (epoch !== generation || deleted) return;
          profile = saved.profile; receivedServer = true;
          status = pendingCount(profile) ? "Saved on this device · syncing" : "Synced";
          publish(); void flush();
          if (!migrationShown && !profile.migration && !hooks.guest().isEmpty && hooks.canChange()) {
            migrationShown = true;
            if (!dialog.open) dialog.showModal();
          }
        } catch { if (epoch === generation) { status = "Could not save downloaded history. Please retry."; show(); } }
      }, () => { if (epoch === generation) { receivedServer = false; status = "Saved on this device · sync unavailable"; show(); } });
      void flush();
    } catch {
      if (epoch === generation) { status = "Saved on this device · offline or account unavailable. Retry, or finish account deletion."; show(); }
    } finally { lock("profile", false); }
  }
  async function flush() {
    if (uploading || deleted || !user || auth.currentUser?.uid !== user.uid || !profile) return;
    uploading = true;
    const epoch = generation, uid = user.uid;
    try {
      for (const op of Object.values(profile.pending)) {
        if (epoch !== generation || deleted || auth.currentUser?.uid !== uid) break;
        const ref = doc(db, "users", uid, "practices", documentKey(op.id));
        const remote = await runTransaction(db, async tx => {
          const existing = await tx.get(ref);
          const remote = existing.exists() ? withoutTimestamp(existing.data()) : null;
          if (remote && (remote.originInstallationId !== op.originInstallationId || remote.writerRevision >= op.writerRevision)) return remote;
          tx.set(ref, { ...op, updatedAt: serverTimestamp() }); return op;
        });
        if (epoch !== generation || deleted) break;
        const saved = await storage.update(uid, p => acceptRemote(p, remote, op.operationId));
        if (epoch !== generation || deleted) break;
        profile = saved.profile;
      }
      if (epoch === generation && !deleted) { status = pendingCount(profile) ? "Saved on this device · syncing" : receivedServer ? "Synced" : "Connecting"; publish(); }
    } catch {
      if (epoch === generation) { status = "Saved on this device · offline or sync unavailable"; show(); }
    } finally { uploading = false; }
  }
  async function removeAccount() {
    if (!confirm("Delete this Google account’s Swadarshan Chakra history from the cloud and this browser? Export a backup first. Old devices cannot upload history again. Offline devices and backups may retain copies. Guest history is kept.")) return;
    const current = auth.currentUser;
    if (!current || current.uid !== user.uid) throw new Error("Sign in again.");
    await reauthenticateWithPopup(current, provider);
    generation += 1; detach?.(); detachRoot?.(); detach = null; detachRoot = null; deleted = true;
    const uid = current.uid, root = doc(db, "users", uid);
    // Mark first, then remove data. Retries keep this state; no device can reactivate it.
    await runTransaction(db, async tx => {
      const value = await tx.get(root);
      if (value.exists() && value.data().state === "active") tx.update(root, { state: "deleted" });
      else if (!value.exists()) throw new Error("Missing account profile.");
    });
    const records = await getDocsFromServer(collection(root, "practices"));
    for (let i = 0; i < records.docs.length; i += 400) {
      const batch = writeBatch(db); records.docs.slice(i, i + 400).forEach(d => batch.delete(d.ref)); await batch.commit();
    }
    await deleteUser(current); await storage.remove(uid); await connect(null);
  }
  button.addEventListener("click", () => { if (hooks.canChange()) { show(); dialog.showModal(); } });
  onAuthStateChanged(auth, next => {
    if (!hooks.canChange()) { deferred = next; return; }
    void connect(next);
  });
  try { await getRedirectResult(auth); } catch { status = "Sign-in did not finish. Please try again."; show(); }
  channel.onmessage = async ({ data }) => {
    if (data !== user?.uid) return;
    const epoch = generation, saved = await storage.update(data);
    if (epoch === generation) { profile = saved.profile; publish(); void flush(); }
  };
  setInterval(() => {
    if (deferred !== undefined && hooks.canChange()) { const next = deferred; deferred = undefined; void connect(next); }
    if (document.visibilityState === "visible" && user && !busy) {
      if (!detach) void connect(user, false); else void flush();
    }
  }, 5000);
  window.addEventListener("online", () => { if (user) void connect(user, false); });
  window.addEventListener("offline", () => { if (user) { receivedServer = false; status = "Saved on this device · offline"; show(); } });
  show();
  return { get uid() { return user?.uid ?? null; }, get deleted() { return deleted; }, change,
    import(records) { return change(h => {
      let added = 0;
      for (const r of records) { if (!profile.documents[documentKey(r.id)]) { h.upsert(r); added += 1; } }
      return { added, updated: 0, unchanged: records.length - added, overlapping: 0 };
    }); } };
}
