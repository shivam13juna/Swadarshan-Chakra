import { initializeApp } from "firebase/app";
import { getAuth, initializeAuth, indexedDBLocalPersistence, GoogleAuthProvider, onAuthStateChanged, signInWithPopup,
  signInWithRedirect, signInWithCredential, getRedirectResult, signOut, deleteUser, reauthenticateWithPopup,
  reauthenticateWithCredential } from "firebase/auth";
import { initializeFirestore, memoryLocalCache, doc, collection, getDocFromServer,
  runTransaction, serverTimestamp, onSnapshot, getDocsFromServer, writeBatch } from "firebase/firestore";
import { PracticeHistory, HistoryText, recordFromJSON, overlap, recordJSON } from "./history.js";
import { AccountStorage, blankProfile, changeProfile, acceptRemote, profileHistory, documentKey } from "./sync-state.js";

function withoutTimestamp(data) { const { updatedAt, ...op } = data; return op; }
const pendingCount = p => Object.keys(p?.pending ?? {}).length;
const actionIcons = {
  sync: "M17 7a7 7 0 0 0-12-2L2 8m0-5v5h5m-4 5a7 7 0 0 0 12 2l3-3m0 5v-5h-5",
  signOut: "M8 3H3v14h5m4-11 4 4-4 4m-5-4h9",
  browser: "M3 3h14v14H3zM3 7h14m-9 5h6m-2-2 2 2-2 2",
  device: "M2 3h16v11H2zM7 18h6m-3-4v4",
  phone: "M6 2h8v16H6zM9 15.2h2",
  export: "M3 12v5h14v-5M10 13V2m-4 4 4-4 4 4",
  removeCopy: "M4 3h12l2 10v4H2v-4L4 3Zm-2 10h16m-6-4h4M5 15h1",
  trash: "M3 5h14M8 2h4l1 3M5 5l1 13h8l1-13M8 8v7m4-7v7"
};
function actionIcon(name) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 20 20"); svg.setAttribute("aria-hidden", "true");
  svg.setAttribute("class", "account-action-icon");
  const path = document.createElementNS(svg.namespaceURI, "path"); path.setAttribute("d", actionIcons[name]);
  svg.append(path); return svg;
}
const download = (text, name) => {
  const url = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  const a = document.createElement("a"); a.href = url; a.download = name; a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
};

