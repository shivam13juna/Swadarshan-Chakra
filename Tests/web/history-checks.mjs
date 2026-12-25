// Checks that web/history.js reads, writes, and sums the history exactly as MeditationCore does: the
// Swift checks (PracticeHistoryTests.swift) assert the same numbers and words on the same fixture.
// Run: node Tests/web/history-checks.mjs
import { readFileSync } from "node:fs";
import { SessionConfiguration, SessionEngine, PER_STEP, TOTAL } from "../../web/engine.js";
import {
  CivilDate, parsePracticeTime, practiceTimeAt, practiceTimeText, makeRecord, recordFromEngine, isWorthKeeping,
  PracticeHistory, HistoryReadError, PracticeInsights, HistoryText, importSummary, readErrorMessage,
  manuallyAddedRecord, averageSecondsPerStep, recordJSON, overlap, recordFromJSON, cycleRows, isCompleted, MEASURES, SPANS,
  CHARTS, DAY_PARTS, Timeline,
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
const record = (id, start, seconds, cycles = 1, planned = cycles) =>
  makeRecord({ id, start, seconds, cycles, planned, timing: PER_STEP });
/// A practice at 7 am, so many days back from today.
const dayRecord = (offset, seconds, cycles = 1) => {
  const { year, month, day } = CivilDate.fromDayNumber(TODAY - offset);
  return record(`d${offset}`, `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}T07:00:00+05:30`, seconds, cycles);
};
const insightsOf = (records, today = TODAY) => new PracticeInsights(new PracticeHistory(records), today);
const shared = () => new PracticeInsights(PracticeHistory.read(fixture).history, TODAY);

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
  const insights = new PracticeInsights(PracticeHistory.read(fixture).history, TODAY);
  equal(insights.all, { seconds: 18150, practices: 19, cycles: 59 }, "in all");
  equal([insights.firstDay, insights.activeDays], [20393, 18], "first day and days practiced");
  equal(insights.todayTotals, { seconds: 1230, practices: 2, cycles: 4 }, "today");
  equal([insights.last7, insights.previous7, insights.last30, insights.previous30], [5430, 3600, 10950, 5400], "spans");
  equal([insights.currentStreak, insights.bestStreak], [4, 6], "streaks");
  equal([insights.rhythmPractices, insights.peak, insights.quiet, insights.busiestWeekday], [18, "earlyMorning", "afternoon", 1], "rhythm");
  equal([insights.amritVelaMornings, insights.fullDay], [2, 1800], "amrit vela and a full day");
  equal([insights.heat[1][6], insights.heat[0][1], insights.heat[2][21]], [2400, 720, 3600], "hours of the week");
  equal([insights.heatLevel(1, 6), insights.heatLevel(0, 1), insights.heatLevel(2, 21), insights.heatLevel(2, 2)], [3, 1, 4, 0], "heat levels");
  const days = [TODAY, TODAY - 2, TODAY - 8, TODAY - 4];
  equal(days.map((day) => insights.level(day)), [3, 2, 4, 0], "calendar levels");
  equal([insights.fullCycles, days.map((day) => insights.level(day, "cycles"))], [6, [3, 2, 4, 0]], "calendar levels in cycles");
  // Weeks run from Monday to Sunday, whatever the browser's region says.
  equal(PracticeInsights.weekdayOrder, [1, 2, 3, 4, 5, 6, 0], "Monday first");
  equal([TODAY, 20773, 20772, 20766].map((day) => PracticeInsights.weekStart(day)), [20773, 20773, 20766, 20766], "Sunday last");
  equal(insights.todayDetail, "2 practices · 4 cycles", "today's words");
  equal(insights.weekComparison, { direction: "up", text: "Up 51% on the 7 days before" }, "the week");
  equal(insights.monthComparison, { direction: "up", text: "Up 103% on the 30 days before" }, "the month");
  equal([insights.streakValue, insights.streakDetail], ["4 days", "Best: 6 days"], "streak words");
  equal([insights.last7Cycles, insights.averageCycleSeconds], [17, 319], "weekly cycle average");
  equal(insights.rhythmNotes, [
    "You practice most in the early morning, especially on Mondays.",
    "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day.",
    "Amrit vela, 3 to 5 am: 2 of the last 30 mornings.",
  ], "rhythm words");
});

check("an empty history", () => {
  const insights = new PracticeInsights(new PracticeHistory(), TODAY);
  equal([insights.all.seconds, insights.currentStreak, insights.bestStreak, insights.firstDay], [0, 0, 0, null], "nothing yet");
  for (const { id, count } of SPANS) {
    const series = insights.seriesFor(id);
    equal([series.trend("time"), series.trend("pace")], ["resting", "resting"], `${id} trend`);
    equal(series.levels, Array(count).fill(null), `${id} line`);
    equal([series.counted, series.starts.length], [0, count], `${id} periods`);
  }
  equal(insights.seriesFor("7-days").trendTitle("time"), "Resting", "title");
  equal(insights.seriesFor("7-days").trendDetail("time"), "No practice in the last 7 days. A single cycle begins again.", "no practice");
  equal(insights.seriesFor("12-weeks").trendDetail("cycles"), "No cycles completed in the last 12 weeks. A single cycle begins again.", "no cycles");
  equal(insights.seriesFor("7-weeks").summary("time").map((stat) => stat.value), ["0 min", "—", "—", "—"], "empty summary");
  equal(insights.seriesFor("7-weeks").summary("pace").map((stat) => stat.value), ["—", "—", "—", "—"], "empty pace");
  equal(insights.seriesFor("7-weeks").summary("pace")[2].help, "No cycles in the last 7 weeks", "empty pace, in words");
  equal([insights.todayDetail, insights.streakDetail], ["Not yet today", "Practice on days in a row"], "words");
  equal([insights.last7Cycles, insights.averageCycleSeconds], [0, null], "no average without sessions");
  equal(insights.weekComparison, { direction: "none", text: "None in the 7 days before either" }, "the week");
  equal(insights.rhythmNotes, ["Practice a few more times, and the hours you favor will show here."], "rhythm");
  equal([insights.level(TODAY), insights.heatLevel(3, 6)], [0, 0], "levels");
});

