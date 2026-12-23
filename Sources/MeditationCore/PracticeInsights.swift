import Foundation

/// What the history says, as the journey screen shows it: totals, streaks and personal bests, the trend
/// over recent weeks, the time a cycle and each of its steps takes, and the hours of the week the
/// practitioner tends to practice. RunningTotals.swift has practice as it adds up, and PracticeHabits.swift
/// the year at a glance, the steps over time and the parts of the day. Computed from day numbers alone, so
/// web/history.js gives the same numbers and the same words.
public struct PracticeInsights: Equatable, Sendable {
    public struct Totals: Equatable, Sendable {
        public var seconds = 0
        public var practices = 0
        public var cycles = 0
        public init(seconds: Int = 0, practices: Int = 0, cycles: Int = 0) {
            self.seconds = seconds
            self.practices = practices
            self.cycles = cycles
        }
    }

    /// Which way a chart's trend line goes.
    public enum Trend: String, Sendable { case rising, steady, easing, beginning, resting }

    /// What a chart shows: the time practiced, the cycles completed, or the pace, the average time a cycle took.
    public enum Measure: String, CaseIterable, Sendable { case time, cycles, pace }

    /// The unit of a chart's bars or places.
    public enum Scale: String, CaseIterable, Sendable {
        case days, weeks, months, quarters, years

        /// How soon the trend line forgets, in days: a day counts half as much as one this much later. Four
        /// days, three weeks, or three months. No trend line is drawn over quarters or years.
        public var halfLife: Int {
            switch self {
            case .days: return 4
            case .weeks: return 21
            case .months, .quarters, .years: return 91
            }
        }
    }

    /// What a chart covers: the last seven days, weeks or months, or a longer run of each. The history opens
    /// on the first.
    public enum Span: String, CaseIterable, Sendable {
        case sevenDays = "7-days", thirtyDays = "30-days", sevenWeeks = "7-weeks", twelveWeeks = "12-weeks",
             sevenMonths = "7-months", twelveMonths = "12-months"

        public var scale: Scale {
            switch self {
            case .sevenDays, .thirtyDays: return .days
            case .sevenWeeks, .twelveWeeks: return .weeks
            case .sevenMonths, .twelveMonths: return .months
            }
        }

        public var count: Int {
            switch self {
            case .sevenDays, .sevenWeeks, .sevenMonths: return 7
            case .thirtyDays: return 30
            case .twelveWeeks, .twelveMonths: return 12
            }
        }
    }

    /// The trend line at one moment, scaled to a whole day, week or month: a running average of each day's
    /// practice in which recent days count most.
    public struct Level: Equatable, Sendable {
        public let seconds: Double
        public let cycles: Double

        public init(seconds: Double, cycles: Double) {
            self.seconds = seconds
            self.cycles = cycles
        }

        public func value(_ measure: Measure) -> Double? {
            switch measure {
            case .time: return seconds
            case .cycles: return cycles
            case .pace: return cycles > 0 ? seconds / cycles : nil
            }
        }
    }

    /// One chart: each day, week or month of its span, oldest first, the last being today, this week or this
    /// month; with its time, cycles and practices, and the trend line over them.
    public struct Series: Equatable, Sendable {
        public let span: Span
        /// The first day of each period.
        public let starts: [Int]
        public let seconds: [Int]
        public let cycles: [Int]
        public let practices: [Int]
        /// The periods an average and the count practiced are taken over: all of them, or those since the
        /// one with the first practice.
        public let counted: Int
        /// The trend line at the end of each period, level with its bar. The period under way is read as of
        /// today, at the pace it's going, so the line doesn't drop just because the period isn't over. Nil
        /// before the first practice.
        public let levels: [Level?]
        /// Where the line stood as the chart began, at the end of the period before its first.
        public let before: Level?

        public init(span: Span, starts: [Int], seconds: [Int], cycles: [Int], practices: [Int], counted: Int,
                    levels: [Level?], before: Level?) {
            self.span = span
            self.starts = starts
            self.seconds = seconds
            self.cycles = cycles
            self.practices = practices
            self.counted = counted
            self.levels = levels
            self.before = before
        }

        public var scale: Scale { span.scale }

        /// The bars. A period without a cycle has no pace, and shows as 0.
        public func values(_ measure: Measure) -> [Int] {
            switch measure {
            case .time: return seconds
            case .cycles: return cycles
            case .pace: return zip(seconds, cycles).map { $1 > 0 ? (2 * $0 + $1) / (2 * $1) : 0 }
            }
        }

        public func trendLine(_ measure: Measure) -> [Double?] { levels.map { $0?.value(measure) } }

        public func total(_ measure: Measure) -> Int { values(measure).reduce(0, +) }
        public func best(_ measure: Measure) -> Int { values(measure).max() ?? 0 }
        /// The top of the chart: its tallest bar, or the trend line where that's higher.
        public func top(_ measure: Measure) -> Double {
            max(1, Double(best(measure)), trendLine(measure).compactMap { $0 }.max() ?? 0)
        }
        /// Periods with a practice begun in them.
        public var practiced: Int { practices.filter { $0 > 0 }.count }

