# Android app

Built 23 December 2026 for version 1.8.4 (build 16). The app runs the practice offline from the website's own files, bundled in the APK, with guest history kept on the phone. Google sign-in, Play Store distribution, and testing on a physical phone are still to come. The scope written on 13 December (artwork review, sign-in plan) is kept below where it still applies.

## Approach

`android/` is a small native shell: one activity (`MainActivity.kt`) with a WebView, serving the files `scripts/build-web.mjs` puts in `.web-build` from `https://appassets.androidplatform.net/`. That address never reaches the network, and it stays the same across updates, so the history kept in the WebView's storage stays readable. The practice engine, history, screens, and their checks are the website's, unchanged. Only `app.js` and `app.css` gained an Android section, active when the activity's bridge (`window.SwadarshanAndroid`) is present.

The 13 December scope proposed Capacitor. A plain WebView does the same job with no npm or plugin dependencies, and gives direct control of the volume keys, the screen, the system bars, and Back, which are the parts this app needs from Android. The build uses AGP 8.11.2, Kotlin 2.2.10, compileSdk/targetSdk 36, and minSdk 26 (Android 8). Its only libraries are AndroidX activity and core.

The APK asks for no permissions, not even internet access. The bundled `auth-config.json` disables accounts, so `account.js` and Firebase are left out. External links open in the browser.

## Controls

The owner asked for these on 23 December 2026:

| Action | Result |
| --- | --- |
| Swipe left across a step or a card | Next step, as Space. On a card the step begins at once; from a pause it resumes and moves on. |
| Swipe right | The step before, as ⌘Z, with the same letting-go of time. Nothing while paused or on the first step. |
| Volume + / Volume − | Next / previous step, exactly as the swipes. Held keys move once. The volume itself never changes during a practice. Outside one, the keys work as usual. |
| Tap the middle of a step | Shows or hides its text and controls, as S. The middle is the central 60% of the screen's width. Cards keep their chakra, dial, and cycle number. |
| Tap near either side | Nothing, so holding the phone by its edges never changes a step. The web's tap-the-halves navigation is off in the app; TalkBack can still use the halves' Next/Previous buttons. |
| Back (button or gesture) | Pauses, and again resumes, as Esc. It cancels a restart/end question and closes the Add practice form. On setup or completion the app goes into the background. |

A swipe has to travel at least 56 CSS pixels, mostly sideways. Vertical drags, second fingers, cancelled touches, and gestures begun before the screen changed do nothing. The hint row on a step reads **Vol − Previous step · Back Pause · Vol + Next step**, followed by "Swipe left for the next step, right to go back · Tap the middle to hide the text". The pause row reads **Back Resume · Vol + Next step**. Setup notes name the volume key instead of Space.

## Screen, bars, and leaving the app

- **Begin to the end of a practice:** running, paused, or answering a confirmation.
  - The activity sets `FLAG_KEEP_SCREEN_ON`, so the screen never sleeps between volume-key presses.
  - It hides the status and navigation bars (immersive; a swipe from the edge shows them for a moment).
  - It takes the volume keys.
- **Completion and setup:** all three are released.
- **First practice:** Android shows its one-time "Viewing full screen" notice. It holds the keys until **Got it** is tapped.
- **Leaving the app, locking the phone, or a call:** pauses the practice and saves its completed cycles, as leaving the page does. Coming back leaves it paused until it is resumed.
  - The app's own lifecycle decides this, not the page's focus. Pulling down the notification shade, or the system's notice, leaves the practice running.
- **Layout:** the page sits below the status bar on setup and history, with a night-coloured band behind the bar's icons as they scroll. The activity passes the bar and camera-cutout insets to CSS as `--inset-*`, which app.css prefers over `env(safe-area-inset-*)`.
- **Keyboard:** the on-screen keyboard shortens the page, for the Add practice form.
- **Other:** rotation and folding keep the page and the practice as they are. If the system stops the page's renderer, the page starts again rather than the app crashing.

## Pictures in portrait

On a screen held upright (aspect ratio 4:5 or narrower), each step shows its whole picture centred on a blurred, dimmed copy of itself, with the counters above and the title, time, and buttons below. Filling a phone would crop the 16:9 pictures to about a quarter of their width, and step 5's two figures would both be lost. Sideways, the picture fills the screen as on a computer.

The same rule applies to the website on phones and to a tall Mac window (FullScreenStageView, `upright`), so the three match. The owner has not yet chosen per-step framing; the review below is still open if they want full-bleed portrait crops instead.

## History and backups

History is the website's guest history in the WebView's localStorage. Completed cycles are saved as they happen. Android's automatic app backup is on, so a new phone restored from a Google backup can bring the history back. That restore has not been tested.

- **Export backup…** opens Android's save dialog (Storage Access Framework) with the usual `Swadarshan Chakra backup YYYY-MM-DD.json` name. The app then says where the file went.
- **Import backup…** opens the document picker. Importing works as on the Mac and web: nothing is duplicated.
- The backup is how phone practice reaches the Mac until sign-in exists.

## Building and signing

```sh
./scripts/build-android.sh          # signed release APK → dist/Swadarshan-Chakra-<version>.apk
./scripts/build-android.sh debug    # debuggable build (WebView DevTools enabled) for testing
```