check("streaks", () => {
  const two = insightsOf([dayRecord(1, 600), dayRecord(2, 600)]);
  equal([two.currentStreak, two.bestStreak, two.streakDetail], [2, 2, "Practice today to keep it"], "from yesterday");
  const resting = insightsOf([dayRecord(80, 600)]);
  equal([resting.currentStreak, resting.streakDetail], [0, "Best: 1 day"], "resting");
  equal(insightsOf([dayRecord(2, 600), dayRecord(3, 600)]).currentStreak, 0, "a missed day ends the streak");
});

const ticks = (series) => series.starts.map((_, index) => {
  const { main, sub } = series.tick(index);
  return sub ? `${main} ${sub}` : main;
}).join("|");
const figures = (series, measure) => series.starts.map((_, index) => series.figure(index, measure)).join("|");
/// A practice on each of these days back from today.
const daily = (from, to, seconds, cycles = 1) =>
  Array.from({ length: to - from + 1 }, (_, index) => dayRecord(from + index, seconds(from + index), cycles));
const values = (series, measure) => series.summary(measure).map((stat) => stat.value);
const titles = (series, measure) => series.summary(measure).map((stat) => stat.title);

check("charts by day, week and month", () => {
  const insights = shared();
  equal(SPANS.map((span) => span.title),
    ["Last 7 days", "Last 30 days", "Last 7 weeks", "Last 12 weeks", "Last 7 months", "Last 12 months"], "spans");
  equal(insights.series.map((series) => series.span.id), SPANS.map((span) => span.id), "a chart for each");
  equal(Object.values(MEASURES).map((measure) => measure.title), ["Time", "Cycles", "Time per cycle"], "measures");
  equal(Object.values(MEASURES).map((measure) => measure.eyebrow),
    ["Trend · time practiced", "Trend · cycles completed", "Trend · time per cycle"], "what the trend shows");
  const [week, days, sevenWeeks, weeks, sevenMonths, months] = SPANS.map((span) => insights.seriesFor(span.id));
  equal(week.starts, Array.from({ length: 7 }, (_, index) => 20769 + index), "seven days");
  equal(week.seconds, [900, 0, 0, 1200, 600, 1500, 1230], "their time");
  equal(days.starts, Array.from({ length: 30 }, (_, index) => 20746 + index), "days");
  equal(days.seconds, [300, 0, 0, 0, 0, 900, 0, 0, 0, 0, 0, 0, 720, 0, 0, 0, 0, 0, 0, 0, 0, 3600, 0, 900, 0, 0, 1200, 600, 1500, 1230], "daily time");
  equal(days.cycles, [1, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 12, 0, 2, 0, 0, 4, 2, 5, 4], "daily cycles");
  equal([days.total("time"), days.practiced, days.counted], [insights.last30, 9, 30], "daily totals");
  equal(weeks.starts, [20696, 20703, 20710, 20717, 20724, 20731, 20738, 20745, 20752, 20759, 20766, 20773], "weeks");
  equal(weeks.seconds, [0, 0, 1200, 0, 1800, 3600, 0, 1200, 720, 0, 5700, 3330], "weekly time");
  equal(weeks.cycles, [0, 0, 4, 0, 6, 12, 0, 4, 2, 0, 18, 11], "weekly cycles");
  equal(weeks.practices, [0, 0, 1, 0, 1, 6, 0, 2, 1, 0, 3, 4], "weekly practices");
  equal([sevenWeeks.starts, sevenWeeks.seconds], [weeks.starts.slice(-7), weeks.seconds.slice(-7)], "seven weeks");
  equal(months.starts, [20423, 20454, 20485, 20513, 20544, 20574, 20605, 20635, 20666, 20697, 20727, 20758], "months");
  equal(months.seconds, [0, 0, 0, 0, 0, 0, 0, 0, 0, 3000, 4800, 9750], "monthly time");
  equal(months.cycles, [0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 16, 31], "monthly cycles");
  equal(months.practices, [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 8, 8], "monthly practices");
  equal([sevenMonths.starts, sevenMonths.cycles], [months.starts.slice(-7), months.cycles.slice(-7)], "seven months");
  // Every bar has its date under it, and, but for thirty days, what it comes to.
  equal(ticks(week), "Thu 12 Nov|Fri 13 Nov|Sat 14 Nov|Sun 15 Nov|Mon 16 Nov|Tue 17 Nov|Today 18 Nov", "a week's ticks");
  equal(ticks(days), "20 Oct|21|22|23|24|25|26|27|28|29|30|31|1 Nov|2|3|4|5|6|7|8|9|10|11|12|13|14|15|16|17|18", "daily ticks");
  equal(ticks(weeks), "31 Aug|7 Sep|14 Sep|21 Sep|28 Sep|5 Oct|12 Oct|19 Oct|26 Oct|2 Nov|9 Nov|16 Nov", "weekly ticks");
  equal(ticks(sevenMonths), "May 2026|Jun|Jul|Aug|Sep|Oct|Nov", "seven months' ticks");
  equal(ticks(months), "Dec 2025|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov", "monthly ticks");
  equal(figures(week, "time"), "15m|||20m|10m|25m|21m", "a week's figures");
  equal(figures(days, "time"), "|".repeat(29), "no daily figures");
  equal(figures(weeks, "time"), "||20m||30m|1h||20m|12m||1h35|56m", "weekly figures");
  equal(figures(weeks, "cycles"), "||4||6|12||4|2||18|11", "weekly figures in cycles");
  equal([days.bar(0, "time"), weeks.bar(11, "cycles"), months.bar(11, "cycles")],
    ["Tuesday, 20 October: 5 min", "Week of 16 Nov: 11 cycles", "November 2026: 31 cycles"], "bars");
  equal(titles(week, "time"), ["Total", "Average a day", "Best day", "Days practiced"], "daily titles");
  equal(values(week, "time"), ["1 hr 31 min", "13 min", "25 min", "5 of 7"], "a week's summary");
  equal(values(days, "time"), ["3 hr 3 min", "6 min", "1 hr", "9 of 30"], "daily summary");
  equal(values(days, "cycles"), ["35 cycles", "1.2 cycles", "12 cycles", "9 of 30"], "daily cycles summary");
  equal(titles(weeks, "time"), ["Total", "Average a week", "Best week", "Weeks practiced"], "weekly titles");
  equal(values(weeks, "time"), ["4 hr 53 min", "24 min", "1 hr 35 min", "7 of 12"], "weekly summary");
  equal(values(weeks, "cycles"), ["57 cycles", "4.8 cycles", "18 cycles", "7 of 12"], "weekly cycles summary");
  equal(titles(months, "time"), ["Total", "Average a month", "Best month", "Months practiced"], "monthly titles");
  equal(values(months, "time"), ["4 hr 53 min", "24 min", "2 hr 43 min", "3 of 12"], "monthly summary");
  equal(values(sevenMonths, "cycles"), ["57 cycles", "8.1 cycles", "31 cycles", "3 of 7"], "seven months' cycles");
  equal(weeks.countedNote, "the 12 weeks shown", "counted");
  equal(weeks.summary("cycles").map((stat) => stat.help), ["Cycles completed in the last 12 weeks", "The total divided by the 12 weeks shown",
    "The most in one week of the last 12 weeks", "Weeks with a practice, of the 12 weeks shown"], "what each number means");
  equal(weeks.spoken("time").startsWith("Time practiced each week, the last 12 weeks, oldest first: Week of 31 Aug: 0 min; Week of 7 Sep: 0 min; Week of 14 Sep: 20 min;"), true, "spoken");
  // A newer practitioner's averages and counts run from their first practice, not from before it.
  const newer = insightsOf([dayRecord(9, 600), dayRecord(2, 1500), dayRecord(0, 300)]);
  equal(newer.series.map((series) => series.counted), [7, 10, 2, 2, 1, 1], "counted from the first practice");
  equal(values(newer.seriesFor("30-days"), "time"), ["40 min", "4 min", "25 min", "3 of 10"], "newer daily");
  equal(newer.seriesFor("30-days").countedNote, "the 10 days since your first practice", "newer counted");
  equal(newer.seriesFor("30-days").summary("time")[0].help, "Time practiced in the last 30 days", "newer total");
  equal(values(newer.seriesFor("7-weeks"), "cycles"), ["3 cycles", "1.5 cycles", "2 cycles", "2 of 2"], "newer weekly");
  equal(values(newer.seriesFor("7-months"), "cycles"), ["3 cycles", "3 cycles", "3 cycles", "1 of 1"], "newer monthly");
  equal(insightsOf([dayRecord(0, 300)]).seriesFor("7-days").average("cycles"), "1 cycle", "one cycle");
  equal([34, 10, 0].map(HistoryText.cycles), ["3.4 cycles", "1 cycle", "0 cycles"], "tenths of cycles");
  equal(HistoryText.monthTitle(TODAY), "November 2026", "a month's words");
  // Months run into a new year, and over a leap day.
  const december = insightsOf([], CivilDate.dayNumber(2026, 12, 31));
  equal(ticks(december.seriesFor("12-months")), "Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec", "December");
  equal(december.seriesFor("12-weeks").starts.at(-1), CivilDate.dayNumber(2026, 12, 28), "the last week begins on Monday");
  const leap = insightsOf([], CivilDate.dayNumber(2028, 3, 31)).seriesFor("7-months");
  equal(ticks(leap), "Sep 2027|Oct|Nov|Dec|Jan 2028|Feb|Mar", "over a leap day");
  equal(leap.starts[5], CivilDate.dayNumber(2028, 2, 1), "February");
});

