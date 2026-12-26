// Swadarshan Chakra in the browser. The practice logic lives in engine.js (a port of
// MeditationCore); this file mirrors the Mac app's SessionModel, its SwiftUI views, and
// AppMain's keyboard and lifecycle handling.
import {
  STAGES, stageLabel, PER_STEP, TOTAL, FREESTYLE, SessionConfiguration, SessionEngine, TimeText,
  loadPreferences, loadTimedPreferences, savePreferences, adoptFreestyleDefault,
} from "./engine.js";
import {
  CivilDate, PracticeHistory, PracticeInsights, HistoryReadError, HistoryText, practiceTimeAt, todayNumber,
  recordFromEngine, isWorthKeeping, isCompleted, importSummary, readErrorMessage,
  manuallyAddedRecord, averageSecondsPerStep, practiceTimeText, cycleRows, MEASURES, SPANS, CHARTS, DAY_PARTS,
} from "./history.js";

const MAXIMUM_UNOBSERVED_GAP = 2.5;
const TICK_MILLISECONDS = 200;
const PAUSED = "Your practice is paused.";
const AWAY = "Paused while you were away.";

const now = () => performance.now() / 1000;
const pad2 = (value) => String(value).padStart(2, "0");
const byId = (id) => document.getElementById(id);
const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
/// Worked by touch, with no keyboard or mouse of its own, as an iPad or a phone is.
const touchScreen = window.matchMedia("(hover: none) and (pointer: coarse)");
const isMac = /Mac|iPhone|iPad|iPod/i.test(navigator.userAgentData?.platform || navigator.platform || "");
/// The Android app's activity, when the page runs inside it (android/…/MainActivity.kt). It keeps the
/// screen on, turns the volume keys into steps, and hides the system bars while a practice is under way.
const androidApp = window.SwadarshanAndroid ?? null;
if (androidApp) document.documentElement.classList.add("android-app");

function make(tag, className = "", text = null) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text != null) node.textContent = text;
  return node;
}

function setText(node, text) {
  if (node.textContent !== text) node.textContent = text;
}

const storage = {
  read(key) {
    try { return window.localStorage.getItem(key); } catch { return null; }
  },
  write(key, value) {
    try { window.localStorage.setItem(key, value); return true; } catch { return false; }
  },
};

// MARK: Model (SessionModel.swift)

const engine = new SessionEngine();
adoptFreestyleDefault(storage.read, storage.write);
const saved = loadPreferences(storage.read);
// With freestyle chosen, the fields still hold the time, and the number of cycles, last entered.
const lastEntered = loadTimedPreferences(storage.read);
const savedTime = saved.isTimed ? saved : lastEntered;
const model = {
  /// Cycle after cycle until the practitioner ends the practice, rather than the number in `cyclesText`,
  /// which waits for when a number is chosen again.
  freestyleCycles: saved.isOpenEnded,
  cyclesText: String(saved.cycles ?? lastEntered.cycles),
  /// Per step or for the whole practice, as the minutes and seconds are entered, or freestyle, with no timer.
  timingMode: saved.timing,
  /// How the minutes and seconds are entered: per step or in total. Freestyle leaves them as they are,
  /// so choosing a timer again brings the same time back.
  fieldTiming: savedTime.timing,
  minutesText: String(savedTime.enteredMinutes),
  secondsText: pad2(savedTime.enteredSecondsComponent),
  pauseReason: PAUSED,
  opensInFullScreen: storage.read("opensInFullScreen") !== "false",
  /// The Android app's "Start sessions in landscape".
  startsInLandscape: storage.read("startsInLandscape") === "true",
  /// Whether each step shows the countdown bar along its bottom edge. Freestyle has no countdown to show.
  showsCountdownBar: storage.read("showsCountdownBar") !== "false",
  showsPracticeUI: true,
  /// What the last export or import did, shown with the journey's backup buttons.
  backupMessage: null,
};

// MARK: History (SessionModel's history, PracticeStore.swift)

/// Every practice kept in this browser, in the backup file's format.
const HISTORY_KEY = "practiceHistory";
let account = null;
let accountBusy = false;
const pendingHistorySaves = new Map();
let writingHistory = false;
function readHistory() {
  const text = storage.read(HISTORY_KEY);
  if (text == null) return null;
  try {
    return PracticeHistory.read(text).history;
  } catch {
    // Never write over a history that can't be read: set it aside and begin a new one.
    storage.write(`${HISTORY_KEY}.unreadable`, text);
    storage.write(HISTORY_KEY, new PracticeHistory().document());
    return new PracticeHistory();
  }
}

let history = readHistory() ?? new PracticeHistory();
let insights = new PracticeInsights(history, todayNumber());
const refreshInsights = () => { insights = new PracticeInsights(history, todayNumber()); };

/// Changes the history as it's stored now, so a practice saved in another tab is never written over.
/// Where the browser keeps nothing, the history lasts for this visit.
async function storeHistory(change) {
  if (account?.uid) return account.change(change);
  const latest = readHistory() ?? history;
  const result = change(latest);
  history = latest;
  if (!storage.write(HISTORY_KEY, history.document())) throw new Error("History could not be saved on this device.");
  refreshInsights();
  return result;
}

/// The practice under way: its own id, and when it began on this device's clock.
let practice = null;
/// Its steps, cycles, and pauses when it was last saved.
let savedState = null;
/// The practice that ended last, as the history keeps it: completion marks it among today's.
let finishedPracticeId = null;

function startPractice() {
  model.showsPracticeUI = true;
  const id = window.crypto?.randomUUID?.() ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
  practice = { id, start: practiceTimeAt(new Date()) };
  savedState = null;
}

/// Save only completed cycles, as the practice progresses and however it ends. Going back into a
/// completed cycle removes it until it completes again; zero cycles leaves no entry. `force` writes
/// even when nothing else has changed, for example as the page leaves.
function savePractice({ ending = false, force = false } = {}) {
  if (!practice) return;
  const current = practice;
  const finished = ending || engine.phase === "complete";
  const state = `${engine.transitionCount}/${engine.completedCycles}/${engine.phase === "running" ? 1 : 0}`;
  const kept = savedState != null;
  if (finished) {
    practice = null;
    savedState = null;
    finishedPracticeId = isWorthKeeping(engine) ? current.id : null;
  }
  if (!isWorthKeeping(engine)) {
    if (kept) {
      savedState = null;
      saveAutomatic(current.id, null);
    }
    return;
  }
  if (!finished && !force && state === savedState) return;
  const record = recordFromEngine(current.id, current.start, engine, androidApp ? "Android" : "web");
  if (!record) return;
  if (!finished) savedState = state;
  saveAutomatic(current.id, record);
}

function saveAutomatic(id, record) {
  if (account?.deleted) return;
  const owner = account?.uid ?? null;
  pendingHistorySaves.set(id, { owner, record });
  void retryHistorySaves();
}
async function retryHistorySaves() {
  if (writingHistory) return;
  writingHistory = true;
  let failed = false;
  try {
    for (const [id, item] of pendingHistorySaves) {
      if ((account?.uid ?? null) !== item.owner) continue;
      await storeHistory(latest => item.record ? latest.upsert(item.record) : latest.remove(id));
      if (pendingHistorySaves.get(id) === item) pendingHistorySaves.delete(id);
    }
  } catch {
    failed = true;
    model.backupMessage = "Practice could not be saved. Keep this page open and export a backup. Saving will retry.";
    render();
  } finally { writingHistory = false; }
  if (!failed && [...pendingHistorySaves.values()].some(item => item.owner === (account?.uid ?? null))) {
    queueMicrotask(retryHistorySaves);
  }
}
setInterval(() => { if (pendingHistorySaves.size) void retryHistorySaves(); }, 5000);

const cycles = () => SessionConfiguration.integer(model.cyclesText, SessionConfiguration.cycleRange);
const cyclesValid = () => model.freestyleCycles || cycles() != null;
/// "Cycle 2 of 3", or "Cycle 2" in freestyle cycles.
const cycleTitle = () => `Cycle ${engine.currentCycle}${engine.configuration.isOpenEnded ? "" : ` of ${engine.configuration.cycles}`}`;
/// "1 / 3 cycles completed", or "1 cycle completed".
const cyclesCompletedText = () => `${engine.configuration.isOpenEnded ? HistoryText.count(engine.completedCycles, "cycle")
  : `${engine.completedCycles} / ${engine.configuration.cycles} cycles`} completed`;

function configuration() {
  if (!cyclesValid()) return null;
  const cycleCount = model.freestyleCycles ? null : cycles();
  return model.timingMode === FREESTYLE ? SessionConfiguration.freestyle(cycleCount) : entered(cycleCount);
}

/// The number of cycles and the time as the fields hold them, even while either is freestyle.
const enteredTime = () => (cycles() == null ? null : entered(cycles()));

function entered(cycleCount) {
  const minutes = SessionConfiguration.integer(model.minutesText, SessionConfiguration.minuteRange(model.fieldTiming));
  const seconds = SessionConfiguration.integer(model.secondsText, SessionConfiguration.secondRange);
  if (minutes == null || seconds == null) return null;
  return SessionConfiguration.make(cycleCount, model.fieldTiming, minutes, seconds);
}

/// Why the entered time cannot be used, or null. An invalid cycle count is reported by its own field.
function durationProblem() {
  if (model.timingMode === FREESTYLE) return null;
  const minuteRange = SessionConfiguration.minuteRange(model.timingMode);
  const minutes = SessionConfiguration.integer(model.minutesText, minuteRange);
  if (minutes == null) return `Enter whole minutes from 0 to ${minuteRange[1]}.`;
  const seconds = SessionConfiguration.integer(model.secondsText, SessionConfiguration.secondRange);
  if (seconds == null) return "Enter whole seconds from 0 to 59.";
  const entered = minutes * 60 + seconds;
  if (model.timingMode === PER_STEP) {
    const [low, high] = SessionConfiguration.durationRange;
    return entered >= low && entered <= high ? null : "Choose 1 second to 120 minutes per step.";
  }
  if (entered > SessionConfiguration.maximumTotalSeconds) return "Choose up to 600 minutes in total.";
  const cycleCount = cycles();
  if (cycleCount == null) return entered === 0 ? "Allow at least 1 second for each step." : null;
  const minimum = cycleCount * STAGES.length;
  if (entered >= minimum) return null;
  return `For ${cycleCount} ${cycleCount === 1 ? "cycle" : "cycles"}, allow at least ${TimeText.duration(minimum)} (1 sec per step).`;
}

/// Switching only changes how the time is entered: the fields are converted so the practice stays the
/// same. Freestyle leaves them as they are, so choosing a timer again brings the same time back.
function setTimingMode(mode) {
  if (mode === model.timingMode || (mode === TOTAL && model.freestyleCycles)) return;
  if (mode !== FREESTYLE) {
    const converted = mode === model.fieldTiming ? null : enteredTime()?.expressed(mode);
    if (converted) {
      model.minutesText = String(converted.enteredMinutes);
      model.secondsText = pad2(converted.enteredSecondsComponent);
    }
    model.fieldTiming = mode;
  }
  model.timingMode = mode;
}

/// Freestyle cycles have no number to share a total among: it becomes the time it gave each step.
function setFreestyleCycles(freestyle) {
  if (freestyle && model.timingMode === TOTAL) setTimingMode(PER_STEP);
  model.freestyleCycles = freestyle;
}

// MARK: Actions

function begin() {
  if (engine.phase === "ready") start(configuration());
}

/// From a finished practice straight into another with the same cycles and time, without setup in between.
function redo() {
  if (engine.phase === "complete") start(engine.configuration);
}

function start(chosen) {
  if (!chosen || accountBusy || pendingHistorySaves.size || byId("account-dialog").open) return;
  // Freestyle saves the fields too, for when a timer or a number of cycles is chosen again.
  const time = chosen.isTimed && !chosen.isOpenEnded ? null : enteredTime();
  if (time) savePreferences(time, storage.write);
  savePreferences(chosen, storage.write);
  preloadArtwork();
  if (model.opensInFullScreen) enterFullScreen();
  model.backupMessage = null;
  engine.begin(chosen, now());
  startPractice();
  update();
  announce(`Practice started. ${cycleTitle()}`);
}

function nextStage(eventTime = now(), isRepeat = false) {
  const wasRunning = engine.phase === "running";
  const transitioned = engine.nextStage(now(), { eventTime, isRepeat, maximumGap: MAXIMUM_UNOBSERVED_GAP });
  if (wasRunning && engine.phase === "paused") model.pauseReason = AWAY;
  update();
  if (transitioned) announceStage();
}

/// ⌘Z (Ctrl+Z off Apple devices), or a click on the left half of a step or its card: back to the step
/// before, which begins again with its full time. What it and the step being left had practiced is let go.
function previousStage(eventTime = now(), isRepeat = false) {
  const wasRunning = engine.phase === "running";
  const wentBack = engine.previousStage(now(), { eventTime, isRepeat, maximumGap: MAXIMUM_UNOBSERVED_GAP });
  if (wasRunning && engine.phase === "paused") model.pauseReason = AWAY;
  update();
  if (wentBack) announceStage();
}

function pause(reason = PAUSED) {
  if (engine.phase === "running" || engine.phase === "confirming") model.pauseReason = reason;
  engine.pause(now());
  update();
}

/// Whether the practitioner is with the practice: the page is in front and has focus. Leaving pauses a
/// running practice; only timed modes count pauses while they're here (SessionModel.setPresent).
function setPresent(present) {
  const wasActive = engine.phase === "running" || engine.phase === "confirming";
  engine.setPresent(present, now());
  if (!present && wasActive) model.pauseReason = AWAY;
  update();
}

function resume() {
  engine.resume(now());
  update();
}

function endAfterCurrentCycle() {
  engine.endAfterCurrentCycle(now());
  update();
  if (engine.endingAfterCycle != null) announce(`Practice will end after cycle ${engine.endingAfterCycle}.`);
}

function cancelCycleEnd() {
  engine.cancelCycleEnd();
  update();
  announce(engine.configuration.isOpenEnded ? "Going on after this cycle." : "Continuing all planned cycles.");
}

