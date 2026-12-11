# Google sign-in and practice sync

Status: proposal for review, not implemented. Prepared 11 December 2026 against app version 1.6.0.

The proposed first release lets someone sign in with the same Google account on the Mac app and website and see the same practice history, manual entries, totals, and statistics. Practice remains available without an account and without an internet connection. Signing in enables cloud sync; it does not control the meditation timer on another device.

## Recommended approach

Use **Firebase Authentication with Google sign-in**, plus **Cloud Firestore for practice records**, in the existing `swadarshan-chakra` Firebase project, subject to checking its configuration. Authentication establishes the user's identity; Firestore stores the data shared by their devices. Use the Firebase UID as the account key, never an email address. The Firebase Apple and web SDKs support exchanging Google sign-in for Firebase authentication. [Apple authentication guide](https://firebase.google.com/docs/auth/ios/google-signin), [web authentication guide](https://firebase.google.com/docs/auth/web/google-signin).

| Component | Responsibility |
| --- | --- |
| Google sign-in + Firebase Authentication | Sign in, restore the account, refresh credentials, sign out |
| Cloud Firestore | Store each account's practice records and deliver changes to connected devices |
| Local account storage + durable upload queue | Save immediately, work offline, retry safely after reconnecting or restarting |
| Small authenticated backend functions | Provision an account's sync profile and delete its cloud data reliably |

```mermaid
flowchart LR
    M[Mac app and local history] <-->|Practice records| D[(Firestore, separated by Firebase UID)]
    W[Web app and local history] <-->|Practice records| D
    M -->|Google credential| A[Firebase Authentication]
    W -->|Google sign-in| A
    A -->|Identity checked by access rules| D
```

## What the repository already provides

| Existing piece | Consequence for this work |
| --- | --- |
| [.firebaserc](.firebaserc) selects `swadarshan-chakra`; [firebase.json](firebase.json) configures Hosting | Reuse this project if appropriate. Repository files do not establish whether Authentication, Firestore, billing, or OAuth clients are already configured in the console. |
| [Package.swift](Package.swift) targets macOS 13 and has no external dependencies | Native SDK compatibility and the command-line build need a small feasibility implementation first. |
| [PracticeStore.swift](Sources/SwadarshanChakra/PracticeStore.swift) writes a local JSON history; [web/app.js](web/app.js) uses one `practiceHistory` localStorage entry | Neither is separated by account or maintains a durable sync queue today. |
| [PracticeHistory.swift](Sources/MeditationCore/PracticeHistory.swift) and [web/history.js](web/history.js) share record IDs and a version-one backup format | Preserve these IDs and backup compatibility. Share protocol fixtures between Swift and JavaScript. |
| The current backup merge prefers the copy with more seconds | This is unsuitable for sync: a newer correction can legitimately contain fewer cycles and fewer seconds. |
| Completed-cycle checkpoints can be removed by going back a step | Sync must transmit reductions and removals, not merely append records. |
| The release script signs ad hoc; the website has a strict same-origin Content Security Policy | Native signing and web authentication/network policy changes are part of the implementation. |

The Firebase console and Apple developer account have not been inspected or changed for this proposal.

## First-release behavior

| Situation | Proposed behavior |
| --- | --- |
| No account | Continue using the app and local history as today. A small **Sign in to sync** action appears in the setup/completion header. |
| Google sign-in | Use Google's standard sign-in flow and button treatment. Request identity scopes only; no Drive, Gmail, or Calendar access. |
| First sign-in on a device | Explain which Google account is selected and offer **Add this device's history to my account** or **Keep it on this device** before uploading existing guest history. |
| Signed in | Show the account and a restrained status: **Synced**, **Syncing**, **Saved on this device · offline**, or **Sign in again**. Keep account controls out of the meditation artwork. |
| Practice or manual entry saved | Save locally first. Queue the changed record, then send it when authenticated and online. Connected devices update their history and derived statistics. |
| Offline, server unavailable, or storage quota reached | Practice continues. Preserve queued changes and show the problem without blocking the timer. Never report “Synced” before a server acknowledgement. |
| Active practice | Remote history changes may update totals, but never change its step, countdown, pause state, or chosen final cycle. Account switching waits until the practice ends. |
| Sign out | Stop listeners and uploads, clear the displayed account history, and return to the separate guest history. Pending work stays tied to its original account. |
| Different Google account | Load only that UID's local and cloud data. Never upload account A's history or queued writes into account B. |