check("trend lines, recent days counting most", () => {
  const insights = shared();
  const rounded = (series) => series.levels.map((level) => (level == null ? null : Math.round(level.seconds)));
  const words = (series, measure = "time") => [series.trendTitle(measure), series.trendDetail(measure)];
  // Every day since the start of the first practice's week counts, half as much for each three weeks since,
  // scaled to a week: worked out here the long way, as of each week's end, or today.
  const weeks = insights.seriesFor("7-weeks");
  const expected = weeks.starts.map((start) => {
    const end = Math.min(start + 6, TODAY);
    let [sum, weight] = [0, 0];
    for (let day = 20388; day <= end; day += 1) {
      const share = 0.5 ** ((end - day) / 21);
      sum += share * insights.totals(day).seconds;
      weight += share;
    }
    return Math.round((sum / weight) * 7);
  });
  equal(rounded(weeks), expected, "the long way");
  equal(rounded(weeks), [1112, 883, 963, 928, 736, 1736, 2310], "seven weeks");
  equal(Math.round(weeks.before.seconds), 481, "as the chart began");
  equal(rounded(insights.seriesFor("12-weeks")), [0, 0, 231, 184, 481, ...rounded(weeks)], "twelve weeks");
  equal(rounded(insights.seriesFor("7-days")), [574, 483, 406, 532, 543, 695, 780], "seven days");
  equal(insights.seriesFor("7-days").levels.map((level) => Math.round(level.cycles * 100)), [174, 147, 123, 167, 173, 225, 253], "in cycles");
  equal(rounded(insights.seriesFor("12-months")), [240, 140, 86, 66, 46, 35, 26, 20, 16, 714, 1612, 3602], "twelve months");
  // The words say where it is and where it was as the chart began.
  equal(SPANS.map((span) => insights.seriesFor(span.id).trendDetail("time")), [
    "13 min a day, up from 9 min a week ago.", "13 min a day, up from 2 min a month ago.",
    "39 min a week, up from 8 min seven weeks ago.", "39 min a week, up from 0 min twelve weeks ago.",
    "1 hr a month, up from 1 min seven months ago.", "1 hr a month, up from 9 min a year ago."], "words");
  equal(SPANS.map((span) => insights.seriesFor(span.id).trend("cycles")), Array(6).fill("rising"), "rising");
  equal(words(weeks, "cycles"), ["Rising", "7.4 cycles a week, up from 1.6 seven weeks ago."], "cycles in words");
  equal(weeks.tooltip(6, "cycles"), "Week of 16 Nov: 11 cycles\nTrend: 7.4 cycles a week", "tooltip");
  equal(weeks.trendHelp, "The trend line: a running average that counts recent days most. A day counts half as much as one three weeks later.", "help");

  // Ten minutes every day reads as ten minutes, and the week under way as a whole one, not as three days.
  const same = insightsOf(daily(0, 100, () => 600));
  equal(words(same.seriesFor("7-days")), ["Steady", "About 10 min a day, much as it was a week ago."], "steady days");
  equal(same.seriesFor("7-weeks").trendDetail("time"), "About 1 hr 10 min a week, much as it was seven weeks ago.", "steady weeks");
  equal([same.seriesFor("7-weeks").seconds.at(-1), rounded(same.seriesFor("7-weeks")).at(-1)], [1800, 4200], "a week under way");
  equal([same.seriesFor("7-weeks").top("time"), weeks.top("time")], [4200, 5700], "room for the line");
  const easing = insightsOf(daily(0, 60, (offset) => (offset < 7 ? 600 : 1200))).seriesFor("7-days");
  equal(words(easing), ["Easing off", "13 min a day, down from 20 min a week ago."], "easing");
  // A day without practice yet doesn't lower the line until it's over; then it does.
  equal(rounded(insightsOf(daily(1, 20, () => 600)).seriesFor("7-days")).at(-1), 600, "this morning");
  equal(rounded(insightsOf(daily(1, 20, () => 600), TODAY + 1).seriesFor("7-days")).slice(-2), [502, 502], "a day missed");

  // A new practitioner's line begins with their first practice, and is compared once there's enough of it.
  const newer = insightsOf(daily(0, 2, () => 900)).seriesFor("7-days");
  equal(rounded(newer), [null, null, null, null, 900, 900, 900], "a new line");
  equal(words(newer), ["Beginning", "15 min a day so far. Keep going, and your trend will show here."], "beginning");
  const weekLong = insightsOf(daily(0, 7, () => 900));
  equal([weekLong.seriesFor("7-days").trend("time"), weekLong.seriesFor("30-days").trend("time")], ["steady", "beginning"], "after a week");
  const monthLong = insightsOf(daily(0, 20, (offset) => (offset > 10 ? 600 : 1200)));
  equal(monthLong.seriesFor("30-days").trendDetail("time"), "19 min a day, up from 10 min on 1 Nov.", "from the fourth day");
  // From Thursday, 29 October: a short first week, and its line sits by its short bar.
  equal(rounded(monthLong.seriesFor("7-weeks")), [null, null, null, 2518, 3824, 5712, 6175], "a short first week");
  equal(monthLong.seriesFor("7-weeks").trendDetail("time"), "1 hr 43 min a week, up from 42 min in the week of 26 Oct.", "from the first week");
  equal(monthLong.seriesFor("7-months").trend("time"), "beginning", "too few months");
  const monthsLong = insightsOf(daily(0, 100, (offset) => (offset > 45 ? 300 : 900)));
  equal(monthsLong.seriesFor("12-months").trendDetail("time").endsWith(" in August."), true, "from the first month");

  // Practice that stopped: resting once the chart is empty, easing off until then.
  const stopped = insightsOf(daily(20, 60, () => 600));
  equal([stopped.seriesFor("7-days").trendTitle("time"), stopped.seriesFor("30-days").trendTitle("time")], ["Resting", "Easing off"], "stopped");
  // Practices dated only after today: no line, and nothing to say.
  const future = insightsOf(daily(-2, -1, () => 600)).seriesFor("7-weeks");
  equal([future.trend("time"), future.trend("cycles")], ["resting", "resting"], "the future");
  equal([future.levels, future.tooltip(0, "time")], [Array(7).fill(null), "Week of 5 Oct: 0 min"], "no line for the future");
});

