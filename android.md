# Android app

Built 23 December 2026 for version 1.8.4 (build 16). The app runs the practice offline from the website's own files, bundled in the APK. Since 1.8.6 (24 December 2026) it can sign in with Google and share one history with the Mac and the website. Since 1.8.7 (25 December 2026) taps on the sides step, a practice can start in landscape, and the screens have room to breathe. Play Store distribution and testing on a physical phone are still to come.

## Approach

`android/` is a small native shell: one activity (`MainActivity.kt`) with a WebView, serving the files `scripts/build-web.mjs` puts in `.web-build` from `https://appassets.androidplatform.net/`. That address never reaches the network, and it stays the same across updates, so the history kept in the WebView's storage stays readable. The practice engine, history, screens, account sync, and their checks are the website's. Only `app.js` and `app.css` gained an Android section, active when the activity's bridge (`window.SwadarshanAndroid`) is present.

The 13 December scope proposed Capacitor. A plain WebView does the same job with no npm or plugin dependencies, and gives direct control of the volume keys, the screen, the system bars, and Back, which are the parts this app needs from Android. The build uses AGP 8.11.2, Kotlin 2.2.10, compileSdk/targetSdk 36, and minSdk 26 (Android 8). Its libraries are AndroidX activity and core, and for signing in AndroidX Credentials 1.6.0 and Google's `googleid` 1.2.0 (1.2.1 needs a newer Kotlin compiler).

The APK asks for internet access and the network's state, only to sign in and sync; Android grants both without a question. The activity serves the page with a content security policy that lets it reach nothing but Google's sign-in service and Firestore, and open no other page inside itself. External links open in the browser.

## Controls

The owner asked for these on 23 December 2026, and for the taps on the sides on 25 December:

| Action | Result |
| --- | --- |
| Tap the right side of a step or a card, or swipe left | Next step, as Space. On a card the step begins at once; from a pause it resumes and moves on. |
| Tap the left side, or swipe right | The step before, as ⌘Z, with the same letting-go of time. Nothing while paused or on the first step. |
| Volume + / Volume − | Next / previous step, exactly as the taps and swipes. Held keys move once. The volume itself never changes during a practice. Outside one, the keys work as usual. |
| Tap the middle of a step | Shows or hides its text and controls, as S. Cards keep their chakra, dial, and cycle number, and take no tap there. |
| Redo this session, once a practice has finished | Begins another at once with the same cycles and time, sideways again if **Start sessions in landscape** is ticked. |
| Back (button or gesture) | Pauses, and again resumes, as Esc. It cancels a restart/end question and closes the Add practice form. On setup or completion the app goes into the background. |

Since 1.8.9 the website takes the same taps on a touch screen, from the same code; the swipes stay the app's, because in a browser a swipe may lead back to the last page. Each side is 30% of the screen's width and the middle 40%, upright or sideways. Going back lets go of a step's time, so what isn't clearly a tap on a side does nothing:

- A tap is under 0.6 seconds, by the touch's own clock, and moves less than 12 CSS pixels. A thumb resting on the screen isn't one.
- The outermost 10 pixels take none: that is where fingers wrap around the phone.
- Within 18 pixels of a button nothing steps, because Android may give such a tap to the button.
- A swipe has to travel at least 56 pixels, mostly sideways. Vertical drags, second fingers, cancelled touches, and gestures begun before the screen changed do nothing.

TalkBack uses the web's Next/Previous halves, which are off for touches here. The hint row on a step reads **Vol − Previous step · Back Pause · Vol + Next step**, followed by "Tap the right side for the next step, the left to go back, the middle to hide this text". The pause row reads **Back Resume · Vol + Next step**. Setup notes name a tap and the volume key instead of Space.

## Screen, bars, and leaving the app

- **Begin to the end of a practice:** running, paused, or answering a confirmation.
  - The activity sets `FLAG_KEEP_SCREEN_ON`, so the screen never sleeps between volume-key presses.
  - It hides the status and navigation bars (immersive; a swipe from the edge shows them for a moment).
  - It takes the volume keys.
