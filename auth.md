# Google sign-in and practice sync

Google sign-in and sync first shipped on 12 December 2026 in **1.7.0 (build 11)** through [PR #1](https://github.com/shivam13juna/Swadarshan-Chakra/pull/1), merged to `main` at `3304528`. The [live website](https://swadarshan-chakra.web.app) includes account sync. Real Mac Google sign-in, Keychain restoration in a fresh process, and private Firestore account access passed. The owner added the Web OAuth callback, Google accepts it, and both website sign-in routes reach Google account selection. The local Mac app is built in `dist/Swadarshan Chakra.app`.

Version **1.8.0 (build 12)** refines both account panels: compact Google sign-in, readable dates, a scrollable practice-selection list, a gold Add selected practices action, and secondary controls under Account settings. A web sync refresh now preserves the user's migration choices. The Google button uses the same official image, and popup, redirect, account isolation, migration consent, and deletion behavior remain covered by the account checks. See [VERIFICATION.md](VERIFICATION.md) for the UI and keyboard checks.

## Infrastructure and cost

The existing Firebase project, `swadarshan-chakra`, still hosts the website. This implementation adds a registered web app and the **default Standard Firestore database in Mumbai (`asia-south1`)**. Firebase returned `freeTier: true` for that database. The tested Firestore rules and empty index configuration have been deployed. Billing remains disabled. Database deletion protection is enabled; PITR and paid backups are disabled.

The implementation targets the **Spark plan**. It uses Google authentication and Firestore directly, without Cloud Functions, Cloud Run, or a paid backend. The earlier proposal's native Google SDK and server-owned account lifecycle have been replaced: the owner confirmed that no Apple signing certificate is available and requested a low-cost setup.

Google sign-in is available without phone-auth charges. Firestore includes 1 GiB stored data, 50,000 reads/day, 20,000 writes/day, 20,000 deletes/day, and 10 GiB/month outbound transfer. These quotas belong to the project, not each person. A small practice app should fit, but usage determines that; free quota is not a guarantee of unlimited service. On Spark, exceeding quota can interrupt cloud operations. The durable local queue keeps practices for retry. No billing account was linked. [Firebase pricing](https://firebase.google.com/pricing), [Firestore quotas](https://firebase.google.com/docs/firestore/quotas).

## What is implemented

- Optional Google sign-in, account display, sign-out, retry, local-cache removal, and account deletion controls in the overview header. Account controls stay outside active meditation.
- The Mac opens the default browser with a **Desktop OAuth client**, PKCE S256, a random state and nonce, and a temporary listener bound to `127.0.0.1`. It validates the callback, exchanges the Google ID token through Firebase Auth, and stores Firebase credentials in the macOS Keychain. Sign-in allows ten minutes for account selection and consent. The listener closes after success, cancellation, or timeout. No Google password is collected by the app.
- The website uses pinned, bundled Firebase Auth and Firestore SDKs. It offers a popup and a separate same-tab redirect action. The auth domain is the same `swadarshan-chakra.web.app` origin as Hosting.
- Guest history and each Firebase UID have separate local stores. Account changes wait until practice finishes. Delayed responses are fenced to the originating account; pending work is never reassigned to a different UID.
- Native history and its upload queue are written atomically to one account file. Web history and its queue share one IndexedDB transaction, including concurrent tabs.
- Manual practices, completed-cycle checkpoints, reductions, and removals sync. Derived statistics remain local, including the average **per cycle over the last seven days**. Preferences and live meditation state do not sync.
- Existing guest history requires an explicit choice before upload. Migration preserves guest history and creates a recovery backup. Matching IDs keep the cloud copy. Possible overlapping practices are unchecked for review, rather than silently deleted from cloud history.
- Version-one backup files remain compatible and contain no credentials or sync metadata. Signed-in imports add previously unseen IDs; they do not overwrite an existing cloud revision or its tombstone.

Google's desktop OAuth flow permits browser authorization with a loopback callback. Firebase's REST API exchanges provider credentials for Firebase credentials; REST Firestore requests authenticated with those Firebase tokens are checked by Firestore Security Rules. The native app therefore does not require the Google Apple SDK's signing/Keychain-access-group setup. **This is not Apple notarization**: distribution remains ad hoc signed, as before. [Desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app), [Firebase Auth REST API](https://firebase.google.com/docs/reference/rest/auth), [Firestore REST authentication](https://firebase.google.com/docs/firestore/use-rest-api).

The packaged-app checks also verify that OAuth configuration comes from the embedded app resources, not SwiftPM’s build-directory fallback, and exercise a temporary Keychain item and a simulated browser callback without using a real Google account. This establishes local callback/storage feasibility, not approval of the real Google OAuth configuration.

- The Android app (since 1.8.6) runs the website's `account.js` and signs in with the phone's own account picker, because Google's sign-in page doesn't open inside an app. See [android.md](android.md#google-sign-in-and-sync). Its practices are marked `Android`; earlier ones from the app say `web`.

## Protocol and storage

Each practice is stored at `users/{uid}/practices/{documentKey}`. The key is the unpadded base64url encoding of the original ID's UTF-8 bytes, supporting IDs from old backups. Its payload is:

```text
id, schemaVersion: 1, originInstallationId, writerRevision,
operationId, deleted, record, updatedAt
```

`record` contains the existing backup fields (`id`, original offset-bearing `start`, `seconds`, `cycles`, `planned`, `timing`, optional `steps`, `cycleSteps`, `device`, `manual`). `planned` is the number of cycles set; for freestyle cycles (since 1.8.6), as for manual entries, it equals `cycles`. `cycleSteps` (since 1.8.4) is flat, five numbers per completed cycle; the rules check its length (`cycles × 5`) and keep it off manual entries, and the apps check each number when reading, as they do for backups. A tombstone has `deleted: true` and `record: null`. `updatedAt` is a Firestore server timestamp, not the device clock.

An originating installation increases `writerRevision` for every durable change. An upload transaction or conditional REST commit accepts a greater revision from that origin even if its duration is shorter. Retries of the same operation are idempotent. Older revisions cannot restore discarded cycles. A callback acknowledging revision 1 cannot remove locally pending revision 2. Same-revision conflicts and different-origin collisions preserve the local payload separately for export and review. The backup merge's “longer duration wins” behavior is not used for sync.

Going back from cycle 2 into cycle 1 produces a tombstone if no complete cycle remains; completing it again restores that same ID with a higher revision. End-now still discards the whole unfinished cycle. Identical checkpoints produce no new operation, and timer ticks do not generate cloud writes.

The website uses a memory-only Firestore cache and account/history listeners for the active account. IndexedDB owns its durable queue. The Mac queries changes by server `updatedAt`, inclusively, with pagination and document-ID ordering, on local changes, on window activation, and every 30 seconds while the app is active and its window is visible. Since 1.8.5 it also keeps the menu bar's number current with the window closed: when the Mac wakes or unlocks, when the network returns, when the chakra is clicked, and every two minutes while the screen is on and unlocked. Nothing is asked while the Mac is asleep, locked, or offline. A failed sync is tried again after 30 seconds, three times, then at the usual pace. A sync that finds nothing new costs two document reads and writes nothing. Native sync is eventually consistent within those intervals. Initial downloads and reconnects consume reads; each signed-in device also checks its account state.

## Deletion on the free plan

`users/{uid}` contains a small control document whose state is initially `active`. Rules allow only the matching authenticated UID to create it. A recent sign-in is required to change it permanently to `deleted`; clients can never reactivate or delete the marker.

Deletion reauthenticates, marks the account deleted, removes its practice documents in batches, and finally deletes the Firebase Auth user and the initiating device's account cache. If deletion is interrupted, sign in to the same account and retry **Delete account and cloud history**. The irreversible marker blocks all further practice writes throughout retries, including stale queued uploads. A subsequent new Firebase UID is a separate account.

**A minimal UID-keyed deletion marker is intentionally retained.** It contains no practice records, email, name, or Google tokens. Removing it would let an old still-valid Firebase token recreate the account path. There is no unattended server cleanup in this Spark implementation: deletion must finish from a connected client. Offline devices, signed-out account caches, recovery backups, and exported files can retain copies; remove those separately when necessary. Clients that observe the deletion marker clear the matching cache and stop uploads.

Firestore rules deny other UIDs and guests, validate field names and bounds, and enforce record origin and increasing revisions. No service-account private key or web OAuth client secret belongs in the app or website. The public Firebase app configuration identifies the project; rules provide access control. No Analytics SDK is initialized.

## Google console configuration

The owner has enabled Google, supplied a Desktop OAuth client for this project, and confirmed the website domain. Both client configurations are enabled. Real Mac sign-in and credential restoration pass. On 12 December 2026, the owner added `https://swadarshan-chakra.web.app/__/auth/handler` to the **Web application client whose ID starts `111229080630-u53k`** while retaining the default Firebase handler. Google now accepts this callback. An isolated browser using the built website, real Firebase configuration, and production CSP reached Google account selection through both popup and same-tab sign-in. Popup cancellation returned safely to the website. These browser checks stopped before account selection and uploaded no history.

1. Open [Firebase Authentication](https://console.firebase.google.com/project/swadarshan-chakra/authentication). Click **Get started**, enable **Google**, select the project support email, and save. Configure the OAuth consent screen's branding, audience, and any test users in [Google Auth Platform](https://console.cloud.google.com/auth/overview?project=swadarshan-chakra).
2. Check Authentication's authorized domains include `swadarshan-chakra.web.app`. For the **web** OAuth client, authorize `https://swadarshan-chakra.web.app/__/auth/handler` as a redirect URI. Keep the existing Firebase domain's handler if Google created it. Same-origin redirect configuration matters for Safari storage restrictions. [Firebase redirect setup](https://firebase.google.com/docs/auth/web/redirect-best-practices).
3. In [Google Auth Platform → Clients](https://console.cloud.google.com/auth/clients?project=swadarshan-chakra), create a **Desktop app** OAuth client in the same project. Download its JSON to `config/google-desktop-client.json` (gitignored). Do not use the web client's secret in this file. The desktop client is a public installed-app client; any desktop `client_secret` provided by Google is not a confidential backend credential.
4. In the Google provider's external/allowed client IDs, include the desktop client ID if it is not already accepted. Test the actual token exchange; do not assume a desktop audience is accepted solely because web login works. [Google provider client configuration](https://docs.cloud.google.com/identity-platform/docs/web/google).
5. Review `config/auth.local.json` (already prepared locally from the Firebase web registration; otherwise copy `config/auth.example.json`). Set `enabled` to `true`, then run `node scripts/configure-auth.mjs`. It imports the desktop JSON and writes public native and web configurations. Neither source configuration contains the desktop client value. `scripts/package-auth.py` injects that value into the packaged app before signing, using the ignored local download or `GOOGLE_DESKTOP_CLIENT_SECRET` in CI. That GitHub Actions secret has been configured. It never prints credentials.
6. Deploy the tested rules with `firebase deploy --only firestore:rules,firestore:indexes --project swadarshan-chakra`. Build with `npm ci && npm run build` and `./scripts/build-app.sh`. The website deploys from `.web-build`, not the source directory.
7. Validate the release with real Mac login, cancel, restart/restore, Google account switching, Mac ↔ web practice sync, and deletion with designated test accounts. Check popup and same-tab redirect on Safari, iPad Safari, and Chrome. The completed checks and remaining device checks are recorded below; guest-history migration remains an explicit user action.

The automated emulator suites do not create production users or practices. The explicit real-Google check opens the owner’s browser and, after consent, provisions only their account control document; it never uploads guest or fabricated practice records. The emulator fixtures use a `demo-` project and disposable local browser profiles.

## Validation and development

Use Node **24.12 or newer** for the pinned Firebase 13 SDK; Java 17+ is needed by the currently used Firestore emulator. Swift checks and app packaging use the repository's existing CLT-compatible toolchain script.

```sh
npm ci
npm test
npm run build
./scripts/check.sh
npm run test:emulators
./scripts/build-app.sh
"dist/Swadarshan Chakra.app/Contents/MacOS/SwadarshanChakra" --verify-auth
"dist/Swadarshan Chakra.app/Contents/MacOS/SwadarshanChakra" --verify-history
```

`--verify-auth` checks isolated native account persistence, Keychain restore/sign-out, random callback state rejection, PKCE and nonce. `--verify-auth-emulator` additionally exercises native REST sync, and the background sync with practices arriving from another device, against Auth on port 9099 and Firestore on 8080 after the rules test loads this repository's rules. It never targets the production project.

The security tests cover guests, cross-user access, invalid payloads, origin changes, lower/same revisions, cycle tombstones, restores, recent-auth deletion, marker immutability, and stale writes after deletion. Pure storage tests cover concurrent transactions, rollback, account boundaries, queued acknowledgements, and conflicts. The existing engine/history/browser checks protect guest practice and cycle-ending behavior.

Local validation: 70 Swift core checks (1,119 assertions), 37 web engine checks, 15 web history checks, 5 sync/storage tests, the Firestore rule suite, 12 emulator-backed account browser checks, 86 guest browser checks, 12 packaged callback/Keychain/resource checks, the packaged history suite, and native REST emulator round trips passed.

Since 1.8.6 the same run also opens the page as the Android app bundles it, beside the website, with a stand-in for the phone's account picker (`Tests/auth/android-page-checks.mjs`): 33 checks in all. They cover a closed picker, a refusal by Google, a debug build, signing in, adding guest practices, sync in both directions, a practice made offline, staying signed in, export, sign-out, and deletion.

Run the account browser fixture with `CHROME_BIN` pointing to a Chrome/headless-shell executable: `firebase emulators:exec --project demo-chakra --only auth,firestore 'node --test Tests/auth/emulator-checks.mjs && node Tests/auth/browser-checks.mjs'`. It uses an isolated temporary profile, only fixture accounts, and production CSP plus local emulator connections. It checks guest migration consent, acknowledged manual practice, account switching deferred during practice, account separation/restoration, deletion-cache clearing, and mobile layout.

Live validation on 12 December 2026: the packaged Mac app completed real Google browser sign-in, exchanged the provider credential for a Firebase session, saved it in Keychain, and accessed the private Firestore account control document. A separate invocation restored the saved account and accessed Firestore without another login. Neither check uploaded practice history. An initial real login exposed a missing embedded configuration value; that packaging bug is fixed and covered by the packaged check. The sign-in timeout was increased from three to ten minutes after an unattended attempt expired, and the successful login used the rebuilt app. After the owner saved the Web callback, Google stopped returning `redirect_uri_mismatch`. The built website's real Firebase popup, popup cancellation, and same-tab redirect passed in an isolated Chromium browser under production CSP, with no website JavaScript or CSP errors. Both sign-in routes reached Google's account-selection page; these checks did not sign into a Google account.

Release validation: the account-security CI, website deployment, and Mac release workflows all passed. The deployed HTML, CSS, app modules, and public auth configuration match the local build; the Firebase bundle's executable code matches, with only generated license-comment differences. The live site's popup, cancellation, and same-tab redirect also passed against the production domain in an isolated browser. The published Mac archive was downloaded: its SHA-256, version/build, code signature, and all 12 packaged auth checks passed. Temporary extracted release files were removed after verification. Completing website login with the owner's account remains a user-driven check.

To repeat the live checks, run `"dist/Swadarshan Chakra.app/Contents/MacOS/SwadarshanChakra" --verify-google-sign-in`, complete Google sign-in in the browser, then run the same executable with `--verify-google-restore`. These checks use the real account, save its Firebase credential in Keychain, and provision only its private account control document. They do not upload practice history. Main-branch workflows deploy the built website and publish the packaged Mac release.

Release limitations: real website Google login, real two-device production practice sync, and Safari/iPad redirect behavior remain unverified. Emulator success and native login do not establish those results.

The Google sign-in images are unmodified pre-approved PNGs from [Google's branding asset bundle](https://developers.google.com/identity/branding-guidelines). They are served locally with the app; the website does not fetch decorative assets from Google.
