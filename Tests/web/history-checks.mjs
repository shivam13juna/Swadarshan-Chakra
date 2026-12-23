// Checks that web/history.js reads, writes, and sums the history exactly as MeditationCore does: the
// Swift checks (PracticeHistoryTests.swift) assert the same numbers and words on the same fixture.
// Run: node Tests/web/history-checks.mjs
import { readFileSync } from "node:fs";
import { SessionConfiguration, SessionEngine, PER_STEP, TOTAL } from "../../web/engine.js";
import {
  CivilDate, parsePracticeTime, practiceTimeAt, practiceTimeText, makeRecord, recordFromEngine, isWorthKeeping,
  PracticeHistory, HistoryReadError, PracticeInsights, HistoryText, importSummary, readErrorMessage,
  manuallyAddedRecord, averageSecondsPerStep, recordJSON, overlap, recordFromJSON, cycleRows,
} from "../../web/history.js";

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
  const [a, e] = [JSON.stringify(actual), JSON.stringify(expected)];
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
}
function throwsKind(body, kind, version = null, what = "error") {
  try {
    body();
  } catch (error) {
    if (!(error instanceof HistoryReadError)) throw error;
    equal(error.kind, kind, what);
    equal(error.version, version, `${what} version`);
    return;
  }
  throw new Error(`${what}: expected ${kind}, nothing was thrown`);
}

const fixture = readFileSync(new URL("../fixtures/history-v1.json", import.meta.url), "utf8");
const TODAY = 20775; // Wednesday, 18 November 2026
const MONDAY = 1;
const record = (id, start, seconds, cycles = 1, planned = cycles) =>
  makeRecord({ id, start, seconds, cycles, planned, timing: PER_STEP });

check("calendar days", () => {
  equal(CivilDate.dayNumber(1970, 1, 1), 0, "1 January 1970");
  equal(CivilDate.dayNumber(2026, 11, 18), TODAY, "18 November 2026");
  equal(CivilDate.weekday(0), 4, "a Thursday");
  equal(CivilDate.weekday(TODAY), 3, "a Wednesday");
  equal(CivilDate.daysInMonth(2, 2024), 29, "2024 is a leap year");
  equal(CivilDate.daysInMonth(2, 2100), 28, "2100 is not");
  equal(CivilDate.daysInMonth(2, 2000), 29, "2000 is");
  for (let day = 0; day < 40000; day += 37) {
    const { year, month, day: date } = CivilDate.fromDayNumber(day);
    equal(CivilDate.dayNumber(year, month, date), day, `day ${day} round trip`);
  }
  equal(CivilDate.fromDayNumber(20513), { year: 2026, month: 3, day: 1 }, "after February");
});

check("practice times", () => {
  const india = parsePracticeTime("2026-11-18T06:42:10+05:30");
  equal([india.dayNumber, india.hour, india.minute, india.second, india.offset], [TODAY, 6, 42, 10, 330], "parts");
  equal(india.instant, TODAY * 86400 + 6 * 3600 + 42 * 60 + 10 - 330 * 60, "instant");
  equal(parsePracticeTime("2026-11-18T01:12:10Z").instant, india.instant, "the same moment in UTC");
  equal(parsePracticeTime("2026-10-25T06:30:00-07:00").offset, -420, "behind UTC");
  for (const bad of ["2026-11-18T06:42:10", "2026-11-18 06:42:10Z", "2026-13-01T00:00:00Z", "2026-11-18T24:00:00Z",
    "2026-11-18T06:42:10+15:00", "2026-02-29T00:00:00Z", "1969-12-31T23:59:59Z", "2026-11-18T06:42:10.5Z",
    "2026-11-18T06:42:10+0530", "", null]) {
    equal(parsePracticeTime(bad), null, `rejects ${bad}`);
  }
  for (const text of ["2026-11-18T06:42:10+05:30", "2026-11-18T01:12:10Z", "2026-10-25T06:30:00-07:00",
    "2024-02-29T23:59:59+14:00"]) {
    equal(practiceTimeText(parsePracticeTime(text)), text, `${text} round trip`);
  }
  const moment = new Date(Date.UTC(2026, 10, 18, 1, 12, 10));
  const local = practiceTimeAt(moment);
  equal(local.instant, moment.getTime() / 1000, "this device's clock");
  equal(parsePracticeTime(practiceTimeText(local)).instant, local.instant, "written and read back");
});

check("reading the shared backup", () => {
  const { history, skipped } = PracticeHistory.read(fixture);
  equal(skipped, 12, "unreadable practices left out");
  equal(history.records.map((kept) => kept.id).join(" "),
    "a20 a19 a18 b05 b06 b07 b08 b09 b10 a17 a09 a08 a07 a06 a05 a04 a03 a01 a02", "each once, oldest first");
  const byId = (id) => history.records.find((kept) => kept.id === id);
  equal([byId("a06").seconds, byId("a06").cycles], [900, 2], "a longer copy replaces the shorter");
  equal(byId("a03").seconds, 1500, "a shorter copy is ignored");
  equal([byId("a08").steps, byId("a08").device], [null, null], "steps and device are optional");
  equal(byId("a09").time.dayNumber, CivilDate.dayNumber(2026, 10, 25), "counted on its own local day");
  equal(history.recordsOn(TODAY).map((kept) => kept.id), ["a01", "a02"], "today's practices");
});