- **Completion and setup:** all three are released.
- **First practice:** Android shows its one-time "Viewing full screen" notice. It holds the keys until **Got it** is tapped.
- **Leaving the app, locking the phone, or a call:** pauses the practice and saves its completed cycles, as leaving the page does. Coming back leaves it paused until it is resumed.
  - The app's own lifecycle decides this, not the page's focus. Pulling down the notification shade, or the system's notice, leaves the practice running.
- **Landscape:** with **Start sessions in landscape** ticked in setup, the screen is sideways for the same span, Begin to the end, and upright on setup, completion and history. The page asks (`setOrientation`) and the activity requests `SENSOR_LANDSCAPE` or `PORTRAIT`, both of which hold whether the phone's auto-rotate is on or off; sideways, it can be held either way round. Unticked, as it is at first, the screen turns with the phone (`UNSPECIFIED`). The choice is kept in localStorage as `startsInLandscape`. On tablets and unfolded phones, Android 16 leaves the orientation to the person and ignores such requests.
- **Layout:** the page sits below the status bar on setup and history, 20 pixels clear of it. A night-coloured band fades in behind the bar's icons once something has scrolled beneath them. The activity passes the bar and camera-cutout insets to CSS as `--inset-*`, which app.css prefers over `env(safe-area-inset-*)`. Phones have their own spacing and type sizes in app.css, on the website too; until 1.8.7 they shared those of small computer windows, which the owner found "way too compact".
- **Opening the app:** the page stays hidden (`is-starting` on `#app`, on the website too) until app.js has laid it out, so only the night shows between the splash screen and the finished page. The account button comes a moment later, into room kept for it.
- **Turning chakras:** both turn in small steps, 15 a second in the header and 30 at the centre of the circle, and hold still behind a panel. Scrolled down to the history, nothing is drawn. On an emulator that draws with the processor, setup takes about 40% more of it than in 1.8.6; a smooth 60 a second would take about 70% more.
- **Keyboard:** the on-screen keyboard shortens the page, for the Add practice form.
- **Other:** turning and folding the phone keep the page and the practice as they are. If the system stops the page's renderer, the page starts again rather than the app crashing.

## Pictures in portrait

Every step's picture fills the screen. On one held upright (aspect ratio 4:5 or narrower) that shows only part of its width, about a quarter on a tall phone, so each keeps the part that matters most:

| Step | In view on a phone held upright |
| --- | --- |
| 1 · बीज रूप | The point of light and the inner golden ring |
| 2 · विश्व महाराजन | The light, the palace, and the central figures, drawn a tenth larger so that the golden frame is left out |
| 3 · पूज्य स्वरूप | The light, the figure, and the globe; the outstretched hands are outside |
| 4 · परम पवित्र ब्राह्मण | The light and the seated figure |
| 5 · फरिश्ता स्वरूप | The figure beneath the light, on the left; the one on the right is outside |

The numbers are `uprightFocus` and `uprightZoom`, in `Stage.swift` for the Mac's tall windows and in `engine.js` for the website and this app. The text then stands over the picture's subject, so its shade is deeper there and as tall as the column of text; a tap in the middle hides both. Sideways, nothing has changed.

Until 1.8.6 the whole picture was shown on a blurred copy of itself. On 24 December 2026 the owner found that "horrible", with nothing above and below, and asked for the pictures to be cropped to fill the screen. [The portrait review](docs/android/crop-review.html) can still be used to try other crops. Pictures 3 to 5 were supplied 941 pixels tall, so on a tall phone they are drawn about two and a half times larger and look a little soft; larger originals would be sharper.

## History and backups

Without an account, history is the website's guest history in the WebView's localStorage. Completed cycles are saved as they happen. Android's automatic app backup is on, so a new phone restored from a Google backup gets the guest history back. The account's sign-in and its copy of the history are kept out of that backup (`data_extraction_rules.xml`, `backup_rules.xml`): signing in on the new phone brings them back.

- **Export backup…** opens Android's save dialog (Storage Access Framework) with the usual `Swadarshan Chakra backup YYYY-MM-DD.json` name. The app then says where the file went.
- **Import backup…** opens the document picker. Importing works as on the Mac and web: nothing is duplicated.

