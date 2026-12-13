# Android app scope

Prepared 13 December 2026 against version 1.8.1. This is a proposed implementation and an artwork review, not an Android release.

## Recommended approach

Package the existing web app with **Capacitor**, bundle the artwork for offline practice, and adapt the interface for a portrait phone. Keep the existing Firebase project, accounts, Firestore database, and practice format. This reuses the tested JavaScript practice engine, history calculations, and sync queue instead of creating a third implementation of those rules.

Firebase provides the account and data services; we still need to build the Android interface, touch navigation, lifecycle handling, and installable package. Capacitor supports adding a native Android runtime to an existing JavaScript app with a build output directory, which this repository already has. [Capacitor setup](https://capacitorjs.com/docs/getting-started), [Android runtime](https://capacitorjs.com/docs/android).

A native Kotlin/Compose app would require another UI and practice-engine implementation. A Trusted Web Activity could display the hosted site through the user's browser, but would need an offline web-app strategy and gives us less direct control over the app lifecycle. For this app, a bundled Capacitor build is the recommended starting point. [Trusted Web Activity overview](https://developer.chrome.com/docs/android/trusted-web-activity).

## What already exists

| Area | Reuse | Android work |
| --- | --- | --- |
| Practice | `web/engine.js`, all three timing modes, cycle checkpoints, back-step semantics | Gestures and native lifecycle events |
| History | `web/history.js`, manual entries, per-cycle average over the last seven calendar days | Portrait layout and native file import/export |
| Sync | `web/account.js`, `web/sync-state.js`, existing Firestore rules | Native Google sign-in adapter; verify durable storage in the Android WebView |
| Interface | Responsive setup, account, history, completion screens | Phone spacing, reachable controls, system-bar and keyboard insets |
| Artwork | Originals in `5_pictures/`, chakra and dial resources | Owner-reviewed portrait framing; bundle suitable assets |
| Build | Existing Node build outputs `.web-build` | Capacitor config, Android Gradle project, signed APK/AAB and CI |

The current web step renderer uses centered `object-fit: cover`. It has left/right **tap** navigation, not swipe navigation. Its browser visibility and wake-lock handlers are useful starting points, but do not establish that Android backgrounding, screen locking, or process death behave correctly.

Android Studio and an Android SDK are installed on this Mac. The SDK has multiple platform versions available. The compatible JDK, Gradle, Capacitor, and plugin versions still need to be pinned and verified by a real Android build.

The read-only Firebase CLI check (`firebase apps:list ANDROID --project swadarshan-chakra --json`) returned no registered Android apps on 13 December 2026. Android registration is still to be done; no Firebase configuration was changed during this scope.

## Confirmed touch controls

The owner confirmed left/right swipes and tap-to-toggle controls on 13 December 2026.

| Action | Result |
| --- | --- |
| Swipe left across the artwork | Advance once. From an introductory card, begin the step immediately, matching the current next-step action. |
| Swipe right across the artwork | Return to the preceding step, using existing reset/checkpoint rules. No action at the first step. |
| Tap artwork on an actual step | Show or hide text, timer, and controls. Never change the step. |
| Tap a cycle or dial introduction | Keep its content visible. The rotating chakra and cycle number are never hidden. |
| Pause button | Pause and reveal the controls. Resume restores the previous visibility choice. |
| Android system Back during practice | Open the pause controls; it must not silently end practice or navigate the WebView away. |
| End after this cycle | Complete the current cycle and stop, as on Mac/web. |
| End now | Ask for confirmation, discard the unfinished cycle, keep completed cycles and their time. |

Swipes apply only to the practice surface. Setup and history retain ordinary vertical scrolling. Interactive controls, dialogs, sliders, and text fields must not initiate a step swipe. Ignore short or mostly vertical drags, multiple fingers, canceled gestures, and gestures that began before the current screen transition. One completed gesture produces at most one transition, with no synthetic click afterward.

Keep Android's edge-back gesture available; navigation swipes should start inside the artwork, away from the system edge. Keep visible Previous/Next controls as an accessible alternative when the overlay is shown. Paused screens use explicit buttons and ignore step swipes. Add a brief first-use hint: “Swipe left for next · right to go back · tap to show controls.”

## Portrait layout

- Setup: compact chakra/header, cycles and timing controls, a prominent Begin meditation button, and the exact existing “Add spinned cycles manually” action. History remains below a clear divider in the same scroll.
- Step: artwork occupies the available phone viewport. A compact top row shows cycle/step and Pause. The lower overlay shows the form name and time without covering essential artwork. Tap can hide this overlay.
- Cycle introduction: centered spinning chakra with its golden aura and cycle number; both always visible.
- Dial introduction: fit the complete circular dial; do not crop it to fill a tall phone.
- Pause and end confirmation: clearly outlined/labeled buttons in a sheet that fits above the system navigation area.
- Completion, history, account, and manual-entry screens: one column, readable values, at least 48 dp touch targets, keyboard-safe fields, and no horizontal page overflow.

Design first for a portrait phone, but handle tablets, foldables, rotation, larger text, and varying aspect ratios. Do not assume a single 9:16 screen or depend on an orientation lock to make the UI work.

## Artwork decisions

Open [the interactive portrait review](docs/android/crop-review.html). It reads the original files and previews a crop with CSS; it does not edit any image or change the app. Switch between 9:16, 9:19.5, and 9:20. For each step, compare **Fill phone** with **Keep entire image**, adjust framing, and record what must remain visible. Download the choices to preserve them outside the browser.

| Step | Original dimensions | Decision to review |
| --- | --- | --- |
| 1 · बीज रूप | 3840 × 2160 | Keep the central point of light. Decide how much of the surrounding golden rings is essential. |
| 2 · विश्व महाराजन | 4622 × 3600 | A centered portrait retains the central figures, palace, and light. Decide whether the surrounding figures and gardens must also remain. |
| 3 · पूज्य स्वरूप | 1672 × 941 | A full-height portrait cuts the outstretched hands and some of the globe. Recommend reviewing the complete-image option first. |
| 4 · परम पवित्र ब्राह्मण | 1672 × 941 | Centering preserves the upper light and face. A tall 9:20 crop clips the sides of the seated figure; compare with the complete image. |
| 5 · फरिश्ता स्वरूप | 1671 × 941 | The two figures are spread horizontally. A narrow full-height crop cannot retain both faces; recommend keeping the complete image unless the owner chooses a different composition. |

For a roughly 16:9 original, a 9:20 full-height crop retains only about **25% of its width**. Steps 3–5 then supply only about **423 pixels across**; simply enlarging that crop cannot create missing detail. If a full-screen portrait composition is preferred for these images, we should first look for higher-resolution originals or agree on separately prepared portrait artwork. A centered crop is not a quality solution by default.

Use the supplied originals, not the small web thumbnails. Keep them unchanged. Store approved framing separately, with source dimensions, positioning, fit mode, and the aspect ratio reviewed. “Keep entire image” can display the original against a quiet background without inventing or removing image content. Check important faces, hands, light points, and the globe against the text overlays at each target phone size.

**Awaiting owner input:** framing/composition for the five steps. All choices in the review begin unapproved. Framing edits or a phone-ratio change clear the affected review markers.

The review was checked in an isolated browser: all five original images load, crop and fit modes render correctly, choices survive reload, framing changes clear review markers, and the JSON download works. Desktop, 390 px, and 320 px layouts were inspected. The original artwork verification script also passes. These are review-page checks, not Android device validation.

## Android Google sign-in and sync

Register an Android app under the existing `swadarshan-chakra` Firebase project. Choose a stable application ID before registration, then register the SHA-1 fingerprints for the debug and release signing certificates; include the Play signing certificate if distributing through Play. Obtain the Android configuration. Android Credential Manager is the current documented Google sign-in path. [Firebase Android Google sign-in](https://firebase.google.com/docs/auth/android/google-signin).

Put sign-in behind a platform adapter. On Android, obtain the Google ID token through Credential Manager using the existing web/server client ID as the token audience, then pass the credential into the app's Firebase JavaScript Auth session. Keep that session as the authority for the reused Firestore sync code. Use the same adapter for reauthentication before deletion, and clear the credential state on sign-out. Verify cancellation, offline failure, account switching, and restoration after restarting the app. [Firebase credential exchange](https://firebase.google.com/docs/auth/web/google-signin#advanced_handle_the_sign-in_flow_manually).

The website's popup/redirect buttons and the Mac desktop OAuth client are not the Android login implementation. Google authorization must not run inside the app's embedded WebView. [Google OAuth browser policy](https://developers.google.com/identity/protocols/oauth2/policies#use-secure-browsers).

Continue using the existing per-account queue, explicit guest-history migration, duplicate handling, origin/revision checks, and deletion marker. The Android installation gets its own installation ID and an “Android” device label. Keep account changes deferred during practice. A new database or Cloud Functions service is not part of this design. Actual sync usage still counts toward the project's existing quotas; adding Android does not guarantee a particular monthly cost.

## Lifecycle, storage, and offline behavior

Bundle the app and approved artwork so guest practice can start without a network connection, including on first launch. Use native app-state callbacks to pause when backgrounded or locked and require an explicit resume on return. Background time must not count. Keep the screen awake only during active practice, then release it. Capacitor exposes app-state and Android back-button events for this integration. [App lifecycle API](https://capacitorjs.com/docs/apis/app).

Preserve current timing rules: a visible timed-mode pause counts as practice; a freestyle pause does not. Card introductions, confirmation screens, and time away never count. Completed-cycle checkpoints must be durable as they happen, not only in a final exit callback that Android might never deliver. A killed app must reopen with completed cycles saved and the unfinished cycle discarded, without duplicate uploads.

Validate IndexedDB and Firebase session persistence in the packaged WebView before relying on the existing browser storage. Use native file-picker/share or document-save flows for backup import/export, including the backup before guest migration; a browser download link alone is not sufficient. Keep the app's local origin stable across updates so history and sessions remain accessible. Restrict the native bridge to bundled app content and open external links outside it.

## Delivery sequence

1. **Artwork review and portrait prototype:** settle framing, safe areas, and swipe/tap behavior with the owner. The review page is ready now; it is not the final app UI.
2. **Offline Android build:** add Capacitor, bundle the assets, implement gestures, lifecycle/back handling, and native backup operations. Produce a debug APK and test it on an emulator and a real phone.
3. **Account integration:** configure the Android Firebase client, add native Google sign-in, and verify Mac ↔ web ↔ Android history, offline queues, migration, sign-out, and deletion behavior.
4. **Release:** produce a signed APK for direct installation. Prepare an AAB and store materials if Play Store distribution is wanted. Keep signing material out of git and preserve the key for future updates.

No existing app version is changed by this scope or review. The next shipped upgrade should follow the owner's patch sequence: **1.8.2**, then **1.8.3**, with an increasing Android `versionCode`. Public distribution route, application ID, release signing, and the owner's Android test device can be settled before their respective implementation/release steps.

## Acceptance checks

- All five images load offline; agreed content remains visible at short and tall portrait ratios. Cycle/chakra/dial introductions stay visible when step controls are hidden.
- Swipe left/right works once per gesture, taps only toggle step controls, and taps on buttons never also navigate. Android edge-back and TalkBack remain usable.
- Timed and freestyle pause accounting matches existing behavior; lock, background, incoming interruptions, and app restart do not inflate practice time.
- End after cycle, end mid-cycle, back across a cycle boundary, restart, and process death preserve exactly the completed cycles.
- Average per cycle over the last seven calendar days, manual practice, scrollable history, and backups match Mac/web behavior.
- Google sign-in cancellation and relaunch are safe; a signed-in practice reaches the other two platforms without duplicate entries. Guest migration preserves explicit selections and requires a successful backup before removing guest records.
- App updates preserve history, queued writes, and account state. Release signing and Firebase fingerprints work in the actual installable build.