        /// Whether the trend line rises over the chart, or eases off, or holds within a twentieth.
        public func trend(_ measure: Measure) -> Trend {
            guard total(measure == .time ? .time : .cycles) > 0, let now = levels.last??.value(measure) else { return .resting }
            guard let (from, _) = reference(measure) else { return .beginning }
            if abs(now - from) <= from * 0.05 { return .steady }
            return now > from ? .rising : .easing
        }

        /// What the line now is compared with: where it stood as the chart began. When practice began after
        /// that, its own beginning, once there's enough of it: from the first week or month of practice,
        /// two of them on; or from the fourth day, a week on, as a first day is never an empty one.
        fileprivate func reference(_ measure: Measure) -> (level: Double, index: Int?)? {
            if let level = before?.value(measure) { return (level, nil) }
            guard let first = levels.firstIndex(where: { $0?.value(measure) != nil }) else { return nil }
            let index = first + (scale == .days ? 3 : 0)
            guard levels.count - 1 - index >= (scale == .days ? 7 : 2), let level = levels[index]?.value(measure) else { return nil }
            return (level, index)
        }
    }

    /// Where the time of the last 30 days went: the time in each of the five steps, over the cycles whose
    /// step times were kept.
    public struct StepTimes: Equatable, Sendable {
        /// Each step's time, all those cycles together.
        public let seconds: [Int]
        public let cycles: Int
        /// Cycles of the last 30 days with only a total time: added by hand, say.
        public let untimed: Int

        public init(seconds: [Int], cycles: Int, untimed: Int) {
            self.seconds = seconds
            self.cycles = cycles
            self.untimed = untimed
        }
    }

    /// The most so far of one thing: its title, its value, and when that was.
    public struct Best: Equatable, Sendable {
        public let title: String
        public let value: String
        public let detail: String
        public init(title: String, value: String, detail: String) {
            self.title = title
            self.value = value
            self.detail = detail
        }
    }

    /// Parts of the day, by the hour a practice begins.
    public enum Band: Int, CaseIterable, Sendable {
        case lateNight, earlyMorning, morning, afternoon, evening, night

        public init(hour: Int) {
            switch hour {
            case 0...3: self = .lateNight
            case 4...6: self = .earlyMorning
            case 7...11: self = .morning
            case 12...16: self = .afternoon
            case 17...20: self = .evening
            default: self = .night
            }
        }
    }

    /// How a total compares with the same span just before it.
    public struct Comparison: Equatable, Sendable {
        public enum Direction: String, Sendable { case up, down, same, none }
        public let direction: Direction
        public let text: String
        public init(direction: Direction, text: String) {
            self.direction = direction
            self.text = text
        }
    }

    /// The step times are the last 30 days'.
    public static let stepDays = 30
    /// The hours of the week are read from the last twelve weeks.
    public static let rhythmDays = 84

    /// Weeks begin on Monday, on every device, whatever its region says. 0 is Sunday.
    public static let firstWeekday = 1

    public let today: Int
    public let all: Totals
    public let firstDay: Int?
    public let activeDays: Int
    public let todayTotals: Totals
    public let last7: Int
    public let last7Cycles: Int
    public let previous7: Int
    public let last30: Int
    public let previous30: Int
    public let currentStreak: Int
    public let bestStreak: Int
    /// A chart for each span.
    public let series: [Series]
    /// This month's practice so far beside last month's, and all practice so far.
    public let months: MonthComparison
    public let lifetime: Lifetime
    /// Each step's time over the last 30 days, and its average over the whole practice.
    public let stepTimes: StepTimes
    public let stepTrend: StepTrend
    /// The practice with the most time, and the one with the most cycles; the latest of them on a tie.
    public let longestSitting: PracticeRecord?
    public let fullestSitting: PracticeRecord?
    /// The first day of the week with the most practice, and what it held.
    public let bestWeek: Int?
    public let bestWeekTotals: Totals
    /// The days of the longest streak.
    public let bestStreakDays: ClosedRange<Int>?
    /// Seconds practiced in practices begun in each hour of each weekday, over the last twelve weeks:
    /// `heat[weekday][hour]`, Sunday first.
    public let heat: [[Int]]
    public let rhythmPractices: Int
    /// How long sittings run in each part of the day, over the same weeks.
    public let sittings: Sittings
    public let peak: Band?
    public let quiet: Band?
    /// The weekday with the most practice in the peak part of the day.
    public let busiestWeekday: Int?
    /// Mornings of the last 30 with a practice begun between 3 and 5 am.
    public let amritVelaMornings: Int
    /// The daily time, and the daily cycles, that show in full gold: most days of the last year with practice
    /// reach them.
    public let fullDay: Int
    public let fullCycles: Int
    private let days: [Int: Totals]
    private let quietIsQuiet: Bool