check("insights from the shared backup", () => {
  const insights = new PracticeInsights(PracticeHistory.read(fixture).history, TODAY, MONDAY);
  equal(insights.all, { seconds: 18150, practices: 19, cycles: 59 }, "in all");
  equal([insights.firstDay, insights.activeDays], [20393, 18], "first day and days practiced");
  equal(insights.todayTotals, { seconds: 1230, practices: 2, cycles: 4 }, "today");
  equal([insights.last7, insights.previous7, insights.last30, insights.previous30], [5430, 3600, 10950, 5400], "spans");
  equal([insights.currentStreak, insights.bestStreak], [4, 6], "streaks");
  equal([insights.recent28, insights.previous28, insights.trend], [10650, 5700, "rising"], "trend");
  equal(insights.weekStarts, [20696, 20703, 20710, 20717, 20724, 20731, 20738, 20745, 20752, 20759, 20766, 20773], "weeks");
  equal(insights.weekTotals, [0, 0, 1200, 0, 1800, 3600, 0, 1200, 720, 0, 5700, 3330], "week totals");
  equal([insights.rhythmPractices, insights.peak, insights.quiet, insights.busiestWeekday], [18, "earlyMorning", "afternoon", 1], "rhythm");
  equal([insights.amritVelaMornings, insights.fullDay], [2, 1800], "amrit vela and a full day");
  equal([insights.heat[1][6], insights.heat[0][1], insights.heat[2][21]], [2400, 720, 3600], "hours of the week");
  equal([insights.heatLevel(1, 6), insights.heatLevel(0, 1), insights.heatLevel(2, 21), insights.heatLevel(2, 2)], [3, 1, 4, 0], "heat levels");
  equal([TODAY, TODAY - 2, TODAY - 8, TODAY - 4].map((day) => insights.level(day)), [3, 2, 4, 0], "calendar levels");
  equal(insights.weekdayOrder, [1, 2, 3, 4, 5, 6, 0], "Monday first");
  equal(insights.todayDetail, "2 practices · 4 cycles", "today's words");
  equal(insights.weekComparison, { direction: "up", text: "Up 51% on the 7 days before" }, "the week");
  equal(insights.monthComparison, { direction: "up", text: "Up 103% on the 30 days before" }, "the month");
  equal([insights.streakValue, insights.streakDetail], ["4 days", "Best: 6 days"], "streak words");
  equal([insights.last7Cycles, insights.averageCycleSeconds], [17, 319], "weekly cycle average");
  equal([insights.trendTitle("time"), insights.trendDetail("time")],
    ["Rising", "2 hr 58 min practiced in the last 4 weeks, up 87% from 1 hr 35 min in the 4 weeks before."], "trend words");
  equal([insights.recentCycles28, insights.previousCycles28, insights.cycleTrend], [34, 19, "rising"], "cycle trend");
  equal([insights.trendTitle("cycles"), insights.trendDetail("cycles")],
    ["Rising", "34 cycles completed in the last 4 weeks, up 79% from 19 in the 4 weeks before."], "cycle trend words");
  equal([PracticeInsights.trendEyebrow("time"), PracticeInsights.trendEyebrow("cycles")],
    ["Trend · time practiced", "Trend · cycles completed"], "what the trend counts");
  equal(insights.rhythmNotes, [
    "You practice most in the early morning, especially on Mondays.",
    "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day.",
    "Amrit vela, 3 to 5 am: 2 of the last 30 mornings.",
  ], "rhythm words");
  equal(new PracticeInsights(new PracticeHistory(), TODAY, 0).weekStart(TODAY), 20772, "Sunday first");
});

check("an empty history", () => {
  const insights = new PracticeInsights(new PracticeHistory(), TODAY, MONDAY);
  equal([insights.all.seconds, insights.currentStreak, insights.bestStreak, insights.firstDay], [0, 0, 0, null], "nothing yet");
  equal([insights.trend, insights.trendTitle("time")], ["resting", "Resting"], "trend");
  equal(insights.trendDetail("cycles"), "No cycles completed in the last 8 weeks. A single cycle begins again.", "no cycles");
  equal(insights.weekTotals, Array(12).fill(0), "weeks");
  equal(insights.series.map((series) => series.counted), [0, 0, 0], "nothing counted");
  equal(insights.seriesFor("weeks").summary("time").map((stat) => stat.value), ["0 min", "—", "—", "—"], "empty summary");
  equal([insights.todayDetail, insights.streakDetail], ["Not yet today", "Practice on days in a row"], "words");
  equal([insights.last7Cycles, insights.averageCycleSeconds], [0, null], "no average without sessions");
  equal(insights.weekComparison, { direction: "none", text: "None in the 7 days before either" }, "the week");
  equal(insights.rhythmNotes, ["Practice a few more times, and the hours you favor will show here."], "rhythm");
  equal([insights.level(TODAY), insights.heatLevel(3, 6)], [0, 0], "levels");
});

