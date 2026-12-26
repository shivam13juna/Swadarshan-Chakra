// Checks that web/engine.js behaves like MeditationCore. Run: node Tests/web/engine-checks.mjs
import {
  STAGES, PER_STEP, TOTAL, FREESTYLE, SessionConfiguration as Config, SessionEngine, TimeText,
  loadPreferences, loadTimedPreferences, savePreferences, adoptFreestyleDefault,
} from "../../web/engine.js";

let checks = 0;
let failures = 0;
function check(name, body) {
  checks += 1;
  try {
    body();
  } catch (error) {
    failures += 1;
    console.error(`✗ ${name}: ${error.message}`);
  }
}
function equal(actual, expected, what = "value") {
  if (actual !== expected) throw new Error(`${what}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
}
function near(actual, expected, what = "value") {
  if (Math.abs(actual - expected) > 1e-9) throw new Error(`${what}: expected ${expected}, got ${actual}`);
}

const perStep = (cycles, minutes, seconds = 0) => new Config(cycles, PER_STEP, minutes, seconds);
const total = (cycles, minutes, seconds = 0) => new Config(cycles, TOTAL, minutes, seconds);
const stageEngine = () => new SessionEngine(0);
/// The same practice: its cycles, how its time is set, and the time entered.
const same = (actual, expected, what = "practice") => equal(JSON.stringify(actual), JSON.stringify(expected), what);

check("ending after this cycle keeps the original pace", () => {
  for (const config of [perStep(3, 0, 10), total(3, 2, 30), total(3, 0, 17)]) {
    const engine = stageEngine();
    engine.begin(config, 0);
    const step = config.secondsPerStage;
    for (let index = 1; index <= 5; index++) engine.tick(index * step + index * 0.000001);
    engine.tick(5.5 * step);
    const remaining = engine.remainingSeconds;
    engine.endAfterCurrentCycle(5.5 * step);
    equal(engine.endingAfterCycle, 2);
    equal(engine.configuration, config, "original plan stays intact");
    equal(engine.remainingSeconds, remaining, "no change in pace");
    for (let index = 6; index <= 10; index++) engine.tick(index * step + index * 0.000001);
    equal(engine.phase, "complete");
    equal(engine.completedCycles, 2);
    equal(engine.currentCycle, 2);
    equal(engine.stageIndex, 4);
    equal(engine.stepSeconds.length, 2, "no next cycle row");
    equal(engine.introductionRemaining, 0, "no next card");
    near(engine.activeSeconds, 10 * step);
    equal(engine.nextStage(1000), false);
    equal(engine.tick(1001), false);
  }
});

check("ending after this cycle resumes the same step with mode-specific pause time", () => {
  for (const config of [perStep(3, 1), Config.freestyle(3)]) {
    const engine = stageEngine();
    engine.begin(config, 0);
    for (let second = 1; second <= 3; second++) engine.nextStage(second);
    engine.pause(3.5);
    const remaining = engine.remainingSeconds;
    engine.endAfterCurrentCycle(20);
    equal(engine.phase, "running");
    equal(engine.stageIndex, 3);
    equal(engine.remainingSeconds, remaining);
    equal(engine.activeSeconds, config.isTimed ? 20 : 3.5);
    engine.nextStage(21);
    equal(engine.phase, "running");
    engine.nextStage(22);
    equal(engine.phase, "complete");
    equal(engine.completedCycles, 1);
    equal(engine.activeSeconds, config.isTimed ? 22 : 5.5);
  }
});

check("scheduled end survives cards, going back and confirmation", () => {
  const engine = new SessionEngine();
  engine.begin(Config.freestyle(3), 0);
  engine.endAfterCurrentCycle(1);
  equal(engine.introductionRemaining, 6);
  engine.tick(6);
  equal(engine.activeSeconds, 0);
  engine.requestConfirmation("end", 7);
  engine.cancelConfirmation(17);
  equal(engine.endingAfterCycle, 1);
  equal(engine.phase, "running");
  engine.cancelCycleEnd();
  equal(engine.endingAfterCycle, null);
  for (let second = 18; second <= 26; second++) engine.nextStage(second);
  equal(engine.completedCycles, 1);
  equal(engine.isIntroducingCycle, true);
  engine.endAfterCurrentCycle(27);
  engine.previousStage(28);
  equal(engine.completedCycles, 0);
  equal(engine.endingAfterCycle, 2);
  engine.nextStage(29);
  equal(engine.phase, "running");
  equal(engine.completedCycles, 1);
  for (let second = 30; second <= 39; second++) engine.nextStage(second);
  equal(engine.phase, "complete");
  equal(engine.completedCycles, 2);
  equal(engine.stepSeconds.length, 2);
});

check("scheduled end cancellation, reset and boundary guards", () => {
  const engine = stageEngine();
  engine.endAfterCurrentCycle(0);
  equal(engine.endingAfterCycle, null);
  engine.begin(perStep(3, 0, 1), 0);
  for (let second = 1; second <= 4; second++) engine.tick(second);
  engine.pause(5);
  engine.endAfterCurrentCycle(8);
  equal(engine.stageIndex, 4);
  equal(engine.remainingSeconds, 0);
  engine.nextStage(8);
  equal(engine.phase, "complete");
  equal(engine.completedCycles, 1);
  engine.cancelCycleEnd();
  engine.endAfterCurrentCycle(9);
  equal(engine.endingAfterCycle, 1);
  engine.reset();
  equal(engine.endingAfterCycle, null);
  engine.begin(perStep(3, 1), 10);
  engine.endAfterCurrentCycle(11);
  engine.pause(12);
  engine.cancelCycleEnd();
  equal(engine.phase, "paused");
  equal(engine.endingAfterCycle, null);
  engine.resume(13);
  for (let second = 14; second <= 18; second++) engine.nextStage(second);
  equal(engine.completedCycles, 1);
  equal(engine.phase, "running");
  engine.endAfterCurrentCycle(19);
  engine.requestConfirmation("restart", 20);
  engine.confirm(21);
  equal(engine.endingAfterCycle, null);
  engine.endAfterCurrentCycle(22);
  engine.tick(100, 2.5);
  equal(engine.phase, "paused");
  equal(engine.endingAfterCycle, 1);
});

check("five forms in order", () => {
  equal(STAGES.length, 5, "count");
  equal(STAGES[3].context, "संगम युग में", "stage 4 context");
  equal(STAGES[4].context, "", "stage 5 context");
  // The part of each picture a screen held upright shows (SessionEngineTests.swift has the same numbers).
  equal(STAGES.map((stage) => stage.uprightFocus).join(), "0.5,0.5,0.5,0.5,0.22", "upright focus");
  equal(STAGES.map((stage) => stage.uprightZoom).join(), "1,1.1,1,1,1", "upright zoom");
});

check("per-step timing", () => {
  const config = perStep(3, 1, 30);
  equal(config.secondsPerStage, 90, "per step");
  equal(config.secondsPerCycle, 450, "per cycle");
  equal(config.plannedSeconds, 1350, "planned");
});

check("total time is shared equally", () => {
  const config = total(3, 10);
  equal(config.secondsPerStage, 40, "per step");
  equal(TimeText.duration(config.secondsPerCycle), "3 min 20 sec", "per cycle");
  const uneven = total(7, 10);
  equal(uneven.plannedSeconds, 600, "planned stays exact");
  equal(TimeText.approximateDuration(uneven.secondsPerStage), "≈ 17 sec", "per step");
  equal(TimeText.approximateDuration(uneven.secondsPerCycle), "≈ 1 min 26 sec", "per cycle");
});

check("validation", () => {
  equal(Config.make(0, PER_STEP, 1), null, "zero cycles");
  equal(Config.make(109, PER_STEP, 1), null, "109 cycles");
  equal(Config.make(1, PER_STEP, 0, 0), null, "zero-length step");
  equal(Config.make(1, PER_STEP, 120, 0)?.enteredSeconds, 7200, "two hours per step");
  equal(Config.make(1, PER_STEP, 120, 1), null, "over two hours per step");
  equal(Config.make(1, PER_STEP, 1, 60), null, "60 seconds");
  equal(Config.make(1, TOTAL, 0, 4), null, "less than a second per step");
  equal(Config.make(1, TOTAL, 600, 0)?.enteredSeconds, 36000, "ten hours");
  equal(Config.make(1, TOTAL, 600, 1), null, "over ten hours");
});

check("minimum total is one second per step", () => {
  equal(Config.make(108, TOTAL, 8, 59), null, "539 s");
  equal(Config.make(108, TOTAL, 9, 0)?.enteredSeconds ?? null, 540, "540 s");
});

check("whole numbers only", () => {
  const range = [0, 120];
  equal(Config.integer("12", range), 12, "12");
  equal(Config.integer("007", range), 7, "007");
  for (const text of ["", " 12", "12 ", "1.5", "-1", "+1", "١٢", "121", "1e2"]) {
    equal(Config.integer(text, range), null, JSON.stringify(text));
  }
});

check("switching how time is entered keeps the practice", () => {
  equal(perStep(3, 1).expressed(TOTAL).enteredSeconds, 900, "per step to total");
  equal(total(7, 10).expressed(PER_STEP).enteredSeconds, 17, "total to per step rounds");
  equal(perStep(108, 120).expressed(TOTAL).enteredSeconds, 36000, "capped at ten hours");
  equal(total(1, 600).expressed(PER_STEP).enteredSeconds, 7200, "ten hours for one cycle");
});

check("time text", () => {
  equal(TimeText.countdown(59.2), "01:00", "countdown rounds up");
  equal(TimeText.countdown(0), "00:00", "zero");
  equal(TimeText.countdown(3600), "1:00:00", "hours");
  equal(TimeText.elapsed(599.9999999), "10:00", "float tolerance");
  equal(TimeText.duration(59), "59 sec", "seconds");
  equal(TimeText.duration(3725), "1 hr 2 min 5 sec", "hours");
  equal(TimeText.duration(7200), "2 hr", "whole hours");
  equal(TimeText.approximateDuration(40), "40 sec", "exact");
});

check("each cycle opens with a three-second card, then step 1's own card, neither practice time", () => {
  const engine = new SessionEngine();
  engine.begin(perStep(2, 0, 10), 100);
  equal(engine.isIntroducingCycle, true, "card at begin");
  equal(engine.isIntroducingStage, false, "the cycle card first");
  equal(engine.tick(102.9), false, "card still showing");
  equal(engine.tick(103), false, "the cycle card gives way");
  equal(engine.isIntroducingCycle, false, "to step 1's card");
  equal(engine.isIntroducingStage, true, "the cycle of ages");
  equal(engine.stageIndex, 0, "before step 1");
  equal(engine.tick(105.9), false, "still showing");
  equal(engine.tick(106), true, "cards end");
  equal(engine.isIntroducing, false, "step begins");
  equal(engine.remainingSeconds, 10, "full first step");
  engine.tick(111);
  near(engine.remainingSeconds, 5, "counting down");
  near(engine.activeSeconds, 5, "cards not counted");
});

check("steps advance one at a time and cycles begin with a card", () => {
  const engine = stageEngine();
  engine.begin(perStep(2, 0, 10), 0);
  engine.tick(0);
  for (let step = 1; step < 5; step += 1) {
    equal(engine.tick(step * 10), true, `step ${step} ends`);
    equal(engine.stageIndex, step, "next step");
  }
  const withCard = new SessionEngine();
  withCard.begin(perStep(2, 0, 10), 0);
  withCard.tick(6);
  let now = 6;
  for (let step = 1; step < 5; step += 1) {
    now += 10;
    equal(withCard.tick(now), true, `step ${step} ends`);
    equal(withCard.isIntroducingStage, true, `the card before step ${step + 1}`);
    equal(withCard.stageIndex, step, "leads to the next step");
    equal(withCard.remainingSeconds, 10, "which waits with its full time");
    now += 3;
    equal(withCard.tick(now), true, "the card ends");
  }
  equal(withCard.tick(now + 10), true, "step 5 ends");
  equal(withCard.completedCycles, 1, "one cycle");
  equal(withCard.stageIndex, 0, "back to the first form");
  equal(withCard.isIntroducingCycle, true, "second cycle card");
  equal(withCard.isIntroducingStage, false, "not a card between steps");
  equal(withCard.currentCycle, 2, "cycle 2");
  near(withCard.activeSeconds, 50, "no card counted");
});

check("each later step opens with a three-second card that is not practice time", () => {
  const engine = new SessionEngine();
  engine.begin(perStep(2, 1), 0);
  equal(engine.tick(6), true, "the cycle's cards end");
  equal(engine.tick(66), true, "step 1 ends");
  equal(engine.isIntroducingStage, true, "card between steps");
  equal(engine.isIntroducing, true, "a card");
  equal(engine.isIntroducingCycle, false, "not a cycle card");
  equal(engine.stageIndex, 1, "leads to step 2");
  equal(engine.remainingSeconds, 60, "step 2 waits with its full time");
  equal(engine.tick(68.9), false, "card still showing");
  near(engine.activeSeconds, 60, "card not counted");
  equal(engine.tick(69), true, "card ends");
  equal(engine.isIntroducing, false, "step 2 begins");
  equal(engine.nextStage(69.05, { eventTime: 69.05 }), false, "a press at the card's end is the same transition");
  equal(engine.nextStage(73), true, "Space ends step 2 early");
  equal(engine.isIntroducingStage, true, "step 3's card");
  equal(engine.nextStage(74), true, "Space on the card begins step 3");
  equal(engine.isIntroducing, false, "card gone");
  equal(engine.remainingSeconds, 60, "full step 3");
  equal(engine.nextStage(74.5, { isRepeat: true }), false, "key repeat");
  equal(engine.nextStage(83), true, "on to step 4's card");
  engine.pause(84);
  equal(engine.phase, "paused", "pausing on the card");
  equal(engine.stageIndex, 3, "begins step 4");
  equal(engine.remainingSeconds, 60, "paused with its full time");
  engine.resume(93);
  engine.tick(103);
  near(engine.remainingSeconds, 50, "counting down");
  near(engine.activeSeconds, 92, "60 + 4 + 9 + 9 paused + 10; no card counted");
  equal(JSON.stringify(engine.stepSeconds), "[[60,4,9,19,0]]", "step by step");
  const direct = stageEngine();
  direct.begin(perStep(1, 1), 0);
  equal(direct.nextStage(5), true, "without cards");
  equal(direct.isIntroducingStage, false, "no card");
  equal(direct.stageIndex, 1, "straight to step 2");
});

check("the time of each step of each cycle is recorded", () => {
  const engine = stageEngine();
  engine.begin(perStep(2, 1), 0);
  equal(JSON.stringify(engine.stepSeconds), "[[0,0,0,0,0]]", "an empty first cycle");
  engine.tick(60);                    // Step 1 runs its full minute.
  engine.nextStage(70);               // Step 2: 10 s, then Space.
  engine.pause(75);                   // Step 3: 5 s, 20 s paused with it, and 5 s more.
  engine.resume(95);
  engine.nextStage(100);
  engine.tick(110);                   // Step 4: 10 s, 100 s away, and 5 s more.
  engine.setPresent(false, 110);
  engine.setPresent(true, 210);
  engine.resume(210);
  engine.nextStage(215);
  engine.nextStage(225);              // Step 5: 10 s, which completes cycle 1.
  equal(JSON.stringify(engine.stepSeconds), "[[60,10,30,15,10],[0,0,0,0,0]]", "cycle 1, and cycle 2 begun");
  for (const time of [226, 227, 228, 229, 230]) engine.nextStage(time);
  equal(engine.phase, "complete", "complete");
  equal(JSON.stringify(engine.stepSeconds), "[[60,10,30,15,10],[1,1,1,1,1]]", "both cycles");
  near(engine.stepSeconds.flat().reduce((sum, seconds) => sum + seconds, 0), engine.activeSeconds, "adds up to the practiced time");
  engine.begin(perStep(1, 1), 300);
  equal(JSON.stringify(engine.stepSeconds), "[[0,0,0,0,0]]", "a new practice starts afresh");
  engine.reset();
  equal(engine.stepSeconds.length, 0, "none after a reset");
});

check("space on the card starts the cycle with a full first step", () => {
  const engine = new SessionEngine();
  engine.begin(perStep(1, 1), 0);
  equal(engine.nextStage(1), true, "skips the card");
  equal(engine.isIntroducingCycle, false, "card gone");
  equal(engine.remainingSeconds, 60, "full step");
  equal(engine.stageIndex, 0, "still the first form");
});

check("pausing on the card begins the cycle, paused with a full step", () => {
  const engine = new SessionEngine();
  engine.begin(perStep(1, 1), 0);
  engine.pause(1);
  equal(engine.phase, "paused", "paused");
  equal(engine.introductionRemaining, 0, "card consumed");
  equal(engine.remainingSeconds, 60, "full step");
});

check("pause keeps the exact remaining time", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  engine.tick(0);
  engine.tick(12.5);
  engine.pause(12.5);
  equal(engine.tick(20), false, "the timer waits");
  engine.resume(50);
  near(engine.remainingSeconds, 47.5, "remaining");
  engine.tick(51);
  near(engine.remainingSeconds, 46.5, "resumes counting");
});

check("progress is the share of the step already practiced", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  near(engine.progress, 0, "start");
  engine.tick(15);
  near(engine.progress, 0.25, "a quarter in");
  engine.pause(30);
  near(engine.progress, 0.5, "paused halfway");
  engine.resume(100);
  engine.nextStage(100);
  near(engine.progress, 0, "the next step starts afresh");
});

check("held Space and stale events never skip", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  engine.tick(0);
  equal(engine.nextStage(5, { isRepeat: true }), false, "key repeat");
  equal(engine.nextStage(5, { eventTime: -1 }), false, "event from before this step");
  equal(engine.nextStage(5), true, "a fresh press");
  equal(engine.stageIndex, 1, "one step");
});

check("a key press at the moment a step ends is coalesced", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 0, 10), 0);
  engine.tick(0);
  equal(engine.tick(10), true, "timer ends step 1");
  equal(engine.nextStage(10.05, { eventTime: 10.05 }), false, "press at the boundary");
  equal(engine.stageIndex, 1, "only one step");
  equal(engine.nextStage(10.4, { eventTime: 10.4 }), true, "a later press");
  equal(engine.stageIndex, 2, "next step");
  const raced = stageEngine();
  raced.begin(perStep(1, 0, 10), 0);
  raced.tick(0);
  equal(raced.nextStage(10.1, { eventTime: 9.95 }), true, "key arrives as the step expires");
  equal(raced.stageIndex, 1, "expiry consumes the press");
});

check("a long unobserved gap pauses at the last sample", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  engine.tick(0);
  engine.tick(10);
  equal(engine.tick(400, 2.5), false, "gap");
  equal(engine.phase, "paused", "paused");
  near(engine.remainingSeconds, 50, "absence not counted");
});

check("the last step of the last cycle completes the practice", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 0, 1), 0);
  engine.tick(0);
  for (let step = 1; step <= 5; step += 1) engine.tick(step);
  equal(engine.phase, "complete", "complete");
  equal(engine.completedCycles, 1, "cycles");
  near(engine.activeSeconds, 5, "practiced");
  equal(TimeText.elapsed(engine.activeSeconds), "00:05", "practiced text");
});

check("a finished practice begins again with its own settings", () => {
  for (const plan of [perStep(3, 0, 45), total(3, 10), Config.freestyle(3), Config.freestyle(null)]) {
    const engine = stageEngine();
    engine.begin(plan, 0);
    // Ended early, after the first of its cycles: again means the whole plan, not what was left of it.
    engine.endAfterCurrentCycle(1);
    for (let now = 1; now <= 5; now += 1) engine.nextStage(now);
    equal(engine.phase, "complete", "complete");
    equal(engine.completedCycles, 1, "one cycle");
    engine.begin(engine.configuration, 60);
    equal(engine.phase, "running", "running again");
    equal(engine.configuration, plan, "the same settings");
    equal(engine.endingAfterCycle, null, "no end asked for");
    equal(engine.stageIndex, 0, "first form");
    equal(engine.currentCycle, 1, "first cycle");
    equal(engine.activeSeconds, 0, "nothing practiced yet");
    equal(engine.stepSeconds.length, 1, "one cycle begun");
    equal(engine.remainingSeconds, plan.secondsPerStage, "a full step");
  }
});

check("restart and end ask first; cancelling restores the previous state", () => {
  const engine = stageEngine();
  engine.begin(perStep(2, 1), 0);
  engine.tick(0);
  engine.tick(10);
  engine.requestConfirmation("restart", 10);
  equal(engine.phase, "confirming", "confirming");
  engine.cancelConfirmation(20);
  equal(engine.phase, "running", "running again");
  near(engine.remainingSeconds, 50, "progress kept");
  engine.pause(20);
  engine.requestConfirmation("end", 21);
  engine.cancelConfirmation(22);
  equal(engine.phase, "paused", "still paused");
  engine.requestConfirmation("restart", 23);
  equal(engine.confirm(23), "restart", "restart confirmed");
  equal(engine.phase, "running", "running from the start");
  equal(engine.stageIndex, 0, "first form");
  engine.requestConfirmation("end", 24);
  equal(engine.confirm(24), "end", "end confirmed");
  equal(engine.phase, "ready", "ready");
});

check("absence during a confirmation stays paused after cancelling", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  engine.tick(0);
  engine.requestConfirmation("end", 5);
  engine.setPresent(false, 7);
  engine.cancelConfirmation(9);
  equal(engine.phase, "paused", "paused");
});

check("a pause counts as practice only while the practitioner is here", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 1), 0);
  engine.pause(10);
  engine.resume(40);
  equal(engine.activeSeconds, 40, "30 s paused with the step");
  equal(engine.remainingSeconds, 50, "the step's own time waited");
  engine.pause(50);
  engine.setPresent(false, 60);
  equal(engine.isPresent, false, "away");
  engine.setPresent(true, 500);
  engine.resume(520);
  equal(engine.activeSeconds, 80, "time away never counts");
  engine.tick(530);
  engine.setPresent(false, 530.1);
  equal(engine.phase, "paused", "leaving pauses a running practice");
  engine.setPresent(true, 900);
  engine.resume(905);
  equal(engine.activeSeconds, 95, "nothing counted until back");
  engine.requestConfirmation("restart", 910);
  engine.cancelConfirmation(950);
  engine.tick(960);
  equal(engine.activeSeconds, 110, "a confirmation is not practice");
  engine.pause(970);
  engine.requestConfirmation("end", 980);
  engine.cancelConfirmation(1000);
  engine.resume(1010);
  equal(engine.activeSeconds, 140, "paused either side of the question");
  engine.setPresent(false, 1020);
  engine.reset();
  engine.begin(perStep(1, 1), 1030);
  equal(engine.isPresent, false, "presence outlasts the practice");
});

check("freestyle has no timer", () => {
  const free = Config.freestyle(3);
  equal(free.timing, FREESTYLE, "timing");
  equal(free.isTimed, false, "untimed");
  equal(perStep(1, 1).isTimed, true, "per step is timed");
  equal(free.stepCount, 15, "steps");
  equal(free.secondsPerStage, 0, "per step");
  equal(free.plannedSeconds, null, "nothing planned");
  equal(Config.minuteRange(FREESTYLE)[1], 0, "no minutes");
  equal(Config.make(0, FREESTYLE, 0), null, "zero cycles");
  equal(Config.make(1, FREESTYLE, 0, 5), null, "no time allowed");
  equal(Config.make(1, "other", 1), null, "unknown timing");
  equal(perStep(3, 1).expressed(FREESTYLE).timing, FREESTYLE, "to freestyle");
  equal(perStep(3, 1).expressed(FREESTYLE).cycles, 3, "keeps cycles");
  equal(free.expressed(PER_STEP), free, "stays freestyle");
});

check("a freestyle step lasts until the practitioner moves on", () => {
  const engine = new SessionEngine();
  engine.begin(Config.freestyle(2), 0);
  equal(engine.tick(2.9), false, "card still showing");
  equal(engine.tick(3), false, "the cycle card gives way to step 1's card");
  equal(engine.tick(6), true, "the cards end after three seconds each");
  equal(engine.tick(4000), false, "a step never ends by itself");
  equal(engine.stageIndex, 0, "still step 1");
  equal(engine.progress, 0, "no progress to show");
  equal(engine.activeSeconds, 3994, "all of it practiced");
  equal(engine.nextStage(4010), true, "Space moves on");
  equal(engine.stageIndex, 1, "step 2");
  equal(engine.isIntroducingStage, true, "its card first");
  equal(engine.tick(4013), true, "the card lasts three seconds");
  for (const time of [4020, 4030, 4040]) {
    engine.nextStage(time);
    equal(engine.tick(time + 3), true, "each card ends by itself");
  }
  engine.nextStage(4050);
  equal(engine.isIntroducingCycle, true, "cycle 2 card");
  engine.tick(4056);
  engine.pause(4060);
  engine.resume(4100);
  for (const time of [4110, 4120, 4130, 4140]) {
    engine.nextStage(time);
    engine.tick(time + 3);
  }
  engine.nextStage(4150);
  equal(engine.phase, "complete", "complete");
  equal(engine.activeSeconds, 4074, "practiced; no pause or card counted");
  equal(JSON.stringify(engine.stepSeconds), "[[4004,7,7,7,7],[14,7,7,7,7]]", "step by step");
});

check("freestyle pauses never count as practice", () => {
  const engine = stageEngine();
  engine.begin(Config.freestyle(1), 0);
  engine.pause(10);
  equal(engine.tick(20), false, "paused timer stays stopped");
  engine.resume(40);
  equal(engine.activeSeconds, 10, "manual pause excluded");
  equal(JSON.stringify(engine.stepSeconds), "[[10,0,0,0,0]]", "step excludes pause too");

  engine.pause(50);
  engine.setPresent(false, 60);
  equal(engine.activeSeconds, 20, "pause before leaving excluded");
  engine.setPresent(true, 500);
  engine.resume(520);
  equal(engine.activeSeconds, 20, "absence and pause after returning excluded");

  engine.tick(530);
  engine.setPresent(false, 530.1);
  engine.setPresent(true, 900);
  engine.resume(905);
  equal(engine.activeSeconds, 30, "automatically paused time excluded");

  engine.requestConfirmation("restart", 910);
  engine.cancelConfirmation(950);
  equal(engine.phase, "running", "running confirmation cancelled");
  engine.tick(960);
  equal(engine.activeSeconds, 45, "confirmation excluded");
  engine.pause(970);
  engine.requestConfirmation("end", 980);
  equal(engine.activeSeconds, 55, "pause before confirmation excluded");
  engine.cancelConfirmation(1000);
  equal(engine.phase, "paused", "paused confirmation cancelled");
  engine.resume(1010);
  equal(engine.activeSeconds, 55, "pause after confirmation excluded");

  engine.tick(1015);
  engine.tick(1100, 2.5);
  equal(engine.phase, "paused", "unobserved gap pauses");
  engine.resume(1200);
  equal(engine.activeSeconds, 60, "gap and following pause excluded");
  for (const time of [1205, 1210, 1215, 1220, 1225]) engine.nextStage(time);
  equal(engine.phase, "complete", "completed after resuming");
  equal(engine.activeSeconds, 85, "only running time practiced");
  equal(JSON.stringify(engine.stepSeconds), "[[65,5,5,5,5]]", "each step excludes pauses");
  equal(engine.stepSeconds.flat().reduce((sum, seconds) => sum + seconds, 0), engine.activeSeconds, "steps add to total");

  const cards = new SessionEngine();
  cards.begin(Config.freestyle(1), 0);
  cards.pause(1.5);
  cards.resume(100);
  cards.tick(105);
  equal(cards.activeSeconds, 5, "pause on opening cards excluded");
  equal(JSON.stringify(cards.stepSeconds), "[[5,0,0,0,0]]", "first step excludes opening pause");
});

const steps = (engine) => JSON.stringify(engine.stepSeconds);

check("Space from a pause resumes and moves on", () => {
  const engine = stageEngine();
  engine.begin(perStep(2, 1), 0);
  engine.tick(20);
  engine.pause(20);
  equal(engine.nextStage(25, { isRepeat: true }), false, "a held key");
  equal(engine.phase, "paused", "still paused");
  equal(engine.nextStage(30), true, "Space from the pause");
  equal(engine.phase, "running", "running again");
  equal(engine.stageIndex, 1, "on to step 2");
  equal(engine.remainingSeconds, 60, "its full time");
  equal(steps(engine), "[[30,0,0,0,0]]", "the pause counts with step 1, as Esc would count it");
  equal(engine.transitionCount, 1, "one transition");
  equal(engine.nextStage(30.5, { isRepeat: true }), false, "held on, it moves no further");
  const cards = new SessionEngine();
  cards.begin(perStep(1, 1), 0);
  cards.pause(1);
  equal(cards.nextStage(5), true, "from a pause begun on the Cycle 1 card");
  equal(cards.isIntroducingStage, true, "to step 2's card");
  equal(steps(cards), "[[4,0,0,0,0]]", "the pause counts with step 1");
  const free = stageEngine();
  free.begin(Config.freestyle(1), 0);
  free.tick(10);
  free.pause(10);
  equal(free.nextStage(50), true, "freestyle");
  equal(steps(free), "[[10,0,0,0,0]]", "a freestyle pause never counts");
  const away = stageEngine();
  away.begin(perStep(1, 1), 0);
  away.tick(10);
  away.setPresent(false, 10.5);
  away.setPresent(true, 100);
  equal(away.nextStage(105), true, "after time away");
  equal(steps(away), "[[15,0,0,0,0]]", "time away never counts; the pause since coming back does");
  const last = stageEngine();
  last.begin(perStep(1, 1), 0);
  for (let time = 1; time <= 4; time += 1) last.nextStage(time);
  last.pause(5);
  equal(last.nextStage(6), true, "from a pause on the last step");
  equal([last.phase, last.completedCycles].join(), "complete,1", "it finishes the practice");
  const asking = stageEngine();
  asking.begin(perStep(1, 1), 0);
  asking.requestConfirmation("restart", 5);
  equal(asking.nextStage(6), false, "while a question is asked");
  equal(asking.phase, "confirming", "still asking");
});

check("going back gives a step a fresh sitting", () => {
  // 10 s on step 1, Space by mistake, ⌘Z on the next step's card, then a whole minute: the minute is kept.
  const engine = new SessionEngine();
  engine.begin(perStep(1, 1), 0);
  equal(engine.hasPreviousStage, false, "nothing before the first step");
  equal(engine.tick(6), true, "the cards end");
  engine.tick(16);
  equal(engine.nextStage(16), true, "Space by mistake");
  equal(engine.isIntroducingStage, true, "on step 2's card");
  equal(engine.hasPreviousStage, true, "step 1 is before it");
  equal(engine.previousStage(17), true, "⌘Z");
  equal(engine.isIntroducing, false, "straight back to the step, without a card");
  equal(engine.stageIndex, 0, "step 1");
  equal(engine.remainingSeconds, 60, "its full time");
  equal(engine.progress, 0, "from the start");
  equal(engine.activeSeconds, 0, "the 10 s are let go");
  equal(steps(engine), "[[0,0,0,0,0]]", "step by step");
  equal(engine.transitionCount, 2, "a transition of its own");
  equal(engine.tick(77), true, "a whole minute");
  equal(steps(engine), "[[60,0,0,0,0]]", "the minute is kept");
  equal(engine.activeSeconds, 60, "in all");
  equal(engine.isIntroducingStage, true, "then step 2's card");
  // From within step 2, with a 10 s pause: both steps' time goes, and step 1 begins again.
  equal(engine.tick(80), true, "step 2 begins");
  engine.tick(90);
  engine.pause(90);
  engine.resume(100);
  engine.tick(110);
  equal(steps(engine), "[[60,30,0,0,0]]", "before going back");
  equal(engine.previousStage(110), true, "back from within step 2");
  equal(engine.stageIndex, 0, "step 1 again");
  equal(steps(engine), "[[0,0,0,0,0]]", "both let go");
  equal(engine.activeSeconds, 0, "in all");
  equal(engine.remainingSeconds, 60, "full time again");
  equal(engine.transitionCount, 4, "transitions");
  engine.tick(125);
  equal(engine.nextStage(125), true, "on to step 2's card");
  equal(engine.nextStage(126), true, "step 2 begins at once");
  engine.tick(131);
  equal(steps(engine), "[[15,5,0,0,0]]", "each step counts only its last sitting");
  equal(engine.activeSeconds, 20, "in all");
  const free = stageEngine();
  free.begin(Config.freestyle(1), 0);
  free.nextStage(30);
  free.tick(45);
  equal(free.previousStage(45), true, "freestyle goes back too");
  equal(free.activeSeconds, 0, "freestyle lets go");
  free.tick(100);
  equal(steps(free), "[[55,0,0,0,0]]", "freestyle step 1 afresh");
});

check("going back across a cycle undoes its completion", () => {
  const engine = stageEngine();
  engine.begin(perStep(2, 1), 0);
  for (let time = 1; time <= 5; time += 1) engine.nextStage(time);
  equal(engine.completedCycles, 1, "cycle 1 complete");
  equal(steps(engine), "[[1,1,1,1,1],[0,0,0,0,0]]", "before going back");
  engine.tick(8);
  equal(engine.previousStage(8), true, "back from cycle 2's first step");
  equal(engine.completedCycles, 0, "cycle 1 no longer complete");
  equal(engine.currentCycle, 1, "in cycle 1");
  equal(engine.stageIndex, 4, "on its last step");
  equal(steps(engine), "[[1,1,1,1,0]]", "cycle 2's row goes, with step 5's time");
  equal(engine.activeSeconds, 4, "in all");
  equal(engine.remainingSeconds, 60, "full time");
  engine.tick(20);
  equal(engine.nextStage(20), true, "on again");
  equal(engine.completedCycles, 1, "cycle 1 complete anew");
  equal(steps(engine), "[[1,1,1,1,12],[0,0,0,0,0]]", "with step 5's new time");
  equal(engine.activeSeconds, 16, "in all");
  const cards = new SessionEngine();
  cards.begin(perStep(2, 1), 0);
  for (let time = 1; time <= 10; time += 1) cards.nextStage(time);
  equal(cards.isIntroducingCycle, true, "the Cycle 2 card");
  equal(cards.previousStage(10.5), true, "back from the Cycle 2 card");
  equal(cards.isIntroducing, false, "without a card");
  equal(cards.currentCycle, 1, "cycle 1");
  equal(cards.stageIndex, 4, "its last step");
  equal(steps(cards), "[[1,1,1,1,0]]", "step by step");
  equal(cards.stepSeconds.flat().reduce((sum, seconds) => sum + seconds, 0), cards.activeSeconds, "steps add to total");
});

check("going back only where there is a step before", () => {
  const engine = new SessionEngine();
  equal(engine.previousStage(0), false, "on setup");
  engine.begin(perStep(1, 1), 0);
  equal(engine.previousStage(1), false, "on the Cycle 1 card");
  engine.tick(3);
  equal(engine.previousStage(4), false, "on step 1's card");
  equal(engine.isIntroducingStage, true, "still on it");
  engine.tick(6);
  engine.tick(10);
  equal(engine.previousStage(10), false, "during step 1");
  equal(steps(engine), "[[4,0,0,0,0]]", "nothing let go");
  equal(engine.transitionCount, 0, "no transition");
  engine.nextStage(11);
  equal(engine.previousStage(11.5, { isRepeat: true }), false, "held ⌘Z");
  equal(engine.previousStage(12, { eventTime: 10.9 }), false, "pressed before this card");
  engine.pause(12);
  equal(engine.previousStage(13), false, "while paused");
  equal(engine.stageIndex, 1, "still step 2");
  engine.resume(20);
  equal(engine.previousStage(21), true, "after resuming");
  equal(engine.stageIndex, 0, "step 1");
  for (let time = 22; time <= 30; time += 1) engine.nextStage(time);
  equal(engine.phase, "complete", "finished");
  equal(engine.previousStage(31), false, "a finished practice stays finished");
  equal(engine.completedCycles, 1, "its cycle kept");
  const asking = stageEngine();
  asking.begin(perStep(1, 1), 0);
  asking.nextStage(5);
  asking.requestConfirmation("end", 6);
  equal(asking.previousStage(7), false, "while a question is asked");
  equal(asking.stageIndex, 1, "still step 2");
});

check("going back as a step ends, and after a gap", () => {
  const engine = stageEngine();
  engine.begin(perStep(1, 0, 10), 0);
  engine.nextStage(5);
  equal(engine.previousStage(15.5), true, "step 2's time ran out unseen");
  equal(engine.stageIndex, 0, "back to step 1");
  equal(engine.remainingSeconds, 10, "full time");
  equal(engine.activeSeconds, 0, "let go");
  equal(engine.transitionCount, 2, "transitions");
  engine.tick(25.5);
  equal(engine.stageIndex, 1, "step 1 ended by itself");
  equal(engine.previousStage(25.625, { eventTime: 25.625 }), true, "not swallowed at the boundary");
  equal(engine.stageIndex, 0, "the step that ended comes back");
  equal(engine.remainingSeconds, 10, "with its full time");
  engine.tick(26.5);
  engine.nextStage(27);
  equal(engine.previousStage(200, { maximumGap: 2.5 }), false, "a long gap");
  equal(engine.phase, "paused", "pauses instead");
  equal(engine.stageIndex, 1, "where it was");
  equal(steps(engine), "[[1.375,0,0,0,0]]", "nothing let go");
});

check("freestyle keeps the time last entered", () => {
  const stored = new Map();
  const write = (key, value) => stored.set(key, value);
  const read = (key) => stored.get(key) ?? null;
  savePreferences(perStep(3, 1, 30), write);
  savePreferences(Config.freestyle(2), write);
  const loaded = loadPreferences(read);
  equal(loaded.timing, FREESTYLE, "freestyle");
  equal(loaded.cycles, 2, "cycles");
  const timed = loadTimedPreferences(read);
  equal(timed.timing, PER_STEP, "time kept");
  equal(timed.enteredSeconds, 90, "1:30 per step");
  savePreferences(total(4, 20), write);
  equal(loadPreferences(read).timing, TOTAL, "a timer again");
});

check("freestyle cycles have no number to plan", () => {
  const timed = new Config(null, PER_STEP, 1, 30);
  const free = Config.freestyle(null);
  for (const open of [timed, free]) {
    equal(open.isOpenEnded, true, "open-ended");
    equal(open.stepCount, null, "no number of steps");
    equal(open.plannedSeconds, null, "no planned time");
  }
  equal(perStep(3, 1).isOpenEnded, false, "a set number");
  // A step's time, and so a cycle's, is known all the same.
  equal(timed.secondsPerStage, 90, "per step");
  equal(timed.secondsPerCycle, 450, "per cycle");
  equal(Config.make(null, PER_STEP, 121), null, "too long a step");
  equal(Config.make(undefined, PER_STEP, 1), null, "undefined is no choice of cycles");
  // A total has nothing to be shared among: it is the same pace, given to each step.
  equal(Config.make(null, TOTAL, 10), null, "no total");
  equal(timed.expressed(TOTAL), timed, "stays per step");
  same(timed.expressed(FREESTYLE), free, "without the timer");
  equal(free.expressed(PER_STEP), free, "no time to carry over");
  same(total(3, 10).openEnded, new Config(null, PER_STEP, 0, 40), "a total's pace");
  same(perStep(3, 1, 30).openEnded, timed, "the same time per step");
  same(perStep(3, 1).expressed(FREESTYLE).openEnded, free, "freestyle both ways");
  same(timed.openEnded, timed, "already open-ended");
});

check("freestyle cycles go on until they are ended", () => {
  for (const config of [new Config(null, PER_STEP, 0, 10), Config.freestyle(null)]) {
    const engine = stageEngine();
    engine.begin(config, 0);
    equal(engine.currentCycle, 1, "the first cycle");
    for (let step = 1; step <= 35; step++) {
      engine.nextStage(step * 5);
      equal(engine.phase, "running", `after step ${step}`);
      equal(engine.completedCycles, Math.floor(step / 5), "completed");
      equal(engine.currentCycle, Math.floor(step / 5) + 1, "current");
    }
    equal(engine.endingAfterCycle, null, "no end in sight");
    // End after this cycle, taken back once, then kept through a step gone back to.
    engine.nextStage(180);
    engine.endAfterCurrentCycle(181);
    equal(engine.endingAfterCycle, 8, "after this cycle");
    equal(engine.canCancelCycleEnd, true, "can be taken back");
    engine.cancelCycleEnd();
    equal(engine.endingAfterCycle, null, "taken back");
    engine.pause(182);
    engine.endAfterCurrentCycle(182);
    equal(engine.phase, "running", "resumed");
    engine.previousStage(183);
    for (let step = 1; step <= 4; step++) {
      engine.nextStage(183 + step);
      equal(engine.phase, "running", "the rest of the cycle");
    }
    engine.nextStage(190);
    equal(engine.phase, "complete", "ended");
    equal(engine.completedCycles, 8, "eight cycles");
    equal(engine.currentCycle, 8, "the last");
    equal(engine.stepSeconds.length, 8, "a row each");
    equal(engine.configuration, config, "as chosen");
    // Restarting begins the same freestyle cycles again, with no end asked for.
    engine.begin(config, 200);
    engine.endAfterCurrentCycle(201);
    engine.requestConfirmation("restart", 202);
    engine.confirm(203);
    equal(engine.configuration.isOpenEnded, true, "still freestyle");
    equal(engine.endingAfterCycle, null, "no end asked for");
  }
});

check("freestyle cycles end between cycles, losing nothing", () => {
  const config = new Config(null, PER_STEP, 1);
  /// Space through whole cycles: each step begun from its card, then moved on from ten seconds later.
  const spun = (cycles, chosen) => {
    const engine = new SessionEngine();
    engine.begin(chosen, 0);
    let now = 0;
    for (let step = 0; step < cycles * STAGES.length; step++) {
      engine.nextStage(now + 1);
      engine.nextStage(now + 11);
      now += 11;
    }
    return { engine, now };
  };
  // On the first cycle's cards nothing has been completed, and a set number of cycles has its own end.
  equal(spun(0, config).engine.isBetweenFreestyleCycles, false, "first cycle");
  equal(spun(2, perStep(3, 1)).engine.isIntroducingCycle, true, "third card");
  equal(spun(2, perStep(3, 1)).engine.isBetweenFreestyleCycles, false, "a set number");

  const { engine: ended, now } = spun(2, config);
  equal(ended.isIntroducingCycle && ended.isBetweenFreestyleCycles, true, "on the cycle's card");
  ended.endBetweenCycles();
  equal(ended.phase, "complete", "ended");
  equal(ended.completedCycles, 2, "two cycles");
  equal(ended.currentCycle, 2, "the last");
  equal(ended.stageIndex, 4, "the last step");
  equal(JSON.stringify(ended.stepSeconds), "[[10,10,10,10,10],[10,10,10,10,10]]", "no row for the third");
  equal(ended.activeSeconds, 100, "all of it kept");
  equal(ended.tick(now + 60), false, "stays finished");
  equal(ended.nextStage(now + 60), false, "stays finished");
  equal(ended.previousStage(now + 60), false, "stays finished");
  // The first step's own card is still between the cycles; the step isn't, nor a pause, nor a later card.
  const { engine } = spun(2, config);
  engine.tick(now + 3.5);
  equal(engine.isIntroducingStage && engine.isBetweenFreestyleCycles, true, "on step 1's card");
  engine.nextStage(now + 4);
  equal(engine.isBetweenFreestyleCycles, false, "on step 1");
  const practicing = JSON.stringify(engine.stepSeconds);
  engine.endBetweenCycles();
  equal(engine.phase, "running", "goes on");
  equal(JSON.stringify(engine.stepSeconds), practicing, "untouched");
  engine.pause(now + 5);
  equal(engine.isBetweenFreestyleCycles, false, "paused");
  engine.nextStage(now + 6);
  equal(engine.isIntroducingStage, true, "step 2's card");
  equal(engine.isBetweenFreestyleCycles, false, "in the cycle");
});

check("freestyle cycles stop at the most a practice holds", () => {
  const most = Config.cycleRange[1];
  const engine = stageEngine();
  engine.begin(Config.freestyle(null), 0);
  for (let step = 1; step <= (most - 1) * STAGES.length; step++) engine.nextStage(step);
  // Its last cycle says so from the start, and that can't be taken back.
  equal(engine.phase, "running", "the last cycle");
  equal(engine.currentCycle, most, "current");
  equal(engine.endingAfterCycle, most, "says it ends");
  equal(engine.canCancelCycleEnd, false, "for good");
  engine.cancelCycleEnd();
  equal(engine.endingAfterCycle, most, "still ends");
  for (let step = 1; step <= 5; step++) engine.nextStage(1000 + step);
  equal(engine.phase, "complete", "ended");
  equal(engine.completedCycles, most, "all kept");
});

check("freestyle cycles keep the number last entered", () => {
  const stored = new Map();
  const write = (key, value) => stored.set(key, value);
  const read = (key) => stored.get(key) ?? null;
  // A number of cycles, one, until a practice begins with freestyle cycles.
  equal(loadPreferences(read).cycles, 1, "a number at first");
  savePreferences(perStep(7, 1, 30), write);
  const open = new Config(null, PER_STEP, 2);
  savePreferences(open, write);
  same(loadPreferences(read), open, "freestyle cycles again");
  same(loadTimedPreferences(read), perStep(7, 2), "the number waits");
  const free = Config.freestyle(null);
  savePreferences(free, write);
  same(loadPreferences(read), free, "freestyle both ways");
  same(loadTimedPreferences(read), perStep(7, 2), "number and time wait");
  // A total last entered waits for a number; beside freestyle cycles it is the same pace, step by step.
  savePreferences(total(3, 10), write);
  same(loadPreferences(read), total(3, 10), "a number again");
  savePreferences(free, write);
  same(loadTimedPreferences(read), total(3, 10), "the total waits");
  write("freestyle", "false");
  same(loadPreferences(read), new Config(null, PER_STEP, 0, 40), "the same pace");
  savePreferences(perStep(4, 2), write);
  same(loadPreferences(read), perStep(4, 2), "a number, as before");
});

check("saved settings", () => {
  const stored = new Map();
  savePreferences(total(3, 10), (key, value) => stored.set(key, value));
  const loaded = loadPreferences((key) => stored.get(key) ?? null);
  equal(loaded.timing, TOTAL, "timing");
  equal(loaded.enteredSeconds, 600, "total");
  equal(loaded.cycles, 3, "cycles");
  const tooShort = new Map([["cycles", "108"], ["timingMode", TOTAL], ["totalDurationSeconds", "300"], ["stepDurationSeconds", "84"]]);
  const fallback = loadTimedPreferences((key) => tooShort.get(key) ?? null);
  equal(fallback.timing, PER_STEP, "invalid total falls back");
  equal(fallback.enteredSeconds, 84, "per-step value kept");
  const empty = loadPreferences(() => null);
  equal(empty.timing, FREESTYLE, "freestyle by default");
  equal(empty.cycles, 1, "default cycles");
  equal(loadTimedPreferences(() => null).enteredSeconds, 60, "default minute");
  const bad = loadTimedPreferences((key) => ({ cycles: "500", stepDurationSeconds: "abc" })[key] ?? null);
  equal(bad.cycles, 1, "out-of-range cycles");
  equal(bad.enteredSeconds, 60, "unreadable duration");
});

check("freestyle is the default, once", () => {
  const stored = new Map();
  const write = (key, value) => stored.set(key, value);
  const read = (key) => stored.get(key) ?? null;
  // Settings saved before 1.8.4: a timed practice was last begun.
  savePreferences(perStep(3, 1, 30), write);
  equal(loadPreferences(read).timing, PER_STEP, "timed before");
  adoptFreestyleDefault(read, write);
  const loaded = loadPreferences(read);
  equal(loaded.timing, FREESTYLE, "freestyle after the update");
  equal(loaded.cycles, 3, "same cycles");
  equal(loadTimedPreferences(read).enteredSeconds, 90, "time kept");
  // Only once: a timer begun afterwards is remembered.
  savePreferences(total(4, 20), write);
  adoptFreestyleDefault(read, write);
  equal(loadPreferences(read).timing, TOTAL, "a timer chosen later stays");
  const fresh = new Map();
  adoptFreestyleDefault((key) => fresh.get(key) ?? null, (key, value) => fresh.set(key, value));
  equal(loadPreferences((key) => fresh.get(key) ?? null).timing, FREESTYLE, "a new browser opens in freestyle");
});

console.log(`${checks - failures}/${checks} web engine checks passed`);
if (failures) process.exit(1);