check("the time a cycle takes, week by week", () => {
  const weeks = shared().seriesFor("12-weeks");
  equal(weeks.values("pace"), [0, 0, 300, 0, 300, 300, 0, 300, 360, 0, 317, 303], "pace");
  equal(figures(weeks, "pace"), "||5:00||5:00|5:00||5:00|6:00||5:17|5:03", "figures");
  equal(weeks.trendLine("pace").map(Math.round), [300, 300, 300, 300, 300, 300, 300, 300, 309, 309, 314, 311], "line");
  equal([weeks.trendTitle("pace"), weeks.trendDetail("pace")], ["Steady", "About 5:11 a cycle, much as it was twelve weeks ago."], "words");
  equal([weeks.bar(0, "pace"), weeks.tooltip(8, "pace")],
    ["Week of 31 Aug: no cycles", "Week of 26 Oct: 6:00 a cycle\nTrend: 5:09 a cycle"], "bars");
  equal(titles(weeks, "pace"), ["Average", "This week", "Longest", "Shortest"], "titles");
  equal(values(weeks, "pace"), ["5:08", "5:03", "6:00", "5:00"], "summary");
  equal(weeks.summary("pace").map((stat) => stat.help), ["The time practiced in the last 12 weeks, divided by its cycles",
    "The time practiced this week, divided by its cycles", "Week of 26 Oct: the longest cycles, on average",
    "Week of 19 Oct: the shortest cycles, on average"], "what each number means");
  equal(titles(shared().seriesFor("7-days"), "pace"), ["Average", "Today", "Longest", "Shortest"], "daily titles");
  const slower = insightsOf(daily(0, 80, (offset) => (offset < 21 ? 800 : 600), 2)).seriesFor("7-weeks");
  equal([slower.trendTitle("pace"), slower.trendDetail("pace")], ["Lengthening", "5:54 a cycle, up from 5:00 seven weeks ago."], "longer cycles");
  const quicker = insightsOf(daily(0, 80, (offset) => (offset < 21 ? 600 : 800), 2)).seriesFor("7-weeks");
  equal([quicker.trendTitle("pace"), quicker.trendDetail("pace")], ["Shortening", "5:46 a cycle, down from 6:40 seven weeks ago."], "shorter cycles");
});

check("where the time goes, step by step", () => {
  const all = [0, 1, 2, 3, 4];
  const steps = shared().stepTimes;
  // a08 has no step times; everything before 20 October is out of the 30 days.
  equal([steps.seconds, steps.cycles, steps.untimed], [[2020, 2070, 2030, 2070, 2040], 33, 2], "the last 30 days");
  equal(all.map((step) => steps.average(step)), ["1:01", "1:03", "1:02", "1:03", "1:02"], "averages");
  equal(all.map((step) => steps.share(step)), ["20%", "20%", "20%", "20%", "20%"], "shares");
  equal(steps.note, "A cycle takes 5:10 on average, shared about equally by its five steps.", "equal steps");
  equal(steps.source, "Averages over 33 cycles; 2 more had no step times.", "source");
  const freestyle = (id, start, seconds, cycles, steps) =>
    makeRecord({ id, start, seconds, cycles, planned: cycles, timing: "freestyle", steps, device: "mac" });
  const uneven = insightsOf([freestyle("u1", "2026-11-17T06:00:00+05:30", 600, 2, [60, 120, 100, 200, 120]),
    freestyle("u2", "2026-11-18T06:00:00+05:30", 300, 1, [30, 60, 50, 100, 60])]).stepTimes;
  equal(all.map((step) => uneven.average(step)), ["0:30", "1:00", "0:50", "1:40", "1:00"], "uneven averages");
  equal(all.map((step) => uneven.share(step)), ["10%", "20%", "17%", "33%", "20%"], "uneven shares");
  equal(all.map((step) => uneven.length(step)), [0.3, 0.6, 0.5, 1, 0.6], "bars");
  equal(uneven.note, "A cycle takes 5:00 on average. Step 4 gets the most of it, step 1 the least.", "uneven steps");
  equal(uneven.source, "Averages over 3 cycles.", "uneven source");
  const manual = insightsOf([manuallyAddedRecord("m", "2026-11-18T06:00:00+05:30", 900, 3)]).stepTimes;
  equal([manual.isEmpty, manual.note, manual.average(0), manual.share(0)],
    [true, "Finish a cycle in the app, and how you spend it will show here.", "—", "—"], "only by hand");
});

