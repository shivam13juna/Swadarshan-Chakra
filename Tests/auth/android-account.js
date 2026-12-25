// account.js as the Android app bundles it, pointed at the Firebase emulators. Bundled only into .artifacts, and
// into a debug build when the app is tested on an Android emulator (android.md); never into a release.
import { startAccount as start } from "../../web/account.js";
import { connectAuthEmulator } from "firebase/auth";
import { connectFirestoreEmulator } from "firebase/firestore";

export const startAccount = (config, hooks) => start(config, hooks, ({ auth, db }) => {
  connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
  connectFirestoreEmulator(db, "127.0.0.1", 8080);
});