/// `hooks.phone` is there in the Android app, where Google's sign-in page doesn't open: `token()` asks which
/// account to use with the phone's own picker and gives Google's token for it, `signedOut()` has the picker
/// forget it, and `save(text, name)` saves a file where the practitioner chooses.
export async function startAccount(config, hooks, configureClients = () => {}) {
  const app = initializeApp(config.firebase);
  const { phone } = hooks;
  // The phone needs none of the popup's machinery, which would load a page of Google's inside this one.
  const auth = phone ? initializeAuth(app, { persistence: indexedDBLocalPersistence }) : getAuth(app);
  const db = initializeFirestore(app, { localCache: memoryLocalCache() });
  configureClients({ auth, db });
  const storage = await AccountStorage.open();
  let installation = localStorage.getItem("chakra-installation");
  if (!installation) { installation = crypto.randomUUID(); localStorage.setItem("chakra-installation", installation); }
  const provider = new GoogleAuthProvider(); provider.setCustomParameters({ prompt: "select_account" });
  const chosenOnPhone = async () => GoogleAuthProvider.credential(await phone.token());
  const signIn = phone ? async () => signInWithCredential(auth, await chosenOnPhone()) : () => signInWithPopup(auth, provider);
  const confirmAccount = phone ? async current => reauthenticateWithCredential(current, await chosenOnPhone())
    : current => reauthenticateWithPopup(current, provider);
  const leave = async () => { await signOut(auth); phone?.signedOut(); };
  const save = phone?.save ?? download;
  const here = phone ? "phone" : "browser";
  let user = null, profile = null, generation = 0, detach = null, detachRoot = null, uploading = false, deleted = false;
  const locks = new Set();
  const lock = (key, on) => { if (on) locks.add(key); else locks.delete(key); hooks.lock(locks.size > 0); };
  let status = "Practice stays on this device until you sign in.", busy = false, receivedServer = false;
  let deferred = undefined;
  let migrationShown = false;
  let settingsOpen = false;
  const migrationChoices = new Map();
  const channel = new BroadcastChannel("chakra-account-changes");
  const button = document.getElementById("account-button");
  const dialog = document.getElementById("account-dialog");
  const body = document.getElementById("account-body");
  button.hidden = false;

  function show() {
    button.textContent = user ? (status === "Synced" ? "Synced · Account" : pendingCount(profile) ? "Syncing practice" : "Your account") : "Sign in to sync";
    const focusKey = body.contains(document.activeElement) ? document.activeElement.dataset.accountFocus : null;
    const listScroll = body.querySelector(".account-history-choices")?.scrollTop ?? 0;
    body.replaceChildren();
    dialog.classList.toggle("account-welcome", !user);
    dialog.setAttribute("aria-labelledby", "account-title");
    const add = (tag, text, className = "", parent = body) => {
      const node = document.createElement(tag); node.textContent = text; node.className = className; parent.append(node); return node;
    };
    const action = (label, work, className = "quiet-button", parent = body, icon = null) => {
      const b = add("button", label, className, parent); b.type = "button"; b.disabled = busy || !hooks.canChange();
      b.dataset.accountFocus = label;
      if (icon) { b.textContent = ""; b.append(actionIcon(icon)); add("span", label, "", b); }
      if (className === "google-button") {
        const img = document.createElement("img"); img.src = "images/google-sign-in.png"; img.alt = "Sign in with Google";
        b.replaceChildren(img); b.setAttribute("aria-label", label);
      }
      b.addEventListener("click", () => run(work)); return b;
    };
    const close = add("button", "×", "account-close");
    close.type = "button"; close.setAttribute("aria-label", "Close account"); close.dataset.accountFocus = "close";
    close.addEventListener("click", () => dialog.close());
    const header = add("header", "", "account-heading");
    const mark = add("img", "", "account-mark", header); mark.src = "images/icon.png"; mark.alt = "";
    const heading = add("div", "", "account-heading-text", header);
    add("h2", user ? "Your account" : "Keep your practice together", "setup-title", heading).id = "account-title";
    if (user) add("p", user.email, "account-email", heading);
    const notice = add("p", busy && !user ? (phone ? "Signing in…" : "Continue in your browser to sign in…") : status, "account-status");
    notice.setAttribute("role", "status");
    notice.classList.toggle("is-synced", !!user && status === "Synced");
    notice.hidden = !user && !busy && ["Practice stays on this device until you sign in.", "Signed out. Guest practice stays on this device."].includes(status);
    if (!user) {
      add("p", "Bring your practice history with you, on your Mac, your phone, and the web.", "account-intro");
      const actions = add("div", "", "account-sign-in");
      action("Sign in with Google", signIn, "google-button", actions).autofocus = true;
      if (!phone) action("Continue in this tab", () => signInWithRedirect(auth, provider), "quiet-button account-action", actions, "browser");
      add("p", "You choose which existing practices to sync.", "account-footnote");
    } else {
      const guest = hooks.guest();
      const candidates = guest.records.filter(r => !profile?.documents[documentKey(r.id)]);
      if (!profile?.migration && receivedServer && candidates.length) {
        const section = add("section", "", "account-migration");
        add("h3", "Add your existing practice", "account-section-title", section);
        add("p", phone ? "Choose what to bring from this phone. Your guest history stays here as it is."
          : "Choose what to bring from this device. A backup is downloaded first.", "account-description", section);
        const selection = add("p", "", "account-selection-count", section);
        const list = add("div", "", "account-history-choices", section);
        const choices = new Map();
        const current = profileHistory(profile);
        for (const r of candidates) {
          const possibleDuplicate = current.records.some(kept => overlap(kept, r) > 60);
          const label = add("label", "", "account-practice", list), input = document.createElement("input");
          // Preserve explicit choices; newly discovered overlaps still default to unchecked.
          input.type = "checkbox"; input.checked = migrationChoices.get(r.id) ?? !possibleDuplicate; input.disabled = busy;
          choices.set(r.id, input);
          input.dataset.accountFocus = `practice-${documentKey(r.id)}`; label.append(input);
          const time = r.time;
          const detail = add("span", "", "account-practice-detail", label);
          add("span", HistoryText.date(time.dayNumber), "account-practice-date", detail);
          add("span", `${HistoryText.time(time.hour, time.minute)} · ${HistoryText.minutes(r.seconds)}${possibleDuplicate ? " · possible duplicate" : ""}`, "account-practice-time", detail);
          add("span", HistoryText.count(r.cycles, "cycle"), "account-practice-cycles", label);
          input.addEventListener("change", () => { migrationChoices.set(r.id, input.checked); updateSelection(); });
        }
        list.scrollTop = listScroll;
        const addSelected = action("Add selected practices", async () => {
          if (!phone) download(guest.document(), "Swadarshan Chakra before sync.json");
          await change(history => candidates.filter(r => choices.get(r.id)?.checked).forEach(r => history.upsert(r)));
          await decision("added");
        }, "gold-button", section);
        const updateSelection = () => {
          const count = candidates.filter(r => choices.get(r.id)?.checked).length;
          selection.textContent = `${count} of ${HistoryText.count(candidates.length, "practice")} selected`;
          addSelected.disabled = busy || !hooks.canChange() || count === 0;
        };
        updateSelection();
        action("Keep guest history on this device", () => decision("kept"), "quiet-button account-action", section, phone ? "phone" : "device");
      } else {
        add("p", "Your practice history stays in sync across your devices.", "account-description");
      }
      if (Object.keys(profile?.conflicts ?? {}).length) {
        add("p", "Some practices need a review. Your local copies have been kept.", "account-description");
        action("Export local copies for review", () => save(new PracticeHistory(Object.values(profile.conflicts)
          .map(op => recordFromJSON(op.record)).filter(Boolean)).document(), "Swadarshan Chakra copies for review.json"));
      }
      const tools = add("div", "", "account-tools");
      action("Sync now", () => connect(user, false), "quiet-button account-action", tools, "sync");
      action("Sign out", leave, "quiet-button account-action", tools, "signOut");
      const settings = add("details", "", "account-settings"); settings.open = settingsOpen;
      const summary = add("summary", "Account settings", "", settings); summary.dataset.accountFocus = "settings";
      settings.addEventListener("toggle", () => { if (settings.isConnected) settingsOpen = settings.open; });
      const settingsBody = add("div", "", "account-settings-body", settings);
      action("Sign in again", signIn, "quiet-button account-action", settingsBody, "sync");
      action("Export history", () => save(profileHistory(profile).document(), "Swadarshan Chakra backup.json"), "quiet-button account-action", settingsBody, "export");
      action("Remove this device’s saved copy", async () => {
        if (!confirm(pendingCount(profile) ? `This removes unsynced practices from this ${here}. Export a backup first. Continue?` : `Remove this account’s cached history from this ${here}?`)) return;
        const uid = user.uid;
        await leave(); await storage.remove(uid);
      }, "quiet-button account-action", settingsBody, "removeCopy");
      add("p", "Removing the saved copy signs you out. Your cloud history is kept.", "account-footnote", settingsBody);
      action("Delete account and cloud history", removeAccount, "quiet-button account-action account-destructive", settingsBody, "trash");
    }
    if (focusKey && dialog.open) [...body.querySelectorAll("[data-account-focus]")]
      .find(node => node.dataset.accountFocus === focusKey)?.focus({ preventScroll: true });
  }

  async function run(work) {
    busy = true; lock("action", true); show();
    try { await work(); }
    catch (error) {
      status = error.code === "auth/popup-blocked" ? "Your browser blocked the popup. Choose Continue in this tab."
        : error.code === "auth/popup-closed-by-user" || error.code === "phone/cancelled" ? "Sign-in cancelled. Your history is unchanged."
        : error.code === "phone/refused" ? "Google did not accept the sign-in. Check this phone’s connection, then try again. Your history is unchanged."
        : error.code === "phone/test-copy" ? "This is a test copy of the app, which Google does not sign in. Install the released app instead."
        : error.code === "phone/unavailable" ? "This phone could not offer its Google accounts. Update Google Play services, then try again."
        : error.code === "auth/user-mismatch" ? "That is another Google account. Choose the one you are signed in with."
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
      if (user?.uid !== next?.uid) { migrationChoices.clear(); settingsOpen = false; }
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
    if (!confirm(`Delete this Google account’s Swadarshan Chakra history from the cloud and this ${here}? Export a backup first. Old devices cannot upload history again. Offline devices and backups may retain copies. Guest history is kept.`)) return;
    const current = auth.currentUser;
    if (!current || current.uid !== user.uid) throw new Error("Sign in again.");
    await confirmAccount(current);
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
    await deleteUser(current); phone?.signedOut(); await storage.remove(uid); await connect(null);
  }
  button.addEventListener("click", () => { if (hooks.canChange()) { show(); dialog.showModal(); } });
  onAuthStateChanged(auth, next => {
    if (!hooks.canChange()) { deferred = next; return; }
    void connect(next);
  });
  if (!phone) try { await getRedirectResult(auth); } catch { status = "Sign-in did not finish. Please try again."; show(); }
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
