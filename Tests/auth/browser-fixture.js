// Bundled only into .artifacts for isolated browser checks; never copied into Hosting.
import { startAccount } from "../../web/account.js";
import { connectAuthEmulator, signInWithCredential, GoogleAuthProvider, signOut } from "firebase/auth";
import { connectFirestoreEmulator, doc, updateDoc } from "firebase/firestore";
import { PracticeHistory, manuallyAddedRecord } from "../../web/history.js";
let auth, db, active = false, visible = new PracticeHistory();
const guest = new PracticeHistory([manuallyAddedRecord("guest", "2026-12-01T06:00:00Z", 300, 1)]);
const config = { firebase: { apiKey: "demo", authDomain: "localhost", projectId: "demo-chakra", appId: "demo" } };
const controller = await startAccount(config, {
  canChange: () => !active, lock: () => {}, guest: () => guest,
  history: value => { visible = value; document.getElementById("fixture-count").textContent = value.records.length; },
}, clients => {
  ({ auth, db } = clients); connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
});
window.qa = {
  async login(name) {
    const encode = x => btoa(JSON.stringify(x)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
    const token = `${encode({ alg: "none", typ: "JWT" })}.${encode({ sub: name, email: `${name}@example.test`, email_verified: true,
      iss: "https://accounts.google.com", aud: "fixture", iat: Math.floor(Date.now()/1000), exp: Math.floor(Date.now()/1000)+3600 })}.`;
    await signInWithCredential(auth, GoogleAuthProvider.credential(token));
  },
  get uid() { return controller.uid; }, get records() { return visible.records; },
  active(value) { active = value; },
  add: () => controller.change(h => h.upsert(manuallyAddedRecord(crypto.randomUUID(), "2026-12-10T06:00:00Z", 300, 1))),
  signOut: () => signOut(auth),
  markDeleted: () => updateDoc(doc(db, "users", auth.currentUser.uid), { state: "deleted" }),
};