    public init(_ history: PracticeHistory, today: Int) {
        self.today = today
        var days: [Int: Totals] = [:]
        var all = Totals()
        var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var rhythmPractices = 0
        var sittings = Array(repeating: Totals(), count: Band.allCases.count)
        var amritVela = Set<Int>()
        var stepSeconds = Array(repeating: 0, count: Stage.all.count)
        var stepCycles = 0, untimedCycles = 0
        var longest: PracticeRecord?, fullest: PracticeRecord?
        for record in history.records {
            let day = record.day
            days[day, default: Totals()].seconds += record.seconds
            days[day, default: Totals()].practices += 1
            days[day, default: Totals()].cycles += record.cycles
            all.seconds += record.seconds
            all.practices += 1
            all.cycles += record.cycles
            if (today - Self.rhythmDays + 1...today).contains(day) {
                heat[CivilDate.weekday(day)][record.start.hour] += record.seconds
                rhythmPractices += 1
                let band = Band(hour: record.start.hour).rawValue
                sittings[band].seconds += record.seconds
                sittings[band].practices += 1
                sittings[band].cycles += record.cycles
            }
            if (today - 29...today).contains(day) && (3...4).contains(record.start.hour) { amritVela.insert(day) }
            if (today - Self.stepDays + 1...today).contains(day) {
                if let steps = record.steps, record.cycles > 0 {
                    for step in steps.indices { stepSeconds[step] += steps[step] }
                    stepCycles += record.cycles
                } else {
                    untimedCycles += record.cycles
                }
            }
            if record.seconds > 0, record.seconds >= longest?.seconds ?? 0 { longest = record }
            if record.cycles > 0, record.cycles >= fullest?.cycles ?? 0 { fullest = record }
        }
        stepTimes = StepTimes(seconds: stepSeconds, cycles: stepCycles, untimed: untimedCycles)
        stepTrend = StepTrend(history.records, today: today)
        self.sittings = Sittings(totals: sittings)
        longestSitting = longest
        fullestSitting = fullest
        self.days = days
        self.all = all
        self.heat = heat
        self.rhythmPractices = rhythmPractices
        amritVelaMornings = amritVela.count
        firstDay = history.records.map(\.day).min()
        activeDays = days.count
        todayTotals = days[today] ?? Totals()

        func span(_ from: Int, _ to: Int) -> Int { (from...to).reduce(0) { $0 + (days[$1]?.seconds ?? 0) } }
        last7 = span(today - 6, today)
        last7Cycles = (today - 6...today).reduce(0) { $0 + (days[$1]?.cycles ?? 0) }
        previous7 = span(today - 13, today - 7)
        last30 = span(today - 29, today)
        previous30 = span(today - 59, today - 30)

        // A streak lives on through today until the day is over.
        var streak = 0
        var day = days[today] != nil ? today : today - 1
        while days[day] != nil {
            streak += 1
            day -= 1
        }
        currentStreak = streak
        var best = 0, run = 0, previous: Int?, bestStreakDays: ClosedRange<Int>?
        for active in days.keys.sorted() {
            run = previous.map { active == $0 + 1 } == true ? run + 1 : 1
            if run >= best { bestStreakDays = (active - run + 1)...active }
            best = max(best, run)
            previous = active
        }
        bestStreak = best
        self.bestStreakDays = bestStreakDays

        var weeks: [Int: Totals] = [:]
        for (day, totals) in days {
            weeks[Self.weekStart(of: day), default: Totals()].seconds += totals.seconds
            weeks[Self.weekStart(of: day), default: Totals()].cycles += totals.cycles
            weeks[Self.weekStart(of: day), default: Totals()].practices += totals.practices
        }
        // The latest of the weeks that tie, as for the sittings.
        let topWeek = weeks.filter { $0.value.seconds > 0 }.max { ($0.value.seconds, $0.key) < ($1.value.seconds, $1.key) }
        bestWeek = topWeek?.key
        bestWeekTotals = topWeek?.value ?? Totals()

        // Today counts toward the trend once there's a practice in it, as it isn't over.
        let through = days[today] == nil ? today - 1 : today
        let firstDay = self.firstDay
        months = MonthComparison(days: days, today: today, firstDay: firstDay)
        lifetime = Lifetime(days: days, today: today, firstDay: firstDay)
        series = Span.allCases.map { span in
            // The chart's periods, with the one before them: where each begins, and the day it ends.
            let starts = (0...span.count).map { Self.start(span.scale, of: today, offset: $0 - span.count) }
            let ends = (1...span.count + 1).map { Self.start(span.scale, of: today, offset: $0 - span.count) - 1 }
            let totals = zip(starts, ends).map { start, end in
                (start...end).reduce(into: Totals()) { sum, day in
                    sum.seconds += days[day]?.seconds ?? 0
                    sum.practices += days[day]?.practices ?? 0
                    sum.cycles += days[day]?.cycles ?? 0
                }
            }
            // The trend line begins with the period of the first practice, so it starts out by that bar.
            var levels = [Level?](repeating: nil, count: starts.count)
            if let firstDay, firstDay <= through {
                let decay = pow(0.5, 1 / Double(span.scale.halfLife))
                var seconds = 0.0, cycles = 0.0, weight = 0.0, day = Self.start(span.scale, of: firstDay)
                for index in starts.indices where ends[index] >= firstDay {
                    while day <= min(ends[index], through) {
                        seconds = seconds * decay + Double(days[day]?.seconds ?? 0)
                        cycles = cycles * decay + Double(days[day]?.cycles ?? 0)
                        weight = weight * decay + 1
                        day += 1
                    }
                    let length = Double(ends[index] - starts[index] + 1)
                    levels[index] = Level(seconds: seconds / weight * length, cycles: cycles / weight * length)
                }
            }
            // From the period with the first practice; none when there's no practice yet.
            let counted = firstDay.map { first in
                first > today ? 0 : span.count - (starts.dropFirst().lastIndex { $0 <= first } ?? 1) + 1
            } ?? 0
            return Series(span: span, starts: Array(starts.dropFirst()), seconds: totals.dropFirst().map(\.seconds),
                          cycles: totals.dropFirst().map(\.cycles), practices: totals.dropFirst().map(\.practices),
                          counted: counted, levels: Array(levels.dropFirst()), before: levels[0])
        }

        // The part of the day with the most practice, and the waking part with the least.
        var bands = Array(repeating: 0, count: Band.allCases.count)
        for weekday in 0..<7 {
            for hour in 0..<24 { bands[Band(hour: hour).rawValue] += heat[weekday][hour] }
        }
        if rhythmPractices >= 3 {
            var peak = Band.lateNight
            for band in Band.allCases where bands[band.rawValue] > bands[peak.rawValue] { peak = band }
            var quiet: Band?
            for band in [Band.afternoon, .evening, .morning, .earlyMorning, .night] where band != peak {
                if quiet == nil || bands[band.rawValue] < bands[quiet!.rawValue] { quiet = band }
            }
            // The weekday with the most practice in that part of the day.
            let peakHours = (0..<24).filter { Band(hour: $0) == peak }
            let weekdayTotals = heat.map { row in peakHours.reduce(0) { $0 + row[$1] } }
            var busiest = 0
            for weekday in 1..<7 where weekdayTotals[weekday] > weekdayTotals[busiest] { busiest = weekday }
            self.peak = peak
            self.quiet = quiet
            busiestWeekday = busiest
            quietIsQuiet = quiet.map { bands[$0.rawValue] * 100 <= bands[peak.rawValue] * 15 } ?? false
        } else {
            peak = nil
            quiet = nil
            busiestWeekday = nil
            quietIsQuiet = false
        }

        // The 90th percentile of the last year's days with practice, and never under a minute or a cycle.
        let year = days.filter { (today - 364...today).contains($0.key) }.map(\.value)
        func most(_ amounts: [Int], atLeast least: Int) -> Int {
            amounts.isEmpty ? 0 : max(least, amounts.sorted()[(9 * amounts.count + 9) / 10 - 1])
        }
        fullDay = most(year.map(\.seconds), atLeast: 60)
        fullCycles = most(year.map(\.cycles), atLeast: 1)
    }

