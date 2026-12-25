// The practice history, ported from Sources/MeditationCore (PracticeHistory.swift, PracticeInsights.swift,
// RunningTotals.swift and PracticeHabits.swift). The Mac app and the web version read and write the same backup file, so
// keep the two in step: Tests/web/history-checks.mjs and the Swift core checks share Tests/fixtures.
import { STAGES, SessionConfiguration, TimeText, PER_STEP, TOTAL, FREESTYLE } from "./engine.js";

const pad2 = (value) => String(value).padStart(2, "0");
const div = (a, b) => Math.trunc(a / b);

// MARK: Dates

/// A date on the practitioner's own calendar. Days are counted from 1 January 1970 as plain numbers,
/// so the Mac app and the web version agree exactly, whatever time zone either runs in.
export const CivilDate = {
  daysInMonth(month, year) {
    if (month === 2) return year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0) ? 29 : 28;
    return [4, 6, 9, 11].includes(month) ? 30 : 31;
  },

  isValid(year, month, day) {
    return year >= 1970 && year <= 9999 && month >= 1 && month <= 12 && day >= 1
      && day <= CivilDate.daysInMonth(month, year);
  },

  /// Days since 1 January 1970 (Howard Hinnant's days_from_civil).
  dayNumber(year, month, day) {
    const shiftedYear = month <= 2 ? year - 1 : year;
    const era = div(shiftedYear >= 0 ? shiftedYear : shiftedYear - 399, 400);
    const yearOfEra = shiftedYear - era * 400;
    const dayOfYear = div(153 * (month > 2 ? month - 3 : month + 9) + 2, 5) + day - 1;
    const dayOfEra = yearOfEra * 365 + div(yearOfEra, 4) - div(yearOfEra, 100) + dayOfYear;
    return era * 146097 + dayOfEra - 719468;
  },

  /// The date a day number names (Howard Hinnant's civil_from_days).
  fromDayNumber(dayNumber) {
    const z = dayNumber + 719468;
    const era = div(z >= 0 ? z : z - 146096, 146097);
    const dayOfEra = z - era * 146097;
    const yearOfEra = div(dayOfEra - div(dayOfEra, 1460) + div(dayOfEra, 36524) - div(dayOfEra, 146096), 365);
    const dayOfYear = dayOfEra - (365 * yearOfEra + div(yearOfEra, 4) - div(yearOfEra, 100));
    const shiftedMonth = div(5 * dayOfYear + 2, 153);
    const day = dayOfYear - div(153 * shiftedMonth + 2, 5) + 1;
    const month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9;
    return { year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day };
  },

  /// 0 is Sunday, 6 is Saturday. 1 January 1970 was a Thursday.
  weekday(dayNumber) {
    return ((dayNumber % 7) + 11) % 7;
  },
};

/// When a practice began, on the clock where it happened, to the second: "2026-11-18T06:42:10+05:30",
/// or "2026-11-18T01:12:10Z" in UTC. Returns { year, month, day, hour, minute, second, offset, dayNumber,
/// instant }, offset in minutes ahead of UTC, or null when the text isn't one.
export function parsePracticeTime(text) {
  if (typeof text !== "string" || (text.length !== 20 && text.length !== 25)) return null;
  const digits = (start, count) => {
    let value = 0;
    for (let index = start; index < start + count; index += 1) {
      const code = text.charCodeAt(index);
      if (code < 48 || code > 57) return null;
      value = value * 10 + (code - 48);
    }
    return value;
  };
  if (text[4] !== "-" || text[7] !== "-" || text[10] !== "T" || text[13] !== ":" || text[16] !== ":") return null;
  const [year, month, day, hour, minute, second] = [[0, 4], [5, 2], [8, 2], [11, 2], [14, 2], [17, 2]]
    .map(([start, count]) => digits(start, count));
  if ([year, month, day, hour, minute, second].includes(null)) return null;
  if (!CivilDate.isValid(year, month, day) || hour > 23 || minute > 59 || second > 59) return null;
  let offset = 0;
  if (text.length === 20) {
    if (text[19] !== "Z") return null;
  } else {
    const hours = digits(20, 2);
    const minutes = digits(23, 2);
    if ((text[19] !== "+" && text[19] !== "-") || text[22] !== ":" || hours == null || minutes == null
        || hours > 14 || minutes > 59) return null;
    offset = (hours * 60 + minutes) * (text[19] === "-" ? -1 : 1);
  }
  return practiceTime(year, month, day, hour, minute, second, offset);
}

function practiceTime(year, month, day, hour, minute, second, offset) {
  const dayNumber = CivilDate.dayNumber(year, month, day);
  return Object.freeze({
    year, month, day, hour, minute, second, offset, dayNumber,
    /// Seconds since 1970 in UTC, which orders practices begun in different time zones.
    instant: dayNumber * 86400 + hour * 3600 + minute * 60 + second - offset * 60,
  });
}

/// A moment on this device's clock.
export function practiceTimeAt(moment = new Date()) {
  return practiceTime(moment.getFullYear(), moment.getMonth() + 1, moment.getDate(), moment.getHours(),
    moment.getMinutes(), moment.getSeconds(), -moment.getTimezoneOffset());
}

export function practiceTimeText(time) {
  const clock = `${String(time.year).padStart(4, "0")}-${pad2(time.month)}-${pad2(time.day)}T${pad2(time.hour)}:${pad2(time.minute)}:${pad2(time.second)}`;
  if (time.offset === 0) return `${clock}Z`;
  const size = Math.abs(time.offset);
  return `${clock}${time.offset < 0 ? "-" : "+"}${pad2(div(size, 60))}:${pad2(size % 60)}`;
}

/// Today's day number on this device's clock.
export function todayNumber(moment = new Date()) {
  return CivilDate.dayNumber(moment.getFullYear(), moment.getMonth() + 1, moment.getDate());
}

// MARK: Practices

const MAXIMUM_SECONDS = 10_000_000;
const TIMINGS = [PER_STEP, TOTAL, FREESTYLE];
const [MINIMUM_CYCLES, MAXIMUM_CYCLES] = SessionConfiguration.cycleRange;

const isCount = (value, high) => Number.isInteger(value) && value >= 0 && value <= high;

const isStepList = (list) => Array.isArray(list) && list.length === STAGES.length
  && list.every((value) => isCount(value, MAXIMUM_SECONDS));

/// One practice, as kept in the history and written to backups: { id, start, seconds, cycles, planned,
/// timing, steps, cycleSteps, device, time }, `time` being the parsed start. Null when any field is wrong.
/// `cycleSteps`: each complete cycle's time in each of the five steps, first cycle first, when known (since
/// 1.8.4); written flat, five numbers a cycle, because Firestore keeps no lists within lists.
export function makeRecord({ id, start, seconds, cycles, planned, timing, steps = null, cycleSteps = null, device = null, manual = false }) {
  const time = parsePracticeTime(start);
  if (typeof id !== "string" || id.length < 1 || id.length > 100 || !time || !isCount(seconds, MAXIMUM_SECONDS)
      || !Number.isInteger(planned) || planned < MINIMUM_CYCLES || planned > MAXIMUM_CYCLES
      || !isCount(cycles, planned) || !TIMINGS.includes(timing)) return null;
  if (steps != null && !isStepList(steps)) return null;
  if (cycleSteps != null && (!Array.isArray(cycleSteps) || cycles < 1 || cycleSteps.length !== cycles
      || !cycleSteps.every(isStepList))) return null;
  if (device != null && (typeof device !== "string" || device.length < 1 || device.length > 40)) return null;
  if (typeof manual !== "boolean" || (manual && (cycles !== planned || seconds < 1 || seconds > 86400
      || steps != null || cycleSteps != null))) return null;
  return Object.freeze({ id, start, seconds, cycles, planned, timing, steps: steps && Object.freeze([...steps]),
    cycleSteps: cycleSteps && Object.freeze(cycleSteps.map((cycle) => Object.freeze([...cycle]))), device, manual, time });
}

/// The history's table of cycles by steps: a row for each cycle, its five step times. Known for every
/// practice the app timed since 1.8.4, and for any single cycle whose steps were kept; null otherwise.
export function cycleRows(record) {
  if (record.cycleSteps) return record.cycleSteps;
  if (record.steps && record.cycles === 1) return [record.steps];
  return null;
}

/// Five numbers a cycle, as files and Firestore keep them, back into a row for each cycle.
function rowsOf(flat) {
  if (flat.length === 0 || flat.length % STAGES.length !== 0) return null;
  return Array.from({ length: flat.length / STAGES.length }, (_, row) => flat.slice(row * STAGES.length, (row + 1) * STAGES.length));
}

/// A completed practice elsewhere. Only its aggregate time is known; individual form times are not.
/// Freestyle keeps version-one backups compatible: no app timer was used for this session.
export function manuallyAddedRecord(id, start, seconds, cycles) {
  return makeRecord({ id, start, seconds, cycles, planned: cycles, timing: FREESTYLE, manual: true });
}

export const averageSecondsPerStep = record => record.manual && record.cycles > 0 ? record.seconds / (record.cycles * STAGES.length) : null;

/// Only complete cycles belong in history, including checkpoints saved during a practice. Freestyle cycles had
/// no number planned: the cycles completed are the practice, which never counts as ended early.
export function recordFromEngine(id, start, engine, device) {
  if (!isWorthKeeping(engine)) return null;
  const cycles = engine.stepSeconds.slice(0, engine.completedCycles);
  const steps = STAGES.map((_, step) => Math.round(cycles.reduce((sum, cycle) => sum + cycle[step], 0)));
  const seconds = Math.round(cycles.reduce((sum, cycle) => sum + cycle.reduce((total, time) => total + time, 0), 0));
  return makeRecord({
    id, start: practiceTimeText(start), seconds, cycles: engine.completedCycles,
    planned: engine.configuration.cycles ?? engine.completedCycles, timing: engine.configuration.timing, steps,
    cycleSteps: cycles.map((cycle) => cycle.map((time) => Math.round(time))), device,
  });
}

/// A practice is kept once it has a whole cycle, however long that took.
export const isWorthKeeping = (engine) => engine.completedCycles >= 1;

/// A whole number, as JSON writes it: not a fraction, and not true or false.
const integer = (value) => (typeof value === "number" && Number.isInteger(value) && Math.abs(value) < 1e15 ? value : null);