/// Freestyle cycles, on the cards that open another: ends here, with those completed.
function endBetweenCycles() {
  engine.endBetweenCycles();
  update();
  announceStage();
}

function request(action) {
  engine.requestConfirmation(action, now());
  update();
}

function cancelConfirmation() {
  engine.cancelConfirmation(now());
  update();
}

function confirm() {
  // Restarting and ending keep only completed cycles and their time.
  if (engine.phase === "confirming") savePractice({ ending: true });
  if (engine.confirm(now()) === "restart") startPractice();
  update();
}

/// From a finished practice back to setup, the home screen, ready for another.
function backToHome() {
  savePractice({ ending: true });
  engine.reset();
  update();
}

/// Esc pauses a running practice and, pressed again, resumes it with the same time left
/// (SessionModel.escape). It also cancels a confirmation.
function escape() {
  if (engine.phase === "running") pause();
  else if (engine.phase === "paused") resume();
  else if (engine.phase === "confirming") cancelConfirmation();
}

/// History follows both setup and the completed session (SessionModel.showJourney).
/// Not during a practice.
function showJourney() {
  if (engine.phase !== "ready" && engine.phase !== "complete") return;
  const behavior = reducedMotion.matches ? "auto" : "smooth";
  journey.scrollIntoView({ block: "start", behavior });
  journeyTitle.focus({ preventScroll: true });
}

/// Downloads every practice kept in this browser, to import on another device or in the Mac app.
function exportHistory() {
  const name = PracticeHistory.backupName(todayNumber());
  if (androidApp) return saveOnPhone(history.document(practiceTimeAt(new Date())), name);
  const url = URL.createObjectURL(new Blob([history.document(practiceTimeAt(new Date()))], { type: "application/json" }));
  const link = make("a");
  link.href = url;
  link.download = name;
  link.hidden = true;
  document.body.append(link);
  link.click();
  link.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 60_000);
  model.backupMessage = `Downloaded ${HistoryText.count(history.records.length, "practice")} as “${name}”.`;
  render();
}

/// Adds the practices in a backup, from this browser, another device, or the Mac app, that aren't here yet,
/// leaving out any that overlap a practice already here: the same sitting, kept on both.
async function importHistory(file) {
  try {
    const { history: incoming, skipped } = PracticeHistory.read(await file.text());
    const merge = account?.uid ? await account.import(incoming.records) : await storeHistory((latest) => latest.mergeBackup(incoming.records));
    model.backupMessage = importSummary(merge, file.name, skipped);
  } catch (error) {
    model.backupMessage = readErrorMessage(error instanceof HistoryReadError ? error : new HistoryReadError("unreadable"), file.name);
  }
  journeyState.month = null;
  journeyState.selected = null;
  journeyState.visible = 5;
  journeyState.expanded = null;
  render();
}

// MARK: Timer and screen

let timer = null;

function pulse() {
  const changed = engine.tick(now(), MAXIMUM_UNOBSERVED_GAP);
  if (engine.phase === "paused") model.pauseReason = AWAY;
  update();
  if (changed) announceStage();
}

let wakeLock = null;
let wakeLockPending = false;

/// From Begin until the practice ends: running, paused, or asking to confirm.
const practiceUnderWay = () => engine.phase === "running" || engine.phase === "paused" || engine.phase === "confirming";

/// The screen stays on from Begin until the practice ends, paused or not, while the practitioner is with it,
/// as on the phone and the Mac: a long step never ends with the screen going dark. The browser lets the lock
/// go while the page is hidden, and it is asked for again on return.
const wakeLockWanted = () => practiceUnderWay() && engine.isPresent && !document.hidden;

function updateWakeLock() {
  const wanted = wakeLockWanted();
  if (wanted && !wakeLock && !wakeLockPending && navigator.wakeLock) {
    wakeLockPending = true;
    navigator.wakeLock.request("screen").then((lock) => {
      wakeLockPending = false;
      if (!wakeLockWanted()) {
        lock.release().catch(() => {});
        return;
      }
      wakeLock = lock;
      // Let go by the browser while it is still wanted, as some browsers do to save power: ask again.
      lock.addEventListener("release", () => {
        if (wakeLock !== lock) return;
        wakeLock = null;
        updateWakeLock();
      });
    }, () => { wakeLockPending = false; });
  } else if (!wanted && wakeLock) {
    const lock = wakeLock;
    wakeLock = null;
    lock.release().catch(() => {});
  }
}

function update() {
  savePractice();
  if (engine.phase === "running") {
    timer ??= window.setInterval(pulse, TICK_MILLISECONDS);
  } else if (timer != null) {
    window.clearInterval(timer);
    timer = null;
  }
  updateWakeLock();
  updateAndroidPractice();
  render();
}

let androidPracticing = false;
let androidOrientation = "any";

/// From Begin until the practice ends, the Android app keeps the screen on, takes the volume keys, and
/// hides the system bars; pauses and confirmations are still the practice. With "Start sessions in landscape"
/// the screen is sideways for as long, and upright the rest of the time, whatever the phone's auto-rotate says;
/// without it, the screen turns with the phone as in any app.
function updateAndroidPractice() {
  if (!androidApp) return;
  const practicing = practiceUnderWay();
  if (practicing !== androidPracticing) {
    androidPracticing = practicing;
    androidApp.setPracticing(practicing);
  }
  const orientation = !model.startsInLandscape ? "any" : practicing ? "landscape" : "portrait";
  if (orientation !== androidOrientation) {
    androidOrientation = orientation;
    androidApp.setOrientation(orientation);
  }
}

// MARK: Elements

const app = byId("app");
const views = {
  overview: byId("overview"), card: byId("cycle-card"), dial: byId("dial-card"), stage: byId("stage"),
};

const overviewScroll = byId("overview-scroll");
const journey = byId("journey");
const orbit = byId("orbit");
const ring = byId("ring");
const ringDashed = byId("ring-dashed");
const orbitChakra = byId("orbit-chakra");
const statusLabel = byId("status-label");
const footerShortcut = byId("footer-shortcut");

const cyclesSelect = byId("cycles-mode");
const cyclesHint = byId("cycles-hint");
const cyclesInput = byId("cycles-input");
const cyclesBox = byId("cycles-box");
const cyclesError = byId("cycles-error");
const timingSelect = byId("timing-mode");
const totalOption = timingSelect.querySelector(`[value="${TOTAL}"]`);
const durationHint = byId("duration-hint");
const durationBox = byId("duration-box");
const minutesInput = byId("minutes-input");
const secondsInput = byId("seconds-input");
const durationError = byId("duration-error");
const summary = [1, 2].map((index) => ({ label: byId(`summary-label-${index}`), value: byId(`summary-value-${index}`) }));
const beginButton = byId("begin-button");
const setupNote = byId("setup-note");
const fullScreenCheckbox = byId("opens-full-screen");
const landscapeCheckbox = byId("starts-in-landscape");
const countdownBarSetting = byId("countdown-bar-setting");
const countdownBarCheckbox = byId("shows-countdown-bar");

const cardCycleCounter = byId("card-cycle-counter");
const cycleChakra = byId("cycle-chakra");
const cycleCardTitle = byId("cycle-card-title");

const stageArt = byId("stage-art");
const stageCycleCounter = byId("stage-cycle-counter");
const stepCounter = byId("step-counter");
const stepText = byId("step-text");
const pausedLabel = byId("paused-label");
const stageTitle = byId("stage-title");
const stageContext = byId("stage-context");
const remainingTime = byId("remaining-time");
const metaDivider = byId("meta-divider");
const cyclesCompleted = byId("cycles-completed");
const runningControls = byId("running-controls");
const pausedControls = byId("paused-controls");
const pauseReason = byId("pause-reason");
const stepMeter = byId("step-meter");
const stepMeterFill = byId("step-meter-fill");

const confirmation = byId("confirmation");
const confirmTitle = byId("confirm-title");
const confirmMessage = byId("confirm-message");
const confirmButton = byId("confirm-button");
const keepPracticing = byId("keep-practicing");
const announcer = byId("announcer");

const stepSpoken = make("span", "visually-hidden");
stepCounter.append(stepSpoken);

/// The five cards around the circle (OrbitView's StageCard).
const cards = STAGES.map((stage) => {
  const card = make("div", "stage-card");
  card.setAttribute("role", "img");
  card.setAttribute("aria-label", `Stage ${stage.id} of 5, ${stageLabel(stage)}`);
  const frame = make("div", "stage-card-frame");
  const image = make("img");
  image.src = `art/form-${stage.id}-small.jpg`;
  image.alt = "";
  image.decoding = "async";
  frame.append(image);
  const title = make("p", "stage-card-title");
  const name = make("span", "stage-card-name", stage.title);
  name.lang = "hi";
  title.append(make("span", "stage-card-number", pad2(stage.id)), name);
  const context = make("p", "stage-card-context", stage.context || " ");
  context.lang = "hi";
  const text = make("div", "stage-card-text");
  text.append(title, context);
  card.append(frame, text);
  orbit.append(card);
  return card;
});

const SVG = "http://www.w3.org/2000/svg";
const chevrons = STAGES.map(() => {
  const chevron = document.createElementNS(SVG, "path");
  chevron.setAttribute("class", "chevron");
  chevron.setAttribute("d", "M-1.8 -3.6 1.8 0 -1.8 3.6");
  byId("chevrons").append(chevron);
  return chevron;
});

/// Each picture is shown at once from the small copy the page already has, then the full copy fades in.
const stageLayers = STAGES.map((stage) => {
  const layer = make("div", "stage-layer is-instant");
  layer.style.setProperty("--upright-focus", `${stage.uprightFocus * 100}%`);
  layer.style.setProperty("--upright-zoom", stage.uprightZoom);
  const preview = make("img");
  preview.src = `art/form-${stage.id}-small.jpg`;
  preview.alt = "";
  const full = make("img", "stage-large");
  full.alt = "";
  full.decoding = "async";
  full.dataset.src = `art/form-${stage.id}.jpg`;
  full.addEventListener("load", () => full.classList.add("is-loaded"));
  layer.append(preview, full);
  stageArt.append(layer);
  return { layer, full };
});

function preloadArtwork() {
  for (const { full } of stageLayers) {
    if (!full.getAttribute("src")) full.setAttribute("src", full.dataset.src);
  }
}

// A scalloped seal, like the app's "checkmark.seal" symbol.
byId("seal-outline").setAttribute("d", `${Array.from({ length: 121 }, (_, index) => {
  const angle = (index / 120) * 2 * Math.PI;
  const radius = 16 + 1.3 * Math.cos(angle * 12);
  return `${index ? "L" : "M"}${(20 + radius * Math.cos(angle)).toFixed(2)} ${(20 + radius * Math.sin(angle)).toFixed(2)}`;
}).join("")}Z`);

// MARK: The halves of a practice screen (StepZones.swift)

/// Each practice screen's two halves, beneath its controls: a click anywhere on the right half moves on,
/// as Space does, and on the left half it goes back a step, as ⌘Z does. Nothing marks them. A finger's taps
/// go by where they land instead (Touch, below).
const stepZones = [views.card, views.dial, views.stage].flatMap((view) => {
  const zones = make("div", "step-zones");
  // A click leaves the focus where it was, so Return never presses a half by surprise.
  zones.addEventListener("mousedown", (event) => event.preventDefault());
  const pair = [["previous", "Previous step"], ["next", "Next step"]].map(([side, label]) => {
    const zone = make("button", `step-zone is-${side}`);
    zone.type = "button";
    zone.tabIndex = -1;
    zone.dataset.action = side;
    zone.setAttribute("aria-label", label);
    return zone;
  });
  zones.append(...pair);
  // Before the screen's own controls, which stay above it.
  view.querySelector(":scope > .stage-overlay, :scope > .corner-bar").before(zones);
  return pair;
});

/// The right half works while the practice runs and from a pause, which it resumes; the left half only
/// while it runs, with a step to go back to.
function renderStepZones() {
  const running = engine.phase === "running";
  for (const zone of stepZones) {
    const disabled = zone.dataset.action === "previous"
      ? !(running && engine.hasPreviousStage)
      : !(running || engine.phase === "paused");
    if (zone.disabled !== disabled) zone.disabled = disabled;
  }
}

/// When the page last came back into focus, and last lost it. The click or tap that brings it back, as one
/// returns from another window, is not meant for the practice: from a pause it would otherwise move on at once.
let focusedAt = -Infinity;
let blurredAt = -Infinity;
const bringsPageBack = () => blurredAt > focusedAt || now() - focusedAt < 0.5;

// MARK: Orbit layout (OrbitView.swift)

const SIN_72 = Math.sin((2 * Math.PI) / 5);
const COS_36 = Math.cos(Math.PI / 5);