    public func totals(on day: Int) -> Totals { days[day] ?? Totals() }

    public func series(_ span: Span) -> Series { series.first { $0.span == span }! }

    /// How brightly a day shows on the calendar, from 0 (no practice) to 4 (a full day), by its time or its cycles.
    public func level(forDay day: Int, _ measure: Measure = .time) -> Int {
        let totals = totals(on: day)
        let (amount, full) = measure == .cycles ? (totals.cycles, fullCycles) : (totals.seconds, fullDay)
        guard amount > 0, full > 0 else { return 0 }
        return amount >= full ? 4 : 1 + 3 * amount / full
    }

    /// How brightly an hour of the week shows, from 0 to 4 (the hour with the most practice).
    public func heatLevel(weekday: Int, hour: Int) -> Int {
        let most = heat.joined().max() ?? 0
        let seconds = heat[weekday][hour]
        guard seconds > 0, most > 0 else { return 0 }
        return 1 + 3 * seconds / most
    }

    /// The first day of the period a day falls in, or of the one `offset` periods from it.
    static func start(_ scale: Scale, of day: Int, offset: Int = 0) -> Int {
        switch scale {
        case .days: return day + offset
        case .weeks: return weekStart(of: day) + 7 * offset
        case .months, .quarters, .years:
            let date = CivilDate(dayNumber: day), months = scale == .months ? 1 : (scale == .quarters ? 3 : 12)
            let month = ((date.year * 12 + date.month - 1) / months + offset) * months
            return CivilDate.dayNumber(year: month / 12, month: month % 12 + 1, day: 1)
        }
    }

    /// The Monday of a day's week.
    public static func weekStart(of day: Int) -> Int { day - (CivilDate.weekday(day) - firstWeekday + 7) % 7 }

    /// The seven weekdays in calendar order, starting with the first.
    public static let weekdayOrder = (0..<7).map { (firstWeekday + $0) % 7 }

    // MARK: Words

    public var todayDetail: String {
        guard todayTotals.practices > 0 else { return "Not yet today" }
        return "\(HistoryText.count(todayTotals.practices, "practice")) · \(HistoryText.count(todayTotals.cycles, "cycle"))"
    }

    public var weekComparison: Comparison { Self.compare(last7, previous7, span: "7 days") }
    public var monthComparison: Comparison { Self.compare(last30, previous30, span: "30 days") }

    public var streakValue: String { HistoryText.count(currentStreak, "day") }
    public var streakDetail: String {
        if currentStreak == 0 { return bestStreak > 0 ? "Best: \(HistoryText.count(bestStreak, "day"))" : "Practice on days in a row" }
        if todayTotals.practices == 0 { return "Practice today to keep it" }
        return currentStreak >= bestStreak ? "Your longest yet" : "Best: \(HistoryText.count(bestStreak, "day"))"
    }