check("trends and streaks", () => {
  const day = (offset, seconds, id = `d${offset}`) => {
    const { year, month, day: date } = CivilDate.fromDayNumber(TODAY - offset);
    return record(id, `${year}-${String(month).padStart(2, "0")}-${String(date).padStart(2, "0")}T07:00:00+05:30`, seconds);
  };
  const steady = new PracticeInsights(new PracticeHistory([day(3, 1000), day(40, 1050)]), TODAY, MONDAY);
  equal([steady.trend, steady.trendDetail("time")],
    ["steady", "17 min practiced in the last 4 weeks, about the same as the 18 min in the 4 weeks before."], "steady");
  equal([steady.cycleTrend, steady.trendDetail("cycles")],
    ["steady", "1 cycle completed in the last 4 weeks, about the same as the 1 in the 4 weeks before."], "steady cycles");
  const easing = new PracticeInsights(new PracticeHistory([day(3, 800), day(40, 1000)]), TODAY, MONDAY);
  equal([easing.trend, easing.trendTitle("time"), easing.trendDetail("time")],
    ["easing", "Easing off", "13 min practiced in the last 4 weeks, down 20% from 17 min in the 4 weeks before."], "easing");
  const beginning = new PracticeInsights(new PracticeHistory([day(1, 600), day(2, 600)]), TODAY, MONDAY);
  equal([beginning.trend, beginning.currentStreak, beginning.streakDetail], ["beginning", 2, "Practice today to keep it"], "from yesterday");
  equal(beginning.trendDetail("time"), "20 min practiced in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here.", "beginning");
  equal(beginning.trendDetail("cycles"), "2 cycles completed in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here.", "beginning cycles");
  const resting = new PracticeInsights(new PracticeHistory([day(80, 600)]), TODAY, MONDAY);
  equal([resting.trend, resting.currentStreak, resting.streakDetail], ["resting", 0, "Best: 1 day"], "resting");
  equal(resting.trendDetail("time"), "No practice in the last 8 weeks. A single cycle begins again.", "resting words");
  const lapsed = new PracticeInsights(new PracticeHistory([day(2, 600), day(3, 600)]), TODAY, MONDAY);
  equal(lapsed.currentStreak, 0, "a missed day ends the streak");
});