check("personal bests", () => {
  const words = (insights) => insights.bests.map(({ title, value, detail }) => `${title}: ${value} (${detail})`);
  equal(words(shared()), ["Longest sitting: 1 hr (10 Nov 2026 · 12 cycles)", "Most in a sitting: 12 cycles (10 Nov 2026 · 1 hr)",
    "Best week: 1 hr 35 min (Week of 9 Nov 2026 · 18 cycles)", "Longest streak: 6 days (5–10 Oct 2026)"], "from the shared backup");
  // They may come today and this week; on a tie, the latest counts.
  equal(words(insightsOf([dayRecord(0, 900), dayRecord(1, 900), dayRecord(2, 300), dayRecord(9, 900), dayRecord(10, 900), dayRecord(11, 300)])),
    ["Longest sitting: 15 min (Today · 1 cycle)", "Most in a sitting: 1 cycle (Today · 15 min)",
      "Best week: 35 min (This week so far · 3 cycles)", "Longest streak: 3 days (Since 16 Nov 2026, and still going)"], "just now");
  // Yesterday's streak lives on through today; the day after, it's over.
  const yesterday = [dayRecord(1, 600), dayRecord(2, 600)];
  equal(insightsOf(yesterday).bests.at(-1).detail, "Since 16 Nov 2026, and still going", "through today");
  equal(insightsOf(yesterday, TODAY + 1).bests.at(-1).detail, "16–17 Nov 2026", "over");
  equal(insightsOf([]).bests, [], "none yet");
  equal([HistoryText.dates(TODAY, TODAY), HistoryText.dates(20724, 20730), HistoryText.dates(20450, 20456)],
    ["18 Nov 2026", "28 Sep – 4 Oct 2026", "28 Dec 2025 – 3 Jan 2026"], "dates");
});

/// A running total's words, the numbers beside it, and the dates under it.
const told = (chart, measure = "time") => [chart.title(measure), chart.detail(measure)];
const dates = (chart) => Array.from({ length: chart.places }, (_, place) => Object.values(chart.tick(place)).join(" ").trim()).join("|");
const hundredths = (points, field) => points.map((point) => Math.round(point[field] * 100));

check("this month beside last month", () => {
  // November's practices add up to 9,750 seconds and 31 cycles; October had 3,600 and 12 by the 18th.
  const { months } = shared();
  equal([months.places, months.current, months.length], [31, 17, 30], "places");
  equal(months.names, ["November", "October"], "names");
  equal(told(months), ["1 hr 43 min ahead", "2 hr 43 min so far in November, against 1 hr by 18 October."], "ahead");
  equal(told(months, "cycles"), ["19 cycles ahead", "31 cycles so far in November, against 12 cycles by 18 October."], "ahead in cycles");
  equal([months.eyebrow("time"), months.eyebrow("cycles")], ["This month and last · time practiced", "This month and last · cycles completed"], "what it shows");
  equal(titles(months, "time"), ["November so far", "By 18 October", "All of October", "Days practiced"], "titles");
  equal(values(months, "time"), ["2 hr 43 min", "1 hr", "1 hr 20 min", "7 of 18"], "numbers");
  equal(values(months, "cycles"), ["31 cycles", "12 cycles", "16 cycles", "7 of 18"], "numbers in cycles");
  equal(months.summary("time").map((stat) => stat.help), ["Time practiced since 1 November", "Time practiced last month by the same day",
    "Time practiced in the whole of last month", "Days with a practice this month, of the 18 days so far"], "what each number means");
  equal(dates(months), Array.from({ length: 31 }, (_, day) => day + 1).join("|"), "dates");
  // Each line rises from nothing, through the days it bends on, this month's to today and last month's to its end.
  const lines = months.lines("cycles");
  equal(lines[0].map((point) => point.value), [0, 2, 2, 14, 14, 16, 16, 20, 22, 27, 31], "this month's line");
  equal(lines[1].map((point) => point.value), [0, 0, 0, 2, 4, 6, 8, 10, 12, 12, 13, 13, 16, 16], "last month's line");
  equal(lines.map((line) => Math.round(line.at(-1).x * 62)), [35, 61], "where they end");
  equal([months.tooltip(0, "time"), months.tooltip(17, "cycles"), months.tooltip(30, "time")],
    ["By 1 November: 12 min\nBy 1 October: 0 min", "By 18 November: 31 cycles\nBy 18 October: 12 cycles", "By 31 October: 1 hr 20 min"], "tooltips");
  equal([months.top("time"), months.top("cycles")], [9750, 31], "top");
  equal(months.rules("time").map((rule) => rule.label), ["1 hr", "2 hr"], "rules");
  equal(months.rules("cycles").map((rule) => rule.value), [10, 20, 30], "rules in cycles");
  equal(months.spoken("time"), "Time practiced, adding up day by day. November so far: 2 hr 43 min; By 18 October: 1 hr; All of October: 1 hr 20 min", "spoken");

  // Half as long a day as last month, and as many cycles.
  const slower = insightsOf(daily(0, 60, (offset) => (offset < 18 ? 300 : 600))).months;
  equal(told(slower), ["1 hr 30 min behind", "1 hr 30 min so far in November, against 3 hr by 18 October."], "behind");
  equal(told(slower, "cycles"), ["Level with last month", "18 cycles so far in November, against 18 cycles by 18 October."], "level");
  equal([slower.trend("time"), slower.trend("cycles")], ["easing", "steady"], "which way");
  // Today isn't over: until it's practiced, last month is counted to the day before too.
  const morning = insightsOf(daily(1, 60, () => 600)).months;
  equal(told(morning), ["Level with last month", "2 hr 50 min so far in November, against 2 hr 50 min by 17 October."], "this morning");
  equal([morning.current, morning.lines("time")[0].length], [17, 2 + 16], "through yesterday");
  // A month that began today, and the last day of a longer month than the one before.
  const begun = insightsOf(daily(0, 60, () => 600), TODAY + 13).months;
  equal(told(begun), ["A new month", "November came to 3 hr. Your next cycle begins December."], "a new month");
  equal(values(begun, "time"), ["0 min", "10 min", "3 hr", "—"], "a new month's numbers");
  equal(begun.lines("time")[0], [{ x: 0, value: 0 }], "a new month's line");
  const full = insightsOf(daily(-43, 30, () => 600), TODAY + 43).months;
  equal(told(full), ["10 min ahead", "5 hr 10 min so far in December, against 5 hr in all of November."], "the 31st");
  equal([full.tooltip(29, "time"), full.tooltip(30, "time")], ["By 30 December: 5 hr\nBy 30 November: 5 hr", "By 31 December: 5 hr 10 min"], "past the shorter month");
  // None by the same day; none at all; and practice that began this month, which has nothing beside it.
  equal(insightsOf([dayRecord(0, 600), dayRecord(24, 600)]).months.detail("time"), "10 min so far in November, against none by 18 October.", "none by then");
  equal(told(insightsOf([dayRecord(80, 600)]).months), ["Resting", "No practice this month or last. A single cycle begins again."], "resting");
  const first = insightsOf(daily(0, 8, () => 600)).months;
  equal(told(first), ["Your first month", "1 hr 30 min so far. From next month, the two will show side by side."], "a first month");
  equal([first.names.length, first.lines("time").length], [1, 1], "alone");
  equal(values(first, "cycles"), ["9 cycles", "—", "—", "9 of 9"], "a first month's numbers");
  equal(first.summary("time")[3].help, "Days with a practice this month, of the 9 days since your first", "counted from the first");
  equal(first.tooltip(17, "time"), "By 18 November: 1 hr 30 min", "a first month's tooltip");
  // In minutes as the words have them, so the lead always adds up: 10 min less 9 min is 1 min.
  equal(told(insightsOf([dayRecord(0, 570), dayRecord(31, 569)]).months),
    ["1 min ahead", "10 min so far in November, against 9 min by 18 October."], "it adds up");
});