    /// The most so far: the longest sitting, the most cycles in one, the best week, and the longest streak.
    public var bests: [Best] {
        var bests: [Best] = []
        func on(_ day: Int) -> String { day == today ? "Today" : HistoryText.mediumDate(day) }
        if let longestSitting {
            bests.append(Best(title: "Longest sitting", value: HistoryText.minutes(longestSitting.seconds),
                              detail: "\(on(longestSitting.day)) · \(HistoryText.count(longestSitting.cycles, "cycle"))"))
        }
        if let fullestSitting {
            bests.append(Best(title: "Most in a sitting", value: HistoryText.count(fullestSitting.cycles, "cycle"),
                              detail: "\(on(fullestSitting.day)) · \(HistoryText.minutes(fullestSitting.seconds))"))
        }
        if let bestWeek {
            let week = bestWeek == Self.weekStart(of: today) ? "This week so far" : "Week of \(HistoryText.mediumDate(bestWeek))"
            bests.append(Best(title: "Best week", value: HistoryText.minutes(bestWeekTotals.seconds),
                              detail: "\(week) · \(HistoryText.count(bestWeekTotals.cycles, "cycle"))"))
        }
        if let days = bestStreakDays {
            let going = currentStreak > 0 && days.count == currentStreak && days.upperBound >= today - 1
            bests.append(Best(title: "Longest streak", value: HistoryText.count(days.count, "day"),
                              detail: going ? "Since \(HistoryText.mediumDate(days.lowerBound)), and still going"
                                            : HistoryText.dates(days)))
        }
        return bests
    }

    /// Total practice time divided by completed cycles in practices begun today or in the six
    /// preceding calendar days. Includes manual and ended-early practices; no cycles means no average.
    public var averageCycleSeconds: Int? {
        guard last7Cycles > 0 else { return nil }
        return Int((Double(last7) / Double(last7Cycles)).rounded())
    }

    /// A few plain sentences about when the practitioner practices, and when they might.
    public var rhythmNotes: [String] {
        guard let peak, let busiestWeekday else {
            return ["Practice a few more times, and the hours you favor will show here."]
        }
        var notes = ["You practice most \(Self.phrase(peak)), especially on \(HistoryText.weekdays[busiestWeekday])s."]
        if let longest = sittings.longest {
            notes.append("You sit longest \(Self.phrase(longest)), \(sittings.value(longest)) on average.")
        }
        if let quiet, quietIsQuiet {
            notes.append(Self.suggestion(quiet))
        } else {
            notes.append("Your practice is spread across the day.")
        }
        if amritVelaMornings > 0 {
            notes.append("Amrit vela, 3 to 5 am: \(amritVelaMornings) of the last 30 mornings.")
        }
        return notes
    }

    static func phrase(_ band: Band) -> String {
        switch band {
        case .lateNight: return "late at night"
        case .earlyMorning: return "in the early morning"
        case .morning: return "in the morning"
        case .afternoon: return "in the afternoon"
        case .evening: return "in the evening"
        case .night: return "at night"
        }
    }

    private static func suggestion(_ band: Band) -> String {
        switch band {
        case .earlyMorning: return "Your early mornings are quiet. Amrit vela, before dawn, is a gentle time to begin."
        case .morning: return "Your mornings are quiet. A cycle before the day gets busy could set its tone."
        case .afternoon: return "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day."
        case .evening: return "Your evenings are quiet. A cycle as the day winds down could help you settle."
        case .night, .lateNight: return "Your nights are quiet. A cycle before sleep could close the day gently."
        }
    }

    private static func compare(_ current: Int, _ previous: Int, span: String) -> Comparison {
        if previous == 0 {
            return current == 0 ? Comparison(direction: .none, text: "None in the \(span) before either")
                                : Comparison(direction: .up, text: "Up from none in the \(span) before")
        }
        let change = Int((abs(Double(current - previous)) / Double(previous) * 100).rounded())
        if change == 0 { return Comparison(direction: .same, text: "The same as the \(span) before") }
        return Comparison(direction: current > previous ? .up : .down,
                          text: "\(current > previous ? "Up" : "Down") \(change)% on the \(span) before")
    }
}

extension PracticeInsights.Measure {
    /// For the switch over the chart: "Time", "Cycles", "Time per cycle".
    public var title: String {
        switch self {
        case .time: return "Time"
        case .cycles: return "Cycles"
        case .pace: return "Time per cycle"
        }
    }

    /// Its tooltip.
    public var help: String {
        switch self {
        case .time: return "Show the time practiced"
        case .cycles: return "Show the cycles completed"
        case .pace: return "Show the average time a cycle took"
        }
    }

    /// What the chart shows, over it: "Trend · time practiced".
    public var eyebrow: String { "Trend · \(words.lowercased())" }

    var words: String {
        switch self {
        case .time: return "Time practiced"
        case .cycles: return "Cycles completed"
        case .pace: return "Time per cycle"
        }
    }
}

extension PracticeInsights.Scale {
    var unit: String {
        switch self {
        case .days: return "day"
        case .weeks: return "week"
        case .months: return "month"
        case .quarters: return "quarter"
        case .years: return "year"
        }
    }

    /// The period under way.
    var current: String { self == .days ? "Today" : "This \(unit)" }