/// One entry of a backup's "practices". Null when any field is wrong.
export function recordFromJSON(value) {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const seconds = integer(value.seconds);
  const cycles = integer(value.cycles);
  const planned = integer(value.planned);
  if (typeof value.id !== "string" || typeof value.start !== "string" || typeof value.timing !== "string"
      || seconds == null || cycles == null || planned == null) return null;
  let steps = null;
  if (value.steps != null) {
    if (!Array.isArray(value.steps)) return null;
    steps = value.steps.map(integer);
    if (steps.includes(null)) return null;
  }
  let cycleSteps = null;
  if (value.cycleSteps != null) {
    if (!Array.isArray(value.cycleSteps)) return null;
    const numbers = value.cycleSteps.map(integer);
    if (numbers.includes(null)) return null;
    cycleSteps = rowsOf(numbers);
    if (!cycleSteps) return null;
  }
  let device = null;
  if (value.device != null) {
    if (typeof value.device !== "string") return null;
    device = value.device;
  }
  if ("manual" in value && typeof value.manual !== "boolean") return null;
  return makeRecord({ id: value.id, start: value.start, seconds, cycles, planned, timing: value.timing, steps, cycleSteps,
    device, manual: value.manual ?? false });
}

/// One line of JSON, its fields in a fixed order.
export function recordJSON(record) {
  const fields = { id: record.id, start: record.start, seconds: record.seconds, cycles: record.cycles,
    planned: record.planned, timing: record.timing };
  if (record.steps) fields.steps = record.steps;
  if (record.cycleSteps) fields.cycleSteps = record.cycleSteps.flat();
  if (record.device != null) fields.device = record.device;
  if (record.manual) fields.manual = true;
  return JSON.stringify(fields);
}

export const isCompleted = (record) => record.cycles >= record.planned;

/// The seconds two practices share, each counted from its start for the time practiced.
export const overlap = (first, second) => Math.max(0,
  Math.min(first.time.instant + first.seconds, second.time.instant + second.seconds)
  - Math.max(first.time.instant, second.time.instant));

/// One person can't practice twice at once, so a new practice that shares more than this many seconds
/// with one already here is the same sitting kept twice: timed on one device, say, and added by hand
/// on another. A minute allows for start times kept to the second, or entered by hand to the minute.
export const OVERLAP_ALLOWANCE = 60;

const isOrdered = (first, second) => (first.time.instant !== second.time.instant
  ? first.time.instant < second.time.instant
  : first.id < second.id);
const compare = (first, second) => (isOrdered(first, second) ? -1 : isOrdered(second, first) ? 1 : 0);

/// Why a file couldn't be read: "unreadable" (not JSON, or not an object), "notABackup", or "newerVersion".
export class HistoryReadError extends Error {
  constructor(kind, version = null) {
    super(kind);
    this.kind = kind;
    this.version = version;
  }
}

/// Every practice kept on this device, oldest first, each once.
export class PracticeHistory {
  /// What a backup file says it is, and the newest layout this version reads.
  static format = "swadarshan-chakra-history";
  static version = 1;

  constructor(records = []) {
    this.records = [];
    this.merge(records);
  }

  get isEmpty() { return this.records.length === 0; }

  /// Saves the practice under way, replacing what was kept of it before.
  upsert(record) {
    this.records = this.records.filter((kept) => kept.id !== record.id);
    const position = this.records.findIndex((kept) => isOrdered(record, kept));
    this.records.splice(position === -1 ? this.records.length : position, 0, record);
  }

  /// Lets go of a practice that going back a step has left with no complete cycles. It returns
  /// under the same id once a cycle completes again.
  remove(id) {
    this.records = this.records.filter((kept) => kept.id !== id);
  }

  /// Adds practices this device doesn't have yet. A practice it has already is kept as it is, unless
  /// the other copy is the longer one: a practice saved partway and finished later.
  merge(incoming) { return this.#merge(incoming, false); }

  /// What Import backup does: merge(), but a new practice that overlaps one already here by more than
  /// OVERLAP_ALLOWANCE is left out, so the same sitting isn't counted twice. Reading a history keeps
  /// every practice in it, overlapping or not; only an import leaves any out.
  mergeBackup(incoming) { return this.#merge(incoming, true); }

  #merge(incoming, leavingOutOverlaps) {
    const result = { added: 0, updated: 0, unchanged: 0, overlapping: 0 };
    const index = new Map();
    this.records.forEach((record, position) => { if (!index.has(record.id)) index.set(record.id, position); });
    for (const record of incoming) {
      const position = index.get(record.id);
      if (position !== undefined) {
        if (record.seconds > this.records[position].seconds) {
          this.records[position] = record;
          result.updated += 1;
        } else {
          result.unchanged += 1;
        }
      } else if (leavingOutOverlaps && this.records.some((kept) => overlap(kept, record) > OVERLAP_ALLOWANCE)) {
        result.overlapping += 1;
      } else {
        index.set(record.id, this.records.length);
        this.records.push(record);
        result.added += 1;
      }
    }
    if (result.added + result.updated > 0) this.records.sort(compare);
    return result;
  }

  recordsOn(day) { return this.records.filter((record) => record.time.dayNumber === day); }

  /// The backup file, or the history kept in this browser: a small JSON document, one practice per line.
  document(exported = null) {
    const lines = ["{", `  "format": "${PracticeHistory.format}",`, `  "version": ${PracticeHistory.version},`,
      '  "app": "Swadarshan Chakra",'];
    if (exported) lines.push(`  "exported": "${practiceTimeText(exported)}",`);
    if (this.records.length === 0) {
      lines.push('  "practices": []');
    } else {
      lines.push('  "practices": [');
      this.records.forEach((record, index) => {
        lines.push(`    ${recordJSON(record)}${index === this.records.length - 1 ? "" : ","}`);
      });
      lines.push("  ]");
    }
    lines.push("}");
    return `${lines.join("\n")}\n`;
  }

  /// What a backup's file name should be: "Swadarshan Chakra backup 2026-11-18.json".
  static backupName(day) {
    const { year, month, day: date } = CivilDate.fromDayNumber(day);
    return `Swadarshan Chakra backup ${String(year).padStart(4, "0")}-${pad2(month)}-${pad2(date)}.json`;
  }

  /// Reads a backup or history file. Practices that can't be read are left out and counted.
  static read(text) {
    let object;
    try { object = JSON.parse(text); } catch { throw new HistoryReadError("unreadable"); }
    if (typeof object !== "object" || object === null || Array.isArray(object)) throw new HistoryReadError("unreadable");
    if (object.format !== PracticeHistory.format || !Array.isArray(object.practices)) {
      throw new HistoryReadError("notABackup");
    }
    if (integer(object.version) == null || object.version < 1) throw new HistoryReadError("notABackup");
    if (object.version > PracticeHistory.version) throw new HistoryReadError("newerVersion", object.version);
    const records = object.practices.map(recordFromJSON).filter(Boolean);
    return { history: new PracticeHistory(records), skipped: object.practices.length - records.length };
  }
}

/// What an import did, in a sentence or two (PracticeHistory.Merge.summary).
export function importSummary({ added, updated, unchanged, overlapping = 0 }, file, skipped) {
  const parts = [];
  if (added === 0 && updated === 0 && overlapping === 0) {
    parts.push(`Everything in “${file}” was already here.`);
  } else {
    if (added === 0 && updated === 0) parts.push(`Nothing was added from “${file}”.`);
    if (added > 0) parts.push(`Added ${HistoryText.count(added, "practice")} from “${file}”.`);
    if (updated > 0) parts.push(`Brought ${HistoryText.count(updated, "practice")} up to date${added > 0 ? "" : ` from “${file}”`}.`);
    if (unchanged > 0) parts.push(`${unchanged} ${unchanged === 1 ? "was" : "were"} already here.`);
  }
  if (overlapping > 0) {
    parts.push(overlapping === 1 ? "1 overlaps a practice already here and was left out."
      : `${overlapping} overlap practices already here and were left out.`);
  }
  if (skipped > 0) parts.push(`${skipped} couldn't be read and ${skipped === 1 ? "was" : "were"} left out.`);
  return parts.join(" ");
}

/// Why a file couldn't be imported (PracticeHistory.ReadError.message).
export function readErrorMessage(error, file) {
  if (error.kind === "notABackup") return `“${file}” isn't a Swadarshan Chakra backup.`;
  if (error.kind === "newerVersion") {
    return `“${file}” comes from a newer version of Swadarshan Chakra. Update this one to import it.`;
  }
  return `“${file}” couldn't be read. Choose a backup saved by Swadarshan Chakra.`;
}

// MARK: Insights (PracticeInsights.swift)

/// Parts of the day, by the hour a practice begins.
export const BANDS = ["lateNight", "earlyMorning", "morning", "afternoon", "evening", "night"];

export function bandOf(hour) {
  if (hour <= 3) return "lateNight";
  if (hour <= 6) return "earlyMorning";
  if (hour <= 11) return "morning";
  if (hour <= 16) return "afternoon";
  if (hour <= 20) return "evening";
  return "night";
}

const PHRASES = {
  lateNight: "late at night",
  earlyMorning: "in the early morning",
  morning: "in the morning",
  afternoon: "in the afternoon",
  evening: "in the evening",
  night: "at night",
};

const SUGGESTIONS = {
  earlyMorning: "Your early mornings are quiet. Amrit vela, before dawn, is a gentle time to begin.",
  morning: "Your mornings are quiet. A cycle before the day gets busy could set its tone.",
  afternoon: "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day.",
  evening: "Your evenings are quiet. A cycle as the day winds down could help you settle.",
  night: "Your nights are quiet. A cycle before sleep could close the day gently.",
  lateNight: "Your nights are quiet. A cycle before sleep could close the day gently.",
};

const emptyTotals = () => ({ seconds: 0, practices: 0, cycles: 0 });

/// What a chart shows (PracticeInsights.Measure): the time practiced, the cycles completed, or the pace, the
/// average time a cycle took. `title` and `help` are for the switch over the chart, `eyebrow` for the chart.
const measureOf = (title, words, help) => Object.freeze({ title, words, help, eyebrow: `Trend · ${words.toLowerCase()}` });
export const MEASURES = Object.freeze({
  time: measureOf("Time", "Time practiced", "Show the time practiced"),
  cycles: measureOf("Cycles", "Cycles completed", "Show the cycles completed"),
  pace: measureOf("Time per cycle", "Time per cycle", "Show the average time a cycle took"),
});

/// The unit of a chart's bars or places (PracticeInsights.Scale). `halfLife`: how soon the trend line forgets, in
/// days: a day counts half as much as one this much later; none is drawn over quarters or years. `current`: the
/// period under way.
const SCALES = {
  days: { unit: "day", halfLife: 4, memory: "four days", current: "Today" },
  weeks: { unit: "week", halfLife: 21, memory: "three weeks", current: "This week" },
  months: { unit: "month", halfLife: 91, memory: "three months", current: "This month" },
  quarters: { unit: "quarter" },
  years: { unit: "year" },
};

/// The Monday of a day's week.
const weekStart = (day) => day - ((CivilDate.weekday(day) - 1 + 7) % 7);

/// The first day of the period a day falls in, or of the one `offset` periods from it (PracticeInsights.start).
function startOf(scale, day, offset = 0) {
  if (scale === "days") return day + offset;
  if (scale === "weeks") return weekStart(day) + 7 * offset;
  const { year, month } = CivilDate.fromDayNumber(day);
  const months = { months: 1, quarters: 3, years: 12 }[scale];
  const index = (div(year * 12 + month - 1, months) + offset) * months;
  return CivilDate.dayNumber(div(index, 12), (index % 12) + 1, 1);
}

/// Under a chart, the date of the period that begins on `start`: the day and month of a day or a week; a month, or
/// the first of a quarter, with its year where one begins; or the year (Scale.tick).
function tickOf(scale, start, first) {
  const { year, month, day } = CivilDate.fromDayNumber(start);
  const name = HistoryText.months[month - 1].slice(0, 3);
  if (scale === "days" || scale === "weeks") return { main: String(day), sub: name };
  if (scale === "years") return { main: String(year), sub: "" };
  return { main: name, sub: first || month === 1 ? String(year) : "" };
}

/// "Wednesday, 18 November", "Week of 16 Nov", "November 2026", "Oct–Dec 2026", "2026" (Scale.period).
function periodOf(scale, start) {
  if (scale === "days") return HistoryText.dayTitle(start);
  if (scale === "weeks") return `Week of ${HistoryText.shortDate(start)}`;
  if (scale === "months") return HistoryText.monthTitle(start);
  const { year, month } = CivilDate.fromDayNumber(start);
  if (scale === "years") return String(year);
  return `${HistoryText.months[month - 1].slice(0, 3)}–${HistoryText.months[month + 1].slice(0, 3)} ${year}`;
}

/// The same in a sentence: "18 Nov", "the week of 16 Nov", "November", "Oct–Dec 2026", "2026"; a month of another
/// year than today's names it (Scale.name).
function nameOf(scale, start, today) {
  if (scale === "days") return HistoryText.shortDate(start);
  if (scale === "weeks") return `the week of ${HistoryText.shortDate(start)}`;
  if (scale !== "months") return periodOf(scale, start);
  const { year, month } = CivilDate.fromDayNumber(start);
  return year === CivilDate.fromDayNumber(today).year ? HistoryText.months[month - 1] : HistoryText.monthTitle(start);
}

/// "on 18 Nov", "in the week of 16 Nov", "in November" (Scale.when).
const whenOf = (scale, start, today) => `${scale === "days" ? "on" : "in"} ${nameOf(scale, start, today)}`;

/// What a chart covers (PracticeInsights.Span): the last seven days, weeks or months, or a longer run of each.
/// The history opens on the first. `ago`: when the chart began, after a number.
const spanOf = (id, scale, count, ago) => Object.freeze({
  id, scale, count, ago, title: `Last ${count} ${scale}`,
});
export const SPANS = Object.freeze([
  spanOf("7-days", "days", 7, "a week ago"),
  spanOf("30-days", "days", 30, "a month ago"),
  spanOf("7-weeks", "weeks", 7, "seven weeks ago"),
  spanOf("12-weeks", "weeks", 12, "twelve weeks ago"),
  spanOf("7-months", "months", 7, "seven months ago"),
  spanOf("12-months", "months", 12, "a year ago"),
]);

/// What the trend card's drop-down offers (PracticeInsights.Chart): the charts of days, weeks and months, and the
/// running totals, each part under its heading.
export const CHARTS = Object.freeze([
  { title: "Trend", charts: SPANS },
  { title: "Running totals", charts: Object.freeze([{ id: "this-month", title: "This month and last" }, { id: "lifetime", title: "Lifetime" }]) },
]);

/// Its time in seconds, or its cycles (Totals.amount).
const amountOf = (totals, measure) => (measure === "cycles" ? totals.cycles : totals.seconds);

/// The trend line at one moment, { seconds, cycles } scaled to a whole day, week or month; its value for a
/// measure, or null when there's none.
function levelValue(level, measure) {
  if (level == null) return null;
  if (measure !== "pace") return level[measure === "time" ? "seconds" : "cycles"];
  return level.cycles > 0 ? level.seconds / level.cycles : null;
}

/// One chart (PracticeInsights.Series): each day, week or month of its span, oldest first, the last being
/// today, this week or this month; with its time, cycles and practices, and the trend line over them.
/// `measure` is one of MEASURES.
export class PracticeSeries {
  constructor({ span, starts, seconds, cycles, practices, counted, levels, before }) {
    /// One of SPANS.
    this.span = span;
    this.scale = span.scale;
    /// The first day of each period.
    this.starts = starts;
    this.seconds = seconds;
    this.cycles = cycles;
    this.practices = practices;
    /// The periods an average and the count practiced are taken over: all of them, or those since the one
    /// with the first practice.
    this.counted = counted;
    /// The trend line at the end of each period, level with its bar. The period under way is read as of
    /// today, at the pace it's going, so the line doesn't drop just because the period isn't over. Null
    /// before the first practice.
    this.levels = levels;
    /// Where the line stood as the chart began, at the end of the period before its first.
    this.before = before;
  }