The script builds the website first. It needs the Android SDK (`ANDROID_HOME`, default `~/Library/Android/sdk`) and a JDK 17+ (default: Android Studio's). The version name and code come from `packaging/Info.plist` (`CFBundleShortVersionString`, `CFBundleVersion`), so the Mac and Android apps always share a version.

The release key is `config/android-release.jks`, a 4096-bit RSA key with the certificate `CN=Swadarshan Chakra`, valid 100 years. `config/android-signing.properties` names it and holds its password. Both are git-ignored. Every update must be signed with this key to install over the app and keep its history, so keep copies somewhere safe. Its SHA-1 fingerprint, needed later for Google sign-in, is `9B:51:0D:34:21:90:34:87:AC:61:62:5C:C3:2D:52:8F:A9:C8:95:3D`.

Every push to `main` that changes the app, the website, or `android/` also builds the APK in the [release workflow](.github/workflows/release.yml) on Linux. Its `android` job restores the key from two repository secrets (added 23 December 2026). `ANDROID_KEYSTORE_BASE64` holds the keystore in base64, and `ANDROID_SIGNING_PROPERTIES` holds the contents of `config/android-signing.properties`. The job runs the web checks, builds with `./scripts/build-android.sh`, and checks with `apksigner` that the certificate's SHA-1 is printed. It then attaches `Swadarshan-Chakra-<version>.apk` and its SHA-256 checksum to release `v<version>`, beside the Mac app. Without the secrets, the job skips the APK with a warning. If the key is ever replaced, update both secrets.

## Verification

On the Android 16 (API 36) Pixel 7 emulator, WebView 159, with real `adb` touches, swipes, and key events:

- **Debug build: 30 practice checks.**
  - Freestyle by default.
  - A tap on Begin.
  - Volume +/− through cards and steps, with the music volume unchanged.
  - Left and right swipes, a vertical drag that changes nothing, middle taps that hide and show the text, and edge taps that do nothing.
  - Back to pause and resume; Volume + and a left swipe from a pause.
  - Home and return leaving the practice paused, and Resume.
  - A whole cycle completed by volume key and kept.
  - The keep-screen-on flag during practice and pause, and its release after completion. These checks read the flag with DevTools detached, because WebView keeps the screen on while DevTools is attached.
- **Debug build: 5 backup checks** through Android's own save and open dialogs, including re-importing the same file.
- **Debug build: 8 rotation and ending checks.**
  - The practice continues sideways, filling the screen.
  - It is whole again upright.
  - End now asks first, and Back cancels the question.
  - Ending with no completed cycle returns to setup and keeps nothing.
- **Debug build: 5 focus checks.**
  - Android's first-time notice shows, and the practice keeps running under it.
  - After Got it, volume up works.
  - The notification shade doesn't pause; going home does.
- **Signed release build: 13 checks** of the same core flow, read through the accessibility tree without DevTools.
- **Signed release build: 7 screen-timeout checks.** With the timeout set to 15 seconds:
  - The screen went dark on setup.
  - It stayed on through 25 untouched seconds of a step, and of a pause.
  - It went dark again after the practice.

Not yet verified: a physical phone, other WebView versions, 3-button navigation, TalkBack, a foldable, process death mid-practice, and restoring Android's app backup.

## Still to do: Google sign-in and sync

Register an Android app under the existing `swadarshan-chakra` Firebase project with the application ID `com.swadarshan.chakra` and the release key's SHA-1 above, plus a debug key's and the Play signing certificate's if used. This changes the Firebase project, so it waits for the owner. Android Credential Manager is the current documented Google sign-in path. [Firebase Android Google sign-in](https://firebase.google.com/docs/auth/android/google-signin).

Put sign-in behind a platform adapter. On Android:

- Obtain the Google ID token through Credential Manager, using the existing web/server client ID as the token audience.
- Pass the credential into the page's Firebase JavaScript Auth session, which stays the authority for the reused Firestore sync code.
- Use the same adapter for reauthentication before deletion, and clear the credential state on sign-out.
- Verify cancellation, offline failure, account switching, and restoration after restarting the app. [Firebase credential exchange](https://firebase.google.com/docs/auth/web/google-signin#advanced_handle_the_sign-in_flow_manually).

Google authorization must not run inside the app's WebView. [Google OAuth browser policy](https://developers.google.com/identity/protocols/oauth2/policies#use-secure-browsers). Enabling sync also means bundling `account.js` again, adding the INTERNET permission, and checking the Firebase API key's restrictions against the app's origin.

Continue using the existing per-account queue, explicit guest-history migration, duplicate handling, origin/revision checks, and deletion marker. The Android installation gets its own installation ID and an "Android" device label. Keep account changes deferred during practice.

## Artwork review (open)

[The interactive portrait review](docs/android/crop-review.html) compares **Fill phone** with **Keep entire image** at 9:16, 9:19.5, and 9:20. The app currently keeps the entire image in portrait.

| Step | Original dimensions | Filling a portrait phone |
| --- | --- | --- |
| 1 · बीज रूप | 3840 × 2160 | Keeps the central point of light; loses most of the golden rings. |
| 2 · विश्व महाराजन | 4622 × 3600 | A centred crop keeps the central figures, palace, and light. |
| 3 · पूज्य स्वरूप | 1672 × 941 | Cuts the outstretched hands and some of the globe. |
| 4 · परम पवित्र ब्राह्मण | 1672 × 941 | Keeps the face and upper light; clips the seated figure's sides. |
| 5 · फरिश्ता स्वरूप | 1671 × 941 | Loses both figures' faces: only a hand and light remain. |

For a roughly 16:9 original, a 9:20 full-height crop retains only about 25% of its width: steps 3–5 would supply about 423 pixels across. Full-screen portrait framing would need higher-resolution originals or separately prepared portrait artwork.