    /// Under a chart, the date of the period that begins on `start`: the day and month of a day or a week; a
    /// month, or the first of a quarter, with its year where one begins; or the year.
    func tick(_ start: Int, first: Bool) -> (main: String, sub: String) {
        let date = CivilDate(dayNumber: start)
        let month = String(HistoryText.months[date.month - 1].prefix(3))
        switch self {
        case .days, .weeks: return ("\(date.day)", month)
        case .months, .quarters: return (month, first || date.month == 1 ? "\(date.year)" : "")
        case .years: return ("\(date.year)", "")
        }
    }

    /// "Wednesday, 18 November", "Week of 16 Nov", "November 2026", "Oct–Dec 2026", "2026".
    func period(_ start: Int) -> String {
        switch self {
        case .days: return HistoryText.dayTitle(start)
        case .weeks: return "Week of \(HistoryText.shortDate(start))"
        case .months: return HistoryText.monthTitle(start)
        case .quarters:
            let date = CivilDate(dayNumber: start)
            return "\(HistoryText.months[date.month - 1].prefix(3))–\(HistoryText.months[date.month + 1].prefix(3)) \(date.year)"
        case .years: return "\(CivilDate(dayNumber: start).year)"
        }
    }

    /// The same in a sentence: "18 Nov", "the week of 16 Nov", "November", "Oct–Dec 2026", "2026"; a month of
    /// another year than today's names it.
    func name(_ start: Int, today: Int) -> String {
        switch self {
        case .days: return HistoryText.shortDate(start)
        case .weeks: return "the week of \(HistoryText.shortDate(start))"
        case .months:
            let date = CivilDate(dayNumber: start)
            return date.year == CivilDate(dayNumber: today).year ? HistoryText.months[date.month - 1] : HistoryText.monthTitle(start)
        case .quarters, .years: return period(start)
        }
    }

    /// "on 18 Nov", "in the week of 16 Nov", "in November"
    func when(_ start: Int, today: Int) -> String { "\(self == .days ? "on" : "in") \(name(start, today: today))" }
}

extension PracticeInsights.Span {
    /// "Last 7 days"
    public var title: String { "Last \(HistoryText.count(count, scale.unit))" }

    /// When the chart began, after a number: "up from 35 min a week ago".
    fileprivate var ago: String {
        switch self {
        case .sevenDays: return "a week ago"
        case .thirtyDays: return "a month ago"
        case .sevenWeeks: return "seven weeks ago"
        case .twelveWeeks: return "twelve weeks ago"
        case .sevenMonths: return "seven months ago"
        case .twelveMonths: return "a year ago"
        }
    }
}

extension PracticeInsights.Series {
    private var unit: String { scale.unit }
    private var length: String { "the last \(HistoryText.count(starts.count, unit))" }

    /// Under each bar, its date: in a week, the weekday and the date; over 30 days, the day's number, with its
    /// month where one begins; the day and month a week begins; a month, with its year where one begins.
    public func tick(_ index: Int) -> (main: String, sub: String) {
        let tick = scale.tick(starts[index], first: index == 0)
        switch span {
        case .sevenDays:
            let weekday = HistoryText.weekdays[CivilDate.weekday(starts[index])].prefix(3)
            return (index == starts.count - 1 ? scale.current : String(weekday), HistoryText.shortDate(starts[index]))
        case .thirtyDays: return (tick.main, index == 0 || tick.main == "1" ? tick.sub : "")
        default: return tick
        }
    }

    /// Under its date, what the bar comes to, in the calendar's short form: "3h55", "24", "5:12"; empty for
    /// none. Thirty days have no room for it, and have the calendar.
    public func figure(_ index: Int, _ measure: PracticeInsights.Measure) -> String {
        let value = values(measure)[index]
        guard span != .thirtyDays, value > 0 else { return "" }
        switch measure {
        case .time: return HistoryText.compact(value)
        case .cycles: return "\(value)"
        case .pace: return TimeText.brief(Double(value))
        }
    }

    /// One bar's period: "Wednesday, 18 November", "Week of 16 Nov", "November 2026".
    public func period(_ index: Int) -> String { scale.period(starts[index]) }

    /// "45 min", "3 cycles", or "5:12 a cycle".
    public static func amount(_ value: Int, _ measure: PracticeInsights.Measure) -> String {
        switch measure {
        case .time: return HistoryText.minutes(value)
        case .cycles: return HistoryText.count(value, "cycle")
        case .pace: return value > 0 ? "\(TimeText.brief(Double(value))) a cycle" : "no cycles"
        }
    }

    /// One bar, for VoiceOver: "Wednesday, 18 November: 45 min".
    public func bar(_ index: Int, _ measure: PracticeInsights.Measure) -> String {
        "\(period(index)): \(Self.amount(values(measure)[index], measure))"
    }

    /// One bar's tooltip: the bar, then where the trend line is.
    public func tooltip(_ index: Int, _ measure: PracticeInsights.Measure) -> String {
        guard let level = trendLine(measure)[index] else { return bar(index, measure) }
        return "\(bar(index, measure))\nTrend: \(trendAmount(level, measure))"
    }

    /// The chart for VoiceOver: what it shows, then each bar, oldest first.
    public func spoken(_ measure: PracticeInsights.Measure) -> String {
        "\(measure.words) each \(unit), \(length), oldest first: "
            + starts.indices.map { bar($0, measure) }.joined(separator: "; ")
    }

    // MARK: The trend