check("a lifetime's practice", () => {
  // Every practice since 1 November 2025, 18,150 seconds and 59 cycles over thirteen months.
  const { lifetime } = shared();
  equal(told(lifetime), ["5 hr 3 min", "Since 1 November 2025: 19 practices on 18 days."], "in all");
  equal([lifetime.title("cycles"), lifetime.eyebrow("cycles")], ["59 cycles", "Lifetime · cycles completed"], "in cycles");
  equal(dates(lifetime), "Nov 2025|Dec|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov", "dates");
  equal([lifetime.places, lifetime.current], [13, 12], "places");
  equal(titles(lifetime, "time"), ["Last 30 days", "Average sitting", "Practices", "Days practiced"], "titles");
  equal(values(lifetime, "time"), ["3 hr 3 min", "16 min", "19", "18 of 383"], "numbers");
  equal(values(lifetime, "cycles"), ["35 cycles", "3.1 cycles", "19", "18 of 383"], "numbers in cycles");
  equal([lifetime.tooltip(0, "cycles"), lifetime.tooltip(11, "time"), lifetime.tooltip(12, "time")],
    ["November 2025: 2 cycles\nIn all by then: 2 cycles", "October 2026: 1 hr 20 min\nIn all by then: 2 hr 20 min",
      "November 2026: 2 hr 43 min\nIn all so far: 5 hr 3 min"], "tooltips");
  equal(lifetime.spoken("cycles").startsWith("Cycles completed in all, month by month, oldest first: November 2025: 2 cycles; December 2025: 2 cycles;"), true, "spoken");
  // One line, from nothing on the morning of the first practice to the middle of today, always rising.
  const [line, ...others] = lifetime.lines("time");
  equal(others, [], "one line");
  equal([line[0], line.at(-1)], [{ x: 0, value: 0 }, { x: (12 + 17.5 / 30) / 13, value: 18150 }], "its ends");
  equal(line.every((point, index) => index === 0 || (line[index - 1].x < point.x && line[index - 1].value <= point.value)), true, "always rising");
  equal([lifetime.rules("time"), lifetime.rules("cycles")].map((rules) => rules.map((rule) => rule.label)), [["2 hr", "4 hr"], ["20 cycles", "40 cycles"]], "rules");

  // A first day, a long practice, and practices dated only after today.
  const newer = insightsOf([dayRecord(0, 300)]).lifetime;
  equal(told(newer), ["5 min", "Since 18 November 2026: 1 practice on 1 day."], "a first day");
  equal([dates(newer), newer.lines("time")[0]], ["18 Nov", [{ x: 0, value: 0 }, { x: 0.5, value: 300 }]], "a first day's line");
  equal([newer.rules("time"), newer.rules("cycles")].map((rules) => rules.map((rule) => rule.label)), [["2 min", "4 min"], ["1 cycle"]], "a first day's rules");
  const long = insightsOf(daily(0, 1499, () => 1200, 4)).lifetime;
  equal([long.title("time"), long.title("cycles")], ["500 hr", "6,000 cycles"], "a long practice");
  equal(values(long, "cycles"), ["120 cycles", "4 cycles", "1,500", "1,500 of 1,500"], "a long practice's numbers");
  equal(dates(long), "2022|2023|2024|2025|2026", "year by year");
  const future = insightsOf(daily(-2, -1, () => 600)).lifetime;
  equal(told(future), ["Resting", "No practice yet. A single cycle begins it."], "the future");
  equal(values(future, "time"), ["0 min", "—", "0", "—"], "none so far");

  // A place for each day for two weeks, then for each week, month, quarter and year, no more than fourteen.
  const spans = [1, 14, 15, 90, 100, 400, 500, 1200, 1300].map((length) => new Timeline(TODAY - length + 1, TODAY));
  equal(spans.map(({ count, scale }) => `${count} ${scale}`), ["1 days", "14 days", "3 weeks", "14 weeks", "4 months", "14 months",
    "6 quarters", "14 quarters", "4 years"], "places by length");
  equal(spans.at(-1).pace, "year by year", "in words");
  equal(Array.from({ length: 6 }, (_, place) => Object.values(spans[6].tick(place)).join(" ")), ["Jul 2025", "Oct ", "Jan 2026", "Apr ", "Jul ", "Oct "], "quarters");
  equal([spans[6].bounds[0], spans[6].bounds.at(-1)], [CivilDate.dayNumber(2025, 7, 1), CivilDate.dayNumber(2027, 1, 1)], "whole quarters");
  equal([spans[2].position(TODAY - 14), spans[2].position(TODAY, 0.5)], [2 / 21, (14 + 2.5) / 21], "positions");
  equal(CHARTS.map(({ title, charts }) => [title, charts.map((chart) => chart.title)]), [["Trend", SPANS.map((span) => span.title)],
    ["Running totals", ["This month and last", "Lifetime"]]], "the drop-down");
  equal([shared().running("this-month").names.length, shared().running("lifetime").places, shared().running("7-days")], [2, 13, null], "found by id");
});