function layoutOrbit() {
  const width = orbit.clientWidth;
  const height = orbit.clientHeight;
  if (!width || !height) return;
  const cardWidth = Math.min(202, Math.max(96, Math.min(width * 0.225, height * 0.275)));
  const cardHeight = cardWidth * 0.565 + 61;
  const radiusX = Math.max(60, (width - cardWidth - 22) / (2 * SIN_72));
  const radiusY = Math.max(60, (height - cardHeight - 16) / (1 + COS_36));
  const centerY = (height + radiusY * (1 - COS_36)) / 2;

  orbit.style.setProperty("--card-image-height", `${cardWidth * 0.565}px`);
  const places = cards.map((card, index) => {
    const angle = (index * 2 * Math.PI) / 5 - Math.PI / 2;
    const x = Math.cos(angle) * radiusX;
    const y = Math.sin(angle) * radiusY;
    card.style.left = `${width / 2 + x - cardWidth / 2}px`;
    card.style.top = `${centerY + y - cardHeight / 2}px`;
    card.style.width = `${cardWidth}px`;
    card.style.height = `${cardHeight}px`;
    card.classList.toggle("is-small", cardWidth < 145);
    return { x: Math.max(0, Math.abs(x) - cardWidth / 2), y };
  });

  chevrons.forEach((chevron, index) => {
    const angle = (index * 2 * Math.PI) / 5 - Math.PI / 2 + Math.PI / 5;
    const x = width / 2 + Math.cos(angle) * radiusX;
    const y = centerY + Math.sin(angle) * radiusY;
    const rotation = (Math.atan2(radiusY * Math.cos(angle), -radiusX * Math.sin(angle)) * 180) / Math.PI;
    chevron.setAttribute("transform", `translate(${x.toFixed(1)} ${y.toFixed(1)}) rotate(${rotation.toFixed(1)})`);
  });
  for (const [ellipse, extra] of [[ring, 0], [ringDashed, 11]]) {
    ellipse.setAttribute("cx", width / 2);
    ellipse.setAttribute("cy", centerY);
    ellipse.setAttribute("rx", radiusX + extra);
    ellipse.setAttribute("ry", radiusY + extra);
  }

  // The chakra in the middle, as far from the first card as from the two at the foot of the circle, with a fifth
  // of the room to the nearest card left around it.
  const above = radiusY - cardHeight / 2;
  const below = places[2].y - cardHeight / 2;
  const chakraY = (places[2].x ** 2 + below ** 2 - above ** 2) / (2 * (above + below));
  const clear = Math.min(...places.map(({ x, y }) => Math.hypot(x, Math.max(0, Math.abs(y - chakraY) - cardHeight / 2))));
  const chakraSize = Math.min(300, clear * 1.6);
  orbitChakra.style.setProperty("--chakra-size", `${chakraSize}px`);
  orbitChakra.style.left = `${width / 2 - chakraSize / 2}px`;
  orbitChakra.style.top = `${centerY + chakraY - chakraSize / 2}px`;
}

// MARK: Rendering

let shownView = "overview";
let shownArt = null;
let confirmationShown = false;

function targetView() {
  if (engine.phase === "ready" || engine.phase === "complete") return "overview";
  if (engine.isIntroducingCycle) return "card";
  return engine.isIntroducingStage ? "dial" : "stage";
}

function render() {
  const target = targetView();
  app.dataset.phase = engine.phase;
  // A view that is fading out keeps what it showed: the last picture must not turn into the next cycle's first.
  if (target === "overview") renderOverview();
  else if (target === "card") renderCard();
  else if (target === "dial") renderDialCard();
  else renderStage();
  renderStepZones();
  renderCycleEnd();
  renderConfirmation();
  renderPracticeUI();
  showView(target);
  if (target === "overview") fitFirstScreen();
}

/// Step artwork only: cards and pauses always show their labels and controls.
const canTogglePracticeUI = () => engine.phase === "running" && !engine.isIntroducing;

/// S, or a finger's tap in the middle of a step: the step's text and controls go, or come back.
function togglePracticeUI() {
  if (!canTogglePracticeUI()) return;
  model.showsPracticeUI = !model.showsPracticeUI;
  render();
}

/// Where the whole page scrolls, as on a phone, the practice section reaches down to the bottom of the
/// first screen, so the history and the steps below it show only once one scrolls. Elsewhere the section's
/// own scroll does this (min-height: 100% in app.css).
function fitFirstScreen() {
  const overview = views.overview;
  const section = overview.querySelector(".practice-section");
  if (getComputedStyle(overview).overflowY !== "auto") {
    section.style.removeProperty("--first-screen");
    return;
  }
  const offset = section.getBoundingClientRect().top - overview.getBoundingClientRect().top + overview.scrollTop;
  section.style.setProperty("--first-screen", `${Math.max(0, Math.floor(overview.clientHeight - offset))}px`);
}

function renderPracticeUI() {
  const onStep = engine.phase === "running" && !engine.isIntroducing;
  const hidden = onStep && !model.showsPracticeUI;
  app.classList.toggle("practice-ui-hidden", hidden);
  for (const overlay of document.querySelectorAll("[data-practice-ui]")) overlay.inert = hidden;
  for (const hint of document.querySelectorAll(".practice-ui-hint")) hint.hidden = !onStep;
}

function showView(target) {
  const still = (name) => name === "overview";
  const fade = !still(target) && !reducedMotion.matches;
  const confirming = engine.phase === "confirming";
  for (const [name, view] of Object.entries(views)) {
    view.inert = name !== target || (name === "stage" && confirming);
  }
  if (target === shownView) return;
  for (const [name, view] of Object.entries(views)) {
    // The overview leaves and returns at once; the cards and the pictures cross-fade.
    view.classList.toggle("is-instant", !fade || still(name));
    view.classList.toggle("is-visible", name === target);
  }
  if (target === "card") turnChakra();
  if (target === "dial") turnDial();
  shownView = target;
}

function turnChakra() {
  cycleChakra.classList.remove("is-turning");
  void cycleChakra.offsetWidth;
  if (!reducedMotion.matches) cycleChakra.classList.add("is-turning");
}

function setShortcut(key, action) {
  const [kbd, label] = footerShortcut.children;
  setText(kbd, key);
  setText(label, action);
}

/// What the overview last showed, setup or one finished practice: a new one starts at the top of its page.
let shownOverview = null;

function renderOverview() {
  const ready = engine.phase === "ready";
  const showing = ready ? "setup" : `practice ${finishedPracticeId}`;
  setText(statusLabel, ready ? "Ready when you are" : "Practice complete");
  // A page left open past midnight begins the new day.
  if (insights.today !== todayNumber()) refreshInsights();
  if (shownOverview !== showing) {
    shownOverview = showing;
    journeyState.month = null;
    journeyState.yearsBack = 0;
    journeyState.selected = null;
    journeyState.visible = 5;
    journeyState.expanded = null;
    for (const scroller of [overviewScroll, journey, views.overview]) scroller.scrollTop = 0;
  }
  if (ready) {
    cards.forEach((card, index) => card.classList.toggle("is-active", index === engine.stageIndex));
    setShortcut("Space", "Next step during practice");
    renderSetup();
    renderToday();
  } else {
    const count = engine.completedCycles;
    // This session's, apart from the day's below.
    setText(byId("completed-cycles"), `${HistoryText.count(count, "cycle")} completed this session`);
    // Timed practice includes pauses with a step; freestyle excludes pauses. With no timer, or freestyle
    // cycles, no time was planned.
    const planned = engine.configuration.plannedSeconds;
    setText(byId("practiced-time"), TimeText.elapsed(engine.activeSeconds));
    setText(byId("planned-time"), planned == null ? "" : TimeText.elapsed(planned));
    byId("planned-divider").hidden = planned == null;
    byId("planned-summary").hidden = planned == null;
    setText(byId("step-summary-note"), "The time practiced in each step, with each cycle's total and its average per step. "
      + (engine.configuration.isTimed ? "Pauses with a step count; the cards and time away don't."
        : "Paused time, the cards, and time away don't count."));
    setShortcut("Return", "Back to home screen");
    renderTimeSummary();
    renderSummaryTables();
  }
  renderJourney();
  layoutOrbit();
}

// MARK: Today, in the setup header (MeditationView's todayButton)

const todayButton = byId("today-button");
const todayPractice = byId("today-practice");
const todayNone = byId("today-none");

/// Today's practice so far: its time and its cycles. It leads down to the journey.
function renderToday() {
  const today = insights.todayTotals;
  const any = today.practices > 0;
  todayPractice.hidden = !any;
  todayNone.hidden = any;
  if (any) {
    setText(byId("today-time"), HistoryText.minutes(today.seconds));
    setText(byId("today-cycles"), HistoryText.count(today.cycles, "cycle"));
  }
  todayButton.setAttribute("aria-label", any
    ? `Today: ${HistoryText.minutes(today.seconds)}, ${HistoryText.count(today.cycles, "cycle")} in ${HistoryText.count(today.practices, "practice")}. Show your journey.`
    : "Today: no practice yet. Show your journey.");
}

// MARK: The journey (JourneyView.swift)

const journeyTitle = byId("journey-title");
const journeySubtitle = byId("journey-subtitle");
const exportButton = byId("export-button");
const backupMessage = byId("backup-message");
const importFile = byId("import-file");
const journeyEmpty = byId("journey-empty");
const journeyContent = byId("journey-content");
const calendarMonth = byId("calendar-month");
const previousMonth = byId("previous-month");
const nextMonth = byId("next-month");
const dayDetail = byId("day-detail");
const trendArrow = byId("trend-arrow");
const rhythmNotes = byId("rhythm-notes");
const backupMenu = byId("backup-menu");
/// A null selection shows recent sessions across all dates, with today's month on the calendar.
/// `measure` and `span`: what the trend shows, one of MEASURES, and over which days, weeks or months, or as which
/// running total, one of CHARTS. `calendar`: a "month", or the "year" `yearsBack` from this one, its days shaded by
/// `yearMeasure`. `steps`: the "recent" 30 days, or "over" time. `rhythm`: "when" one practices, or for how "long".
const journeyState = { month: null, selected: null, visible: 5, expanded: null, measure: "time", span: SPANS[0].id,
  calendar: "month", yearsBack: 0, yearMeasure: "time", steps: "recent", rhythm: "when" };

// MARK: Practice completed elsewhere

const manualDialog = byId("manual-practice-dialog");
const manualForm = byId("manual-practice-form");
const manualStart = byId("manual-start");
const manualCycles = byId("manual-cycles");
const manualMinutes = byId("manual-minutes");
const manualSeconds = byId("manual-seconds");
const manualError = byId("manual-error");
const stepAverageText = seconds => seconds == null ? "—" : seconds < 1 ? "<1 sec" : TimeText.elapsed(Math.round(seconds));

function manualEntry() {
  const integer = (input, low, high) => /^\d+$/.test(input.value) && Number(input.value) >= low && Number(input.value) <= high ? Number(input.value) : null;
  const cycles = integer(manualCycles, 1, 108);
  const minutes = integer(manualMinutes, 0, 1440);
  const seconds = integer(manualSeconds, 0, 59);
  const total = minutes != null && seconds != null ? minutes * 60 + seconds : null;
  const start = new Date(manualStart.value);
  const dateValid = Number.isFinite(start.getTime()) && manualStart.value >= manualStart.min && start <= new Date();
  const timeValid = total != null && total >= 1 && total <= 86400;
  const error = !dateValid ? "Choose a start date and time in the past."
    : cycles == null ? "Enter 1–108 whole cycles."
    : seconds == null ? "Enter whole seconds from 0 to 59."
    : !timeValid && manualMinutes.value !== "" ? "Enter a total time from 1 second to 24 hours." : null;
  return { start, cycles, total, dateValid, timeValid, error, valid: dateValid && cycles != null && timeValid };
}

function renderManualPractice() {
  const entry = manualEntry();
  setText(byId("manual-average"), stepAverageText(entry.timeValid && entry.cycles != null ? entry.total / (entry.cycles * STAGES.length) : null));
  byId("save-manual-practice").disabled = !entry.valid;
  setText(manualError, entry.error ?? "");
  manualError.hidden = entry.error == null;
  manualStart.setAttribute("aria-invalid", String(!entry.dateValid));
  manualCycles.setAttribute("aria-invalid", String(entry.cycles == null));
  manualMinutes.setAttribute("aria-invalid", String(!entry.timeValid && manualMinutes.value !== ""));
  manualSeconds.setAttribute("aria-invalid", String(!/^\d+$/.test(manualSeconds.value) || Number(manualSeconds.value) > 59));
}

function openManualPractice() {
  if (engine.phase !== "ready" && engine.phase !== "complete") return;
  manualForm.reset();
  const current = practiceTimeText(practiceTimeAt()).slice(0, 16);
  manualStart.value = current;
  manualStart.max = current;
  renderManualPractice();
  manualDialog.showModal();
}

