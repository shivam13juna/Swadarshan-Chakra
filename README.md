<p align="center">
  <img src="docs/images/icon.png" width="120" alt="The gold Swadarshan Chakra">
</p>

<h1 align="center">Swadarshan Chakra</h1>

<p align="center">
  <b>स्वदर्शन चक्र</b> · a calm, full-screen companion for the Swadarshan Chakra meditation on your Mac
</p>

<p align="center">
  <a href="https://github.com/shivam13juna/Swadarshan-Chakra/releases/latest"><b>Download for Mac</b></a> · <a href="https://swadarshan-chakra.web.app"><b>Practice in your browser</b></a>
  <br>
  <sub>Mac app: macOS 13 Ventura or later · Apple Silicon · Free · Works entirely offline</sub>
</p>

<br>

![The setup screen: the five forms in a circle around the turning chakra, with your practice settings on the right](docs/screenshots/setup.jpg)

## What it does

Swadarshan Chakra guides you through five consecutive forms of spiritual self-awareness, one at a time. Each form's picture fills your screen while you contemplate it. When its time is up, the hand on the cycle of ages turns to where the next form stands, and the next form begins. After the fifth, the circle starts again. One pass through all five forms is a **cycle**. At the end, you can see how you spent your time, step by step and cycle by cycle. Every practice is kept, and **your journey**, below setup and every finished practice, shows how your practice is growing: a calendar of your days and their cycles, your trend, and the hours you tend to practice.

You choose how many cycles to practice and how much time to give them. The app keeps time, so you don't have to. Or practice freestyle: with no timer, with no set number of cycles, or with neither.