check("trend charts by day, week and month", () => {
  const insights = new PracticeInsights(PracticeHistory.read(fixture).history, TODAY, MONDAY);
  equal(insights.series.map((series) => series.scale), ["days", "weeks", "months"], "scales");
  const [days, weeks, months] = ["days", "weeks", "months"].map((scale) => insights.seriesFor(scale));
  equal(days.starts, Array.from({ length: 30 }, (_, index) => 20746 + index), "days");
  equal(days.seconds, [300, 0, 0, 0, 0, 900, 0, 0, 0, 0, 0, 0, 720, 0, 0, 0, 0, 0, 0, 0, 0, 3600, 0, 900, 0, 0, 1200, 600, 1500, 1230], "daily time");
  equal(days.cycles, [1, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 12, 0, 2, 0, 0, 4, 2, 5, 4], "daily cycles");
  equal([days.total("time"), days.practiced, days.counted], [insights.last30, 9, 30], "daily totals");
  equal([weeks.starts, weeks.seconds], [insights.weekStarts, insights.weekTotals], "weeks");
  equal(weeks.cycles, [0, 0, 4, 0, 6, 12, 0, 4, 2, 0, 18, 11], "weekly cycles");
  equal(weeks.practices, [0, 0, 1, 0, 1, 6, 0, 2, 1, 0, 3, 4], "weekly practices");
  equal(months.starts, [20423, 20454, 20485, 20513, 20544, 20574, 20605, 20635, 20666, 20697, 20727, 20758], "months");
  equal(months.seconds, [0, 0, 0, 0, 0, 0, 0, 0, 0, 3000, 4800, 9750], "monthly time");
  equal(months.cycles, [0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 16, 31], "monthly cycles");
  equal(months.practices, [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 8, 8], "monthly practices");
  equal([days.title, weeks.title, months.title],
    ["Each day · last 30 days", "Each week · last 12 weeks", "Each month · last 12 months"], "titles");
  equal(days.labels, ["20 Oct", "4 Nov", "Today"], "daily labels");
  equal(weeks.labels, ["31 Aug", "12 Oct", "This week"], "weekly labels");
  equal(months.labels, ["Dec 2025", "Jun 2026", "This month"], "monthly labels");
  equal([days.bar(0, "time"), weeks.bar(11, "cycles"), months.bar(11, "cycles")],
    ["Tuesday, 20 October: 5 min", "Week of 16 Nov: 11 cycles", "November 2026: 31 cycles"], "bars");
  const values = (series, measure) => series.summary(measure).map((stat) => stat.value);
  equal(days.summary("time").map((stat) => stat.title), ["Total", "Average a day", "Best day", "Days practiced"], "daily titles");
  equal(values(days, "time"), ["3 hr 3 min", "6 min", "1 hr", "9 of 30"], "daily summary");
  equal(values(days, "cycles"), ["35 cycles", "1.2 cycles", "12 cycles", "9 of 30"], "daily cycles summary");
  equal(weeks.summary("time").map((stat) => stat.title), ["Total", "Average a week", "Best week", "Weeks practiced"], "weekly titles");
  equal(values(weeks, "time"), ["4 hr 53 min", "24 min", "1 hr 35 min", "7 of 12"], "weekly summary");
  equal(values(weeks, "cycles"), ["57 cycles", "4.8 cycles", "18 cycles", "7 of 12"], "weekly cycles summary");
  equal(months.summary("time").map((stat) => stat.title), ["Total", "Average a month", "Best month", "Months practiced"], "monthly titles");
  equal(values(months, "time"), ["4 hr 53 min", "24 min", "2 hr 43 min", "3 of 12"], "monthly summary");
  equal(values(months, "cycles"), ["57 cycles", "4.8 cycles", "31 cycles", "3 of 12"], "monthly cycles summary");
  equal(weeks.countedNote, "the 12 weeks shown", "counted");
  equal(weeks.summary("cycles").map((stat) => stat.help), ["Cycles completed in the last 12 weeks", "The total divided by the 12 weeks shown",
    "The most in one week of the last 12 weeks", "Weeks with a practice, of the 12 weeks shown"], "what each number means");
  equal(weeks.spoken("time").startsWith("Time practiced each week · last 12 weeks, oldest first: Week of 31 Aug: 0 min; Week of 7 Sep: 0 min; Week of 14 Sep: 20 min;"), true, "spoken");
  // A newer practitioner's averages and counts run from their first practice, not from before it.
  const day = (offset, seconds) => {
    const { year, month, day: date } = CivilDate.fromDayNumber(TODAY - offset);
    return record(`d${offset}`, `${year}-${String(month).padStart(2, "0")}-${String(date).padStart(2, "0")}T07:00:00+05:30`, seconds);
  };
  const newer = new PracticeInsights(new PracticeHistory([day(9, 600), day(2, 1500), day(0, 300)]), TODAY, MONDAY);
  equal(newer.series.map((series) => series.counted), [10, 2, 1], "counted from the first practice");
  equal(values(newer.seriesFor("days"), "time"), ["40 min", "4 min", "25 min", "3 of 10"], "newer daily");
  equal(newer.seriesFor("days").countedNote, "the 10 days since your first practice", "newer counted");
  equal(newer.seriesFor("days").summary("time")[0].help, "Time practiced in the last 30 days", "newer total");
  equal(values(newer.seriesFor("weeks"), "cycles"), ["3 cycles", "1.5 cycles", "2 cycles", "2 of 2"], "newer weekly");
  equal(values(newer.seriesFor("months"), "cycles"), ["3 cycles", "3 cycles", "3 cycles", "1 of 1"], "newer monthly");
  equal(new PracticeInsights(new PracticeHistory([day(0, 300)]), TODAY, MONDAY).seriesFor("days").average("cycles"), "1 cycle", "one cycle");
  equal([HistoryText.shortMonth(TODAY), HistoryText.monthTitle(TODAY)], ["Nov 2026", "November 2026"], "months' words");
  const december = new PracticeInsights(new PracticeHistory(), CivilDate.dayNumber(2026, 12, 31), 0);
  equal(december.seriesFor("months").labels, ["Jan 2026", "Jul 2026", "This month"], "December");
  equal(december.seriesFor("weeks").starts.at(-1), CivilDate.dayNumber(2026, 12, 27), "Sunday first");
});