  /// The bars. A period without a cycle has no pace, and shows as 0.
  values(measure) {
    if (measure === "time") return this.seconds;
    if (measure === "cycles") return this.cycles;
    return this.seconds.map((seconds, index) => {
      const cycles = this.cycles[index];
      return cycles > 0 ? div(2 * seconds + cycles, 2 * cycles) : 0;
    });
  }

  trendLine(measure) { return this.levels.map((level) => levelValue(level, measure)); }

  total(measure) { return this.values(measure).reduce((sum, value) => sum + value, 0); }
  best(measure) { return Math.max(0, ...this.values(measure)); }
  /// The top of the chart: its tallest bar, or the trend line where that's higher.
  top(measure) { return Math.max(1, this.best(measure), ...this.trendLine(measure).filter((level) => level != null)); }
  /// Periods with a practice begun in them.
  get practiced() { return this.practices.filter((count) => count > 0).length; }

  get #unit() { return SCALES[this.scale].unit; }
  get #length() { return `the last ${this.span.count} ${this.scale}`; }

  /// Under each bar, its date: in a week, the weekday and the date; over 30 days, the day's number, with its
  /// month where one begins; the day and month a week begins; a month, with its year where one begins.
  tick(index) {
    const start = this.starts[index];
    if (this.span.id === "7-days") {
      const weekday = HistoryText.weekdays[CivilDate.weekday(start)].slice(0, 3);
      return { main: index === this.starts.length - 1 ? SCALES.days.current : weekday, sub: HistoryText.shortDate(start) };
    }
    const { main, sub } = tickOf(this.scale, start, index === 0);
    return { main, sub: this.scale !== "days" || index === 0 || main === "1" ? sub : "" };
  }

  /// Under its date, what the bar comes to, in the calendar's short form: "3h55", "24", "5:12"; empty for none.
  /// Thirty days have no room for it, and have the calendar.
  figure(index, measure) {
    const value = this.values(measure)[index];
    if (this.span.id === "30-days" || value <= 0) return "";
    if (measure === "time") return HistoryText.compact(value);
    return measure === "cycles" ? String(value) : TimeText.brief(value);
  }

  /// One bar's period: "Wednesday, 18 November", "Week of 16 Nov", "November 2026".
  period(index) { return periodOf(this.scale, this.starts[index]); }

  /// "45 min", "3 cycles", or "5:12 a cycle".
  static amount(value, measure) {
    if (measure === "time") return HistoryText.minutes(value);
    if (measure === "cycles") return HistoryText.count(value, "cycle");
    return value > 0 ? `${TimeText.brief(value)} a cycle` : "no cycles";
  }

  /// One bar, for screen readers: "Wednesday, 18 November: 45 min".
  bar(index, measure) { return `${this.period(index)}: ${PracticeSeries.amount(this.values(measure)[index], measure)}`; }

  /// One bar's tooltip: the bar, then where the trend line is.
  tooltip(index, measure) {
    const level = levelValue(this.levels[index], measure);
    return level == null ? this.bar(index, measure) : `${this.bar(index, measure)}\nTrend: ${this.#trendAmount(level, measure)}`;
  }

  /// The chart for screen readers: what it shows, then each bar, oldest first.
  spoken(measure) {
    return `${MEASURES[measure].words} each ${this.#unit}, ${this.#length}, oldest first: `
      + this.starts.map((_, index) => this.bar(index, measure)).join("; ");
  }

  // MARK: The trend

  /// Whether the trend line rises over the chart, or eases off, or holds within a twentieth: "rising", "steady",
  /// "easing", "beginning" or "resting".
  trend(measure) {
    const now = levelValue(this.levels.at(-1), measure);
    if (now == null || this.total(measure === "time" ? "time" : "cycles") === 0) return "resting";
    const reference = this.#reference(measure);
    if (reference == null) return "beginning";
    if (Math.abs(now - reference.level) <= reference.level * 0.05) return "steady";
    return now > reference.level ? "rising" : "easing";
  }

  /// What the line now is compared with, { level, index }: where it stood as the chart began, with no index.
  /// When practice began after that, its own beginning, once there's enough of it: from the first week or month
  /// of practice, two of them on; or from the fourth day, a week on, as a first day is never an empty one.
  #reference(measure) {
    const before = levelValue(this.before, measure);
    if (before != null) return { level: before, index: null };
    const line = this.trendLine(measure);
    const first = line.findIndex((level) => level != null);
    if (first < 0) return null;
    const index = first + (this.scale === "days" ? 3 : 0);
    if (line.length - 1 - index < (this.scale === "days" ? 7 : 2) || line[index] == null) return null;
    return { level: line[index], index };
  }