manualForm.addEventListener("input", renderManualPractice);
manualForm.addEventListener("change", renderManualPractice);
manualForm.addEventListener("submit", async event => {
  event.preventDefault();
  if (!manualDialog.open || (engine.phase !== "ready" && engine.phase !== "complete")) return;
  const entry = manualEntry();
  if (!entry.valid) { renderManualPractice(); return; }
  const id = window.crypto?.randomUUID?.() ?? `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
  const record = manuallyAddedRecord(id, practiceTimeText(practiceTimeAt(entry.start)), entry.total, entry.cycles);
  if (!record) return;
  try {
    await storeHistory(latest => latest.upsert(record));
  } catch {
    setText(manualError, "This practice couldn’t be saved. Check that browser storage is available, then try again.");
    manualError.hidden = false;
    return;
  }
  journeyState.calendar = "month";
  journeyState.month = CivilDate.dayNumber(record.time.year, record.time.month, 1);
  journeyState.selected = record.time.dayNumber;
  const records = [...history.recordsOn(record.time.dayNumber)].reverse();
  journeyState.visible = Math.max(5, records.findIndex(item => item.id === record.id) + 1);
  journeyState.expanded = record.id;
  model.backupMessage = `Added ${HistoryText.count(record.cycles, "cycle")} · ${HistoryText.minutes(record.seconds)} of practice.`;
  manualDialog.close();
  renderOverview();
  const summary = [...byId("sessions-list").children].find(row => row.dataset.practiceId === record.id)?.querySelector("summary");
  summary?.scrollIntoView({ block: "nearest", behavior: reducedMotion.matches ? "instant" : "smooth" });
  summary?.focus({ preventScroll: true });
});

const tiles = Object.fromEntries(["today", "week", "month", "average"].map((name) =>
  [name, { value: byId(`tile-${name}`), detail: byId(`tile-${name}-detail`) }]));

for (const weekday of PracticeInsights.weekdayOrder) {
  byId("calendar-weekdays").append(make("span", "", HistoryText.weekdays[weekday].slice(0, 3)));
}

/// "↻ 3": a turning arrow and the count of cycles (JourneyView's CycleCount), in blue.
const CYCLE_ICON = "M13.5 9.5a5.5 5.5 0 1 1-5.5-5.5h2.5M8.6 1.6 11 4l-2.4 2.4";
function cycleCount(text) {
  const count = make("span", "cycle-count");
  const icon = document.createElementNS(SVG, "svg");
  icon.setAttribute("class", "icon cycle-icon");
  icon.setAttribute("viewBox", "0 0 16 16");
  icon.setAttribute("aria-hidden", "true");
  const path = document.createElementNS(SVG, "path");
  path.setAttribute("d", CYCLE_ICON);
  icon.append(path);
  count.append(icon, make("span", "", text));
  return count;
}

/// "Saturday, 14 November: 1 hr 50 min, 5 cycles, 3 practices" (Journey.dayLabel)
function dayLabel(day, totals) {
  if (totals.practices === 0) return `${HistoryText.dayTitle(day)}: no practice`;
  return `${HistoryText.dayTitle(day)}: ${HistoryText.minutes(totals.seconds)}, ${HistoryText.count(totals.cycles, "cycle")}, ${HistoryText.count(totals.practices, "practice")}`;
}

/// Always six weeks, so the card keeps its height from month to month. Date and cycles share
/// the top row; duration has its own row unless the cell needs that space for the cycle count.
const calendarCells = Array.from({ length: 42 }, () => {
  const cell = make("button", "day");
  cell.type = "button";
  cell.dataset.action = "select-day";
  const number = make("span", "day-number");
  const cycles = cycleCount("");
  cycles.classList.add("day-cycles");
  const time = make("span", "day-time");
  for (const part of [number, cycles, time]) part.setAttribute("aria-hidden", "true");
  cell.append(number, cycles, time);
  byId("calendar-days").append(cell);
  return { cell, number, cycles, cyclesText: cycles.lastElementChild, time };
});

function fitCalendarCells() {
  // Read all sizes before changing classes. Hidden duration still measures at its natural width,
  // so widening the window can restore it without alternating between layouts.
  const layouts = calendarCells.map(({ cell, number, cycles, time }) => {
    if (!cell.clientWidth || cell.classList.contains("is-blank") || cycles.hidden) return [cell, false];
    const style = getComputedStyle(cell);
    const available = cell.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
    const topWidth = number.getBoundingClientRect().width + cycles.getBoundingClientRect().width + parseFloat(style.columnGap);
    return [cell, topWidth > available || time.getBoundingClientRect().width > available];
  });
  for (const [cell, compact] of layouts) cell.classList.toggle("is-compact", compact);
}

/// A switch between two or three views of a card (ViewSwitch): a button for each { value, title, help }, which sets
/// one of journeyState's keys. Returns what marks the one shown, of those on offer.
function makeSwitch(id, key, choices) {
  const buttons = choices.map(({ value, title, help }) => {
    const button = make("button", "", title);
    button.type = "button";
    button.dataset.action = "switch-view";
    button.dataset.key = key;
    button.dataset.value = value;
    button.title = help;
    return button;
  });
  byId(id).append(...buttons);
  return (shown, offered = () => true) => {
    for (const button of buttons) {
      button.setAttribute("aria-pressed", String(button.dataset.value === shown));
      button.hidden = !offered(button.dataset.value);
    }
  };
}

/// What each switch shows again once it's changed.
const switched = { measure: renderTrend, calendar: renderCalendar, yearMeasure: renderCalendar, steps: renderStepTimes, rhythm: renderRhythm };
function switchView(key, value) {
  if (key === "calendar" && value === "year" && journeyState.calendar !== "year") {
    journeyState.yearsBack = insights.yearPage(journeyState.month ?? insights.today);
  }
  journeyState[key] = value;
  switched[key]();
}

const showCalendarView = makeSwitch("calendar-view", "calendar", [
  { value: "month", title: "Month", help: "Show one month, day by day" },
  { value: "year", title: "Year", help: "Show twelve months at a glance" }]);
const showYearMeasure = makeSwitch("year-measure", "yearMeasure", ["time", "cycles"].map((value) =>
  ({ value, title: MEASURES[value].title, help: `Shade the days by their ${MEASURES[value].title.toLowerCase()}` })));
const showMeasure = makeSwitch("trend-measure", "measure", Object.entries(MEASURES).map(([value, { title, help }]) => ({ value, title, help })));
const showStepsView = makeSwitch("step-times-view", "steps", [
  { value: "recent", title: "Last 30 days", help: "Show each step's average time and its share of the last 30 days" },
  { value: "over", title: "Over time", help: "Show how each step's time has changed since your first practice" }]);
const showRhythmView = makeSwitch("rhythm-view", "rhythm", [
  { value: "when", title: "When", help: "Show the hours of the week you practice" },
  { value: "long", title: "How long", help: "Show how long you sit in each part of the day" }]);

/// The trend's drop-down (JourneyView's chartMenu).
const trendSpan = byId("trend-span");
trendSpan.append(...CHARTS.map(({ title, charts }) => {
  const group = make("optgroup");
  group.label = title;
  group.append(...charts.map((chart) => new Option(chart.title, chart.id)));
  return group;
}));
trendSpan.addEventListener("change", () => {
  journeyState.span = trendSpan.value;
  renderTrend();
});

/// Where the time goes (StepTimesCard): each step's bar, average and share, or its line, average now and change.
const stepRows = STAGES.map((stage) => {
  const row = make("li");
  const title = make("span", "step-title", stage.title);
  title.lang = "hi";
  title.title = `Step ${stage.id}: ${stageLabel(stage)}`;
  const track = make("span", "step-track");
  track.setAttribute("aria-hidden", "true");
  const bar = make("span", "step-bar");
  const line = make("span", "step-line");
  track.append(bar, line);
  const average = make("span", "step-average");
  const share = make("span", "step-share");
  row.append(make("span", "step-number", pad2(stage.id)), title, track, average, share);
  byId("step-times-list").append(row);
  return { bar, line, average, share };
});

/// How long sittings run in each part of the day (SittingRows).
const sittingRows = Object.entries(DAY_PARTS).map(([band, { title, hours }]) => {
  const row = make("li");
  const name = make("span", "sitting-name");
  name.append(make("span", "", title), make("span", "sitting-hours", hours));
  const track = make("span", "step-track");
  track.setAttribute("aria-hidden", "true");
  const bar = make("span", "step-bar");
  track.append(bar);
  const average = make("span", "step-average");
  const count = make("span", "sitting-count");
  row.append(name, track, average, count);
  byId("sittings-list").append(row);
  return { band, row, bar, average, count };
});

const heatMap = byId("heat-map");
const heatCells = PracticeInsights.weekdayOrder.map((weekday) => {
  heatMap.append(make("span", "heat-label", HistoryText.weekdays[weekday].slice(0, 3)));
  return Array.from({ length: 24 }, (_, hour) => {
    const cell = make("span", "heat-cell");
    heatMap.append(cell);
    return { cell, weekday, hour };
  });
}).flat();
heatMap.append(make("span"));
for (let mark = 0; mark < 24; mark += 3) heatMap.append(make("span", "heat-mark", HistoryText.hourMark(mark)));

/// The arrow inside the trend's circle (JourneyView's trend symbols).
const TREND_ARROWS = {
  rising: "M7 13 13 7M8.5 7H13v4.5",
  steady: "M5.5 10h9M11 6.5l3.5 3.5-3.5 3.5",
  easing: "M7 7l6 6M13 8.5V13H8.5",
  beginning: "M10 5.5v9M5.5 10h9",
  resting: "M12.5 6.5a4 4 0 1 0 1.5 6 3.2 3.2 0 0 1-1.5-6z",
};
const DIRECTION_ICONS = { up: "M4 12 12 4M5.5 4H12v6.5", down: "M4 4l8 8M12 5.5V12H5.5", same: "M3.5 6h9M3.5 10h9" };

function setTile(name, value, detail, direction = null) {
  setText(tiles[name].value, value);
  const box = tiles[name].detail;
  box.replaceChildren();
  if (direction && DIRECTION_ICONS[direction]) {
    const icon = document.createElementNS(SVG, "svg");
    icon.setAttribute("class", "icon");
    icon.setAttribute("viewBox", "0 0 16 16");
    icon.setAttribute("aria-hidden", "true");
    const path = document.createElementNS(SVG, "path");
    path.setAttribute("d", DIRECTION_ICONS[direction]);
    icon.append(path);
    box.append(icon);
  }
  box.append(make("span", "", detail));
  box.classList.toggle("is-up", direction === "up");
}

/// "6:42 am · 15 min · 3 cycles · Mac" (Journey.line)
function practiceLine(record) {
  const parts = [HistoryText.time(record.time.hour, record.time.minute), HistoryText.minutes(record.seconds),
    isCompleted(record) ? HistoryText.count(record.cycles, "cycle") : `${record.cycles} of ${record.planned} cycles`];
  if (record.manual) parts.push("added manually");
  else if (record.timing === FREESTYLE) parts.push("freestyle");
  if (record.device) parts.push(record.device === "web" ? "Web" : record.device === "mac" ? "Mac" : record.device);
  return parts.join(" · ");
}

function renderJourney() {
  const empty = history.isEmpty;
  setText(journeySubtitle, empty ? "Nothing kept yet." : `${HistoryText.count(insights.all.practices, "practice")} · ${HistoryText.minutes(insights.all.seconds)} · ${HistoryText.count(insights.all.cycles, "cycle")} since ${HistoryText.date(insights.firstDay)}`);
  exportButton.disabled = empty;
  setText(backupMessage, model.backupMessage ?? "");
  backupMessage.hidden = model.backupMessage == null;
  journeyEmpty.hidden = !empty;
  journeyContent.hidden = empty;
  if (empty) return;

  setTile("today", HistoryText.minutes(insights.todayTotals.seconds), insights.todayDetail);
  setTile("week", HistoryText.minutes(insights.last7), insights.weekComparison.text, insights.weekComparison.direction);
  setTile("month", HistoryText.minutes(insights.last30), insights.monthComparison.text, insights.monthComparison.direction);
  setTile("average", insights.averageCycleSeconds == null ? "—" : TimeText.duration(insights.averageCycleSeconds),
    "Per cycle · last 7 days");
  byId("average-cycle").title = `Total practice time divided by all ${insights.last7Cycles} completed cycles in the last 7 days, including today`;
  setText(byId("history-streak"), `Current streak: ${insights.streakValue}`);
  renderCalendar();
  renderSessions();
  renderBests();
  renderTrend();
  renderStepTimes();
  renderRhythm();
}

/// One month, or the year at a glance.
function renderCalendar() {
  const year = journeyState.calendar === "year";
  showCalendarView(journeyState.calendar);
  for (const id of ["calendar-weekdays", "calendar-days", "day-detail"]) byId(id).hidden = year;
  for (const id of ["year", "year-foot"]) byId(id).hidden = !year;
  for (const [button, which] of [[previousMonth, "Previous"], [nextMonth, "Next"]]) {
    button.title = `${which} ${journeyState.calendar}`;
    button.setAttribute("aria-label", button.title);
  }
  if (year) renderYear();
  else renderMonth();
}

/// Twelve months, each with its name, what it comes to, and its days shaded as the month's are (YearGrid).
function renderYear() {
  const { yearsBack, yearMeasure, selected } = journeyState;
  const { today } = insights;
  const months = insights.year(yearsBack);
  setText(calendarMonth, insights.yearTitle(yearsBack));
  previousMonth.disabled = (insights.firstDay ?? today) >= months[0].start;
  nextMonth.disabled = yearsBack <= 0;
  showYearMeasure(yearMeasure);
  setText(byId("year-summary"), PracticeInsights.yearSummary(months, yearMeasure));
  byId("year").dataset.measure = yearMeasure;
  byId("year").replaceChildren(...months.map((month, index) => {
    const end = month.start + month.length;
    const button = make("button", today >= month.start && today < end ? "year-month is-current" : "year-month");
    button.type = "button";
    button.dataset.action = "open-month";
    button.dataset.month = String(month.start);
    // Months before the first practice stay quiet, and open nothing.
    button.disabled = end <= (insights.firstDay ?? today);
    button.title = month.spoken;
    button.setAttribute("aria-label", month.spoken);
    const head = make("span", "year-head");
    head.append(make("span", "", month.name(index === 0)), make("span", "year-figure", month.figure(yearMeasure)));
    const days = make("span", "year-days");
    for (let day = month.start; day < end; day += 1) {
      const cell = make("span", "year-day");
      if (day === month.start) cell.style.gridColumnStart = String(((CivilDate.weekday(day) - PracticeInsights.firstWeekday + 7) % 7) + 1);
      if (day <= today) cell.dataset.level = String(insights.level(day, yearMeasure));
      cell.classList.toggle("is-future", day > today);
      cell.classList.toggle("is-today", day === today);
      cell.classList.toggle("is-selected", day === selected);
      days.append(cell);
    }
    button.append(head, days);
    return button;
  }));
}

function renderMonth() {
  const today = insights.today;
  const current = CivilDate.fromDayNumber(today);
  const first = journeyState.month ?? CivilDate.dayNumber(current.year, current.month, 1);
  const shown = CivilDate.fromDayNumber(first);
  const length = CivilDate.daysInMonth(shown.month, shown.year);
  const leading = (CivilDate.weekday(first) - PracticeInsights.firstWeekday + 7) % 7;
  const weeks = Math.ceil((leading + length) / 7);
  const earliest = CivilDate.fromDayNumber(insights.firstDay ?? today);
  const selected = journeyState.selected;
  setText(calendarMonth, `${HistoryText.months[shown.month - 1]} ${shown.year}`);
  previousMonth.disabled = shown.year * 12 + shown.month <= earliest.year * 12 + earliest.month;
  nextMonth.disabled = shown.year * 12 + shown.month >= current.year * 12 + current.month;
  calendarCells.forEach(({ cell, number, cycles, cyclesText, time }, index) => {
    const offset = index - leading;
    const inMonth = offset >= 0 && offset < length;
    cell.classList.toggle("is-blank", !inMonth);
    cell.classList.toggle("is-spare", index >= weeks * 7);
    cell.tabIndex = inMonth ? 0 : -1;
    cell.setAttribute("aria-hidden", String(!inMonth));
    if (!inMonth) return;
    const day = first + offset;
    const totals = insights.totals(day);
    cell.dataset.day = String(day);
    cell.dataset.level = String(insights.level(day));
    cell.disabled = day > today;
    cell.classList.toggle("is-today", day === today);
    cell.classList.toggle("is-selected", day === selected);
    cell.setAttribute("aria-pressed", String(day === selected));
    setText(number, String(offset + 1));
    cycles.hidden = totals.practices === 0;
    time.hidden = totals.practices === 0;
    setText(cyclesText, String(totals.cycles));
    setText(time, HistoryText.compact(totals.seconds));
    cell.setAttribute("aria-label", dayLabel(day, totals));
    cell.title = totals.practices === 0 ? "" : dayLabel(day, totals);
  });
  fitCalendarCells();

  setText(dayDetail, selected == null ? "Select a day to see its sessions." : dayLabel(selected, insights.totals(selected)));
}

function renderSessions() {
  const selected = journeyState.selected;
  const records = [...(selected == null ? history.records : history.recordsOn(selected))].reverse();
  setText(byId("sessions-title"), selected == null ? "Recent sessions" : HistoryText.dayTitle(selected));
  byId("all-practice-dates").hidden = selected == null;
  const empty = byId("sessions-empty");
  empty.hidden = records.length !== 0;
  setText(empty, selected === insights.today ? "No practice yet today." : "No practice on this day.");
  const list = byId("sessions-list");
  const rows = records.slice(0, journeyState.visible).map(record => {
    const row = make("details", "session");
    row.dataset.practiceId = record.id;
    row.open = journeyState.expanded === record.id;
    const summary = make("summary");
    const heading = make("span", "session-heading");
    const mode = record.manual ? "Added manually" : { perStep: "Time per step", total: "Total time", freestyle: "Freestyle" }[record.timing];
    const cycles = isCompleted(record) ? HistoryText.count(record.cycles, "cycle") : `${record.cycles} of ${record.planned} cycles`;
    heading.append(make("span", "session-date", `${HistoryText.date(record.time.dayNumber)} · ${HistoryText.time(record.time.hour, record.time.minute)}`),
      make("span", "session-meta", `${cycles} · ${mode}`));
    summary.append(heading, make("span", "session-time", HistoryText.minutes(record.seconds)));
    summary.setAttribute("aria-label", `${HistoryText.date(record.time.dayNumber)}, ${practiceLine(record)}. ${record.manual ? "Show average time per step." : "Show the time in each step, cycle by cycle."}`);
    const detail = make("div", "session-detail");
    detail.append(make("p", "", isCompleted(record) ? "Completed" : "Ended early"));
    const rows = cycleRows(record);
    if (rows) {
      detail.append(make("p", "eyebrow", "Step by step"), stepTable(rows));
    } else if (record.steps) {
      // Kept before each cycle's times were: only all its cycles together.
      detail.append(make("p", "eyebrow", "Step by step"), stepTable([], record.steps, record.cycles),
        make("p", "", "Each cycle’s own times weren’t kept for this practice, only all its cycles together."));
    } else if (record.manual) {
      const average = make("div", "session-average");
      average.append(make("span", "", "Average per step"), make("strong", "", stepAverageText(averageSecondsPerStep(record))));
      detail.append(average, make("p", "", `${TimeText.elapsed(record.seconds)} ÷ (${record.cycles} × 5 steps). Individual form times weren’t recorded.`));
    } else detail.append(make("p", "", "Step times weren’t saved for this practice."));
    if (record.device) detail.append(make("p", "", `Practiced on ${record.device === "mac" ? "Mac" : record.device === "web" ? "Web" : record.device}`));
    row.append(summary, detail);
    row.addEventListener("toggle", () => {
      if (!row.isConnected) return;
      if (row.open) {
        journeyState.expanded = record.id;
        for (const other of list.children) if (other !== row) other.open = false;
      } else if (journeyState.expanded === record.id) journeyState.expanded = null;
    });
    return row;
  });
  list.replaceChildren(...rows);
  const more = byId("more-practices");
  more.hidden = records.length <= journeyState.visible;
  setText(more, `Show more sessions (${Math.max(0, records.length - journeyState.visible)} remaining)`);
  const count = byId("sessions-count");
  count.hidden = records.length === 0;
  setText(count, `${Math.min(records.length, journeyState.visible)} of ${HistoryText.count(records.length, "session")} · Most recent first`);
}

/// A month, or a year, on or back.
function turnCalendar(pages) {
  if (journeyState.calendar === "year") {
    journeyState.yearsBack = Math.max(0, journeyState.yearsBack - pages);
    renderCalendar();
    return;
  }
  const current = CivilDate.fromDayNumber(journeyState.month ?? insights.today);
  const index = current.year * 12 + current.month - 1 + pages;
  showMonth(CivilDate.dayNumber(Math.floor(index / 12), (index % 12) + 1, 1));
}

/// Turns the calendar to a month. In the current one show recent sessions; in another, pick its last day with
/// practice, or its first.
function showMonth(first) {
  const { year, month } = CivilDate.fromDayNumber(first);
  const today = CivilDate.fromDayNumber(insights.today);
  journeyState.calendar = "month";
  journeyState.month = first;
  journeyState.visible = 5;
  journeyState.expanded = null;
  if (year === today.year && month === today.month) {
    journeyState.selected = null;
  } else {
    let picked = first;
    for (let day = first; day < first + CivilDate.daysInMonth(month, year); day += 1) {
      if (insights.totals(day).practices > 0) picked = day;
    }
    journeyState.selected = picked;
  }
  renderJourney();
}

/// Personal bests (BestsCard): a title, the value, and when it was.
function renderBests() {
  byId("bests-list").replaceChildren(...insights.bests.map(({ title, value, detail }) => {
    const item = make("div");
    item.append(make("dt", "", title), make("dd", "best-value", value), make("dd", "best-detail", detail));
    return item;
  }));
}

/// The trend card (JourneyView's trendCard): what it shows and what that comes to, then the chart and its numbers.
function renderTrend() {
  const { span } = journeyState;
  const running = insights.running(span);
  // A time per cycle doesn't add up, so the running totals show the time instead, until there's a trend again.
  const measure = running && journeyState.measure === "pace" ? "time" : journeyState.measure;
  const series = running ?? insights.seriesFor(span);
  const trend = series.trend(measure);
  setText(byId("trend-eyebrow"), running ? running.eyebrow(measure) : MEASURES[measure].eyebrow);
  showMeasure(measure, (offered) => !running || offered !== "pace");
  trendSpan.value = span;
  setText(byId("trend-title"), running ? running.title(measure) : series.trendTitle(measure));
  setText(byId("trend-detail"), running ? running.detail(measure) : series.trendDetail(measure));
  trendArrow.setAttribute("d", TREND_ARROWS[trend]);
  byId("trend-key").hidden = running != null || trend === "resting";
  byId("trend-note").title = running ? "" : series.trendHelp;
  const names = running?.names ?? [];
  byId("trend-names").hidden = names.length < 2;
  byId("trend-names").replaceChildren(...names.map((name) => make("li", "", name)));

  const chart = byId("trend-chart");
  chart.setAttribute("aria-label", series.spoken(measure));
  chart.replaceChildren(...(running ? runningChart(running, measure) : barChart(series, measure)));
  if (running) {
    renderTicks(byId("trend-ticks"), Array.from({ length: running.places }, (_, place) => running.tick(place)), running.current,
      { least: names.length ? 13 : 22 });
  } else {
    renderTicks(byId("trend-ticks"), series.starts.map((_, index) => series.tick(index)), series.starts.length - 1,
      { figures: series.starts.map((_, index) => series.figure(index, measure)), inline: series.scale !== "days", least: span === "30-days" ? 13 : 22 });
  }
  byId("trend-stats").replaceChildren(...series.summary(measure).map(({ title, value, help }) => {
    const item = make("div");
    item.title = help;
    item.append(make("dt", "", title), make("dd", "", value));
    return item;
  }));
}

/// A bar for each day, week or month, this period's dimmer as it isn't over, with the trend line over them
/// (TrendChart).
function barChart(series, measure) {
  const values = series.values(measure);
  const top = series.top(measure);
  return [...values.map((value, index) => {
    const slot = make("div", index === values.length - 1 ? "trend-slot is-current" : "trend-slot");
    slot.title = series.tooltip(index, measure);
    const bar = make("div", "trend-bar");
    bar.style.height = value === 0 ? "0" : `max(3px, ${(100 * value) / top}%)`;
    slot.append(bar);
    return slot;
  }), ...trendLine(series.trendLine(measure), top)];
}

/// Lines in hundredths of a chart, each [class, path], so they stretch with it while their thickness stays the same;
/// and a dot on one.
const at = (x, y) => `${x.toFixed(3)} ${y.toFixed(3)}`;
function drawing(paths) {
  const lines = document.createElementNS(SVG, "svg");
  lines.setAttribute("class", "chart-lines");
  lines.setAttribute("viewBox", "0 0 100 100");
  lines.setAttribute("preserveAspectRatio", "none");
  lines.append(...paths.map(([name, path]) => {
    const line = document.createElementNS(SVG, "path");
    line.setAttribute("class", name);
    line.setAttribute("d", path);
    return line;
  }));
  return lines;
}
function dotAt(name, [x, y]) {
  const dot = make("span", name);
  dot.style.left = `${x}%`;
  dot.style.top = `${y}%`;
  return dot;
}
const straight = (points) => points.map(([x, y], index) => `${index === 0 ? "M" : "L"}${at(x, y)}`).join("");

/// The trend line over the bars (TrendLine): through the middle of each bar's place, curving between them and
/// never past them; and a dot where it is now. A dark edge keeps it clear of the gold.
function trendLine(levels, top) {
  const points = levels.flatMap((level, index) =>
    (level == null ? [] : [[(100 * (index + 0.5)) / levels.length, 100 - (100 * level) / top]]));
  if (points.length === 0) return [];
  let path = `M${at(...points[0])}`;
  for (let index = 1; index < points.length - 1; index += 1) {
    const [[x, y], [nextX, nextY]] = [points[index], points[index + 1]];
    path += `Q${at(x, y)} ${at((x + nextX) / 2, (y + nextY) / 2)}`;
  }
  path += `L${at(...points.at(-1))}`;
  return [drawing(points.length > 1 ? [["trend-line-edge", path], ["trend-line-stroke", path]] : []), dotAt("trend-now", points.at(-1))];
}

/// A running total (RunningChart): the line that's growing in gold, over a wash of it, and last month's in gray
/// behind; round amounts ruled across, named at the left, where the lines are still low.
function runningChart(running, measure) {
  const top = running.top(measure);
  const rules = running.rules(measure).map(({ value, label }) => {
    const rule = make("div", "trend-rule");
    rule.style.top = `${100 - (100 * value) / top}%`;
    rule.append(make("span", "", label));
    return rule;
  });
  const lines = running.lines(measure).map((points) => points.map(({ x, value }) => [100 * x, 100 - (100 * value) / top]));
  const paths = lines.map((points, index) => [index === 0 ? "running-now" : "running-before", straight(points)]).reverse();
  const [now] = lines;
  const slots = Array.from({ length: running.places }, (_, place) => {
    const slot = make("div", "trend-slot is-place");
    slot.title = running.tooltip(place, measure);
    return slot;
  });
  return [...rules, drawing([["running-area", `${straight(now)}L${at(now.at(-1)[0], 100)}Z`], ...paths]), ...slots,
    ...lines.map((points, index) => [index === 0 ? "running-dot" : "running-dot is-before", points]).reverse()
      .flatMap(([name, points]) => (points.length > 1 ? [dotAt(name, points.at(-1))] : []))];
}

/// The dates under a chart's places, the current one's brighter; then what each place comes to, for a chart that says
/// (ChartTicks). `inline`: a date may go on one line. `least`: the room one needs, for a month's name or a day's number.
function renderTicks(host, dates, current, { figures = [], inline = true, least = 22 } = {}) {
  Object.assign(host.dataset, { current, inline, least });
  host.replaceChildren(...dates.map(({ main, sub }, index) => {
    const tick = make("div", index === current ? "trend-tick is-current" : "trend-tick");
    const date = make("span", "trend-date");
    date.append(make("span", "trend-main", main), make("span", "trend-sub", sub));
    tick.append(date);
    if (figures.some(Boolean)) tick.append(make("span", "trend-figure", figures[index]));
    return tick;
  }));
  fitTicks(host);
}

/// Each date on one line where there's room, and no more of them than fit, counting back from the current one; and
/// what the places come to only where those stay apart.
function fitTicks(host) {
  const ticks = [...host.children];
  const slot = host.clientWidth / ticks.length;
  if (!(slot > 0)) return;
  const { current, inline, least } = host.dataset;
  host.classList.toggle("is-inline", inline === "true" && slot >= 48);
  host.classList.toggle("is-tight", slot < 36);
  const every = Math.max(1, Math.ceil(Number(least) / slot));
  ticks.forEach((tick, index) => tick.classList.toggle("is-left-out", (Number(current) - index) % every !== 0));
}

/// Where the time went, step by step: the last 30 days', or how each step has changed (StepTimesCard).
function renderStepTimes() {
  const over = journeyState.steps === "over";
  const times = over ? insights.stepTrend : insights.stepTimes;
  showStepsView(journeyState.steps);
  setText(byId("step-times-note"), times.note);
  const list = byId("step-times-list");
  list.classList.toggle("is-over-time", over);
  list.hidden = times.isEmpty;
  byId("step-times-source").hidden = times.isEmpty;
  byId("step-dates").hidden = times.isEmpty || !over;
  if (times.isEmpty) return;
  setText(byId("step-times-source"), times.source);
  stepRows.forEach(({ bar, line, average, share }, step) => {
    bar.hidden = over;
    line.hidden = !over;
    if (over) line.replaceChildren(...stepLine(times, step));
    else bar.style.width = times.seconds[step] === 0 ? "0" : `max(3px, ${100 * times.length(step)}%)`;
    setText(average, over ? times.now(step) : times.average(step));
    setText(share, over ? times.difference(step) : times.share(step));
  });
  if (over) {
    const { timeline } = times;
    renderTicks(byId("step-ticks"), Array.from({ length: timeline.count }, (_, place) => timeline.tick(place)), timeline.count - 1, { inline: false });
  }
}

/// A step's line, a dot for each day, week or month with a cycle in it, the last one's larger.
function stepLine(trend, step) {
  const points = trend.line(step).map(({ x, y }) => [100 * x, 100 - 100 * y]);
  const slots = Array.from({ length: trend.timeline.count }, (_, place) => {
    const slot = make("span", "step-slot");
    slot.title = trend.tooltip(step, place);
    return slot;
  });
  return [drawing([["step-stroke", straight(points)]]), ...slots,
    ...points.map((point, index) => dotAt(index === points.length - 1 ? "step-dot is-now" : "step-dot", point))];
}

/// When the practitioner practices, by the hours of the week; or how long they sit, by the part of the day.
function renderRhythm() {
  const long = journeyState.rhythm === "long";
  showRhythmView(journeyState.rhythm);
  setText(byId("rhythm-title"), `${long ? "How long you sit" : "When you practice"} · last 12 weeks`);
  byId("rhythm").hidden = long;
  byId("sittings").hidden = !long;
  const { sittings } = insights;
  setText(byId("sittings-note"), sittings.note);
  setText(byId("sittings-source"), sittings.source);
  for (const { band, row, bar, average, count } of sittingRows) {
    row.title = sittings.spoken(band);
    row.classList.toggle("is-empty", sittings.average(band) == null);
    bar.style.width = sittings.length(band) === 0 ? "0" : `max(3px, ${100 * sittings.length(band)}%)`;
    setText(average, sittings.value(band));
    setText(count, sittings.count(band));
  }
  for (const { cell, weekday, hour } of heatCells) cell.dataset.level = String(insights.heatLevel(weekday, hour));
  const notes = insights.rhythmNotes;
  rhythmNotes.replaceChildren(...notes.map((note) => make("li", "", note)));
  heatMap.setAttribute("aria-label", `The hours of the week you practice, over the last twelve weeks. ${notes.join(" ")}`);
}

// MARK: Your time (TimeSummaryPanel.swift)

const timeRows = byId("time-rows");
const timeAll = byId("time-all");
let shownSummary = null;

const clock = TimeText.brief;

/// One row of a table: its name, then its values, the last two being its average and its total.
function tableRow(name, values) {
  const row = make("tr");
  const head = make("th", "", name);
  head.scope = "row";
  row.append(head, ...values.map((value, index) =>
    make("td", index === values.length - 2 ? "average" : index === values.length - 1 ? "total" : "", value)));
  return row;
}

/// One row of the cycles: the cycle (or "All"), each step's time, the average per step, and the total.
function timeRow(name, seconds, stepCount) {
  const total = seconds.reduce((sum, value) => sum + value, 0);
  return tableRow(name, [...seconds.map(clock), clock(total / stepCount), clock(total)]);
}

/// A practice step by step, in the history (JourneyView's StepTable): the completion screen's table, a row
/// for each cycle, then all together; or, for a practice kept before each cycle's times were, that row alone.
function stepTable(rows, together = null, cycleCount = rows.length) {
  const wrap = make("div", "time-table-wrap");
  const table = make("table", "time-table cycle-table");
  table.setAttribute("aria-label", "Step by step");
  const body = make("tbody");
  body.append(...rows.map((seconds, index) => timeRow(pad2(index + 1), seconds, STAGES.length)));
  const foot = make("tfoot");
  const sums = together ?? STAGES.map((_, step) => rows.reduce((sum, seconds) => sum + seconds[step], 0));
  if (together || rows.length > 1) foot.append(timeRow("All", sums, STAGES.length * Math.max(1, cycleCount)));
  table.append(byId("step-summary").querySelector("thead").cloneNode(true), body, foot);
  wrap.append(table);
  return wrap;
}

/// For each cycle, the time practiced in each of its steps, its total, and its average per step; then
/// all cycles together. Only timed modes count pauses with a step; cards and time away never count.
function renderTimeSummary() {
  const cycles = engine.stepSeconds;
  const key = JSON.stringify(cycles);
  if (key === shownSummary) return;
  shownSummary = key;
  timeRows.replaceChildren(...cycles.map((seconds, index) => timeRow(pad2(index + 1), seconds, STAGES.length)));
  const together = STAGES.map((_, step) => cycles.reduce((sum, seconds) => sum + seconds[step], 0));
  timeAll.replaceChildren(...(cycles.length > 1 ? [timeRow("All", together, STAGES.length * cycles.length)] : []));
}

// MARK: This session beside today (TimeSummaryPanel's sessionTable and todayTable)

const todaySummary = byId("today-summary");
const todayTableWrap = byId("today-table-wrap");
const sessionRows = byId("session-rows");
const sessionAll = byId("session-all");
const todayRows = byId("today-rows");
const todayAll = byId("today-all");
/// Side by side, the tables show this many rows at once; a longer one scrolls within itself.
const SIDE_ROWS = 6;
let shownTables = null;

const perCycle = (seconds, cycles) => (cycles > 0 ? clock(seconds / cycles) : "—");

/// Empty rows that bring a table to the height of the one beside it. Stacked, they're hidden.
function fillerRows(count, columns) {
  return Array.from({ length: Math.max(0, count) }, () => {
    const row = make("tr", "filler");
    row.setAttribute("aria-hidden", "true");
    const cell = make("td");
    cell.colSpan = columns;
    row.append(cell);
    return row;
  });
}

/// This session's cycles, each with its time, then all together; beside them, of one height so their
/// rows and totals line up, today's practices so far, oldest first, the one just finished marked, then
/// the day together. Past six rows the longer table scrolls, today's showing the latest. With nothing
/// begun today, this session's stand alone.
function renderSummaryTables() {
  const cycles = engine.stepSeconds.map((seconds) => seconds.reduce((sum, value) => sum + value, 0));
  const records = history.recordsOn(insights.today);
  const key = JSON.stringify([cycles, insights.today, finishedPracticeId,
    records.map((record) => [record.id, record.start, record.seconds, record.cycles, record.planned])]);
  if (key === shownTables) return;
  shownTables = key;
  const rows = Math.min(Math.max(cycles.length, records.length), SIDE_ROWS);
  const totals = cycles.length > 1 || records.length > 1;

  sessionRows.replaceChildren(...cycles.map((seconds, index) => tableRow(pad2(index + 1), [clock(seconds)])),
    ...fillerRows(rows - cycles.length, 2));
  sessionAll.replaceChildren(...(totals ? [tableRow("All", [clock(cycles.reduce((sum, value) => sum + value, 0))])] : []));

  todaySummary.hidden = records.length === 0;
  const day = insights.todayTotals;
  setText(byId("today-summary-title"), `${HistoryText.count(day.cycles, "cycle")} so far.`);
  todayRows.replaceChildren(...records.map((record, index) => {
    // When it began, its cycles ("2 of 3" when it ended early), its average per cycle, and its time.
    const row = tableRow(pad2(index + 1), [HistoryText.time(record.time.hour, record.time.minute),
      isCompleted(record) ? String(record.cycles) : `${record.cycles} of ${record.planned}`,
      perCycle(record.seconds, record.cycles), clock(record.seconds)]);
    if (record.id === finishedPracticeId) {
      row.classList.add("is-current");
      row.title = "This session";
      row.firstElementChild.append(make("span", "visually-hidden", ", this session"));
    }
    return row;
  }), ...fillerRows(rows - records.length, 5));
  todayAll.replaceChildren(...(totals
    ? [tableRow("Today", ["", String(day.cycles), perCycle(day.seconds, day.cycles), clock(day.seconds)])]
    : []));
  todayTableWrap.scrollTop = todayTableWrap.scrollHeight;
}

function syncInputs() {
  if (cyclesInput.value !== model.cyclesText) cyclesInput.value = model.cyclesText;
  if (minutesInput.value !== model.minutesText) minutesInput.value = model.minutesText;
  if (secondsInput.value !== model.secondsText) secondsInput.value = model.secondsText;
  if (timingSelect.value !== model.timingMode) timingSelect.value = model.timingMode;
  cyclesSelect.value = model.freestyleCycles ? "freestyle" : "number";
}

function renderSetup() {
  const perStep = model.timingMode === PER_STEP;
  const freestyle = model.timingMode === FREESTYLE;
  const cycleCount = cycles();
  const open = model.freestyleCycles;
  // Freestyle cycles have no number to enter; the field keeps its own for when one is chosen again.
  cyclesBox.hidden = open;
  cyclesBox.classList.toggle("is-invalid", !cyclesValid());
  cyclesInput.setAttribute("aria-invalid", String(!cyclesValid()));
  cyclesError.hidden = cyclesValid();
  setText(cyclesHint, open ? "As many as you like. End after any cycle." : "1–108 rounds");
  // A total needs a number of cycles to share it among.
  totalOption.disabled = open;
  timingSelect.title = open
    ? "Set the time for each step, or no timer (freestyle). A total needs a number of cycles to share it."
    : "Set the time for each step, a total shared by every step, or no timer (freestyle)";

  // Freestyle has no time to enter; the fields keep theirs for when a timer is chosen again.
  durationBox.hidden = freestyle;
  countdownBarSetting.hidden = freestyle;
  const problem = durationProblem();
  durationBox.classList.toggle("is-invalid", problem != null);
  for (const input of [minutesInput, secondsInput]) input.setAttribute("aria-invalid", String(problem != null));
  durationError.hidden = problem == null;
  setText(durationError, problem ?? "");
  minutesInput.setAttribute("aria-label", perStep ? "Minutes per step" : "Total minutes");
  secondsInput.setAttribute("aria-label", perStep ? "Additional seconds per step" : "Additional total seconds");
  let hint = perStep ? "For each form" : "No timer, at your own pace";
  if (model.timingMode === TOTAL) {
    hint = cycleCount == null ? "For all cycles" : cycleCount === 1 ? "For 1 cycle" : `For all ${cycleCount} cycles`;
  }
  setText(durationHint, hint);

  // The two amounts the practitioner did not enter, calculated from the one they did. Freestyle has
  // no time to calculate, only steps.
  const chosen = configuration();
  let values = [["Per step", chosen && TimeText.approximateDuration(chosen.secondsPerStage)],
                ["Per cycle", chosen && TimeText.approximateDuration(chosen.secondsPerCycle)]];
  if (perStep) {
    values = [["Per cycle", chosen && TimeText.duration(chosen.secondsPerCycle)],
              ["Planned time", chosen?.plannedSeconds != null && TimeText.duration(chosen.plannedSeconds)]];
  } else if (freestyle) {
    values = [["Per cycle", `${STAGES.length} steps`], ["In all", chosen && `${chosen.stepCount} steps`]];
  }
  if (open) values[1] = ["In all", "Up to you"];
  values.forEach(([label, value], index) => {
    setText(summary[index].label, label);
    setText(summary[index].value, value || "—");
  });
  beginButton.disabled = chosen == null;
  // Without a keyboard, a tap on the right does what Space does, and in the Android app the volume key too.
  const onward = androidApp ? "A tap on the right or volume up" : touchScreen.matches ? "A tap on the right" : "Space";
  let note = `This time is shared equally by every step. ${onward} moves to the next step early.`;
  if (perStep) note = `Each step gets this full time. ${onward} moves to the next step early.`;
  if (freestyle) note = `No timer: stay with each step as long as you like. ${onward} moves to the next step.`;
  setText(setupNote, note);
}

function setCapsule(capsule, visible, spoken) {
  if (!capsule.firstChild) {
    const shown = make("span");
    shown.setAttribute("aria-hidden", "true");
    capsule.append(shown, make("span", "visually-hidden"));
  }
  setText(capsule.children[0], visible);
  setText(capsule.children[1], spoken);
}

/// "Cycle 02 / 03", or "Cycle 02" in freestyle cycles.
const cycleCapsule = () => `Cycle ${[engine.currentCycle, engine.configuration.cycles].filter((count) => count != null).map(pad2).join(" / ")}`;

function renderCard() {
  setCapsule(cardCycleCounter, cycleCapsule(), cycleTitle());
  setText(cycleCardTitle, `Cycle ${engine.currentCycle}`);
}

// MARK: The card between two steps (DialCardView.swift, YugaDial.swift)

/// Where the hand points for each step, in degrees clockwise from twelve o'clock: the top, where the
/// Confluence Age meets Sat Yuga (step 1); the middle of Sat Yuga's quarter (2); the middle of Dwapar
/// Yuga's (3); the middle of the Confluence Age's wedge, 336° to 360° in the picture (4); and near
/// that wedge's end (5), 4° short of the top: the age is ending, but not yet over.
const DIAL_ANGLES = [0, 45, 225, 348, 356];
const DIAL_PLACES = ["the top, where the Confluence Age meets Sat Yuga", "Sat Yuga", "Dwapar Yuga",
  "the Confluence Age", "the end of the Confluence Age, just short of Sat Yuga"];
const dialCycleCounter = byId("dial-cycle-counter");
const yugaDial = byId("yuga-dial");
const dialHand = byId("yuga-dial-hand");

function renderDialCard() {
  setCapsule(dialCycleCounter, cycleCapsule(), cycleTitle());
  const turns = engine.stageIndex > 0;
  yugaDial.setAttribute("aria-label",
    `Step ${engine.stageIndex + 1} of 5. On the cycle of ages, the hand ${turns ? "turns" : "points"} to ${DIAL_PLACES[engine.stageIndex]}.`);
}

let dialTurn = null;

/// As the card comes into view, the hand stands where the step just finished does. Once the card has
/// faded in, it turns clockwise, as a clock does, to where the next step stands; a longer way takes a
/// little longer, and the longest ends well before the card does. Before a cycle's first step it simply
/// stands at the top, where that step is. A turn cut short by leaving the card early never carries
/// over to the next card.
function turnDial() {
  const from = DIAL_ANGLES[Math.max(0, engine.stageIndex - 1)];
  const to = DIAL_ANGLES[engine.stageIndex];
  dialTurn?.cancel();
  dialTurn = null;
  dialHand.style.transform = `rotate(${to}deg)`;
  if (reducedMotion.matches || from === to) return;
  dialTurn = dialHand.animate(
    [{ transform: `rotate(${from}deg)` }, { transform: `rotate(${to}deg)` }],
    { duration: (0.8 + (to - from) / 150) * 1000, delay: 400, easing: "ease-in-out", fill: "backwards" },
  );
}

function showStageArt(stage) {
  if (shownArt === stage.id) return;
  // Pictures cross-fade while the step screen is on view, and switch out of sight otherwise.
  const animate = shownView === "stage" && !reducedMotion.matches;
  stageLayers.forEach(({ layer }, index) => {
    layer.classList.toggle("is-instant", !animate);
    layer.classList.toggle("is-current", index === stage.id - 1);
  });
  stageArt.setAttribute("aria-label", stageLabel(stage));
  shownArt = stage.id;
}

function renderStage() {
  const stage = engine.currentStage;
  const running = engine.phase === "running";
  showStageArt(stage);
  setCapsule(stageCycleCounter, cycleCapsule(), cycleTitle());
  setText(stepText, `Step ${pad2(engine.stageIndex + 1)} / 05`);
  setText(stepSpoken, `Step ${engine.stageIndex + 1} of 5${running ? "" : ", paused"}`);
  pausedLabel.hidden = running;
  setText(stageTitle, stage.title);
  setText(stageContext, stage.context);
  stageContext.hidden = !stage.context;
  // Freestyle has no countdown: each step lasts until the practitioner moves on.
  remainingTime.hidden = !engine.configuration.isTimed;
  metaDivider.hidden = !engine.configuration.isTimed;
  setText(remainingTime, TimeText.countdown(engine.remainingSeconds));
  setText(cyclesCompleted, cyclesCompletedText());
  runningControls.hidden = !running;
  pausedControls.hidden = running;
  setText(pauseReason, model.pauseReason);
  renderStepMeter();
}

let meterStep = null;
let meterGlide = null;

/// StepMeter: the bar along the bottom empties as the step's time runs out and holds still while
/// paused. The browser runs the glide between ticks, on the compositor, with no work per frame.
/// It is left out in freestyle and when turned off in setup.
function renderStepMeter() {
  const shown = engine.configuration.isTimed && model.showsCountdownBar;
  stepMeter.hidden = !shown;
  if (!shown) {
    meterGlide?.cancel();
    meterGlide = null;
    meterStep = null;
    return;
  }
  const fraction = 1 - engine.progress;
  // A step coming into view, or the next step, starts the bar afresh, like a new StepMeterView.
  const fresh = shownView !== "stage" || meterStep !== engine.transitionCount;
  meterStep = engine.transitionCount;
  if (engine.phase !== "running") {
    meterGlide?.cancel();
    meterGlide = null;
    stepMeterFill.style.transform = `scaleX(${fraction})`;
  } else if (fresh || !meterGlide) {
    meterGlide?.cancel();
    stepMeterFill.style.transform = "scaleX(0)";
    meterGlide = stepMeterFill.animate(
      [{ transform: `scaleX(${fraction})` }, { transform: "scaleX(0)" }],
      { duration: Math.max(engine.remainingSeconds, 0.01) * 1000, easing: "linear" },
    );
  }
}

/// The same control on steps and their cards (CycleEndControl), so a scheduled end stays visible and can be
/// undone. On the cards that open another of the freestyle cycles, it ends the practice there instead: nothing of
/// that cycle has been practiced, and it is the moment to decide on one more. A view fading out keeps its own.
function renderCycleEnd() {
  const cycle = engine.endingAfterCycle;
  const between = cycle == null && engine.isBetweenFreestyleCycles;
  for (const control of views[targetView()].querySelectorAll("[data-cycle-end]")) {
    control.querySelector('[data-action="end-after-cycle"]').hidden = cycle != null || between;
    const endNow = control.querySelector('[data-action="end-between-cycles"]');
    if (endNow) {
      endNow.hidden = !between;
      endNow.title = `End here, with ${cyclesCompletedText()}`;
    }
    control.querySelector(".cycle-end-pending").hidden = cycle == null;
    control.querySelector('[data-action="cancel-cycle-end"]').hidden = !engine.canCancelCycleEnd;
    setText(control.querySelector(".cycle-end-label"), cycle == null ? "" : `Ending after cycle ${cycle}`);
  }
}

function renderConfirmation() {
  const confirming = engine.phase === "confirming";
  if (confirming) {
    const restart = engine.pendingConfirmation === "restart";
    setText(confirmTitle, restart ? "Begin this practice again?" : "End this practice now?");
    const kept = engine.completedCycles;
    const result = kept === 0 ? "No complete cycles yet, so nothing will be saved."
      : `Your ${HistoryText.count(kept, "completed cycle")} and ${kept === 1 ? "its" : "their"} practice time will be kept.`;
    setText(confirmMessage, `The unfinished cycle and all its time will be discarded. ${result}`
      + (restart ? " You’ll begin again at the first step." : ""));
    setText(confirmButton, restart ? "Restart practice" : "End now");
  }
  if (confirming === confirmationShown) return;
  confirmationShown = confirming;
  confirmation.hidden = !confirming;
  if (confirming) keepPracticing.focus();
}

function announce(text) {
  announcer.textContent = "";
  window.setTimeout(() => { announcer.textContent = text; }, 60);
}

function announceStage() {
  if (engine.phase === "complete") announce("Meditation complete.");
  else if (engine.isIntroducingCycle) announce(cycleTitle());
  // The card between steps says where the hand turns; the step is announced as it begins.
  else if (!engine.isIntroducingStage) announce(stageLabel(engine.currentStage));
}

// MARK: Full screen

const fullScreenSupported = !androidApp && Boolean(document.fullscreenEnabled || document.webkitFullscreenEnabled);
const isFullScreen = () => Boolean(document.fullscreenElement || document.webkitFullscreenElement);
let leavingFullScreenOnPurpose = false;
let lastEscapeKey = -Infinity;

function enterFullScreen() {
  if (!fullScreenSupported || isFullScreen()) return;
  const root = document.documentElement;
  try {
    const request = root.requestFullscreen ? root.requestFullscreen({ navigationUI: "hide" }) : root.webkitRequestFullscreen();
    // In Chrome, Esc can then pause the practice as in the Mac app; holding Esc still leaves full screen.
    Promise.resolve(request).then(() => navigator.keyboard?.lock?.(["Escape"])).catch(() => {});
  } catch { /* The page stays in its window. */ }
}

function exitFullScreen() {
  if (!isFullScreen()) return;
  leavingFullScreenOnPurpose = true;
  navigator.keyboard?.unlock?.();
  try {
    const exit = document.exitFullscreen ? document.exitFullscreen() : document.webkitExitFullscreen();
    Promise.resolve(exit).catch(() => { leavingFullScreenOnPurpose = false; });
  } catch {
    leavingFullScreenOnPurpose = false;
  }
}

function fullScreenChanged() {
  const active = isFullScreen();
  document.documentElement.classList.toggle("is-fullscreen", active);
  for (const button of document.querySelectorAll('[data-action="fullscreen"]')) {
    button.setAttribute("aria-label", active ? "Exit full screen" : "Enter full screen");
    button.title = active ? "Exit full screen (F)" : "Full screen (F)";
  }
  if (active) return;
  navigator.keyboard?.unlock?.();
  const purposeful = leavingFullScreenOnPurpose;
  leavingFullScreenOnPurpose = false;
  // Esc is the pause key. When the browser spends it on leaving full screen, the page never
  // receives the key, so the exit stands in for it, though never to resume: the browser also
  // leaves full screen in other ways, and a paused practice carries on only when asked.
  if (!purposeful && now() - lastEscapeKey > 0.5 && engine.phase !== "paused") escape();
}

document.addEventListener("fullscreenchange", fullScreenChanged);
document.addEventListener("webkitfullscreenchange", fullScreenChanged);

// MARK: Input

cyclesInput.addEventListener("input", () => { model.cyclesText = cyclesInput.value; renderSetup(); });
minutesInput.addEventListener("input", () => { model.minutesText = minutesInput.value; renderSetup(); });
secondsInput.addEventListener("input", () => { model.secondsText = secondsInput.value; renderSetup(); });

// A click into a field selects its whole value, so typing replaces it (SetupPanel's selectWholeValueOfFocusedField).
// Tab already selects it; a click in a field that is already being edited still places the insertion point.
for (const input of [cyclesInput, minutesInput, secondsInput]) {
  let focusing = false;
  input.addEventListener("pointerdown", () => { focusing = document.activeElement !== input; });
  input.addEventListener("click", () => {
    if (focusing) input.setSelectionRange(0, input.value.length);
    focusing = false;
  });
}

cyclesSelect.addEventListener("change", () => {
  setFreestyleCycles(cyclesSelect.value === "freestyle");
  syncInputs();
  renderSetup();
});

timingSelect.addEventListener("change", () => {
  setTimingMode(timingSelect.value);
  syncInputs();
  renderSetup();
});

for (const button of document.querySelectorAll("[data-step]")) {
  button.addEventListener("click", () => {
    const [low, high] = SessionConfiguration.cycleRange;
    const current = cycles() ?? 1;
    model.cyclesText = String(Math.min(high, Math.max(low, current + Number(button.dataset.step))));
    syncInputs();
    renderSetup();
  });
}

fullScreenCheckbox.addEventListener("change", () => {
  model.opensInFullScreen = fullScreenCheckbox.checked;
  storage.write("opensInFullScreen", String(model.opensInFullScreen));
});

landscapeCheckbox.addEventListener("change", () => {
  model.startsInLandscape = landscapeCheckbox.checked;
  storage.write("startsInLandscape", String(model.startsInLandscape));
  updateAndroidPractice();
});

countdownBarCheckbox.addEventListener("change", () => {
  model.showsCountdownBar = countdownBarCheckbox.checked;
  storage.write("showsCountdownBar", String(model.showsCountdownBar));
});

byId("setup").addEventListener("submit", (event) => {
  event.preventDefault();
  begin();
});

document.addEventListener("click", (event) => {
  if (!backupMenu.contains(event.target)) backupMenu.open = false;
  const button = event.target.closest("[data-action]");
  if (!button || button.disabled) return;
  switch (button.dataset.action) {
    case "pause": pause(); break;
    case "next": if (!bringsPageBack() && !followsTouch(event)) nextStage(); break;
    case "previous": if (!bringsPageBack() && !followsTouch(event)) previousStage(); break;
    case "resume": resume(); break;
    case "restart": request("restart"); break;
    case "end": request("end"); break;
    case "end-after-cycle": endAfterCurrentCycle(); break;
    case "cancel-cycle-end": cancelCycleEnd(); break;
    case "end-between-cycles": endBetweenCycles(); break;
    case "cancel-confirmation": cancelConfirmation(); break;
    case "confirm": confirm(); break;
    case "home": backToHome(); break;
    case "redo": redo(); break;
    case "fullscreen": isFullScreen() ? exitFullScreen() : enterFullScreen(); break;
    case "journey": showJourney(); break;
    case "add-practice": openManualPractice(); break;
    case "cancel-manual": manualDialog.close(); break;
    case "export-backup": backupMenu.open = false; exportHistory(); break;
    case "import-backup": backupMenu.open = false; importFile.click(); break;
    case "previous-month": turnCalendar(-1); break;
    case "next-month": turnCalendar(1); break;
    case "open-month":
      showMonth(Number(button.dataset.month));
      // The month's button has gone with the year: carry on from the switch above it.
      byId("calendar-view").firstElementChild.focus({ preventScroll: true });
      calendarMonth.scrollIntoView({ block: "nearest" });
      break;
    case "select-day":
      journeyState.selected = Number(button.dataset.day);
      journeyState.visible = 5;
      journeyState.expanded = null;
      renderJourney();
      break;
    case "all-dates":
      journeyState.selected = null;
      journeyState.month = null;
      journeyState.visible = 5;
      journeyState.expanded = null;
      renderJourney();
      byId("sessions-title").focus({ preventScroll: true });
      break;
    case "switch-view": switchView(button.dataset.key, button.dataset.value); break;
    case "more-practices":
      journeyState.visible += 5;
      renderSessions();
      if (button.hidden) byId("sessions-list").lastElementChild?.querySelector("summary").focus({ preventScroll: true });
      break;
    default: break;
  }
});

importFile.addEventListener("change", () => {
  const [file] = importFile.files ?? [];
  importFile.value = "";
  if (file) importHistory(file);
});

// A practice kept in another tab shows here too.
window.addEventListener("storage", (event) => {
  if (account?.uid || (event.key !== HISTORY_KEY && event.key !== null)) return;
  history = readHistory() ?? new PracticeHistory();
  refreshInsights();
  if (engine.phase === "ready" || engine.phase === "complete") render();
});

const isTextField = (element) => element instanceof HTMLInputElement && element.type === "text";
const isToggle = (element) => element instanceof HTMLSelectElement
  || (element instanceof HTMLInputElement && element.type === "checkbox");
const isControl = (element) => element instanceof HTMLButtonElement || element?.tagName === "SUMMARY" || isToggle(element);

/// Event times share performance.now()'s clock; fall back to now for any that don't.
function eventTime(event) {
  const current = now();
  const stamp = event.timeStamp / 1000;
  return Number.isFinite(stamp) && stamp > 0 && Math.abs(current - stamp) < 60 ? stamp : current;
}

/// ⌘Z (Ctrl+Z off Apple devices), by the Z this keyboard types, or by the Z key's place where it types
/// no Latin letters.
const isUndoKey = (event) => (isMac ? event.metaKey && !event.ctrlKey : event.ctrlKey && !event.metaKey)
  && !event.altKey && !event.shiftKey
  && (event.key.toLowerCase() === "z" || (event.code === "KeyZ" && !/^[\x20-\x7e]+$/.test(event.key)));

/// Outside practice, Space activates focused controls, including history disclosures. During a
/// paused practice it must not activate Resume or Restart as an unexpected side effect.
const spaceBelongsTo = (target) => (engine.phase === "ready" || engine.phase === "complete")
  ? true
  : engine.phase !== "running" && (isTextField(target) || isToggle(target));

document.addEventListener("keydown", (event) => {
  if (event.isComposing || manualDialog.open || byId("account-dialog").open) return;
  const target = event.target;
  const modified = event.metaKey || event.ctrlKey || event.altKey;

  if (event.key === "Escape") {
    if (modified) return;
    if (backupMenu.open && (engine.phase === "ready" || engine.phase === "complete")) {
      backupMenu.open = false;
      backupMenu.querySelector("summary").focus({ preventScroll: true });
      event.preventDefault();
      return;
    }
    lastEscapeKey = now();
    if (!event.repeat) escape();
    if (engine.phase !== "ready" && engine.phase !== "complete") event.preventDefault();
    return;
  }

  if (event.key === " " || event.code === "Space") {
    if (modified) return;
    // Space moves on; from a pause it resumes and moves on at once.
    if (engine.phase === "running" || engine.phase === "paused") {
      event.preventDefault();
      nextStage(eventTime(event), event.repeat);
    } else if (!spaceBelongsTo(target)) {
      event.preventDefault();
    }
    return;
  }

  if (event.key === "Enter") {
    if (event.altKey || event.shiftKey) return;
    if (event.metaKey || event.ctrlKey) {
      if (engine.phase === "confirming") {
        event.preventDefault();
        confirm();
      }
      return;
    }
    // A focused button or menu answers its own Return.
    if (isControl(target) || event.repeat) return;
    if (engine.phase === "ready") { event.preventDefault(); begin(); }
    else if (engine.phase === "paused") { event.preventDefault(); resume(); }
    else if (engine.phase === "complete") { event.preventDefault(); backToHome(); }
    return;
  }

  // ⌘Z (Ctrl+Z off Apple devices) goes back a step during practice; held down, it goes back only once.
  // On setup and completion it belongs to the focused field, and a finished practice stays finished.
  if (isUndoKey(event)) {
    if (engine.phase === "running") {
      event.preventDefault();
      previousStage(eventTime(event), event.repeat);
    } else if (engine.phase === "paused" || engine.phase === "confirming") {
      event.preventDefault();
    }
    return;
  }

  if (modified || event.repeat || isTextField(target)) return;
  const key = event.key.toLowerCase();
  if ((key === "s" || (event.code === "KeyS" && !/^[\x20-\x7e]+$/.test(event.key))) && canTogglePracticeUI()) {
    event.preventDefault();
    togglePracticeUI();
  } else if (key === "f" && fullScreenSupported) {
    event.preventDefault();
    if (isFullScreen()) exitFullScreen(); else enterFullScreen();
  } else if (key === "j" && (engine.phase === "ready" || engine.phase === "complete")) {
    event.preventDefault();
    showJourney();
  } else if (key === "r" && engine.phase === "paused") {
    event.preventDefault();
    request("restart");
  } else if (key === "r" && engine.phase === "complete") {
    event.preventDefault();
    redo();
  } else if (key === "e" && engine.phase === "paused") {
    event.preventDefault();
    request("end");
  }
});

// Buttons press on Space's release, so the release must be held back too.
document.addEventListener("keyup", (event) => {
  if ((event.key === " " || event.code === "Space") && !spaceBelongsTo(event.target)) event.preventDefault();
});

// MARK: Presence (AppMain.updatePresence)

let absenceCheck = null;
const inFront = () => !document.hidden && document.hasFocus();

window.addEventListener("blur", () => {
  // On Android the app's own lifecycle says when the practitioner leaves (androidPresence): the notification
  // shade, or the system's notice the first time the bars hide, take focus without leaving the practice.
  if (androidApp) return;
  blurredAt = now();
  window.clearTimeout(absenceCheck);
  // Switching to another window or app pauses; a passing focus change does not.
  absenceCheck = window.setTimeout(() => {
    if (!document.hasFocus()) setPresent(false);
  }, 250);
});

window.addEventListener("focus", () => {
  focusedAt = now();
  window.clearTimeout(absenceCheck);
  if (inFront()) setPresent(true);
});

document.addEventListener("visibilitychange", () => {
  if (document.hidden) setPresent(false);
  else {
    if (inFront()) setPresent(true);
    updateWakeLock();
  }
});

// Leaving the page pauses the practice and keeps only its completed cycles.
window.addEventListener("pagehide", () => {
  setPresent(false);
  savePractice({ force: true });
});
window.addEventListener("pageshow", () => { if (inFront()) setPresent(true); });

// Leaving or reloading the page mid-practice asks first, as quitting the app does.
window.addEventListener("beforeunload", (event) => {
  if (pendingHistorySaves.size || engine.phase === "running" || engine.phase === "paused" || engine.phase === "confirming") {
    event.preventDefault();
    event.returnValue = "";
  }
});

// MARK: Touch

/// How far a finger travels across the screen, mostly sideways, for a swipe; less is a tap or nothing.
const SWIPE = 56;
const TAP = 12;
/// The sides that step, as shares of the screen's width. The middle, which only hides the text, is the widest.
const SIDE = 0.3;
/// A finger wrapped around the edge of a phone or tablet is not a tap, and one that just misses a button is not a
/// step: the browser may give that tap to the button.
const EDGE = 10;
const NEAR_BUTTON = 18;
let touch = null;
/// When a finger last lifted from a practice screen.
let lastTouchAt = -Infinity;

/// A tap is a gesture, handled as the finger lifts; the click that follows it on a half is not a step. A mouse's
/// click is one, and so is a click from VoiceOver or TalkBack, with no touch.
const followsTouch = (event) => event.pointerType === "touch" || event.pointerType === "pen" || now() - lastTouchAt < 0.8;

const isNearButton = (view, x, y) => [...view.querySelectorAll("button:not(.step-zone)")].some((button) => {
  const box = button.closest("[inert]") ? null : button.getBoundingClientRect();
  return box?.width > 0 && x > box.left - NEAR_BUTTON && x < box.right + NEAR_BUTTON
    && y > box.top - NEAR_BUTTON && y < box.bottom + NEAR_BUTTON;
});

const goOn = () => { if (engine.phase === "running" || engine.phase === "paused") nextStage(); };
const goBack = () => { if (engine.phase === "running") previousStage(); };

/// A tap on the right side moves on and one on the left goes back, as a mouse's click on either half does. In the
/// middle of a step it shows or hides the text and controls, as S does.
function tapped(view, x, y) {
  const { left, right, width } = view.getBoundingClientRect();
  if (x < left + EDGE || x > right - EDGE || isNearButton(view, x, y)) return;
  if (x >= right - width * SIDE) goOn();
  else if (x <= left + width * SIDE) goBack();
  else togglePracticeUI();
}

// Whatever is neither a short, still tap nor a swipe changes nothing. Swipes are the Android app's: to the left moves
// on, as Space does, and to the right goes back a step, as ⌘Z does. In a browser one may lead back to the last page.
for (const view of [views.card, views.dial, views.stage]) {
  view.addEventListener("pointerdown", (event) => {
    const control = event.target.closest("button:not(.step-zone), a, input, select, summary, [data-cycle-end]");
    if (event.pointerType === "mouse" || !event.isPrimary || control || touch) {
      touch = null;
      return;
    }
    // Timed by the touch itself, so a page busy for a moment doesn't make a quick tap look like a long press.
    touch = { id: event.pointerId, x: event.clientX, y: event.clientY, at: eventTime(event), transition: engine.transitionCount };
  });
  view.addEventListener("pointercancel", () => { touch = null; });
  view.addEventListener("pointerup", (event) => {
    if (event.pointerType === "mouse") return;
    const start = touch;
    touch = null;
    lastTouchAt = now();
    // A gesture begun on the screen before isn't meant for this one, nor is the tap that brings the page back.
    if (!start || event.pointerId !== start.id || engine.transitionCount !== start.transition || bringsPageBack()) return;
    const dx = event.clientX - start.x;
    const dy = event.clientY - start.y;
    if (Math.abs(dx) >= SWIPE && Math.abs(dx) > 1.5 * Math.abs(dy)) {
      if (androidApp) { if (dx < 0) goOn(); else goBack(); }
    } else if (Math.hypot(dx, dy) < TAP && eventTime(event) - start.at < 0.6) {
      tapped(view, start.x, start.y);
    }
  });
}

// MARK: Android (MainActivity.kt)

/// A backup on its way to the place the practitioner picks: its name and how many practices it holds.
let androidBackup = null;
function saveOnPhone(text, name) {
  androidBackup = { name, count: JSON.parse(text).practices.length };
  androidApp.saveBackup(name, text);
}

/// Signing in on the phone: its own account picker opens, and window.androidSignedIn has the answer.
let androidSignIn = null;
const askForAccount = () => new Promise((resolve, reject) => {
  androidSignIn = { resolve, reject };
  androidApp.signIn();
});

if (androidApp) {
  /// Volume up and down, while a practice is under way: the next step and the one before, as Space and ⌘Z.
  window.androidStep = (step, isRepeat) => {
    if (manualDialog.open || byId("account-dialog").open) return;
    if (step === "next" && (engine.phase === "running" || engine.phase === "paused")) nextStage(now(), isRepeat);
    else if (step === "previous" && engine.phase === "running") previousStage(now(), isRepeat);
  };

  /// Back pauses a practice and resumes it, as Esc does, and closes whatever is open. With nothing to
  /// close it isn't handled here, and the app goes into the background.
  window.androidBack = () => {
    const accountDialog = byId("account-dialog");
    if (manualDialog.open) manualDialog.close();
    else if (accountDialog.open) accountDialog.close();
    else if (backupMenu.open) backupMenu.open = false;
    else if (engine.phase === "running" || engine.phase === "paused" || engine.phase === "confirming") escape();
    else return false;
    return true;
  };

  /// Leaving the app or locking the phone pauses the practice and keeps its completed cycles, as leaving the
  /// page does; coming back leaves it paused until it is resumed.
  window.androidPresence = (present) => {
    if (!present) {
      setPresent(false);
      savePractice({ force: true });
    } else if (inFront()) {
      setPresent(true);
    }
  };

  /// The system bars and any camera cutout, which the page keeps its text and buttons clear of.
  window.androidInsets = (insets) => {
    for (const side of ["top", "right", "bottom", "left"]) {
      document.documentElement.style.setProperty(`--inset-${side}`, `${Number(insets?.[side]) || 0}px`);
    }
  };
  window.androidInsets(JSON.parse(androidApp.insets()));

  // The band behind the status bar's icons shows only once something has scrolled beneath them.
  views.overview.addEventListener("scroll", () => {
    views.overview.classList.toggle("is-scrolled", views.overview.scrollTop > 4);
  }, { passive: true });

  window.androidBackupSaved = (result) => {
    const backup = androidBackup;
    androidBackup = null;
    if (!backup || result?.status === "cancelled") return;
    model.backupMessage = result?.status === "saved"
      ? `Saved ${HistoryText.count(backup.count, "practice")} as “${result.name || backup.name}”.`
      : "The backup could not be saved there. Choose another place and try again.";
    render();
  };

  /// Google's token for the account chosen, or why there is none: "cancelled", "refused" by Google,
  /// "test-copy" (a debug build, which Google doesn't know), "unavailable", or "failed".
  window.androidSignedIn = (answer) => {
    const asked = androidSignIn;
    androidSignIn = null;
    if (answer?.token) asked?.resolve(answer.token);
    else asked?.reject(Object.assign(new Error("No account was chosen."), { code: `phone/${answer?.status ?? "failed"}` }));
  };

  byId("previous-key").textContent = "Vol −";
  byId("next-key").textContent = "Vol +";
  for (const key of document.querySelectorAll(".escape-key")) key.textContent = "Back";
}

// MARK: Start

if (!fullScreenSupported) document.documentElement.classList.add("no-fullscreen");
fullScreenCheckbox.checked = model.opensInFullScreen;
landscapeCheckbox.checked = model.startsInLandscape;
countdownBarCheckbox.checked = model.showsCountdownBar;
engine.setPresent(inFront(), now());
byId("confirm-hint").textContent = androidApp ? "Back to keep practicing"
  : `Esc to keep practicing · ${isMac ? "⌘Return" : "Ctrl+Enter"} to confirm`;
if (!androidApp) byId("previous-key").textContent = isMac ? "⌘Z" : "Ctrl+Z";
syncInputs();
render();
updateAndroidPractice();
layoutOrbit();
fitFirstScreen();
app.classList.remove("is-starting");
new ResizeObserver(() => layoutOrbit()).observe(orbit);
new ResizeObserver(fitFirstScreen).observe(views.overview);
new ResizeObserver(fitCalendarCells).observe(byId("calendar-days"));
const tickRows = new ResizeObserver((entries) => { for (const { target } of entries) fitTicks(target); });
for (const id of ["trend-ticks", "step-ticks"]) tickRows.observe(byId(id));
document.fonts.ready.then(fitCalendarCells);

// Fetch the full pictures once the page is idle, unless the visitor has asked to save data.
if (!navigator.connection?.saveData) {
  (window.requestIdleCallback ?? ((callback) => window.setTimeout(callback, 1500)))(preloadArtwork);
}

// Load Firebase only when this deployment is configured. Guest practice never contacts Firebase.
fetch("auth-config.json").then(response => response.json()).then(async config => {
  if (!config.enabled) return;
  const { startAccount } = await import("./account.js");
  account = await startAccount(config, {
    guest: () => readHistory() ?? new PracticeHistory(),
    canChange: () => (engine.phase === "ready" || engine.phase === "complete") && !manualDialog.open && pendingHistorySaves.size === 0,
    lock: value => { accountBusy = value; },
    deleted: uid => { for (const [id, item] of pendingHistorySaves) if (item.owner === uid) pendingHistorySaves.delete(id); },
    history: value => { history = value; refreshInsights(); render(); },
    phone: androidApp && { token: askForAccount, signedOut: () => androidApp.signOut(), save: saveOnPhone },
  });
}).catch(() => { /* Guest practice remains available if account services cannot load. */ });