check("each cycle's step times", () => {
  const start = "2026-11-18T06:00:00+05:30";
  const rows = [[61, 52, 48, 57, 30], [58, 50, 49, 55, 31]];
  const detailed = makeRecord({ id: "detailed", start, seconds: 491, cycles: 2, planned: 3, timing: "freestyle",
    steps: [119, 102, 97, 112, 61], cycleSteps: rows, device: "mac" });
  equal(cycleRows(detailed), rows, "rows");
  equal(recordJSON(detailed), '{"id":"detailed","start":"2026-11-18T06:00:00+05:30","seconds":491,"cycles":2,"planned":3,"timing":"freestyle","steps":[119,102,97,112,61],"cycleSteps":[61,52,48,57,30,58,50,49,55,31],"device":"mac"}', "flat in files");
  equal(PracticeHistory.read(new PracticeHistory([detailed]).document()).history.records.map(recordJSON), [recordJSON(detailed)], "round trip");
  const single = makeRecord({ id: "single", start, seconds: 300, cycles: 1, planned: 1, timing: PER_STEP, steps: [60, 60, 60, 60, 60], device: "web" });
  equal(cycleRows(single), [[60, 60, 60, 60, 60]], "a single cycle");
  equal(cycleRows(record("older", start, 600, 2)), null, "kept before");
  equal(cycleRows(manuallyAddedRecord("manual", start, 600, 2)), null, "manual");
  for (const bad of [[[61, 52, 48, 57, 30]], [[61, 52, 48, 57], [58, 50, 49, 55]], [[61, 52, 48, 57, 30], [58, 50, 49, 55, -1]]]) {
    equal(makeRecord({ id: "bad", start, seconds: 491, cycles: 2, planned: 3, timing: "freestyle", cycleSteps: bad }), null, `bad ${JSON.stringify(bad)}`);
  }
  equal(makeRecord({ id: "none", start, seconds: 0, cycles: 0, planned: 1, timing: "freestyle", cycleSteps: [] }), null, "no cycles");
  equal(makeRecord({ id: "manual", start, seconds: 600, cycles: 2, planned: 2, timing: "freestyle",
    cycleSteps: [[60, 60, 60, 60, 60], [60, 60, 60, 60, 60]], manual: true }), null, "manual with rows");
  const read = (cycleSteps) => recordFromJSON({ id: "x", start, seconds: 491, cycles: 2, planned: 3, timing: "freestyle", cycleSteps });
  equal(cycleRows(read([61, 52, 48, 57, 30, 58, 50, 49, 55, 31])), rows, "read flat");
  equal(read(null)?.cycleSteps, null, "null");
  for (const bad of [[61, 52, 48, 57, 30], [[61, 52, 48, 57, 30], [58, 50, 49, 55, 31]], [61, 52, 48, 57, 30, 58, 50, 49, 55, 31.5],
    [61, 52, 48, 57, 30, 58, 50, 49, 55, true], [], "61"]) {
    equal(read(bad), null, `reads ${JSON.stringify(bad)}`);
  }
});

check("weekly cycle average", () => {
  const today = record("today", "2026-11-18T07:00:00+05:30", 600, 3);
  const freestyle = makeRecord({ id: "freestyle", start: "2026-11-18T20:00:00+05:30", seconds: 1800,
    cycles: 6, planned: 6, timing: "freestyle", device: "web" });
  const history = new PracticeHistory([today, freestyle,
    record("six", "2026-11-12T07:00:00+05:30", 3000),
    record("seven", "2026-11-11T07:00:00+05:30", 9000),
    record("future", "2026-11-19T07:00:00+05:30", 9000)]);
  const insights = new PracticeInsights(history, TODAY, MONDAY);
  equal([insights.last7Cycles, insights.last7, insights.averageCycleSeconds], [10, 5400, 540], "all cycles across sessions");
  equal(new PracticeInsights(new PracticeHistory([today, freestyle]), TODAY, MONDAY).averageCycleSeconds, 267, "six cycles and three cycles contribute nine, not two equally weighted sessions");
  const partial = record("partial", "2026-11-17T06:00:00+05:30", 600, 0, 3);
  const withPartial = new PracticeInsights(new PracticeHistory([...history.records, partial]), TODAY, 0);
  equal([withPartial.last7Cycles, withPartial.averageCycleSeconds], [10, 600], "includes all practice time but only completed cycles");
  equal(new PracticeInsights(new PracticeHistory([partial]), TODAY, MONDAY).averageCycleSeconds, null, "no completed cycles means no average");
  equal(new PracticeInsights(new PracticeHistory([record("old", "2026-11-11T06:00:00+05:30", 600)]), TODAY, MONDAY)
    .averageCycleSeconds, null, "no recent sessions");
  equal(new PracticeInsights(new PracticeHistory([record("zero", "2026-11-18T06:00:00+05:30", 0)]), TODAY, MONDAY)
    .averageCycleSeconds, 0, "a saved zero-length cycle is distinct from no sessions");
  equal(new PracticeInsights(new PracticeHistory([record("a", "2026-11-18T06:00:00+05:30", 60),
    record("b", "2026-11-17T06:00:00+05:30", 61)]), TODAY, MONDAY).averageCycleSeconds, 61, "rounds once to seconds");
});