  trendTitle(measure) {
    const pace = measure === "pace";
    return { rising: pace ? "Lengthening" : "Rising", steady: "Steady", easing: pace ? "Shortening" : "Easing off",
      beginning: "Beginning", resting: "Resting" }[this.trend(measure)];
  }

  /// Where the trend line is now, and where it was: "43 min a day, up from 35 min a week ago."
  trendDetail(measure) {
    const trend = this.trend(measure);
    if (trend === "resting") {
      return `${measure === "time" ? "No practice" : "No cycles completed"} in ${this.#length}. A single cycle begins again.`;
    }
    const amount = this.#trendAmount(levelValue(this.levels.at(-1), measure), measure);
    if (trend === "beginning") return `${amount} so far. Keep going, and your trend will show here.`;
    const { level, index } = this.#reference(measure);
    let when = this.span.ago;
    if (index != null) {
      const start = this.starts[index];
      when = whenOf(this.scale, start, start);
    }
    if (trend === "steady") return `About ${amount}, much as it was ${when}.`;
    // The unit's been said already: "6.2 cycles a week, up from 2.8 seven weeks ago".
    const was = measure === "cycles" ? HistoryText.decimal(Math.round(level * 10)) : this.#trendFigure(level, measure);
    return `${amount}, ${trend === "rising" ? "up" : "down"} from ${was} ${when}.`;
  }

  /// What the trend line is, for its key's tooltip.
  get trendHelp() {
    return `The trend line: a running average that counts recent days most. A day counts half as much as one ${SCALES[this.scale].memory} later.`;
  }

  /// "45 min a day", "3.4 cycles a week", "5:12 a cycle".
  #trendAmount(level, measure) { return `${this.#trendFigure(level, measure)} a ${measure === "pace" ? "cycle" : this.#unit}`; }

  #trendFigure(level, measure) {
    if (measure === "time") return HistoryText.minutes(Math.round(level));
    if (measure === "cycles") return HistoryText.cycles(Math.round(level * 10));
    return TimeText.brief(Math.round(level));
  }

  // MARK: Numbers

  /// The four numbers beside the chart, each { title, value, help }: the total, the average, the best period,
  /// and the periods practiced; for the pace, its average, this period's, and its longest and shortest.
  summary(measure) {
    if (measure === "pace") return this.#paceSummary;
    const unit = this.#unit;
    const Unit = `${unit[0].toUpperCase()}${unit.slice(1)}`;
    const best = this.best(measure);
    return [
      { title: "Total", value: PracticeSeries.amount(this.total(measure), measure), help: `${MEASURES[measure].words} in ${this.#length}` },
      { title: `Average a ${unit}`, value: this.average(measure), help: `The total divided by ${this.countedNote}` },
      { title: `Best ${unit}`, value: best > 0 ? PracticeSeries.amount(best, measure) : "—", help: `The most in one ${unit} of ${this.#length}` },
      { title: `${Unit}s practiced`, value: this.counted > 0 ? `${this.practiced} of ${this.counted}` : "—",
        help: `${Unit}s with a practice, of ${this.countedNote}` },
    ];
  }

  get #paceSummary() {
    const values = this.values("pace");
    const some = values.filter((value) => value > 0);
    const [longest, shortest] = some.length ? [Math.max(...some), Math.min(...some)] : [0, 0];
    const cycles = this.total("cycles");
    const { current } = SCALES[this.scale];
    const pace = (value) => (value > 0 ? TimeText.brief(value) : "—");
    const when = (value, word) => (value > 0 ? `${this.period(values.lastIndexOf(value))}: the ${word} cycles, on average`
      : `No cycles in ${this.#length}`);
    return [
      { title: "Average", value: pace(cycles > 0 ? div(2 * this.total("time") + cycles, 2 * cycles) : 0),
        help: `The time practiced in ${this.#length}, divided by its cycles` },
      { title: current, value: pace(values.at(-1)), help: `The time practiced ${current.toLowerCase()}, divided by its cycles` },
      { title: "Longest", value: pace(longest), help: when(longest, "longest") },
      { title: "Shortest", value: pace(shortest), help: when(shortest, "shortest") },
    ];
  }

  /// The total over the periods counted, to the minute, or to a tenth of a cycle.
  average(measure) {
    const counted = this.counted;
    if (counted <= 0) return "—";
    const total = this.total(measure);
    if (measure === "time") return HistoryText.minutes(div(2 * total + counted, 2 * counted));
    return HistoryText.cycles(div(20 * total + counted, 2 * counted));
  }

  /// What the average and the count practiced are taken over.
  get countedNote() {
    return this.counted === this.starts.length
      ? `the ${HistoryText.count(this.counted, this.#unit)} shown`
      : `the ${HistoryText.count(this.counted, this.#unit)} since your first practice`;
  }
}

/// Where the time of the last 30 days went (PracticeInsights.StepTimes): the time in each of the five steps,
/// all cycles whose step times were kept together. `untimed`: the cycles with only a total time, added by
/// hand, say.
export class StepTimes {
  constructor(seconds, cycles, untimed) {
    this.seconds = seconds;
    this.cycles = cycles;
    this.untimed = untimed;
    this.total = seconds.reduce((sum, value) => sum + value, 0);
  }

  get isEmpty() { return this.cycles === 0 || this.total === 0; }

  /// A step's average time in a cycle: "1:02".
  average(step) { return this.cycles > 0 ? TimeText.brief(div(2 * this.seconds[step] + this.cycles, 2 * this.cycles)) : "—"; }

  /// A step's share of the time: "21%".
  share(step) { return this.total > 0 ? `${div(200 * this.seconds[step] + this.total, 2 * this.total)}%` : "—"; }

  /// A step's bar, against the longest step's, 0 to 1.
  length(step) {
    const longest = Math.max(...this.seconds);
    return longest > 0 ? this.seconds[step] / longest : 0;
  }

  /// What the bars say, in a sentence or two. Steps within a twentieth of each other are about equal.
  get note() {
    if (this.isEmpty) return "Finish a cycle in the app, and how you spend it will show here.";
    const most = Math.max(...this.seconds);
    const least = Math.min(...this.seconds);
    const cycle = `A cycle takes ${TimeText.brief(div(2 * this.total + this.cycles, 2 * this.cycles))} on average`;
    if ((most - least) * 20 <= most) return `${cycle}, shared about equally by its five steps.`;
    return `${cycle}. Step ${this.seconds.indexOf(most) + 1} gets the most of it, step ${this.seconds.indexOf(least) + 1} the least.`;
  }

  /// The cycles the averages are from.
  get source() {
    const counted = `Averages over ${HistoryText.count(this.cycles, "cycle")}`;
    return this.untimed === 0 ? `${counted}.` : `${counted}; ${this.untimed} more had no step times.`;
  }
}

// MARK: Running totals (RunningTotals.swift)

/// The running total at the end of each of these days (PracticeInsights.adding).
function adding(days, from, through) {
  const sum = emptyTotals();
  return Array.from({ length: Math.max(0, through - from + 1) }, (_, index) => {
    const totals = days.get(from + index);
    if (totals) for (const field of Object.keys(sum)) sum[field] += totals[field];
    return { ...sum };
  });
}

/// A line through each day's total, from nothing: only the days where it bends, and its ends. Points are { x,
/// value }, x from 0 to 1 along the chart (PracticeInsights.line).
function lineThrough(start, totals, measure, at) {
  const values = totals.map((day) => amountOf(day, measure));
  const bends = values.flatMap((value, index) => (index === 0 || index === values.length - 1
    || values[index - 1] !== value || value !== values[index + 1] ? [{ x: at(index), value }] : []));
  return [{ x: start, value: 0 }, ...bends];
}

/// A chart whose lines only ever rise, as practice adds up day by day: this month's beside last month's
/// (MonthComparison), or all practice so far (Lifetime). The trend card shows either in place of its bars.
class RunningTotals {
  /// The top of the chart: the most any of its lines reaches.
  top(measure) { return Math.max(1, ...this.lines(measure).flat().map((point) => point.value)); }

  /// Round amounts to rule the chart at, no more than four, each { value, label }: every 30 min, say, or every 50 cycles.
  rules(measure) {
    const top = this.top(measure);
    const fits = (step) => div(top, step) <= 4;
    let step = measure === "time" ? [60, 120, 300, 600, 900, 1800].find(fits) : undefined;
    for (let unit = measure === "time" ? 3600 : 1; step == null; unit *= 10) step = [unit, 2 * unit, 5 * unit].find(fits);
    return Array.from({ length: div(top, step) }, (_, index) => {
      const value = step * (index + 1);
      return { value, label: PracticeSeries.amount(value, measure) };
    });
  }
}

/// This month's practice so far beside last month's, each adding up day by day, to show whether there's more of it
/// than there was by the same day.
export class MonthComparison extends RunningTotals {
  constructor(days, today, firstDay) {
    super();
    this.today = today;
    /// The first day of this month, and of last month.
    this.start = startOf("months", today);
    this.lastStart = startOf("months", today, -1);
    /// The days in this month.
    this.length = startOf("months", today, 1) - this.start;
    /// The running total at the end of each day of this month so far. Today counts once there's a practice in it,
    /// as it isn't over.
    const through = days.has(today) ? today : today - 1;
    this.now = adding(days, this.start, through);
    /// The same for every day of last month.
    this.last = adding(days, this.lastStart, this.start - 1);
    /// This month's days with a practice, and the days so far, from the first practice when that was this month.
    this.practiced = Array.from({ length: today - this.start + 1 }, (_, index) => this.start + index).filter((day) => days.has(day)).length;
    this.counted = Math.max(0, through - Math.max(this.start, firstDay ?? this.start) + 1);
    /// Practice began this month, so there's no month to compare it with.
    this.isFirst = firstDay != null && firstDay >= this.start && firstDay <= today;
  }