Include manual practices and imported backups. Compute the calendar, streaks, lifetime totals, and the last-seven-days average per cycle from the merged records using the existing logic. Do not sync derived statistics independently.

Keep timing preferences, full-screen behavior, countdown visibility, and other device settings local in the first release. Live session handoff, simultaneous control of one practice, additional login providers, and a new history-editing interface are later features.

## Native sign-in: resolve this first

The preferred path adds `GoogleSignIn`, `FirebaseAuth`, and `FirebaseFirestore` through Swift Package Manager. Register the native app with bundle ID `com.swadarshan.chakra`, add the Firebase configuration and reversed-client-ID URL scheme, and route the authentication callback through the existing AppKit lifecycle. Restore the account on launch and use the SDKs' credential storage rather than putting tokens in preferences or history. Google's guide includes a macOS URL-event handler. [Mac integration](https://developers.google.com/identity/sign-in/ios/sign-in).

**The current ad-hoc signing pipeline does not meet Google's documented credential-storage setup.** Google specifies an Apple-issued signing certificate and a macOS Keychain access group. Its native SDK setup also specifies an **iOS-type OAuth client for macOS**, alongside the appropriate web/server client ID for backend identity. Validate these details against the configured project before creating clients. [Google setup and signing requirements](https://developers.google.com/identity/sign-in/ios/start-integrating).

The first milestone must prove sign-in, Firebase credential exchange, token restoration after relaunch, and one private Firestore read/write in a **packaged Mac app**. Check macOS 13 compatibility, the selected SDK versions, Keychain entitlements, and the command-line build. Firebase labels macOS Authentication support as partial, so an iOS tutorial alone is not sufficient evidence that the packaged Mac flow works. [Firebase Apple platform support](https://firebase.google.com/docs/ios/learn-more).

For distributed builds, plan the Apple signing identity, secure CI credential handling, and notarization. Pin reviewed dependencies in `Package.resolved`. Update packaging to include required SDK resources as well as the app's existing resource bundle. If the preferred SDK path cannot fit the available signing/toolchain setup, stop at that milestone and compare a browser-mediated OAuth alternative; that alternative is not included as an assumed fallback implementation.

## Web sign-in and deployment

Add the modular Firebase web SDK with pinned dependencies and a small bundling step that produces locally served JavaScript. The current website has no build step, so update its workflow and local development instructions together.

Use a popup from a deliberate user click where suitable, with a tested redirect flow for mobile browsers and popup-blocked cases. For the existing `swadarshan-chakra.web.app` site, configure the matching `authDomain`, authorized domain, and `/__/auth/handler` redirect URI. Firebase documents additional configuration for redirect sign-in on `web.app` hosts under modern browser storage restrictions. Test Safari and iPad Safari as well as Chrome. [Redirect setup](https://firebase.google.com/docs/auth/web/redirect-best-practices).

The current CSP permits only same-origin scripts and connections. Add the exact Google/Firebase script, frame, and connection destinations required by the chosen integration; verify them under the production headers. Preserve the other restrictions and avoid broad wildcard allowances. Update the Hosting workflow to build the web assets. Deploy Firestore rules and indexes through an appropriately scoped deployment identity; the existing Hosting credential must not be assumed to have those permissions.

## Data and conflict rules

Store one document per practice under `users/{uid}/practices/{documentKey}`. Keep the original practice ID in the payload and use a deterministic safe encoding for document keys, including IDs from older backups. Do not store the whole history as one shared document.

| Data | Proposed fields |
| --- | --- |
| Existing practice payload | `id`, `start` with its original UTC offset, `seconds`, `cycles`, `planned`, `timing`, optional `steps`, `device`, `manual` |
| Sync metadata | `schemaVersion`, `originInstallationId`, monotonically increasing `writerRevision`, `operationId`, server `updatedAt`, `deleted` |
| Local account state | UID, records, acknowledged revisions, pending operations, migration decisions, sync status |

Preserve original practice dates and offsets so uploading from another time zone does not move a practice to a different calendar day. Keep unknown per-form timings absent for manual or legacy records. Existing backups may include historical partial practices; retain them as recorded rather than applying today's completion rule retroactively.

The following rules are application design decisions, not behavior provided automatically by Google login:

1. **A live practice has one originating installation.** Only that installation advances or rewinds that session in this release. A different device creates independent practice IDs and cannot resume an already-running session.
2. **Write revisions, not maximum durations.** Atomically increment the originating record's revision with each durable change. Apply a larger revision even when its payload has fewer cycles or fewer seconds. Do not use the current “longer record wins” backup merge or device wall-clock timestamps to resolve sync.
3. **Retry idempotently.** While online, use a Firestore transaction to compare the stored origin/revision and apply a newer operation. Replaying an acknowledged operation changes nothing. Reject stale revisions; flag conflicting payloads at the same revision rather than choosing arbitrarily.
4. **Transmit removals explicitly.** If going back removes the last completed cycle, send a tombstone for that practice ID. A stale offline copy must not recreate it. If the originating practice completes a cycle again, a higher revision can replace that tombstone. Retain tombstones for the first release; do not expire them without a separate stale-client strategy.
5. **Merge independent practices by ID.** Same-ID imports do not overwrite a newer cloud revision. Different-ID records that appear to describe the same sitting are offered for review during import/migration; an overlap in clock time alone is not grounds for silently deleting cloud data.
6. **Recompute locally.** Apply remote changes to history and insights without modifying `SessionEngine`. Coalesce identical checkpoints; never send the 200 ms timer ticks to Firestore.

Firestore's offline cache uses last-write-wins for multiple changes to one document. That does not enforce the rules above. Prefer an explicit account-scoped local queue and memory-only Firestore cache initially, so pending writes and account transitions have one owner. Firestore transactions fail offline; keep work queued locally until they can run online. [Offline behavior](https://firebase.google.com/docs/firestore/manage-data/enable-offline), [transaction behavior](https://firebase.google.com/docs/firestore/manage-data/transactions).

On the Mac, store history and its pending operations in one atomically written account-state file. On the web, use an IndexedDB transaction for the record and queue entry, including coordination between tabs. Keep the version-one JSON export as a separate history-only view of this data; sync metadata and credentials do not belong in backups.

## Preserve the cycle-ending behavior

| Example | What every synced device must eventually show |
| --- | --- |
| Finish cycle 1, end during step 3 of cycle 2 | One completed cycle, with only cycle 1's time |
| Plan 3 cycles, choose End after this cycle during cycle 2 | Two completed cycles and their time; original plan remains 3 |
| End during cycle 1 | No new practice entry |
| Cycle 1 was uploaded; go back from cycle 2 into cycle 1 | Remove that completed-cycle checkpoint through a newer revision/tombstone, including on other devices |
| Complete that cycle again | Restore the same practice ID once, with the newer time |
| An old device reconnects with the earlier, longer copy | Its stale payload does not restore discarded time |
| Two devices record different sessions offline | Both sessions appear after reconnecting, once each |

## Existing history and account lifecycle

Before migrating, save a local recovery backup. Preserve the guest history until migration is acknowledged. Fetch the account's existing records, match IDs, show possible duplicate sittings, and upload only the accepted entries. Record which account the user attached them to so retries, reinstall flows, or switching accounts do not silently attach the same guest data elsewhere. Exact-ID conflicts keep the current cloud revision and expose any differing local copy for review.

Partition storage into guest and UID-specific profiles. Capture the owning UID at practice start and tag every queued operation and asynchronous callback with it. On sign-out/account change, detach listeners and fence late callbacks before switching the visible profile. Retained account caches become visible only for the matching authenticated identity; they never turn into guest data. Offer an explicit way to remove an account's local cache, explaining any unsynced work before deletion.

Use a server-owned account control document at `users/{uid}` with an active/deleting state. An idempotent backend operation provisions it only after checking that the authenticated Firebase user still exists, is enabled, and has an unrevoked session. Clients cannot create or reactivate this control document. Every practice write requires an existing active account document.

Include **Delete account and cloud history** in the account controls. Require recent authentication and explicit confirmation. A trusted, retryable backend operation marks the account as deleting, blocks further writes, removes its practice documents and subcollections, deletes the Firebase Auth user, and finally removes the control document. A missing account document also denies practice writes, so old queued writes cannot recreate data; provisioning must not recreate a deleted Firebase user. Do not offer an arbitrary caller-supplied deletion path. Offer export first. Firebase documents using a callable function for recursive data deletion. [Deletion approach](https://firebase.google.com/docs/firestore/solutions/delete-collections).

Update the application's privacy text: signed-in practice history is stored in Firebase, while guest practice remains local. The current “no accounts / app never goes online” wording will need to reflect this opt-in feature. Do not add Analytics as a side effect of adding Firebase.

## Access control and operating cost

Firestore rules must require an authenticated UID matching the path, validate the payload and allowed fields, and enforce revision/origin invariants. Deny access to another account's records and deny writes while an account is being deleted. Treat public Firebase app configuration as identifiers, not as the security boundary. Keep service-account keys and Apple signing private keys out of both app bundles and browser assets. [Firestore rules](https://firebase.google.com/docs/firestore/security/rules-conditions), [Firebase configuration](https://firebase.google.com/docs/ios/learn-more).

Keep listener ownership explicit and detach unused listeners. An initial history download, reconnections, migration, and repeated corrections all consume operations; a timer tick should consume none. Current Firestore free quotas include 1 GiB stored data, 50,000 document reads/day, and 20,000 writes/day. These are planning context, not a guarantee that a deployed app costs nothing. Choose the database location and usage alerts after checking the actual project. [Firestore quotas](https://firebase.google.com/docs/firestore/quotas).

The proposed deployed account-lifecycle functions require the Blaze plan. Confirm billing before choosing that production setup. Google authentication and routine record synchronization still use Firebase SDKs; the small backend handles account provisioning and deletion. [Functions deployment requirements](https://firebase.google.com/docs/functions/get-started).

## Implementation sequence and acceptance

| Stage | Deliverable and exit condition |
| --- | --- |
| 1. Native feasibility and cloud inventory | Confirm project ownership/configuration, signing identity and SDK compatibility; prove packaged Mac login, credential restoration, and an isolated Firestore write. |
| 2. Data contract and local storage | Shared fixtures for revisions, tombstones, account boundaries, and legacy migration; atomic local record/queue persistence on both platforms. |
| 3. Authentication UI | Mac and web sign-in, cancellation, restoration, sign-out, account display, and reauthentication; meditation still works without login. |
| 4. Sync and migration | Listen, upload, retry, reconcile, show status, and attach selected guest history. Verify the complete cycle-ending matrix above. |
| 5. Account lifecycle and access rules | Deny cross-user access; verify provisioning, resumable deletion, and stale-client behavior; establish billing and deployment permissions. |
| 6. Release validation | Real Mac ↔ web synchronization, Safari redirects, offline/relaunch recovery, an app upgrade, documentation, signed packaging, and staged rollout. |

Use Firebase Auth and Firestore emulators for automated two-user isolation, invalid writes, stale operations, retry ordering, and migration tests. Real Google sign-in still needs testing on registered apps and approved test accounts; an emulator pass does not prove OAuth redirects or Keychain persistence. [Authentication emulator](https://firebase.google.com/docs/emulator-suite/connect_auth).

Acceptance also requires: manual entries appearing exactly once on both devices; unchanged statistics for the same merged history; no cross-account upload after signing out with pending work; no loss after a local write failure; cancellation leaving guest history untouched; and current version-one backups continuing to import/export.

Expected repository changes include native `AuthService` and `HistorySyncService` adapters, a shared sync contract alongside `MeditationCore`, account-aware `PracticeStore` and `SessionModel`, web auth/storage/sync modules, header account controls, `Package.swift` and SDK resource packaging, OAuth configuration and entitlements, the web build/CSP, Firestore rules/indexes, emulator tests, account-lifecycle functions, and both deployment workflows. The meditation state machine should remain independent of authentication and networking.

Before implementation, settle four external setup choices: use of the existing Firebase project, Apple signing/team availability, Firestore location and billing for the deletion function, and the Google OAuth consent screen's intended audience/test accounts. The recommended product defaults are optional sign-in, history-only sync, and a choice before uploading existing guest history.