check("manually added practices", () => {
  const fixture = readFileSync(new URL("../fixtures/history-manual-v1.json", import.meta.url), "utf8");
  const { history, skipped } = PracticeHistory.read(fixture);
  equal(skipped, 3, "rejects invalid metadata, incomplete cycles and fabricated form times");
  equal(history.records.map(record => record.id), ["manual-old", "manual-new"], "valid manual records");
  const start = "2026-11-18T06:00:00+05:30";
  const manual = manuallyAddedRecord("manual-new", start, 600, 3);
  equal(history.records.at(-1), manual, "entry matches shared backup");
  equal([manual.manual, manual.planned, manual.steps, manual.device], [true, 3, null, null], "complete cycles with unknown form times");
  equal(averageSecondsPerStep(manual), 40, "three cycles have fifteen steps");
  equal(recordJSON(manual), '{"id":"manual-new","start":"2026-11-18T06:00:00+05:30","seconds":600,"cycles":3,"planned":3,"timing":"freestyle","manual":true}', "same encoding as Swift");
  const regular = record("regular", start, 1200);
  equal(averageSecondsPerStep(regular), null, "only manual entries use the aggregate calculation");
  equal(recordJSON(regular).includes("manual"), false, "legacy encoding unchanged");
  const insights = new PracticeInsights(new PracticeHistory([...history.records, regular]), TODAY, MONDAY);
  equal([insights.last7Cycles, insights.averageCycleSeconds, insights.todayTotals.cycles], [4, 450, 4], "manual cycles contribute within their own dates");
  equal(PracticeHistory.read(history.document()).history.records, history.records, "backup round trip");
  equal(history.merge(history.records), { added: 0, updated: 0, unchanged: 2, overlapping: 0 }, "reimport does not duplicate");
  for (const [seconds, cycles] of [[0,3], [-1,3], [86401,3], [600,0], [600,109], [2.5,3], [600,1.5]]) {
    equal(manuallyAddedRecord("bad", start, seconds, cycles), null, `invalid ${seconds} seconds, ${cycles} cycles`);
  }
  equal(averageSecondsPerStep(manuallyAddedRecord("tiny", start, 1, 1)), 0.2, "fractional average stays exact");
  equal(manuallyAddedRecord("maximum", start, 86400, 108).seconds, 86400, "maximum manual duration");
});

check("merging another device's practices", () => {
  const incoming = PracticeHistory.read(fixture).history.records;
  const local = new PracticeHistory([record("a01", "2026-11-18T04:12:00+05:30", 600, 2, 3),
    record("local-1", "2026-11-14T06:00:00Z", 1200, 4)]);
  equal(local.merge(incoming), { added: 18, updated: 1, unchanged: 0, overlapping: 0 }, "first import");
  equal(local.records.length, 20, "all kept");
  equal(local.records.find((kept) => kept.id === "a01").seconds, 900, "the longer copy");
  equal(local.merge(incoming), { added: 0, updated: 0, unchanged: 19, overlapping: 0 }, "importing again changes nothing");
  local.upsert(record("a01", "2026-11-18T04:12:00+05:30", 300));
  equal([local.records.length, local.records.find((kept) => kept.id === "a01").seconds], [20, 300], "saving replaces");
  const india = record("i", "2026-11-18T06:00:00+05:30", 600);
  const utc = record("u", "2026-11-18T01:00:00Z", 600);
  equal(new PracticeHistory([utc, india]).records.map((kept) => kept.id), ["i", "u"], "ordered by the moment, across zones");
  equal(importSummary({ added: 18, updated: 1, unchanged: 0 }, "b.json", 12),
    "Added 18 practices from “b.json”. Brought 1 practice up to date. 12 couldn't be read and were left out.", "summary");
  equal(importSummary({ added: 0, updated: 0, unchanged: 19 }, "b.json", 0), "Everything in “b.json” was already here.", "nothing new");
  equal(importSummary({ added: 0, updated: 1, unchanged: 1 }, "b.json", 1),
    "Brought 1 practice up to date from “b.json”. 1 was already here. 1 couldn't be read and was left out.", "updates only");
  equal(PracticeHistory.backupName(TODAY), "Swadarshan Chakra backup 2026-11-18.json", "file name");
});

check("an import leaves out the same sitting kept twice", () => {
  // On this device: a sitting added by hand, 7:00 for 21 minutes, and a timed practice at 9:00.
  const byHand = manuallyAddedRecord("by-hand", "2026-11-18T07:00:00+05:30", 1260, 3);
  const mac = record("mac", "2026-11-18T09:00:00+05:30", 900);
  // From the other device: that sitting, timed there (7:04:13 in India, kept in UTC), and practices around it.
  const sameSitting = record("ipad-same", "2026-11-18T01:34:13Z", 1200, 3);
  const backup = [sameSitting,
    record("ipad-next", "2026-11-18T07:20:00+05:30", 600), // shares just a minute with by-hand
    record("ipad-restart", "2026-11-18T07:29:59+05:30", 300), // begun as ipad-next ended
    record("ipad-twice", "2026-11-18T07:33:00+05:30", 420), // shares 119 seconds with ipad-restart
    mac,
    record("ipad-after", "2026-11-18T09:13:59+05:30", 600)]; // shares 61 seconds with mac
  equal([overlap(byHand, sameSitting), overlap(sameSitting, byHand)], [1007, 1007], "shared seconds, across zones");
  equal(overlap(mac, record("touching", "2026-11-18T09:15:00+05:30", 60)), 0, "one beginning as the other ends");
  equal(overlap(mac, record("later", "2026-11-18T10:00:00+05:30", 60)), 0, "apart");

  const history = new PracticeHistory([byHand, mac]);
  equal(history.mergeBackup(backup), { added: 2, updated: 0, unchanged: 1, overlapping: 3 }, "first import");
  equal(history.records.map((kept) => kept.id), ["by-hand", "ipad-next", "ipad-restart", "mac"], "what's kept");
  equal(history.mergeBackup(backup), { added: 0, updated: 0, unchanged: 3, overlapping: 3 }, "importing again");
  equal(history.records.length, 4, "still four");
  equal(history.mergeBackup([record("ipad-next", "2026-11-18T07:20:00+05:30", 660)]),
    { added: 0, updated: 1, unchanged: 0, overlapping: 0 }, "a longer copy is that practice, not an overlap");

  equal(new PracticeHistory([byHand, sameSitting]).records.length, 2, "a history as kept keeps them all");
  const kept = new PracticeHistory([byHand]);
  equal(kept.merge([sameSitting]), { added: 1, updated: 0, unchanged: 0, overlapping: 0 }, "merging keeps them all");
  equal(PracticeHistory.read(new PracticeHistory([byHand, sameSitting]).document()).history.records.length, 2, "reading keeps them all");

  equal(importSummary({ added: 2, updated: 0, unchanged: 1, overlapping: 3 }, "b.json", 0),
    "Added 2 practices from “b.json”. 1 was already here. 3 overlap practices already here and were left out.", "summary");
  equal(importSummary({ added: 0, updated: 0, unchanged: 3, overlapping: 3 }, "b.json", 0),
    "Nothing was added from “b.json”. 3 were already here. 3 overlap practices already here and were left out.", "nothing added");
  equal(importSummary({ added: 0, updated: 0, unchanged: 0, overlapping: 1 }, "b.json", 1),
    "Nothing was added from “b.json”. 1 overlaps a practice already here and was left out. 1 couldn't be read and was left out.", "one");
});