  /// The day of last month this one is compared with: as many days in, or its last.
  get #day() { return Math.min(Math.max(this.now.length, 1), this.last.length); }
  get #total() { return this.now.at(-1) ?? emptyTotals(); }
  get #then() { return this.last[this.#day - 1]; }
  get #lastTotal() { return this.last.at(-1); }
  get #month() { return HistoryText.months[CivilDate.fromDayNumber(this.start).month - 1]; }
  get #lastMonth() { return HistoryText.months[CivilDate.fromDayNumber(this.lastStart).month - 1]; }

  /// How much more there is than by the same day last month, in cycles or in whole minutes, as the words have
  /// them; less than nothing when there's less.
  #lead(measure) {
    const shown = (totals) => (measure === "cycles" ? totals.cycles : Math.round(totals.seconds / 60));
    return shown(this.#total) - shown(this.#then);
  }

  /// The places along the chart, each with a date under it and a tooltip, and the one under way.
  get places() { return Math.max(this.length, this.last.length); }
  get current() { return this.today - this.start; }
  /// What each line is, when there's more than one.
  get names() { return this.isFirst ? [this.#month] : [this.#month, this.#lastMonth]; }

  /// The lines, the one that's growing first.
  lines(measure) {
    return (this.isFirst ? [this.now] : [this.now, this.last])
      .map((totals) => lineThrough(0, totals, measure, (index) => (index + 0.5) / this.places));
  }

  tick(place) { return { main: String(place + 1), sub: "" }; }

  /// One place's tooltip; empty where no line has reached.
  tooltip(place, measure) {
    return [[this.now, this.#month], [this.isFirst ? [] : this.last, this.#lastMonth]].filter(([totals]) => place < totals.length)
      .map(([totals, month]) => `By ${place + 1} ${month}: ${PracticeSeries.amount(amountOf(totals[place], measure), measure)}`).join("\n");
  }

  eyebrow(measure) { return `This month and last · ${MEASURES[measure].words.toLowerCase()}`; }

  /// Rising when it's ahead of last month by the same day, easing when it's behind.
  trend(measure) {
    if (amountOf(this.#total, measure) === 0 && amountOf(this.#lastTotal, measure) === 0) return "resting";
    if (this.isFirst || this.now.length === 0) return "beginning";
    const lead = this.#lead(measure);
    return lead === 0 ? "steady" : lead > 0 ? "rising" : "easing";
  }

  /// "1 hr 10 min ahead", "3 cycles behind", "Level with last month"
  title(measure) {
    const lead = Math.abs(this.#lead(measure));
    const amount = PracticeSeries.amount(measure === "cycles" ? lead : lead * 60, measure);
    return { rising: `${amount} ahead`, steady: "Level with last month", easing: `${amount} behind`,
      beginning: this.isFirst ? "Your first month" : "A new month", resting: "Resting" }[this.trend(measure)];
  }

  /// "5 hr 30 min so far in November, against 4 hr 20 min by 18 October."
  detail(measure) {
    const amount = (totals) => PracticeSeries.amount(amountOf(totals, measure), measure);
    const trend = this.trend(measure);
    if (trend === "resting") {
      return `${measure === "time" ? "No practice" : "No cycles completed"} this month or last. A single cycle begins again.`;
    }
    if (trend === "beginning") {
      return this.isFirst ? `${amount(this.#total)} so far. From next month, the two will show side by side.`
        : `${this.#lastMonth} came to ${amount(this.#lastTotal)}. Your next cycle begins ${this.#month}.`;
    }
    return `${amount(this.#total)} so far in ${this.#month}, against ${amountOf(this.#then, measure) === 0 ? "none" : amount(this.#then)} `
      + (this.now.length >= this.last.length ? `in all of ${this.#lastMonth}.` : `by ${this.#day} ${this.#lastMonth}.`);
  }

  /// The four numbers beside the chart, each { title, value, help }.
  summary(measure) {
    const { words } = MEASURES[measure];
    const amount = (totals) => (this.isFirst ? "—" : PracticeSeries.amount(amountOf(totals, measure), measure));
    return [
      { title: `${this.#month} so far`, value: PracticeSeries.amount(amountOf(this.#total, measure), measure), help: `${words} since 1 ${this.#month}` },
      { title: `By ${this.#day} ${this.#lastMonth}`, value: amount(this.#then), help: `${words} last month by the same day` },
      { title: `All of ${this.#lastMonth}`, value: amount(this.#lastTotal), help: `${words} in the whole of last month` },
      { title: "Days practiced", value: this.counted > 0 ? `${this.practiced} of ${this.counted}` : "—",
        help: `Days with a practice this month, of the ${HistoryText.count(this.counted, "day")} ${this.isFirst ? "since your first" : "so far"}` },
    ];
  }

  /// The chart for screen readers.
  spoken(measure) {
    return `${MEASURES[measure].words}, adding up day by day. `
      + this.summary(measure).slice(0, this.isFirst ? 1 : 3).map(({ title, value }) => `${title}: ${value}`).join("; ");
  }
}

/// Days cut into a chart's places: one for each day for up to two weeks, then for each week, month, quarter or year,
/// whichever is the first to make no more than fourteen.
export class Timeline {
  constructor(first, last) {
    for (const scale of Object.keys(SCALES)) {
      this.scale = scale;
      /// The first day of each period, then the day after the last one.
      this.bounds = [startOf(scale, first)];
      while (this.bounds.at(-1) <= last && (this.bounds.length <= 14 || scale === "years")) {
        this.bounds.push(startOf(scale, this.bounds.at(-1), 1));
      }
      if (this.bounds.at(-1) > last) break;
    }
  }

  get count() { return this.bounds.length - 1; }

  /// The period a day falls in.
  place(day) { return Math.max(0, this.bounds.filter((start, index) => index < this.count && start <= day).length - 1); }

  /// How far along the chart a day begins, or, with `share`, how far through it.
  position(day, share = 0) {
    const place = this.place(day);
    const [start, end] = this.bounds.slice(place, place + 2);
    return (place + (day - start + share) / (end - start)) / this.count;
  }

  /// The date under a place, in its shortest form.
  tick(place) { return tickOf(this.scale, this.bounds[place], place === 0); }

  /// "day by day", "week by week"
  get pace() { return `${SCALES[this.scale].unit} by ${SCALES[this.scale].unit}`; }
}

/// All practice so far, adding up day by day since the first.
export class Lifetime extends RunningTotals {
  constructor(days, today, firstDay) {
    super();
    /// The day of the first practice.
    this.first = Math.min(firstDay ?? today, today);
    this.timeline = new Timeline(this.first, today);
    /// The running total at the end of each day, from the first practice's through today.
    this.totals = adding(days, this.first, today);
    /// Days with a practice.
    this.practiced = [...days.keys()].filter((day) => day <= today).length;
    /// The last 30 days'.
    this.recent = adding(days, today - 29, today).at(-1);
  }

  get #total() { return this.totals.at(-1); }

  /// The total by the end of a period, and what the period added to it.
  #period(place, measure) {
    const through = (day) => (day < this.first ? 0
      : amountOf(this.totals[Math.min(day - this.first, this.totals.length - 1)], measure));
    const total = through(this.timeline.bounds[place + 1] - 1);
    return { total, added: total - through(this.timeline.bounds[place] - 1) };
  }

  get places() { return this.timeline.count; }
  get current() { return this.timeline.count - 1; }
  get names() { return []; }

  lines(measure) {
    return [lineThrough(this.timeline.position(this.first), this.totals, measure, (index) => this.timeline.position(this.first + index, 0.5))];
  }

  tick(place) { return this.timeline.tick(place); }

  tooltip(place, measure) {
    const { total, added } = this.#period(place, measure);
    return `${periodOf(this.timeline.scale, this.timeline.bounds[place])}: ${PracticeSeries.amount(added, measure)}\n`
      + `In all ${place === this.current ? "so far" : "by then"}: ${PracticeSeries.amount(total, measure)}`;
  }

  eyebrow(measure) { return `Lifetime · ${MEASURES[measure].words.toLowerCase()}`; }

  trend(measure) { return amountOf(this.#total, measure) > 0 ? "rising" : "resting"; }

  /// All of it: "26 hr 40 min", "302 cycles"
  title(measure) { return this.trend(measure) === "resting" ? "Resting" : PracticeSeries.amount(amountOf(this.#total, measure), measure); }

  detail(measure) {
    if (this.trend(measure) === "resting") {
      return `${measure === "time" ? "No practice" : "No cycles completed"} yet. A single cycle begins it.`;
    }
    return `Since ${HistoryText.date(this.first)}: ${HistoryText.count(this.#total.practices, "practice")} on ${HistoryText.count(this.practiced, "day")}.`;
  }

  summary(measure) {
    const { practices, cycles, seconds } = this.#total;
    const average = measure === "cycles" ? HistoryText.cycles(practices > 0 ? div(20 * cycles + practices, 2 * practices) : 0)
      : HistoryText.minutes(practices > 0 ? div(2 * seconds + practices, 2 * practices) : 0);
    return [
      { title: "Last 30 days", value: PracticeSeries.amount(amountOf(this.recent, measure), measure), help: `${MEASURES[measure].words} in the last 30 days` },
      { title: "Average sitting", value: practices > 0 ? average : "—", help: "The total divided by the practices" },
      { title: "Practices", value: HistoryText.grouped(practices), help: `Practices since ${HistoryText.date(this.first)}` },
      { title: "Days practiced", value: practices > 0 ? `${HistoryText.grouped(this.practiced)} of ${HistoryText.grouped(this.totals.length)}` : "—",
        help: `Days with a practice, of the ${HistoryText.count(this.totals.length, "day")} since your first` },
    ];
  }

  spoken(measure) {
    return `${MEASURES[measure].words} in all, ${this.timeline.pace}, oldest first: ` + Array.from({ length: this.places }, (_, place) =>
      `${periodOf(this.timeline.scale, this.timeline.bounds[place])}: ${PracticeSeries.amount(this.#period(place, measure).total, measure)}`).join("; ");
  }
}

// MARK: Habits (PracticeHabits.swift)

/// One month of the calendar's year (PracticeInsights.Month): its first day, its days, its totals, and its days with
/// a practice.
export class Month {
  constructor(start, length, totals, practiced) {
    this.start = start;
    this.length = length;
    this.totals = totals;
    this.practiced = practiced;
  }

  /// "Nov"; "Jan 2027" where a year begins, or a page does.
  name(first) {
    const { main, sub } = tickOf("months", this.start, first);
    return sub ? `${main} ${sub}` : main;
  }

  /// What it comes to, in the calendar's short form: "5h12", "42"; empty for none.
  figure(measure) {
    if (measure !== "cycles") return HistoryText.compact(this.totals.seconds);
    return this.totals.cycles > 0 ? HistoryText.grouped(this.totals.cycles) : "";
  }

  /// "November 2026: 5 hr 12 min, 42 cycles, 18 days practiced"
  get spoken() {
    const title = HistoryText.monthTitle(this.start);
    if (this.practiced === 0) return `${title}: no practice`;
    return `${title}: ${HistoryText.minutes(this.totals.seconds)}, ${HistoryText.count(this.totals.cycles, "cycle")}, ${HistoryText.count(this.practiced, "day")} practiced`;
  }
}

/// The parts of the day as the list has them, from before dawn round to midnight and past it (Band.fromDawn).
export const DAY_PARTS = Object.freeze({
  earlyMorning: { title: "Early morning", hours: "4–7 am" },
  morning: { title: "Morning", hours: "7 am–noon" },
  afternoon: { title: "Afternoon", hours: "noon–5 pm" },
  evening: { title: "Evening", hours: "5–9 pm" },
  night: { title: "Night", hours: "9 pm–midnight" },
  lateNight: { title: "Late night", hours: "midnight–4 am" },
});

/// How long sittings run in each part of the day, over the last twelve weeks (PracticeInsights.Sittings).
export class Sittings {
  /// A part of the day is compared once it has this many sittings: one long one doesn't make a habit.
  static enough = 3;

  /// `totals`: the practices begun in each part of the day, by its name: their time, count and cycles.
  constructor(totals) { this.totals = totals; }

  /// Its average sitting, in seconds; null without one.
  average(band) {
    const { seconds, practices } = this.totals[band];
    return practices > 0 ? div(2 * seconds + practices, 2 * practices) : null;
  }

  /// "32 min", or "—"
  value(band) { return this.average(band) == null ? "—" : HistoryText.minutes(this.average(band)); }

  /// "14 sittings"; empty for none.
  count(band) { return this.totals[band].practices > 0 ? HistoryText.count(this.totals[band].practices, "sitting") : ""; }

  /// Its bar, against the longest, 0 to 1.
  length(band) {
    const longest = Math.max(...BANDS.map((other) => this.average(other) ?? 0));
    return longest > 0 ? (this.average(band) ?? 0) / longest : 0;
  }

  /// The parts of the day with enough sittings, and which of them have the longest and the shortest.
  get #compared() { return Object.keys(DAY_PARTS).filter((band) => this.totals[band].practices >= Sittings.enough); }
  get #most() { return this.#compared.reduce((most, band) => (most != null && this.average(band) <= this.average(most) ? most : band), null); }
  get #least() { return this.#compared.reduce((least, band) => (least != null && this.average(band) >= this.average(least) ? least : band), null); }

  /// The part of the day with the longest sittings; null until two can be compared, or when they're within a
  /// twentieth of each other.
  get longest() {
    const [most, least] = [this.#most, this.#least];
    return most != null && (this.average(most) - this.average(least)) * 20 > this.average(most) ? most : null;
  }

  /// What the bars say: "You sit longest in the early morning: 32 min on average, against 18 min in the evening."
  get note() {
    const [most, least] = [this.#most, this.#least];
    if (most == null) return "Practice a few more times, and when you sit longest will show here.";
    if (this.#compared.length === 1) return `You sit ${this.value(most)} on average ${PHRASES[most]}.`;
    if (this.longest == null) return `You sit about as long whatever the time of day, ${this.value(most)} on average.`;
    return `You sit longest ${PHRASES[most]}: ${this.value(most)} on average, against ${this.value(least)} ${PHRASES[least]}.`;
  }

  /// The sittings the averages are from.
  get source() {
    const count = BANDS.reduce((sum, band) => sum + this.totals[band].practices, 0);
    return `Averages over ${HistoryText.count(count, "sitting")}, by when each began.`;
  }

  /// One row, for its tooltip and screen readers: "Early morning, 4–7 am: 32 min on average over 14 sittings"
  spoken(band) {
    const { title, hours } = DAY_PARTS[band];
    return `${title}, ${hours}: ${this.average(band) == null ? "no practice" : `${this.value(band)} on average over ${this.count(band)}`}`;
  }
}

/// Each step's average time in a cycle, period by period since the first practice whose step times were kept
/// (PracticeInsights.StepTrend).
export class StepTrend {
  constructor(records, today) {
    this.today = today;
    const timed = records.filter((record) => record.steps && record.cycles > 0 && record.time.dayNumber <= today);
    this.timeline = new Timeline(timed.reduce((first, record) => Math.min(first, record.time.dayNumber), today), today);
    /// Each period's time in each of the five steps, over its cycles whose step times were kept.
    this.seconds = Array.from({ length: this.timeline.count }, () => STAGES.map(() => 0));
    this.cycles = Array(this.timeline.count).fill(0);
    for (const record of timed) {
      const place = this.timeline.place(record.time.dayNumber);
      this.cycles[place] += record.cycles;
      record.steps.forEach((time, step) => { this.seconds[place][step] += time; });
    }
    /// The periods with a cycle in them.
    this.known = this.cycles.flatMap((cycles, place) => (cycles > 0 ? [place] : []));
  }

  get isEmpty() { return this.known.length === 0; }
  /// "August"; and "in November", "on 18 Nov"
  get #first() { return nameOf(this.timeline.scale, this.timeline.bounds[this.known[0]], this.today); }
  get #last() { return whenOf(this.timeline.scale, this.timeline.bounds[this.known.at(-1)], this.today); }

  /// A step's average in one period, in seconds; null without a cycle.
  average(step, place) {
    const cycles = this.cycles[place];
    return cycles > 0 ? div(2 * this.seconds[place][step] + cycles, 2 * cycles) : null;
  }

  /// A step's averages, the first period's to the last's.
  #averages(step) { return this.known.map((place) => this.average(step, place)); }
  #change(step) { return this.#averages(step).at(-1) - this.#averages(step)[0]; }

  /// A step's average now: "1:02".
  now(step) { return this.isEmpty ? "—" : TimeText.brief(this.#averages(step).at(-1)); }

  /// And how that's changed since the first: "+0:18", "−0:04", "same".
  difference(step) {
    if (this.known.length < 2) return "";
    const change = this.#change(step);
    return change === 0 ? "same" : `${change > 0 ? "+" : "−"}${TimeText.brief(Math.abs(change))}`;
  }

  /// A step's line, { x, y } from 0 to 1: how far along the chart each period is, and how high. Every step's is drawn
  /// to one scale, about its own middle, so the one that changed most is the one that moves most; a change of less
  /// than a tenth of the longest step stays small.
  line(step) {
    if (this.isEmpty) return [];
    const all = STAGES.map((_, index) => this.#averages(index));
    const reach = Math.max(1, ...all.map((values) => Math.max(...values) - Math.min(...values)), Math.max(...all.flat()) / 10);
    const middle = (Math.max(...all[step]) + Math.min(...all[step])) / 2;
    return this.known.map((place, index) => ({ x: (place + 0.5) / this.timeline.count, y: 0.5 + (all[step][index] - middle) / reach }));
  }

  /// Which step has grown the most, or else shortened the most, or that they all have, each by at least half as much;
  /// a twentieth either way is much the same.
  get note() {
    if (this.isEmpty) return "Finish a cycle in the app, and how you spend it will show here.";
    if (this.known.length < 2) {
      return `This is your first ${SCALES[this.timeline.scale].unit} of step times. From the next, how each step changes will show here.`;
    }
    const changes = STAGES.map((_, step) => this.#change(step));
    const told = (step, verb) =>
      `Step ${step + 1} has ${verb} the most since ${this.#first}: ${TimeText.brief(this.#averages(step)[0])} to ${this.now(step)} a cycle.`;
    const cycle = (place) => TimeText.brief(div(2 * this.seconds[place].reduce((sum, time) => sum + time, 0) + this.cycles[place], 2 * this.cycles[place]));
    const whole = `since ${this.#first}: a cycle took ${cycle(this.known[0])} then, and ${cycle(this.known.at(-1))} ${this.#last}.`;
    const matters = (step) => Math.abs(changes[step]) * 20 > this.#averages(step)[0];
    const [most, least] = [Math.max(...changes), Math.min(...changes)];
    if (most > 0 && matters(changes.indexOf(most))) return least * 2 >= most ? `Every step has grown ${whole}` : told(changes.indexOf(most), "grown");
    if (least < 0 && matters(changes.indexOf(least))) return most * 2 <= least ? `Every step has shortened ${whole}` : told(changes.indexOf(least), "shortened");
    return `Much the same ${whole}`;
  }

  /// What the numbers at the end of each row are.
  get source() {
    return this.known.length < 2 ? `Average times ${this.#last}.` : `Average times ${this.#last}, and the change since ${this.#first}.`;
  }

  /// One place on a step's line: "November 2026: 1:02 a cycle"
  tooltip(step, place) {
    const average = this.average(step, place);
    return `${periodOf(this.timeline.scale, this.timeline.bounds[place])}: ${average == null ? "no step times" : `${TimeText.brief(average)} a cycle`}`;
  }

  /// A step's row for screen readers: "1:20 a cycle in November, +0:18 since August"
  spoken(step) {
    if (this.isEmpty) return "no step times";
    const now = `${this.now(step)} a cycle ${this.#last}`;
    return this.known.length < 2 ? now : `${now}, ${this.difference(step)} since ${this.#first}`;
  }
}

/// What the history says, as the journey screen shows it: totals, streaks and personal bests, the trend over
/// recent weeks, the time a cycle and each of its steps takes, and the hours of the week the practitioner
/// tends to practice.
export class PracticeInsights {
  /// The step times are the last 30 days'.
  static stepDays = 30;
  /// The hours of the week are read from the last twelve weeks.
  static rhythmDays = 84;

  /// Weeks begin on Monday, on every device, whatever its region says. 0 is Sunday.
  static firstWeekday = 1;

  constructor(history, today) {
    this.today = today;
    const days = new Map();
    const all = emptyTotals();
    const heat = Array.from({ length: 7 }, () => Array(24).fill(0));
    let rhythmPractices = 0;
    const sittings = Object.fromEntries(BANDS.map((band) => [band, emptyTotals()]));
    const amritVela = new Set();
    const stepSeconds = STAGES.map(() => 0);
    let stepCycles = 0;
    let untimedCycles = 0;
    let longest = null;
    let fullest = null;
    for (const record of history.records) {
      const day = record.time.dayNumber;
      if (!days.has(day)) days.set(day, emptyTotals());
      const totals = days.get(day);
      totals.seconds += record.seconds;
      totals.practices += 1;
      totals.cycles += record.cycles;
      all.seconds += record.seconds;
      all.practices += 1;
      all.cycles += record.cycles;
      if (day >= today - PracticeInsights.rhythmDays + 1 && day <= today) {
        heat[CivilDate.weekday(day)][record.time.hour] += record.seconds;
        rhythmPractices += 1;
        const band = sittings[bandOf(record.time.hour)];
        band.seconds += record.seconds;
        band.practices += 1;
        band.cycles += record.cycles;
      }
      if (day >= today - 29 && day <= today && (record.time.hour === 3 || record.time.hour === 4)) amritVela.add(day);
      if (day >= today - PracticeInsights.stepDays + 1 && day <= today) {
        if (record.steps && record.cycles > 0) {
          record.steps.forEach((seconds, step) => { stepSeconds[step] += seconds; });
          stepCycles += record.cycles;
        } else untimedCycles += record.cycles;
      }
      if (record.seconds > 0 && record.seconds >= (longest?.seconds ?? 0)) longest = record;
      if (record.cycles > 0 && record.cycles >= (fullest?.cycles ?? 0)) fullest = record;
    }
    /// Each step's time over the last 30 days, and its average over the whole practice.
    this.stepTimes = new StepTimes(stepSeconds, stepCycles, untimedCycles);
    this.stepTrend = new StepTrend(history.records, today);
    /// The practice with the most time, and the one with the most cycles; the latest of them on a tie.
    this.longestSitting = longest;
    this.fullestSitting = fullest;
    this.days = days;
    this.all = all;
    /// Seconds practiced in practices begun in each hour of each weekday, over the last twelve weeks:
    /// heat[weekday][hour], Sunday first.
    this.heat = heat;
    this.rhythmPractices = rhythmPractices;
    /// How long sittings run in each part of the day, over the same weeks.
    this.sittings = new Sittings(sittings);
    /// Mornings of the last 30 with a practice begun between 3 and 5 am.
    this.amritVelaMornings = amritVela.size;
    this.firstDay = history.records.length
      ? history.records.reduce((first, record) => Math.min(first, record.time.dayNumber), Infinity)
      : null;
    this.activeDays = days.size;
    this.todayTotals = days.get(today) ?? emptyTotals();

    const span = (from, to) => {
      let sum = 0;
      for (let day = from; day <= to; day += 1) sum += days.get(day)?.seconds ?? 0;
      return sum;
    };
    this.last7 = span(today - 6, today);
    this.last7Cycles = Array.from({ length: 7 }, (_, offset) => days.get(today - offset)?.cycles ?? 0)
      .reduce((sum, count) => sum + count, 0);
    this.previous7 = span(today - 13, today - 7);
    this.last30 = span(today - 29, today);
    this.previous30 = span(today - 59, today - 30);
    // A streak lives on through today until the day is over.
    let streak = 0;
    for (let day = days.has(today) ? today : today - 1; days.has(day); day -= 1) streak += 1;
    this.currentStreak = streak;
    let best = 0;
    let run = 0;
    let previous = null;
    /// The first and last days of the longest streak.
    this.bestStreakDays = null;
    for (const active of [...days.keys()].sort((a, b) => a - b)) {
      run = previous != null && active === previous + 1 ? run + 1 : 1;
      if (run >= best) this.bestStreakDays = [active - run + 1, active];
      best = Math.max(best, run);
      previous = active;
    }
    this.bestStreak = best;

    const weeks = new Map();
    for (const [day, totals] of days) {
      const start = PracticeInsights.weekStart(day);
      const week = weeks.get(start) ?? emptyTotals();
      week.seconds += totals.seconds;
      week.cycles += totals.cycles;
      week.practices += totals.practices;
      weeks.set(start, week);
    }
    /// The first day of the week with the most practice, and what it held; the latest on a tie.
    this.bestWeek = null;
    this.bestWeekTotals = emptyTotals();
    for (const [start, totals] of weeks) {
      if (totals.seconds > 0 && (totals.seconds > this.bestWeekTotals.seconds
          || (totals.seconds === this.bestWeekTotals.seconds && start > this.bestWeek))) {
        this.bestWeek = start;
        this.bestWeekTotals = totals;
      }
    }

    // Today counts toward the trend once there's a practice in it, as it isn't over.
    const through = days.has(today) ? today : today - 1;
    const firstDay = this.firstDay;
    /// This month's practice so far beside last month's, and all practice so far.
    this.months = new MonthComparison(days, today, firstDay);
    this.lifetime = new Lifetime(days, today, firstDay);
    /// A chart for each span.
    this.series = SPANS.map((chartSpan) => {
      const { scale, count } = chartSpan;
      // The chart's periods, with the one before them: where each begins, and the day it ends.
      const starts = Array.from({ length: count + 1 }, (_, index) => startOf(scale, today, index - count));
      const ends = starts.map((_, index) => startOf(scale, today, index + 1 - count) - 1);
      const totals = starts.map((start, index) => {
        const sum = emptyTotals();
        for (let day = start; day <= ends[index]; day += 1) {
          const totals = days.get(day);
          if (totals) for (const field of Object.keys(sum)) sum[field] += totals[field];
        }
        return sum;
      });
      // The trend line begins with the period of the first practice, so it starts out by that bar.
      const levels = starts.map(() => null);
      if (firstDay != null && firstDay <= through) {
        const decay = 0.5 ** (1 / SCALES[scale].halfLife);
        let [seconds, cycles, weight, day] = [0, 0, 0, startOf(scale, firstDay)];
        starts.forEach((start, index) => {
          if (ends[index] < firstDay) return;
          for (; day <= Math.min(ends[index], through); day += 1) {
            seconds = seconds * decay + (days.get(day)?.seconds ?? 0);
            cycles = cycles * decay + (days.get(day)?.cycles ?? 0);
            weight = weight * decay + 1;
          }
          const length = ends[index] - start + 1;
          levels[index] = { seconds: (seconds / weight) * length, cycles: (cycles / weight) * length };
        });
      }
      // From the period with the first practice; none when there's no practice yet.
      let counted = 0;
      if (firstDay != null && firstDay <= today) {
        let first = 1;
        starts.forEach((start, index) => { if (index > 0 && start <= firstDay) first = index; });
        counted = count - first + 1;
      }
      const shown = totals.slice(1);
      return new PracticeSeries({
        span: chartSpan, starts: starts.slice(1), counted, levels: levels.slice(1), before: levels[0],
        seconds: shown.map((sum) => sum.seconds), cycles: shown.map((sum) => sum.cycles), practices: shown.map((sum) => sum.practices),
      });
    });

    // The part of the day with the most practice, and the waking part with the least.
    const bands = Object.fromEntries(BANDS.map((band) => [band, 0]));
    for (const row of heat) row.forEach((seconds, hour) => { bands[bandOf(hour)] += seconds; });
    this.peak = null;
    this.quiet = null;
    this.busiestWeekday = null;
    this.quietIsQuiet = false;
    if (rhythmPractices >= 3) {
      let peak = "lateNight";
      for (const band of BANDS) if (bands[band] > bands[peak]) peak = band;
      let quiet = null;
      for (const band of ["afternoon", "evening", "morning", "earlyMorning", "night"]) {
        if (band !== peak && (quiet == null || bands[band] < bands[quiet])) quiet = band;
      }
      // The weekday with the most practice in that part of the day.
      const peakHours = Array.from({ length: 24 }, (_, hour) => hour).filter((hour) => bandOf(hour) === peak);
      const weekdayTotals = heat.map((row) => peakHours.reduce((sum, hour) => sum + row[hour], 0));
      let busiest = 0;
      for (let weekday = 1; weekday < 7; weekday += 1) if (weekdayTotals[weekday] > weekdayTotals[busiest]) busiest = weekday;
      this.peak = peak;
      this.quiet = quiet;
      this.busiestWeekday = busiest;
      this.quietIsQuiet = quiet != null && bands[quiet] * 100 <= bands[peak] * 15;
    }

    // The 90th percentile of the last year's days with practice, and never under a minute or a cycle.
    const year = [...days].filter(([day]) => day >= today - 364 && day <= today).map(([, totals]) => totals);
    const most = (amounts, least) => (amounts.length === 0 ? 0
      : Math.max(least, amounts.sort((a, b) => a - b)[div(9 * amounts.length + 9, 10) - 1]));
    /// The daily time, and the daily cycles, that show in full gold: most days of the last year with practice reach
    /// them.
    this.fullDay = most(year.map((totals) => totals.seconds), 60);
    this.fullCycles = most(year.map((totals) => totals.cycles), 1);
    this.mostHeat = Math.max(0, ...heat.flat());
  }

  totals(day) { return this.days.get(day) ?? emptyTotals(); }

  /// The chart for one of SPANS, by its id.
  seriesFor(id) { return this.series.find((series) => series.span.id === id); }

  /// The running total one of CHARTS shows, by its id; null for the charts of days, weeks and months.
  running(id) { return { "this-month": this.months, lifetime: this.lifetime }[id] ?? null; }

  /// How brightly a day shows on the calendar, from 0 (no practice) to 4 (a full day), by its time or its cycles.
  level(day, measure = "time") {
    const amount = amountOf(this.totals(day), measure);
    const full = measure === "cycles" ? this.fullCycles : this.fullDay;
    if (amount <= 0 || full <= 0) return 0;
    return amount >= full ? 4 : 1 + div(3 * amount, full);
  }

  /// The twelve months that end `pages` years before this one, oldest first.
  year(pages = 0) {
    return Array.from({ length: 12 }, (_, index) => {
      const start = startOf("months", this.today, index - 11 - 12 * pages);
      const end = startOf("months", start, 1);
      const active = Array.from({ length: end - start }, (_, day) => this.totals(start + day)).filter((day) => day.practices > 0);
      const sum = emptyTotals();
      for (const day of active) for (const field of Object.keys(sum)) sum[field] += day[field];
      return new Month(start, end - start, sum, active.length);
    });
  }

  /// The page of the year a month falls on, counting back from this one.
  yearPage(month) {
    const index = (day) => { const date = CivilDate.fromDayNumber(day); return date.year * 12 + date.month; };
    return div(Math.max(0, index(this.today) - index(month)), 12);
  }

  /// "Last 12 months", then "Dec 2024 – Nov 2025"
  yearTitle(pages) {
    if (pages <= 0) return "Last 12 months";
    const name = (offset) => {
      const { year, month } = CivilDate.fromDayNumber(startOf("months", this.today, offset - 12 * pages));
      return `${HistoryText.months[month - 1].slice(0, 3)} ${year}`;
    };
    return `${name(-11)} – ${name(0)}`;
  }

  /// Under the year: "62 days practiced · 26 hr 40 min"
  static yearSummary(months, measure) {
    const [days, amount] = [months.reduce((sum, month) => sum + month.practiced, 0), months.reduce((sum, month) => sum + amountOf(month.totals, measure), 0)];
    return `${HistoryText.count(days, "day")} practiced · ${PracticeSeries.amount(amount, measure)}`;
  }

  /// How brightly an hour of the week shows, from 0 to 4 (the hour with the most practice).
  heatLevel(weekday, hour) {
    const seconds = this.heat[weekday][hour];
    if (seconds <= 0 || this.mostHeat <= 0) return 0;
    return 1 + div(3 * seconds, this.mostHeat);
  }

  /// The Monday of a day's week.
  static weekStart(day) { return weekStart(day); }

  /// The seven weekdays in calendar order, starting with the first.
  static weekdayOrder = Array.from({ length: 7 }, (_, index) => (PracticeInsights.firstWeekday + index) % 7);

  // MARK: Words

  get todayDetail() {
    if (this.todayTotals.practices === 0) return "Not yet today";
    return `${HistoryText.count(this.todayTotals.practices, "practice")} · ${HistoryText.count(this.todayTotals.cycles, "cycle")}`;
  }

  get weekComparison() { return compareSpans(this.last7, this.previous7, "7 days"); }
  get monthComparison() { return compareSpans(this.last30, this.previous30, "30 days"); }

  get streakValue() { return HistoryText.count(this.currentStreak, "day"); }
  get streakDetail() {
    if (this.currentStreak === 0) {
      return this.bestStreak > 0 ? `Best: ${HistoryText.count(this.bestStreak, "day")}` : "Practice on days in a row";
    }
    if (this.todayTotals.practices === 0) return "Practice today to keep it";
    return this.currentStreak >= this.bestStreak ? "Your longest yet" : `Best: ${HistoryText.count(this.bestStreak, "day")}`;
  }

  /// The most so far, each { title, value, detail }: the longest sitting, the most cycles in one, the best week,
  /// and the longest streak.
  get bests() {
    const bests = [];
    const on = (day) => (day === this.today ? "Today" : HistoryText.mediumDate(day));
    const { longestSitting, fullestSitting, bestWeek, bestWeekTotals, bestStreakDays } = this;
    if (longestSitting) {
      bests.push({ title: "Longest sitting", value: HistoryText.minutes(longestSitting.seconds),
        detail: `${on(longestSitting.time.dayNumber)} · ${HistoryText.count(longestSitting.cycles, "cycle")}` });
    }
    if (fullestSitting) {
      bests.push({ title: "Most in a sitting", value: HistoryText.count(fullestSitting.cycles, "cycle"),
        detail: `${on(fullestSitting.time.dayNumber)} · ${HistoryText.minutes(fullestSitting.seconds)}` });
    }
    if (bestWeek != null) {
      const week = bestWeek === PracticeInsights.weekStart(this.today) ? "This week so far" : `Week of ${HistoryText.mediumDate(bestWeek)}`;
      bests.push({ title: "Best week", value: HistoryText.minutes(bestWeekTotals.seconds),
        detail: `${week} · ${HistoryText.count(bestWeekTotals.cycles, "cycle")}` });
    }
    if (bestStreakDays) {
      const [first, last] = bestStreakDays;
      const length = last - first + 1;
      const going = this.currentStreak > 0 && length === this.currentStreak && last >= this.today - 1;
      bests.push({ title: "Longest streak", value: HistoryText.count(length, "day"),
        detail: going ? `Since ${HistoryText.mediumDate(first)}, and still going` : HistoryText.dates(first, last) });
    }
    return bests;
  }

  /// Total practice time divided by completed cycles in practices begun today or in the six
  /// preceding calendar days. Includes manual and ended-early practices; no cycles means no average.
  get averageCycleSeconds() {
    return this.last7Cycles > 0 ? Math.round(this.last7 / this.last7Cycles) : null;
  }

  /// A few plain sentences about when the practitioner practices, and when they might.
  get rhythmNotes() {
    if (this.peak == null || this.busiestWeekday == null) {
      return ["Practice a few more times, and the hours you favor will show here."];
    }
    const notes = [`You practice most ${PHRASES[this.peak]}, especially on ${HistoryText.weekdays[this.busiestWeekday]}s.`];
    const { longest } = this.sittings;
    if (longest != null) notes.push(`You sit longest ${PHRASES[longest]}, ${this.sittings.value(longest)} on average.`);
    notes.push(this.quiet != null && this.quietIsQuiet ? SUGGESTIONS[this.quiet] : "Your practice is spread across the day.");
    if (this.amritVelaMornings > 0) notes.push(`Amrit vela, 3 to 5 am: ${this.amritVelaMornings} of the last 30 mornings.`);
    return notes;
  }
}

/// How a total compares with the same span just before it: { direction: "up" | "down" | "same" | "none", text }.
function compareSpans(current, previous, span) {
  if (previous === 0) {
    return current === 0
      ? { direction: "none", text: `None in the ${span} before either` }
      : { direction: "up", text: `Up from none in the ${span} before` };
  }
  const change = Math.round((Math.abs(current - previous) / previous) * 100);
  if (change === 0) return { direction: "same", text: `The same as the ${span} before` };
  return { direction: current > previous ? "up" : "down", text: `${current > previous ? "Up" : "Down"} ${change}% on the ${span} before` };
}

/// Words and numbers for the history, the same on the Mac and on the web.
export const HistoryText = {
  months: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
    "November", "December"],
  /// Sunday first.
  weekdays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],

  /// Whole minutes: "45 min", "2 hr 10 min", "2 hr"; "< 1 min" for a few seconds, "0 min" for none.
  minutes(seconds) {
    const minutes = Math.round(Math.max(0, seconds) / 60);
    if (minutes === 0) return seconds > 0 ? "< 1 min" : "0 min";
    if (minutes < 60) return `${minutes} min`;
    const hours = HistoryText.grouped(div(minutes, 60));
    return minutes % 60 === 0 ? `${hours} hr` : `${hours} hr ${minutes % 60} min`;
  },

  /// The shortest form, for a calendar day beside its cycles: "45m", "2h10", "2h"; "<1m" for a few
  /// seconds; empty for none.
  compact(seconds) {
    const minutes = Math.round(Math.max(0, seconds) / 60);
    if (minutes === 0) return seconds > 0 ? "<1m" : "";
    if (minutes < 60) return `${minutes}m`;
    return minutes % 60 === 0 ? `${div(minutes, 60)}h` : `${div(minutes, 60)}h${String(minutes % 60).padStart(2, "0")}`;
  },

  /// "1 cycle", "3 cycles", "1,200 cycles"
  count(number, singular) {
    return `${HistoryText.grouped(number)} ${singular}${number === 1 ? "" : "s"}`;
  },

  /// "1,200": thousands set apart.
  grouped(number) {
    return number >= 1000 ? `${HistoryText.grouped(div(number, 1000))},${String(number % 1000).padStart(3, "0")}` : String(number);
  },

  /// "3.4 cycles", "3 cycles", "1 cycle"
  cycles(tenths) { return `${HistoryText.decimal(tenths)} cycle${tenths === 10 ? "" : "s"}`; },

  /// "3.4", "3"
  decimal(tenths) { return tenths % 10 === 0 ? String(div(tenths, 10)) : `${div(tenths, 10)}.${tenths % 10}`; },

  /// "18 November 2026"
  date(day) {
    const { year, month, day: date } = CivilDate.fromDayNumber(day);
    return `${date} ${HistoryText.months[month - 1]} ${year}`;
  },

  /// "Tuesday, 18 November"
  dayTitle(day) {
    const { month, day: date } = CivilDate.fromDayNumber(day);
    return `${HistoryText.weekdays[CivilDate.weekday(day)]}, ${date} ${HistoryText.months[month - 1]}`;
  },

  /// "18 Nov"
  shortDate(day) {
    const { month, day: date } = CivilDate.fromDayNumber(day);
    return `${date} ${HistoryText.months[month - 1].slice(0, 3)}`;
  },

  /// "18 Nov 2026"
  mediumDate(day) { return `${HistoryText.shortDate(day)} ${CivilDate.fromDayNumber(day).year}`; },

  /// "18 Nov 2026", "5–10 Oct 2026", "28 Sep – 3 Oct 2026", "28 Dec 2025 – 3 Jan 2026"
  dates(first, last) {
    const [start, end] = [first, last].map(CivilDate.fromDayNumber);
    if (first === last) return HistoryText.mediumDate(first);
    if (start.year !== end.year) return `${HistoryText.mediumDate(first)} – ${HistoryText.mediumDate(last)}`;
    if (start.month !== end.month) return `${HistoryText.shortDate(first)} – ${HistoryText.mediumDate(last)}`;
    return `${start.day}–${HistoryText.mediumDate(last)}`;
  },

  /// "November 2026"
  monthTitle(day) {
    const { year, month } = CivilDate.fromDayNumber(day);
    return `${HistoryText.months[month - 1]} ${year}`;
  },

  /// "6:42 am"
  time(hour, minute) {
    return `${hour % 12 === 0 ? 12 : hour % 12}:${pad2(minute)} ${hour < 12 ? "am" : "pm"}`;
  },

  /// The marks along the hours of the day: "12a", "3a", … "9p".
  hourMark(hour) {
    return `${hour % 12 === 0 ? 12 : hour % 12}${hour < 12 ? "a" : "p"}`;
  },
};