    public func trendTitle(_ measure: PracticeInsights.Measure) -> String {
        switch trend(measure) {
        case .rising: return measure == .pace ? "Lengthening" : "Rising"
        case .steady: return "Steady"
        case .easing: return measure == .pace ? "Shortening" : "Easing off"
        case .beginning: return "Beginning"
        case .resting: return "Resting"
        }
    }

    /// Where the trend line is now, and where it was: "43 min a day, up from 35 min a week ago."
    public func trendDetail(_ measure: PracticeInsights.Measure) -> String {
        let trend = trend(measure)
        guard trend != .resting, let now = levels.last??.value(measure) else {
            return "\(measure == .time ? "No practice" : "No cycles completed") in \(length). A single cycle begins again."
        }
        let amount = trendAmount(now, measure)
        guard let (from, index) = reference(measure) else {
            return "\(amount) so far. Keep going, and your trend will show here."
        }
        let when: String
        if let index {
            when = scale.when(starts[index], today: starts[index])
        } else {
            when = span.ago
        }
        if trend == .steady { return "About \(amount), much as it was \(when)." }
        // The unit's been said already: "6.2 cycles a week, up from 2.8 seven weeks ago".
        let was = measure == .cycles ? HistoryText.decimal(tenths: Int((from * 10).rounded())) : trendFigure(from, measure)
        return "\(amount), \(trend == .rising ? "up" : "down") from \(was) \(when)."
    }

    /// What the trend line is, for its key's tooltip.
    public var trendHelp: String {
        let memory: String
        switch scale {
        case .days: memory = "four days"
        case .weeks: memory = "three weeks"
        case .months, .quarters, .years: memory = "three months"
        }
        return "The trend line: a running average that counts recent days most. A day counts half as much as one \(memory) later."
    }

    /// "45 min a day", "3.4 cycles a week", "5:12 a cycle".
    private func trendAmount(_ level: Double, _ measure: PracticeInsights.Measure) -> String {
        "\(trendFigure(level, measure)) a \(measure == .pace ? "cycle" : unit)"
    }

    private func trendFigure(_ level: Double, _ measure: PracticeInsights.Measure) -> String {
        switch measure {
        case .time: return HistoryText.minutes(Int(level.rounded()))
        case .cycles: return HistoryText.cycles(tenths: Int((level * 10).rounded()))
        case .pace: return TimeText.brief(level.rounded())
        }
    }

    // MARK: Numbers

    /// The four numbers beside the chart, each a title, its value, and what it means: the total, the average,
    /// the best period, and the periods practiced; for the pace, its average, this period's, and its longest
    /// and shortest.
    public func summary(_ measure: PracticeInsights.Measure) -> [(title: String, value: String, help: String)] {
        if measure == .pace { return paceSummary }
        let total = total(measure), best = best(measure)
        return [("Total", Self.amount(total, measure), "\(measure.words) in \(length)"),
                ("Average a \(unit)", average(measure), "The total divided by \(countedNote)"),
                ("Best \(unit)", best > 0 ? Self.amount(best, measure) : "—", "The most in one \(unit) of \(length)"),
                ("\(unit.capitalized)s practiced", counted > 0 ? "\(practiced) of \(counted)" : "—",
                 "\(unit.capitalized)s with a practice, of \(countedNote)")]
    }

    private var paceSummary: [(title: String, value: String, help: String)] {
        let values = values(.pace), some = values.filter { $0 > 0 }
        let cycles = total(.cycles)
        func pace(_ value: Int?) -> String { value.map { $0 > 0 ? TimeText.brief(Double($0)) : "—" } ?? "—" }
        func when(_ value: Int?, _ word: String) -> String {
            guard let value, let index = values.lastIndex(of: value) else { return "No cycles in \(length)" }
            return "\(period(index)): the \(word) cycles, on average"
        }
        return [("Average", pace(cycles > 0 ? (2 * total(.time) + cycles) / (2 * cycles) : nil),
                 "The time practiced in \(length), divided by its cycles"),
                (scale.current, pace(values.last), "The time practiced \(scale.current.lowercased()), divided by its cycles"),
                ("Longest", pace(some.max()), when(some.max(), "longest")),
                ("Shortest", pace(some.min()), when(some.min(), "shortest"))]
    }

    /// The total over the periods counted, to the minute, or to a tenth of a cycle.
    public func average(_ measure: PracticeInsights.Measure) -> String {
        guard counted > 0 else { return "—" }
        let total = total(measure)
        if measure == .time { return HistoryText.minutes((2 * total + counted) / (2 * counted)) }
        return HistoryText.cycles(tenths: (20 * total + counted) / (2 * counted))
    }

    /// What the average and the count practiced are taken over.
    public var countedNote: String {
        counted == starts.count ? "the \(HistoryText.count(counted, unit)) shown"
                                : "the \(HistoryText.count(counted, unit)) since your first practice"
    }
}

extension PracticeInsights.StepTimes {
    public var total: Int { seconds.reduce(0, +) }
    public var isEmpty: Bool { cycles == 0 || total == 0 }

    /// A step's average time in a cycle: "1:02".
    public func average(_ step: Int) -> String {
        cycles > 0 ? TimeText.brief(Double((2 * seconds[step] + cycles) / (2 * cycles))) : "—"
    }