check("writing and reading a backup", () => {
  const { history } = PracticeHistory.read(fixture);
  const text = history.document(parsePracticeTime("2026-11-18T20:05:00+05:30"));
  equal(text.split("\n").slice(0, 6), ["{", '  "format": "swadarshan-chakra-history",', '  "version": 1,',
    '  "app": "Swadarshan Chakra",', '  "exported": "2026-11-18T20:05:00+05:30",', '  "practices": ['], "header");
  equal(text.split("\n")[6],
    '    {"id":"a20","start":"2025-11-01T06:00:00+05:30","seconds":600,"cycles":2,"planned":2,"timing":"perStep","steps":[120,120,120,120,120],"device":"mac"},',
    "one practice per line");
  const back = PracticeHistory.read(text);
  equal(back.skipped, 0, "nothing skipped");
  equal(back.history.records.map((kept) => [kept.id, kept.start, kept.seconds, kept.cycles, kept.planned, kept.timing, kept.steps, kept.device]),
    history.records.map((kept) => [kept.id, kept.start, kept.seconds, kept.cycles, kept.planned, kept.timing, kept.steps, kept.device]), "round trip");
  equal(new PracticeHistory().document(), '{\n  "format": "swadarshan-chakra-history",\n  "version": 1,\n  "app": "Swadarshan Chakra",\n  "practices": []\n}\n', "empty");
});

check("files that aren't backups", () => {
  throwsKind(() => PracticeHistory.read("not json"), "unreadable");
  throwsKind(() => PracticeHistory.read("[]"), "unreadable");
  throwsKind(() => PracticeHistory.read('{"format": "something-else", "version": 1, "practices": []}'), "notABackup");
  throwsKind(() => PracticeHistory.read('{"format": "swadarshan-chakra-history", "version": 1}'), "notABackup");
  throwsKind(() => PracticeHistory.read('{"format": "swadarshan-chakra-history", "version": "1", "practices": []}'), "notABackup");
  throwsKind(() => PracticeHistory.read('{"format": "swadarshan-chakra-history", "version": 2, "practices": []}'), "newerVersion", 2);
  equal(PracticeHistory.read('{"format": "swadarshan-chakra-history", "version": 1, "practices": []}').history.records.length, 0, "empty");
  equal(readErrorMessage(new HistoryReadError("unreadable"), "b.json"),
    "“b.json” couldn't be read. Choose a backup saved by Swadarshan Chakra.", "unreadable message");
  equal(readErrorMessage(new HistoryReadError("notABackup"), "b.json"), "“b.json” isn't a Swadarshan Chakra backup.", "not a backup");
  equal(readErrorMessage(new HistoryReadError("newerVersion", 2), "b.json"),
    "“b.json” comes from a newer version of Swadarshan Chakra. Update this one to import it.", "newer version");
});