No Mac, or nothing to install? The same practice runs in any modern browser at **[swadarshan-chakra.web.app](https://swadarshan-chakra.web.app)**, on a computer or a phone. Your settings and your practice history stay in that browser, and a backup file carries your history between the browser and the Mac app. There is also [an Android app](#on-an-android-phone), steered by swipes and the volume keys.

### The five steps

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/form-1.jpg" width="360" alt="Step 1 during practice: बीज रूप — परमधाम में"><br>
      <b>1 · बीज रूप</b> — परमधाम में<br>
      <sub>Beej roop, Paramdham me</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/form-2.jpg" width="360" alt="Step 2 during practice: विश्व महाराजन — सतयुग में"><br>
      <b>2 · विश्व महाराजन</b> — सतयुग में<br>
      <sub>Vishwa Maharajan, Satyug me</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/form-3.jpg" width="360" alt="Step 3 during practice: पूज्य स्वरूप — द्वापर युग में"><br>
      <b>3 · पूज्य स्वरूप</b> — द्वापर युग में<br>
      <sub>Pujya Swaroop, Dwapar Yug me</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/form-4.jpg" width="360" alt="Step 4 during practice: परम पवित्र ब्राह्मण — संगम युग में"><br>
      <b>4 · परम पवित्र ब्राह्मण</b> — संगम युग में<br>
      <sub>Param Pavitra Brahmin, Sangam Yug me</sub>
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <img src="docs/screenshots/form-5.jpg" width="360" alt="Step 5 during practice: फरिश्ता स्वरूप"><br>
      <b>5 · फरिश्ता स्वरूप</b><br>
      <sub>Farishta Swaroop</sub>
    </td>
  </tr>
</table>

## Install

1. Download **Swadarshan-Chakra-…-macOS-arm64.zip** from the [latest release](https://github.com/shivam13juna/Swadarshan-Chakra/releases/latest).
2. Open the zip and drag **Swadarshan Chakra** into your **Applications** folder.
3. Open it. The first time, macOS says it can't verify the app, because it isn't notarized by Apple. Click **Done**, open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. You only need to do this once.

Swadarshan Chakra lives in your **menu bar** as a small gold chakra, with the number of cycles you've done today beside it in golden yellow. The number counts from midnight and includes practices added by hand or imported from a backup. Signed in, it keeps up with your other devices by itself, with the window closed: as soon as you wake or unlock the Mac, when it's back online, when you click the chakra, and every two minutes while the screen is on. Click the chakra to open the meditation; right-click it to quit. Closing the window (the **×** at the top right, or <kbd>⌘</kbd> <kbd>W</kbd>) ends any practice, and the chakra opens the setup screen again.

> [!NOTE]
> On an Intel Mac, build the app from source. See [For developers](#for-developers).

## Your practice, step by step

### 1. Set it up

<img src="docs/screenshots/total-time.jpg" width="320" align="right" alt="The practice panel set to 10 minutes of total time for 3 cycles, which gives 40 seconds per step">

**Cycles:** click the drop-down to choose how you'd like to set them.

- **Number of cycles** is anywhere from 1 to 108.
- **Freestyle cycles** are for when you don't know how many it will be. One follows another until you end the practice, with [**End after this cycle**](#2-meditate).

**Time** has a drop-down of its own.

- **Time per step** gives every form the time you enter.<br>*1 minute per step → 5 minutes per cycle.*
- **Total time** is the time you have for the whole practice, shared equally by every step.<br>*10 minutes for 3 cycles → 40 seconds per step.*<br>It needs a number of cycles to share the time among. Choose freestyle cycles and it becomes the same time per step.
- **Freestyle**, the default, has no countdown. Stay with each form as long as you like, and press <kbd>Space</kbd>, or click the right half of the screen, for the next. <kbd>Esc</kbd> pauses practice-time tracking until you resume.

With a timer, **Show countdown bar** puts a thin bar along the bottom of each step to show how much of its time is left. Untick it if you'd rather not see it.

Clicking a field selects its whole value, so you can type the new one straight away. The panel shows what your choice works out to. Press **Begin meditation** (or <kbd>Return</kbd>). Setup opens in Freestyle with one cycle; begin with a timer, or with freestyle cycles, and that's remembered for next time, along with the number and the time you last entered.

**Today**, at the top of the screen, shows how long you've practiced today and how many cycles. Click it, or scroll down, for [your journey](#your-journey).

<br clear="right">

### 2. Meditate

Each step fills your screen, as in [the five steps](#the-five-steps) above.

- The current **cycle** and **step** are in the top-left corner. The form's name and the time remaining are at the bottom. Freestyle cycles have no total to show: only *Cycle 03*, and *2 cycles completed*.
- The screen stays on from **Begin** until the practice ends, paused or not, on the Mac, in the browser, and on Android, so a long step never ends with the display going dark. Switch away, or hide the page, and it sleeps as usual. In a browser this needs Chrome, Edge, Safari 16.4 or later, or Firefox 126 or later, and a battery saver may refuse it.
- A thin white bar along the bottom edge shows how much of the step's time is left, unless you've turned it off. It is full as the step begins, empties as the time runs out, and holds still while paused.
- When a step's time is up, the next one begins by itself, after [a short card](#3-before-each-step) showing where it stands in the cycle of ages. Ready sooner? Press <kbd>Space</kbd>, or click anywhere on the right half of the screen. In freestyle there is no countdown and no bar: each step waits for your <kbd>Space</kbd> or click.
- Moved on too soon? Press <kbd>⌘</kbd> <kbd>Z</kbd>, or click anywhere on the left half of the screen, to go back to the step before, even from the card that follows it. That step begins again at once with its full time, and only this new sitting counts: what it had before is let go, and so is any time on the step you left, which starts afresh when you reach it again. Going back from a cycle's first step returns to the last step of the cycle before, which is then no longer complete. The first step of a practice has nothing before it, and a finished practice stays finished.
- Nothing marks the two halves, so the picture stays as it is. The cards before each step and each cycle work the same way. On the web, <kbd>Ctrl</kbd> <kbd>Z</kbd> goes back off Apple devices.
- **On a touch screen**, such as an iPad's or a phone's in the browser, tap the right side for the next step and the left side to go back. Tap the middle of a step to hide its text and buttons, as <kbd>S</kbd> does, and again to bring them back.
- <kbd>Esc</kbd> pauses, and <kbd>Esc</kbd> again carries on. In timed modes the countdown waits, but time paused with the step still counts as practice, so you can give it longer. In freestyle, paused time never counts. From the pause, <kbd>Space</kbd> or a click on the right half carries on and moves to the next step at once. You can also restart or end the practice there; the pause screen shows the keys for those.
- Choose **End after this cycle** on a step, its opening card, or the pause screen to finish the current cycle and stop before another begins. For example, during cycle 2 of 3, it finishes cycle 2 and shows the completion summary. From a pause it resumes the same step with its remaining time. **Ending after cycle 2** stays visible, with **Cancel** to continue the original plan. Step durations stay the same in both timed modes; freestyle still waits for you to move through the five steps. Going back into an earlier cycle keeps the originally chosen ending cycle. With freestyle cycles, this is how a practice ends: press it in the cycle you'd like to be the last. One practice holds up to 108 cycles, so the 108th is always its last, and says so as it begins.
- **End now**, on the pause screen, asks before stopping immediately. The unfinished cycle and **all** its practice time are discarded; completed cycles remain saved. If the first cycle is unfinished, nothing is saved. Restarting, closing, and quitting follow the same rule. Freestyle cycles have an **End now** [between cycles](#4-a-moment-between-cycles) too, which has nothing to discard.
- The **×** in the top-right corner (or <kbd>⌘</kbd> <kbd>W</kbd>) ends the practice and closes the window. The chakra in the menu bar opens the setup screen again.
- If you switch to another app or your Mac goes to sleep, the practice pauses and waits for you. Nothing moves on while you're away.

![The practice paused in the second cycle, with End after this cycle, Resume, Restart, and End now in the bottom-right corner](docs/screenshots/paused.jpg)

### 3. Before each step

![The card between the first and second steps: the cycle of ages, its white hand turned to Sat Yuga](docs/screenshots/between-steps.jpg)

Every step opens with a short card showing the cycle of ages, three quarters as high as the screen, with a white hand fixed at the swastika's centre. The hand shows where the step stands in the cycle. Between steps it turns clockwise like a clock's, from where the step you've finished stands to where the next one does:

- Before step 1, **बीज रूप**: the hand stands at the top, where the Confluence Age meets Sat Yuga. It doesn't turn; this card follows the cycle's own card.
- Before step 2, **विश्व महाराजन**: from the top to Sat Yuga.
- Before step 3, **पूज्य स्वरूप**: on to Dwapar Yuga.
- Before step 4, **परम पवित्र ब्राह्मण**: on to the Confluence Age.
- Before step 5, **फरिश्ता स्वरूप**: a little further, near the end of the Confluence Age but short of the top. The age is ending, but it isn't over yet.

After three seconds the step begins on its own. Press <kbd>Space</kbd>, or click the right half, to begin it right away; <kbd>⌘</kbd> <kbd>Z</kbd> or the left half goes back to the step before. The card isn't counted as practice time, and every step still gets its full time.

### 4. A moment between cycles

![The card that opens the second cycle: the gold chakra above the words "Cycle 2"](docs/screenshots/cycle-card.jpg)

Each cycle opens with a short card: the gold chakra from the centre of the setup screen moves round by one form in its soft golden aura, above *Cycle 1*, *Cycle 2*, and so on. After three seconds it gives way to step 1's card, and then the first step begins. Neither card is counted as practice time, and every step still gets its full time. <kbd>Space</kbd> or a click on the right half of either card begins the step at once; <kbd>⌘</kbd> <kbd>Z</kbd> or the left half goes back to the last step of the cycle before.

With freestyle cycles, this is the moment to decide on one more. **End now**, in the bottom-right corner of either card, finishes the practice there, with every cycle you've completed.

### 5. Finish

![The completed practice: time practiced and planned, then this session's cycles beside today's practices so far, this one marked](docs/screenshots/complete.jpg)

When the last cycle ends, the main panel shows how many cycles you completed this session and how long you actually practiced, beside the time you planned if you set both a timer and a number of cycles. In timed modes, that includes time paused with a step in front of you. Freestyle counts only time spent running; pauses are excluded from both the total and each step's time. Time away doesn't count in either mode: in another app, or with your Mac asleep or locked.

Below that, two tables sit side by side, so the whole summary fits on one screen.

- **This session**, on the left, shows how you spent it: each cycle's time. With more than one cycle, a last row adds them all up.
- **Today**, on the right and wider, counts the cycles you've done today and lists every practice begun today, oldest first. This session is marked in gold. Each row shows when it started, its cycles (*2 of 3* if it ended early), **Average per cycle**, and **Time practiced**. A last row adds up the day. Practices added by hand or imported from a backup count too.

The two tables are always the same height, so their rows and totals line up. Each shows up to six rows and scrolls within itself after that, keeping its column titles and last row in view. A busy day opens scrolled to your latest practice. In a narrow window or on a phone, **This session** comes first and **Today** below it.

The screen ends at its footer. Scroll down for **Step by step**, which breaks this session down further: a row per cycle with the time you gave each of the five steps, then **Average per step** and **Total this cycle**.

Further down, [your practice history](#your-journey) already includes this session. Scroll down or choose **View history** to see it.

**Back to home screen**, or <kbd>Return</kbd>, takes you to setup, ready for another practice. **Redo this session**, or <kbd>⌘</kbd> <kbd>R</kbd> (<kbd>R</kbd> on the web), skips setup: another practice begins at once with the same cycles and time. If you ended this one early, you get the whole of it again.

## Your journey

![Your practice history: four summary cards above a calendar and a list of recent sessions](docs/screenshots/journey.jpg)

Only completed cycles and their time are saved, including checkpoints during practice. An unfinished cycle contributes nothing to history, totals, or averages, even if it lasted more than a minute. Going back into a completed cycle removes that cycle and its time until it completes again; with no completed cycles, the entry disappears. Earlier history and imported backups remain readable as recorded. History follows the chakra and practice settings in one continuous scroll, beginning just below the opening screen, which ends at its footer. A gold divider, a quieter background, and the **Your practice history** heading mark the transition. Scroll down, click **Today** or **Scroll to your history**, or press <kbd>⌘</kbd> <kbd>J</kbd> (<kbd>J</kbd> on the web). The practice controls scroll away with the opening section. History appears below the session summary after a practice ends too.

- **Summary:** time practiced today and in the last 7 and 30 days, with comparisons to the previous periods. **Average per cycle** divides total practice time by all completed cycles in practices begun in the last seven calendar days, including today; timed, freestyle, manually added, and sessions ended early all contribute. Its label reads **Per cycle · last 7 days**, with minutes and seconds shown, and it displays a dash when no cycles were completed in that period. Lifetime time, practices, and cycles appear beneath the section title.
- **Calendar and sessions:** the calendar is beside a list of recent sessions, newest first. Each day shows its date and cycle count across the top, with duration below. Narrow cells prioritize the cycle count and leave duration in the selected-day summary and tooltip. Weeks begin on Monday. Select a day to filter the list, **All dates** to return, or **Show more sessions** to reach older entries. Expand a session to see whether it was completed, where it was practiced, and **Step by step**, the completion screen's table: a row per cycle with its time in each of the five steps, its **Average per step** and its **Total**, then all cycles together. Practices kept before version 1.8.4 saved only all their cycles together, so they show that row alone; a single cycle shows in full. A day with no sessions says so. The calendar's **Year** switch shows the last twelve months at a glance instead: every day shaded by its time, or by its cycles with the switch below, and what each month comes to. Click a month to open it, or step back a year at a time.
- **Personal bests:** below the sessions, your longest sitting, the most cycles in one sitting, your best week, and your longest streak, each with when it was. A streak you're still on says so.
- **Trend:** a bar for each of the last 7 days, with its date and what it comes to under it. The drop-down at its top right shows the last 30 days, the last 7 or 12 weeks, or the last 7 or 12 months instead; the switch beside it shows **Time** practiced, **Cycles** completed, or **Time per cycle**, the average time a cycle took. The **trend line** over the bars is a running average that counts recent days most, so one long or missed day doesn't sway it. The headline reads it for you: rising, steady, or easing off, with where the line is now and where it was as the chart began ("45 min a day, up from 36 min a week ago"). The current day, week, or month is dimmer, as it isn't over; the line counts it at the pace it's going. Beside the bars: the total, the average, the best, and how many of the days, weeks, or months had a practice. Averages and counts start from your first practice when that falls inside the chart.
- **Running totals:** the same drop-down has two more charts, of practice as it adds up, in time or in cycles. **This month and last** draws this month's total, day by day, over last month's, and says whether you're ahead ("2 hr 55 min ahead: 12 hr 30 min so far in November, against 9 hr 35 min by 18 October"). **Lifetime** is everything since your first practice, in one line that only ever rises.
- **Where your time goes:** each of the five steps' average time in a cycle over the last 30 days, and its share of the whole. **Over time** draws a line for each step instead, from your first practice to now, by the day, week, month, or longer, as your practice goes on: its average now, how much that has changed, and which step has grown the most.
- **When you practice:** the hours of the week you tend to practice, over the last twelve weeks. Notes beside it name your quietest part of the day, a good time for another cycle, and count the mornings you practiced at amrit vela, between 3 and 5 am. **How long** shows your average sitting in each part of the day instead, and names the one where you sit longest; a part of the day is compared once it has three sittings.

![A past session expanded: each cycle's time in each of the five steps, its average per step and total, then all cycles together](docs/screenshots/history-session.jpg)

![Personal bests; the trend in time practiced over the last 7 days, rising, with its trend line; where the time goes, step by step; and the hours of the week with the most practice](docs/screenshots/trend.jpg)

![The other views: the calendar's year, each day shaded by its time; this month's running total ahead of last month's; each step's time over the months; and the average sitting in each part of the day](docs/screenshots/months.jpg)

### Practice done elsewhere

Choose the yellow **Add spinned cycles manually** button in the setup panel, below “Five forms. One complete cycle.” and above the divider. Enter when you started, how many complete cycles you spun (1–108), and the total time in minutes and seconds (up to 24 hours). The form previews **Average per step**: total time divided by the number of cycles × five steps. For example, **3 cycles in 10 minutes → 40 seconds per step**.

**Save practice** adds one session and opens it on its date in the calendar. It is labelled **Added manually** and contributes to your totals, patterns, and weekly cycle average. Its calculated average remains visible when you expand it; individual form times are left unspecified. Manual entries travel in backups too. Cancel or <kbd>Esc</kbd> closes the form without adding anything.

### Moving your history to another device

The **Backups** menu beside the history title contains **Import backup…** and **Export backup…**. Export saves every practice to a file, such as `Swadarshan Chakra backup 2026-11-18.json`. On another Mac, or in the web version, **Import backup…** adds the practices it doesn't have yet. Nothing is replaced, and importing the same file twice changes nothing, so you can carry your history back and forth: Mac to Mac, browser to browser, or between the Mac app and a browser, either way. A practice whose time overlaps one already here by more than a minute is left out, and the import says so: it's the same sitting kept twice, timed on your iPad, say, and added by hand on your Mac. In the Mac app, both are in the **File** menu too.

## Full screen or a window

Opening the app from the menu bar shows setup in an ordinary window. **Start sessions in full screen**, at the bottom of setup, enters full screen when you press **Begin meditation**. Untick it to practice in the same window. Your choice is remembered for future sessions. A session begun from a window returns to that window when it finishes or you end it early; one begun from an already-fullscreen window keeps that mode.

You can also switch at any time, as in any Mac app: click the green window button (in full screen, move your pointer to the top of the screen to reveal it), choose **View ▸ Enter Full Screen**, or press <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd>.

## On an Android phone

The Android app is the same practice made for a phone, with the pictures on board, so it works offline. Sign in with Google and it shares one history with your Mac and the website; without an account, your history stays on the phone.

- **Install:** on the phone, download `Swadarshan-Chakra-<version>.apk` from the [latest release](https://github.com/shivam13juna/Swadarshan-Chakra/releases/latest), or copy it over with a USB cable or Google Drive, and open it. Android asks once to allow installing apps from that source. A newer copy installs over it and keeps your history.
- **Next step:** tap the right side of the screen, swipe left, or press **Volume +**. On a step's card it begins the step at once; from a pause it resumes and moves on.
- **Previous step:** tap the left side, swipe right, or press **Volume −**.
- **Hide the text:** tap the middle of a step, as <kbd>S</kbd> does on a computer, and tap again to bring it back. Only short, clean taps count: a finger resting on a side, one on the phone's very edge, or a tap that just misses a button changes nothing.
- **Landscape:** tick **Start sessions in landscape**, above **Begin meditation**, and the screen turns sideways for the whole practice and back upright when it ends, whether the phone's auto-rotate is on or off. Without it, the screen turns with the phone as usual.
- **Pause:** press **Back** (the button or the gesture). Back again resumes.
- From **Begin** until the practice ends, paused or not, the screen stays on, so the volume keys always reach the app, and the status and navigation bars are hidden. The first time, Android says how to bring them back; tap **Got it**, and until you do the volume keys still change the volume.
- Each picture fills the screen. Held upright, a phone shows the middle of it, or in the fifth the figure beneath the light; start the session in landscape, or turn the phone sideways, to see it whole.
- Leaving the app or locking the phone pauses the practice, as switching away does on the Mac. A glance at the notification shade doesn't.
- **One history everywhere:** tap **Sign in to sync**, then **Sign in with Google**, and choose the account you use on your Mac or the website. The phone's own account picker opens. You then choose which of the phone's practices to add. Without a connection, practices wait on the phone and sync later.
- Without an account, **Backups → Export backup…** saves your history, to Drive or Downloads, to import on the Mac.

## Keyboard shortcuts

| Keys | Action |
|---|---|
| <kbd>Return</kbd> | Begin · Resume · Back to home screen |
| <kbd>Space</kbd> | Next step, or start a step right away from its card; from a pause, carry on to the next step (or click the right half of the screen) |
| <kbd>⌘</kbd> <kbd>Z</kbd> | Back to the step before, during practice (or click the left half) |
| <kbd>Esc</kbd> | Pause · Resume |
| <kbd>S</kbd> | Show or hide text and controls on step artwork screens; artwork, timing, and navigation continue |
| <kbd>⌘</kbd> <kbd>J</kbd> | Down to your journey |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>E</kbd> / <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>I</kbd> | Export / Import a backup |
| <kbd>⌘</kbd> <kbd>R</kbd> / <kbd>⌘</kbd> <kbd>E</kbd> | Restart / End now, while paused (asks first) |
| <kbd>⌘</kbd> <kbd>R</kbd> | Redo this session, once it has finished |
| <kbd>⌘</kbd> <kbd>Return</kbd> | Confirm restart, end, or quit |
| <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd> | Enter or leave full screen |
| <kbd>⌘</kbd> <kbd>M</kbd> | Minimize, in a window |
| <kbd>⌘</kbd> <kbd>W</kbd> | Close to the menu bar, ending any practice |
| <kbd>⌘</kbd> <kbd>Q</kbd> | Quit (asks first if a practice is under way) |

Holding <kbd>Space</kbd> or <kbd>⌘</kbd> <kbd>Z</kbd> down never moves more than one step. Holding <kbd>S</kbd> toggles once. Cycle introductions always show the rotating chakra and cycle number; the dial cards also stay visible, and S does nothing on either card. The visibility choice returns on the next artwork step. Pausing reveals the controls, resuming restores the choice, and a new or restarted practice begins with the UI visible.

## Privacy

Guest practice works offline and keeps history on your device. Configured builds offer optional Google sign-in to sync practice history through Firebase Authentication and Cloud Firestore. Existing guest history is uploaded only after you choose to add it. Account histories and pending uploads are kept separately; signing out returns to guest history. No Analytics or advertising tracking is added.

The Android app uses the internet only to sign in and sync: without an account, nothing leaves the phone. Android's own backup carries guest history to a new phone, but never the sign-in. Mac history is stored in `~/Library/Application Support/Swadarshan Chakra`; sign-in credentials are stored in Keychain. The website uses localStorage for guest history and IndexedDB for account history. Backups contain history only. Deleting an account erases its cloud practices and leaves a small deletion marker to block stale uploads; offline devices and exported backups may retain copies. See [Google sign-in setup and rollout status](auth.md).

## For developers

<details>
<summary><b>Build, check, and release</b></summary>
<br>

Requires macOS 13 or later and Swift 5.9 or later. Apple's Command Line Tools are enough; there are no third-party dependencies. With the 27.2 Command Line Tools, whose newest SDK needs Xcode to build SwiftUI, the scripts build against the macOS 26.5 SDK the tools also include; `scripts/toolchain.sh` explains.

```sh
# Build the app into dist/ and open it
./scripts/build-app.sh --launch

# Verify the artwork, run the core checks, and compile
./scripts/check.sh
```

`build-app.sh` makes a release build for this Mac's architecture, embeds the five pictures and the icon, and signs the app locally (ad hoc). Add `--debug` for a debug build. Temporary `.app-build.*` folders are cleaned up automatically. A previous app still in use is kept until a later build can safely remove it; a failed installation preserves any copy needed for recovery.

The app also has built-in checks:

```sh
APP="dist/Swadarshan Chakra.app/Contents/MacOS/SwadarshanChakra"
"$APP" --verify-resources            # the packaged app decodes all five pictures
"$APP" --verify-timer                # live cycle card, step cards, 12-second step, and step bar; about 23 s, off screen
"$APP" --smoke-test                  # drives the real full-screen window and practice controls; takes over the screen
"$APP" --smoke-test-window           # windowed setup, session full screen, completion/early-end restoration
"$APP" --render-previews <folder>    # renders every screen to PNG, as used for the screenshots here, and a sample backup
"$APP" --verify-backup <file>        # reads a backup as Import Backup does, and says what it holds; nothing is saved
"$APP" --verify-history              # practices through the app's own model, kept in a temporary file; off screen, about a second
```

**Web version.** `web/` is the same practice for the browser. Run `npm ci && npm run build` with Node 24.12 or newer to bundle Firebase and prepare `.web-build`, then preview with `firebase serve --only hosting`. `engine.js` is a port of `MeditationCore`; `Tests/web/engine-checks.mjs` mirrors the core checks, and `check.sh` runs it when Node is installed. `history.js` ports the practice history. `Tests/web/history-checks.mjs` and the core checks read the shared fixtures `Tests/fixtures/history-v1.json` and `history-manual-v1.json`, and expect the same numbers and words, so each version reads the other's backups. The optional `manual` flag preserves manually entered practices without inventing per-form timings. The optional `cycleSteps` list (since 1.8.4) keeps each complete cycle's five step times, written flat, five numbers a cycle, because Firestore keeps no lists within lists; older versions ignore it. A practice in freestyle cycles is written with `planned` equal to its `cycles`, so every version reads it as complete. `app.js` and `app.css` follow the SwiftUI screens. Run `CHROME_BIN=/path/to/chrome node Tests/web/practice-ui-browser-checks.mjs` for isolated keyboard, timer, and layout checks of the S shortcut; that check disables account services and never uses your browser profile.

**Android app.** `android/` is a small native shell around the website's own files, bundled for offline use; see [android.md](android.md). With the Android SDK and Android Studio's JDK installed, `./scripts/build-android.sh` builds the website, then a release APK at `dist/Swadarshan-Chakra-<version>.apk`, with the version and build number taken from `packaging/Info.plist`. It is signed with the key that `config/android-signing.properties` names (`config/android-release.jks`). Neither file is in git. Keep a copy of both somewhere safe: Android installs an update over the app only when it carries the same signature, and without it the app would have to be uninstalled first, losing its history. After a release build, the script also installs it on the Android emulator you have open, as an update that keeps the app's history (`./scripts/install-android.sh` does only that). `./scripts/build-android.sh debug` builds an inspectable app for testing.

**Publishing.** Pushing to `main` publishes all three:

For each upgrade, increment the patch version by one in `packaging/Info.plist`: **1.8.1 → 1.8.2 → 1.8.3**, and so on. Also increase `CFBundleVersion` by one. Keep the major and minor numbers unless the owner explicitly requests a different version.

- **The Mac app.** The [release workflow](.github/workflows/release.yml) runs when a push changes the app, the website, or `android/`. It runs the checks, then builds, signs, and verifies the app. It publishes `Swadarshan-Chakra-<version>-macOS-arm64.zip`, with a SHA-256 checksum, as release `v<version>`, using `CFBundleShortVersionString` from `packaging/Info.plist`. A new version gets a new release. Otherwise the current version's release gets the new build, and its tag moves to that commit.
- **The Android app.** The same workflow then runs the web checks and builds the APK on Linux. It signs it with the release key from two repository secrets: `ANDROID_KEYSTORE_BASE64`, the keystore in base64, and `ANDROID_SIGNING_PROPERTIES`, the contents of `config/android-signing.properties`. It checks the signature and attaches `Swadarshan-Chakra-<version>.apk`, with a SHA-256 checksum, to the same release. Without the secrets, it skips the APK with a warning.
- **The website.** The [website workflow](.github/workflows/website.yml) runs when a push changes `web/`. It checks the engine and deploys to Firebase Hosting, using the `FIREBASE_SERVICE_ACCOUNT` repository secret. That secret is a key for the `github-deploy` service account, which can only manage Hosting.

Either workflow can also be run by hand from the Actions tab. Removing the Mac app's first-launch prompt would require Apple notarization with a Developer ID.

**Project layout**

Google sign-in, Mac/web history synchronization, and their validation are documented in [auth.md](auth.md).

| Path | Contents |
|---|---|
| `Sources/MeditationCore` | Settings, the five forms, and the session state machine: timing and freestyle, cycles, the cards before steps, pause, Space, going back a step, and the time of each step |
| `Sources/SwadarshanChakra` | The macOS app: the menu bar item, the window and full screen, and the SwiftUI screens |
| `Tests/MeditationCoreTests` | 59 deterministic checks that run without Xcode |
| `web` | The web version, published to [swadarshan-chakra.web.app](https://swadarshan-chakra.web.app) |
| `android` | The Android app: its activity, launcher icon, and Gradle build around the website |
| `Tests/web` | Node checks for the web version's engine |
| `docs` | The screenshots and icon this README uses |
| `5_pictures` | The five original pictures. The bundled copies must match them byte for byte, and `Stage.swift` maps each to its form |
| `dial_pictures` | The original cycle of ages (`yuga_chakra_v3.png`; `yuga_chakra_v2.png` is the one before it) and its hour hand (`white_clock_hand.png`), for the cards before steps. The bundled copies must match them byte for byte; `YugaDial.swift` records where the swastika's centre and the hand's base lie |
| `scripts` | Build, check, icon, and artwork-verification scripts |

[VERIFICATION.md](VERIFICATION.md) records what has been verified and how; [prd_v2.md](prd_v2.md) is the product specification.

</details>