## Building and signing

```sh
./scripts/build-android.sh          # signed release APK → dist/Swadarshan-Chakra-<version>.apk, and onto the open emulator
./scripts/build-android.sh debug    # debuggable build (WebView DevTools enabled) for testing
./scripts/install-android.sh        # only installs the APK in dist/ on the open emulator
```

**On a phone,** install the APK in `dist/`, or the one attached to the latest GitHub release. A debug build is another app to Google, which never signs it in.

The owner asked on 23 December 2026 for every update to be installed on the running emulator. `install-android.sh` picks the one with a window and updates the app in place, so its history stays. Emulators started with `-no-window` belong to another project's tests and are left alone. Set `ANDROID_SERIAL` to use another device. Without an open emulator, and on GitHub, nothing is installed.

The script builds the website first. It needs the Android SDK (`ANDROID_HOME`, default `~/Library/Android/sdk`) and a JDK 17+ (default: Android Studio's). The version name and code come from `packaging/Info.plist` (`CFBundleShortVersionString`, `CFBundleVersion`), so the Mac and Android apps always share a version.

The release key is `config/android-release.jks`, a 4096-bit RSA key with the certificate `CN=Swadarshan Chakra`, valid 100 years. `config/android-signing.properties` names it and holds its password. Both are git-ignored. Every update must be signed with this key to install over the app and keep its history, so keep copies somewhere safe. Its SHA-1 fingerprint, which Google sign-in knows the app by, is `9B:51:0D:34:21:90:34:87:AC:61:62:5C:C3:2D:52:8F:A9:C8:95:3D`.

Every push to `main` that changes the app, the website, or `android/` also builds the APK in the [release workflow](.github/workflows/release.yml) on Linux. Its `android` job restores the key from two repository secrets (added 23 December 2026). `ANDROID_KEYSTORE_BASE64` holds the keystore in base64, and `ANDROID_SIGNING_PROPERTIES` holds the contents of `config/android-signing.properties`. The job runs the web checks, builds with `./scripts/build-android.sh`, and checks with `apksigner` that the certificate's SHA-1 is printed. It then attaches `Swadarshan-Chakra-<version>.apk` and its SHA-256 checksum to release `v<version>`, beside the Mac app. Without the secrets, the job skips the APK with a warning. If the key is ever replaced, update both secrets.

## Google sign-in and sync

Google refuses to open its sign-in page inside an app's WebView ([secure browsers](https://developers.google.com/identity/protocols/oauth2/policies#use-secure-browsers)), so the website's popup can't work here. Instead:

1. **Sign in with Google** calls the bridge's `signIn()`, and Android's Credential Manager opens the phone's own account picker (`GetSignInWithGoogleOption`). A phone with no Google account is offered to add one.
2. The activity gives the page Google's ID token through `window.androidSignedIn`, or says why there is none: `cancelled`, `refused` (Google didn't accept the app, or the phone is offline), `test-copy` (a debug build), `unavailable` (no Google Play services, or too old), or `failed`. Android reports a refusal as a cancellation too, with the same status, so `whyNoToken` goes by the message: `[16] Account reauth failed` for a refusal, `[16] Cancelled by user` for a closed picker. The app also logs it (`adb logcat -s SwadarshanChakra`).
3. `account.js` exchanges the token for a Firebase session (`signInWithCredential`). From there everything is the website's: the per-account copy and upload queue in IndexedDB, the Firestore listeners, the choice of guest practices to add, duplicates, and the deletion marker. See [auth.md](auth.md).

What differs from the website is in `account.js` behind `hooks.phone`:

- One button to sign in, and no popup code, so nothing is asked of the network until someone signs in.
- Deleting the account asks for it again with the picker. Another account can't confirm it.
- Signing out also has the picker forget the account.
- Guest practices are added without saving a backup first, since the guest history stays on the phone as it was.
- Exports open Android's save dialog, and questions use Android's own dialog.