    /// A step's share of the time: "21%".
    public func share(_ step: Int) -> String {
        total > 0 ? "\((200 * seconds[step] + total) / (2 * total))%" : "—"
    }

    /// A step's bar, against the longest step's.
    public func length(_ step: Int) -> Double {
        let longest = seconds.max() ?? 0
        return longest > 0 ? Double(seconds[step]) / Double(longest) : 0
    }

    /// What the bars say, in a sentence or two. Steps within a twentieth of each other are about equal.
    public var note: String {
        guard !isEmpty, let most = seconds.max(), let least = seconds.min(),
              let longest = seconds.firstIndex(of: most), let shortest = seconds.firstIndex(of: least) else {
            return "Finish a cycle in the app, and how you spend it will show here."
        }
        let cycle = "A cycle takes \(TimeText.brief(Double((2 * total + cycles) / (2 * cycles)))) on average"
        if (most - least) * 20 <= most { return "\(cycle), shared about equally by its five steps." }
        return "\(cycle). Step \(longest + 1) gets the most of it, step \(shortest + 1) the least."
    }

    /// The cycles the averages are from.
    public var source: String {
        let counted = "Averages over \(HistoryText.count(cycles, "cycle"))"
        return untimed == 0 ? "\(counted)." : "\(counted); \(untimed) more had no step times."
    }
}

/// Words and numbers for the history, the same on the Mac and on the web.
public enum HistoryText {
    public static let months = ["January", "February", "March", "April", "May", "June", "July", "August",
                                "September", "October", "November", "December"]
    /// Sunday first.
    public static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// Whole minutes: "45 min", "2 hr 10 min", "2 hr"; "< 1 min" for a few seconds, "0 min" for none.
    public static func minutes(_ seconds: Int) -> String {
        let minutes = Int((Double(max(0, seconds)) / 60).rounded())
        if minutes == 0 { return seconds > 0 ? "< 1 min" : "0 min" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(grouped(minutes / 60)) hr" : "\(grouped(minutes / 60)) hr \(minutes % 60) min"
    }

    /// The shortest form, for a calendar day beside its cycles: "45m", "2h10", "2h"; "<1m" for a few
    /// seconds; empty for none.
    public static func compact(_ seconds: Int) -> String {
        let minutes = Int((Double(max(0, seconds)) / 60).rounded())
        if minutes == 0 { return seconds > 0 ? "<1m" : "" }
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(String(format: "%02d", minutes % 60))"
    }

    /// "1 cycle", "3 cycles", "1,200 cycles"
    public static func count(_ number: Int, _ singular: String) -> String {
        "\(grouped(number)) \(singular)\(number == 1 ? "" : "s")"
    }

    /// "1,200": thousands set apart.
    public static func grouped(_ number: Int) -> String {
        guard number >= 1000 else { return "\(number)" }
        return "\(grouped(number / 1000)),\(String(format: "%03d", number % 1000))"
    }

    /// "3.4 cycles", "3 cycles", "1 cycle"
    public static func cycles(tenths: Int) -> String { "\(decimal(tenths: tenths)) cycle\(tenths == 10 ? "" : "s")" }

    /// "3.4", "3"
    public static func decimal(tenths: Int) -> String {
        tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    /// "18 November 2026"
    public static func date(_ day: Int) -> String {
        let date = CivilDate(dayNumber: day)
        return "\(date.day) \(months[date.month - 1]) \(date.year)"
    }

    /// "Tuesday, 18 November"
    public static func dayTitle(_ day: Int) -> String {
        let date = CivilDate(dayNumber: day)
        return "\(weekdays[CivilDate.weekday(day)]), \(date.day) \(months[date.month - 1])"
    }

    /// "18 Nov"
    public static func shortDate(_ day: Int) -> String {
        let date = CivilDate(dayNumber: day)
        return "\(date.day) \(months[date.month - 1].prefix(3))"
    }

    /// "18 Nov 2026"
    public static func mediumDate(_ day: Int) -> String { "\(shortDate(day)) \(CivilDate(dayNumber: day).year)" }

    /// "18 Nov 2026", "5–10 Oct 2026", "28 Sep – 3 Oct 2026", "28 Dec 2025 – 3 Jan 2026"
    public static func dates(_ days: ClosedRange<Int>) -> String {
        let first = CivilDate(dayNumber: days.lowerBound), last = CivilDate(dayNumber: days.upperBound)
        if days.count == 1 { return mediumDate(days.lowerBound) }
        if first.year != last.year { return "\(mediumDate(days.lowerBound)) – \(mediumDate(days.upperBound))" }
        if first.month != last.month { return "\(shortDate(days.lowerBound)) – \(mediumDate(days.upperBound))" }
        return "\(first.day)–\(mediumDate(days.upperBound))"
    }

    /// "November 2026"
    public static func monthTitle(_ day: Int) -> String {
        let date = CivilDate(dayNumber: day)
        return "\(months[date.month - 1]) \(date.year)"
    }

    /// "6:42 am"
    public static func time(hour: Int, minute: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12):\(String(format: "%02d", minute)) \(hour < 12 ? "am" : "pm")"
    }

    /// The marks along the hours of the day: "12a", "3a", … "9p".
    public static func hourMark(_ hour: Int) -> String {
        "\(hour % 12 == 0 ? 12 : hour % 12)\(hour < 12 ? "a" : "p")"
    }
}