check("a year at a glance", () => {
  const insights = shared();
  const year = insights.year();
  const { yearSummary } = PracticeInsights;
  equal(year.map((month, index) => month.name(index === 0)).join("|"), "Dec 2025|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov", "months");
  equal(year.map((month) => month.figure("time")).join("|"), "|||||||||50m|1h20|2h43", "their time");
  equal(year.map((month) => month.figure("cycles")).join("|"), "|||||||||10|16|31", "their cycles");
  equal([year[11].start, year[11].length, year[11].practiced, year[2].length], [20758, 30, 7, 28], "days");
  equal([year[11].spoken, year[0].spoken], ["November 2026: 2 hr 43 min, 31 cycles, 7 days practiced", "December 2025: no practice"], "in words");
  equal([yearSummary(year, "time"), yearSummary(year, "cycles")], ["17 days practiced · 4 hr 53 min", "17 days practiced · 57 cycles"], "in all");
  // Twelve months further back: only the first practice, on 1 November 2025.
  const before = insights.year(1);
  equal([insights.yearTitle(0), insights.yearTitle(1)], ["Last 12 months", "Dec 2024 – Nov 2025"], "titles");
  equal([before[11].name(false), before[11].figure("time"), yearSummary(before, "cycles")], ["Nov", "10m", "1 day practiced · 2 cycles"], "the year before");
  equal([year[11], year[0], before[11], before[0]].map((month) => insights.yearPage(month.start)), [0, 0, 1, 1], "pages");
  // An hour for one cycle, and ten minutes for six: each fills its day in its own measure.
  const two = insightsOf([record("long", "2026-11-17T06:00:00+05:30", 3600), record("many", "2026-11-18T06:00:00+05:30", 600, 6)]);
  equal([TODAY - 1, TODAY].map((day) => two.level(day)), [4, 1], "shaded by time");
  equal([TODAY - 1, TODAY].map((day) => two.level(day, "cycles")), [1, 4], "shaded by cycles");
});

check("how long sittings run, by part of the day", () => {
  const { sittings } = shared();
  // Eleven sittings before 7 am come to 9,300 seconds; no other part of the day has three to compare.
  equal(sittings.spoken("earlyMorning"), "Early morning, 4–7 am: 14 min on average over 11 sittings", "early morning");
  equal([sittings.spoken("night"), sittings.spoken("lateNight")], ["Night, 9 pm–midnight: 1 hr on average over 1 sitting",
    "Late night, midnight–4 am: 16 min on average over 2 sittings"], "night");
  equal([sittings.note, sittings.source, sittings.longest], ["You sit 14 min on average in the early morning.",
    "Averages over 18 sittings, by when each began.", null], "words");
  equal(Object.keys(DAY_PARTS).map((band) => Math.round(sittings.length(band) * 100)), [23, 25, 8, 21, 100, 27], "bars");
  const at = (hour, day, seconds) => record(`h${hour}-${day}`, `2026-11-0${day}T${String(hour).padStart(2, "0")}:00:00+05:30`, seconds);
  // Long mornings against short evenings; one long night doesn't count.
  const mornings = insightsOf([...[1, 2, 3].flatMap((day) => [at(5, day, 1800), at(18, day, 600)]), at(22, 4, 7200)]);
  equal(mornings.sittings.note, "You sit longest in the early morning: 30 min on average, against 10 min in the evening.", "longest");
  equal(mornings.rhythmNotes[1], "You sit longest in the early morning, 30 min on average.", "among the notes");
  const even = insightsOf([1, 2, 3].flatMap((day) => [at(5, day, 1200), at(18, day, 1170)]));
  equal(even.sittings.note, "You sit about as long whatever the time of day, 20 min on average.", "about the same");
  equal(even.rhythmNotes.filter((note) => note.startsWith("You sit")), [], "nothing to note");
  const few = insightsOf([at(5, 1, 1200)]).sittings;
  equal([few.note, few.value("morning"), few.spoken("morning")],
    ["Practice a few more times, and when you sit longest will show here.", "—", "Morning, 7 am–noon: no practice"], "too few");
});