check("practices from the engine", () => {
  const engine = new SessionEngine(0);
  engine.begin(new SessionConfiguration(2, PER_STEP, 0, 30), 0);
  for (let now = 30; now <= 300; now += 30) engine.tick(now);
  equal(engine.phase, "complete", "finished");
  const start = parsePracticeTime("2026-11-18T06:00:00+05:30");
  const finished = recordFromEngine("x", start, engine, "web");
  equal([finished.seconds, finished.cycles, finished.planned, finished.timing, finished.steps, finished.device, finished.start],
    [300, 2, 2, PER_STEP, [60, 60, 60, 60, 60], "web", "2026-11-18T06:00:00+05:30"], "the record");
  equal(finished.cycleSteps, [[30, 30, 30, 30, 30], [30, 30, 30, 30, 30]], "each cycle's steps");
  const short = new SessionEngine(0);
  short.begin(new SessionConfiguration(3, PER_STEP, 1, 0), 0);
  short.tick(20);
  equal(isWorthKeeping(short), false, "twenty seconds aren't kept");
  short.tick(40);
  short.tick(60);
  equal([isWorthKeeping(short), recordFromEngine("y", start, short, "web")], [false, null], "even a minute needs a completed cycle");
  const quick = new SessionEngine(0);
  quick.begin(new SessionConfiguration(1, PER_STEP, 0, 2), 0);
  for (let now = 2; now <= 10; now += 2) quick.tick(now);
  equal([quick.phase, isWorthKeeping(quick)], ["complete", true], "so is a whole cycle");
  // Going back into a completed cycle removes it until its fifth step completes again.
  const undone = new SessionEngine(0);
  undone.begin(new SessionConfiguration(2, PER_STEP, 1, 0), 0);
  for (let now = 60; now <= 300; now += 60) undone.tick(now);
  equal(isWorthKeeping(undone), true, "a complete cycle");
  const kept = new PracticeHistory([finished]);
  kept.upsert(recordFromEngine("z", start, undone, "web"));
  undone.previousStage(301);
  equal(isWorthKeeping(undone), false, "let go by going back");
  kept.remove("z");
  kept.remove("not-here");
  equal(kept.records.map((record) => record.id), ["x"], "it leaves the history");
  undone.tick(361);
  kept.upsert(recordFromEngine("z", start, undone, "web"));
  equal([kept.records.map((record) => record.id), kept.records.at(-1).seconds], [["x", "z"], 300], "and returns once the cycle completes");
});

check("unfinished cycles never enter history or averages", () => {
  const start = parsePracticeTime("2026-11-18T06:00:00+05:30");
  for (const config of [new SessionConfiguration(3, PER_STEP, 1), new SessionConfiguration(3, TOTAL, 15), SessionConfiguration.freestyle(3)]) {
    const engine = new SessionEngine(0);
    engine.begin(config, 0);
    for (let step = 1; step <= 5; step++) engine.nextStage(step * 30);
    const completed = recordFromEngine("kept", start, engine, "web");
    equal([completed.seconds, completed.steps], [150, [30, 30, 30, 30, 30]], "first cycle");
    engine.nextStage(180);
    engine.pause(200);
    engine.resume(400);
    engine.nextStage(410);
    engine.requestConfirmation("end", 420);
    const ended = recordFromEngine("kept", start, engine, "web");
    equal(ended, completed, "all incomplete-cycle time discarded");
    equal([ended.planned, ended.cycles], [3, 1], "original plan retained");
    const insights = new PracticeInsights(new PracticeHistory([ended]), start.dayNumber, 0);
    equal([insights.last7, insights.averageCycleSeconds], [150, 150], "no incomplete time in statistics");
    engine.cancelConfirmation(500);
    engine.endAfterCurrentCycle(501);
    for (let step = 1; step <= 3; step++) engine.nextStage(501 + step);
    equal(engine.phase, "complete", "finishes second cycle");
    const finished = recordFromEngine("kept", start, engine, "web");
    equal([finished.cycles, finished.seconds], [2, Math.round(engine.activeSeconds)], "kept once completed");
    engine.begin(config, 1000);
    engine.pause(1040);
    engine.resume(1640);
    engine.requestConfirmation("end", 1650);
    equal(recordFromEngine("discarded", start, engine, "web"), null, "no completed cycles, no record");
    equal(isWorthKeeping(engine), false);
  }
});

check("words and numbers", () => {
  equal([0, 29, 30, 89, 90, 3600, 3630, 7800].map(HistoryText.minutes),
    ["0 min", "< 1 min", "1 min", "1 min", "2 min", "1 hr", "1 hr 1 min", "2 hr 10 min"], "minutes");
  equal([0, 20, 2700, 7800, 7200, 7500].map(HistoryText.compact), ["", "<1m", "45m", "2h10", "2h", "2h05"], "compact");
  equal([HistoryText.time(0, 5), HistoryText.time(12, 0), HistoryText.time(19, 40)], ["12:05 am", "12:00 pm", "7:40 pm"], "times");
  equal([0, 3, 12, 15].map(HistoryText.hourMark), ["12a", "3a", "12p", "3p"], "hour marks");
  equal([HistoryText.date(TODAY), HistoryText.dayTitle(TODAY), HistoryText.shortDate(20696)],
    ["18 November 2026", "Wednesday, 18 November", "31 Aug"], "dates");
  equal([HistoryText.count(1, "day"), HistoryText.count(2, "day")], ["1 day", "2 days"], "counts");
});

console.log(`${checks - failures}/${checks} web history checks passed`);
if (failures) process.exit(1);