**Registration.** The Android app `com.swadarshan.chakra` was added to the Firebase project `swadarshan-chakra` on 24 December 2026, with the owner's approval, as `1:111229080630:android:39abb0a92250621a83b497`, with the release key's SHA-1. Firebase created its Android OAuth client. Tokens are made out to the project's web client (`google_client_id` in `strings.xml`). None of these are secrets. Publishing on Google Play would add Play's own signing certificate: register its SHA-1 as well. No Firestore rule changed.

**Testing it.** Real sign-in needs the release key, so only the release build has it. A debug build installs beside the release as `com.swadarshan.chakra.debug`, and may use the Firebase emulators on the Mac. To try it there: bundle `Tests/auth/android-account.js` over `.web-build/account.js`, write an `auth-config.json` for the project `demo-chakra`, assemble the debug build, and forward ports 9099 and 8080 with `adb reverse`.

On 25 December 2026 the owner installed a debug build left in `android/app/build/outputs/apk/debug` by such a test, and it only said "Sign-in cancelled". Since then a debug build is called **Test Swadarshan Chakra** and says that it can't sign in, and a release build deletes any debug build from that folder.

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

For Google sign-in (1.8.6), on a separate Android 15 emulator with WebView 124, by touch and volume key, with the Firebase emulators behind it:

- **Debug build: 15 checks.** Signed out, nothing is asked of the network. Google's own page opens on a phone without an account, and going back leaves everything as it was. Then, with a stand-in for the picker's answer: signing in, adding a guest practice, a practice marked `Android` reaching the cloud, one made without a connection waiting and syncing once it's back, staying signed in after the app is stopped, airplane mode, Android's question before removing the saved copy, and signing out.
- **Debug build: 4 backup checks.** Android's backup holds the guest history and nothing of the account. After a reinstall and restore, the guest history is back and nobody is signed in.
- **Debug build: 2 background checks.** A practice made elsewhere is there at once when the app comes back to the front, and within ten seconds if the connection was lost meanwhile.
- **Leaving the picker without an account,** in both builds: the release says that the sign-in was cancelled, the debug build that it is a test copy. The rule that tells a refusal from a closed picker was also run on ten of the library's own exceptions.
- **The real project** accepts requests from the app's address: its sign-in settings, a made-up token (refused as unreadable, as it should be), and Firestore's cross-origin check.

For taps on the sides, landscape, and the new layout (1.8.7), on the same kind of Android 15 emulator, by real touches in a debug build, 77 checks:

- **Taps: 23.** The right, the left, and the middle, on cards, steps, and from a pause; a resting finger, the very edges, and a near miss of Pause, which do nothing; swipes and volume keys as before.
- **Landscape: 39.** Begin turns the screen and the end turns it back, with auto-rotate on, off, and off with the screen locked sideways; through a pause, the End now question, and leaving the app and coming back; the choice remembered.
- **The phone itself turned on its side: 9.** Setup stays upright with the option on, the practice goes sideways either way round, and without the option the screen follows the phone.
- **Look: 6.** The header's distance from the status bar, and its two rows with the account button and before it; nothing wider than the screen; nothing shown until it is laid out; the chakra's turning (24° a second, clockwise); and the band behind the status bar.
- **Opening the app,** filmed: from the splash screen straight to the finished page, with only the account button joining it.
- **Signed release build: 12 checks** of two practices in landscape, with auto-rotate off and on, read through the accessibility tree: the setting, the turn and the turn back, taps, volume keys, Back, and the way home.
- **The phone's own rotation lock,** with auto-rotate off, stays as it was through a landscape practice, after it, and when the app is stopped halfway, so other apps open as before.

For the new cycle of ages, the redo, and the taps now shared with the website (1.8.9), on the same emulator:

- **Debug build: 90 checks,** the 77 above and 13 new: a middle tap left and right of the centre on the first step; the new dial's picture and size; and **Redo this session** with auto-rotate off, unlocked and locked sideways, which turns the screen again, completes, turns it back, and keeps both practices.
- **Signed release build: 15 checks,** the 12 above and 3 of the redo.

Not yet verified: a physical phone, Android 8 to 14 for sign-in, 3-button navigation, TalkBack, a foldable, and process death mid-practice.