check("each step's time, over the whole practice", () => {
  const all = [0, 1, 2, 3, 4];
  // Two cycles of five minutes in November 2025; 29 whose times were kept in November 2026, 9,030 seconds.
  const steps = shared().stepTrend;
  equal([steps.timeline.count, steps.cycles[0], steps.cycles[12]], [13, 2, 29], "months");
  equal(steps.note, "Much the same since November 2025: a cycle took 5:00 then, and 5:11 in November.", "much the same");
  equal(steps.source, "Average times in November, and the change since November 2025.", "source");
  equal(all.map((step) => steps.now(step)), ["1:02", "1:02", "1:02", "1:03", "1:02"], "now");
  equal(all.map((step) => steps.difference(step)), ["+0:02", "+0:02", "+0:02", "+0:03", "+0:02"], "changes");
  equal(steps.spoken(3), "1:03 a cycle in November, +0:03 since November 2025", "spoken");
  equal([steps.tooltip(3, 12), steps.tooltip(3, 1)], ["November 2026: 1:03 a cycle", "December 2025: no step times"], "tooltips");

  /// A cycle a day for these days back from today, each step's time by the day.
  const practice = (from, to, times) => insightsOf(Array.from({ length: to - from + 1 }, (_, index) => {
    const { id, start } = dayRecord(from + index, 1);
    const kept = times(from + index);
    return makeRecord({ id, start, seconds: kept.reduce((sum, time) => sum + time, 0), cycles: 1, planned: 1, timing: "freestyle", steps: kept, device: "mac" });
  })).stepTrend;
  // Eight weeks in which the fourth step grows from a minute to a minute and a half.
  const growing = practice(0, 55, (offset) => [60, 60, 60, offset < 28 ? 90 : 60, 58]);
  equal([growing.timeline.count, growing.timeline.scale], [9, "weeks"], "weeks");
  equal(growing.note, "Step 4 has grown the most since the week of 21 Sep: 1:00 to 1:30 a cycle.", "grown");
  equal(all.map((step) => growing.difference(step)), ["same", "same", "same", "+0:30", "same"], "one change");
  // Drawn to one scale, about each step's own middle: the fourth climbs the whole height, the others stay level.
  // In the week it changed, three days of 60 seconds and four of 90 make 77.
  equal(hundredths(growing.line(3), "y"), [0, 0, 0, 0, 57, 100, 100, 100, 100], "the fourth's line");
  equal(growing.line(0), Array.from({ length: 9 }, (_, place) => ({ x: (place + 0.5) / 9, y: 0.5 })), "a level line");
  equal(practice(0, 9, (offset) => [60, offset < 5 ? 40 : 60, 60, 60, 60]).note, "Step 2 has shortened the most since 9 Nov: 1:00 to 0:40 a cycle.", "shortened");
  equal(practice(0, 9, (offset) => Array(5).fill(offset < 5 ? 75 : 60)).note,
    "Every step has grown since 9 Nov: a cycle took 5:00 then, and 6:15 on 18 Nov.", "all grown");
  equal(practice(0, 9, (offset) => Array(5).fill(offset < 5 ? 45 : 60)).note,
    "Every step has shortened since 9 Nov: a cycle took 5:00 then, and 3:45 on 18 Nov.", "all shortened");
  const first = practice(0, 0, () => [60, 60, 60, 60, 60]);
  equal(first.note, "This is your first day of step times. From the next, how each step changes will show here.", "a first day");
  equal([first.now(0), first.difference(0), first.source, first.spoken(0)], ["1:00", "", "Average times on 18 Nov.", "1:00 a cycle on 18 Nov"], "a first day's numbers");
  const manual = insightsOf([manuallyAddedRecord("m", "2026-11-18T06:00:00+05:30", 900, 3)]).stepTrend;
  equal([manual.note, manual.now(0), manual.line(0)], ["Finish a cycle in the app, and how you spend it will show here.", "—", []], "only by hand");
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
  const insights = new PracticeInsights(history, TODAY);
  equal([insights.last7Cycles, insights.last7, insights.averageCycleSeconds], [10, 5400, 540], "all cycles across sessions");
  equal(new PracticeInsights(new PracticeHistory([today, freestyle]), TODAY).averageCycleSeconds, 267, "six cycles and three cycles contribute nine, not two equally weighted sessions");
  const partial = record("partial", "2026-11-17T06:00:00+05:30", 600, 0, 3);
  const withPartial = new PracticeInsights(new PracticeHistory([...history.records, partial]), TODAY, 0);
  equal([withPartial.last7Cycles, withPartial.averageCycleSeconds], [10, 600], "includes all practice time but only completed cycles");
  equal(new PracticeInsights(new PracticeHistory([partial]), TODAY).averageCycleSeconds, null, "no completed cycles means no average");
  equal(new PracticeInsights(new PracticeHistory([record("old", "2026-11-11T06:00:00+05:30", 600)]), TODAY)
    .averageCycleSeconds, null, "no recent sessions");
  equal(new PracticeInsights(new PracticeHistory([record("zero", "2026-11-18T06:00:00+05:30", 0)]), TODAY)
    .averageCycleSeconds, 0, "a saved zero-length cycle is distinct from no sessions");
  equal(new PracticeInsights(new PracticeHistory([record("a", "2026-11-18T06:00:00+05:30", 60),
    record("b", "2026-11-17T06:00:00+05:30", 61)]), TODAY).averageCycleSeconds, 61, "rounds once to seconds");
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
  const insights = new PracticeInsights(new PracticeHistory([...history.records, regular]), TODAY);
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

check("freestyle cycles", () => {
  const start = parsePracticeTime("2026-11-18T06:00:00+05:30");
  for (const config of [new SessionConfiguration(null, PER_STEP, 1), SessionConfiguration.freestyle(null)]) {
    const engine = new SessionEngine();
    engine.begin(config, 0);
    equal(recordFromEngine("open", start, engine, "web"), null, "no completed cycles, no record");
    let now = 0;
    for (let cycle = 1; cycle <= 3; cycle++) {
      for (let step = 0; step < 5; step++) {
        engine.nextStage(now + 1);
        engine.nextStage(now + 31);
        now += 31;
      }
      // As it goes, and however it ends, what was completed is the whole practice: never "1 of" anything.
      const kept = recordFromEngine("open", start, engine, "web");
      equal([kept.cycles, kept.planned, kept.seconds], [cycle, cycle, cycle * 150], "as it goes");
      equal([isCompleted(kept), kept.timing, kept.cycleSteps.length], [true, config.timing, cycle], "a complete practice");
    }
    const checkpoint = recordFromEngine("open", start, engine, "web");
    engine.nextStage(now + 1);
    engine.nextStage(now + 20);
    equal(recordFromEngine("open", start, engine, "web"), checkpoint, "an unfinished cycle adds nothing");
    engine.previousStage(now + 21);
    engine.previousStage(now + 22);
    engine.nextStage(now + 52);
    engine.endBetweenCycles();
    equal(engine.phase, "complete", "ended between cycles");
    equal(recordFromEngine("open", start, engine, "web"), checkpoint, "the same record");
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
  equal([HistoryText.count(1200, "cycle"), HistoryText.grouped(1050007), HistoryText.minutes(1200 * 3600)], ["1,200 cycles", "1,050,007", "1,200 hr"], "thousands");
});

console.log(`${checks - failures}/${checks} web history checks passed`);
if (failures) process.exit(1);
