import Foundation

/// What the history says, as the journey screen shows it: totals, streaks, the trend over recent
/// weeks, and the hours of the week the practitioner tends to practice. Computed from day numbers
/// alone, so web/history.js gives the same numbers and the same words.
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

    /// The last four weeks against the four before.
    public enum Trend: String, Sendable { case rising, steady, easing, beginning, resting }

    /// What the trend counts: the time practiced, or the cycles completed.
    public enum Measure: String, CaseIterable, Sendable { case time, cycles }

    /// A trend chart's span: each of the last 30 days, of the last 12 weeks, or of the last 12 months.
    public enum Scale: String, CaseIterable, Sendable { case days, weeks, months }

    /// One trend chart: each day, week or month of its span, oldest first, the last being today, this week
    /// or this month; with its time, cycles and practices.
    public struct Series: Equatable, Sendable {
        public let scale: Scale
        /// The first day of each period.
        public let starts: [Int]
        public let seconds: [Int]
        public let cycles: [Int]
        public let practices: [Int]
        /// The periods an average and the count practiced are taken over: all of them, or those since the
        /// one with the first practice.
        public let counted: Int

        public init(scale: Scale, starts: [Int], seconds: [Int], cycles: [Int], practices: [Int], counted: Int) {
            self.scale = scale
            self.starts = starts
            self.seconds = seconds
            self.cycles = cycles
            self.practices = practices
            self.counted = counted
        }

        public func values(_ measure: Measure) -> [Int] { measure == .time ? seconds : cycles }
        public func total(_ measure: Measure) -> Int { values(measure).reduce(0, +) }
        public func best(_ measure: Measure) -> Int { values(measure).max() ?? 0 }
        /// Periods with a practice begun in them.
        public var practiced: Int { practices.filter { $0 > 0 }.count }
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

    public static let weeksShown = 12
    public static let daysShown = 30
    public static let monthsShown = 12
    /// The hours of the week are read from the last twelve weeks.
    public static let rhythmDays = 84

    public let today: Int
    /// 0 is Sunday.
    public let firstWeekday: Int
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
    public let recent28: Int
    public let previous28: Int
    public let recentCycles28: Int
    public let previousCycles28: Int
    /// The time practiced in the last four weeks against the four before.
    public let trend: Trend
    /// The cycles completed in the last four weeks against the four before.
    public let cycleTrend: Trend
    /// Each of the last 30 days, of the last 12 weeks, and of the last 12 months.
    public let series: [Series]
    /// The first day of each of the last twelve weeks, oldest first; the last is this week.
    public let weekStarts: [Int]
    public let weekTotals: [Int]
    /// Seconds practiced in practices begun in each hour of each weekday, over the last twelve weeks:
    /// `heat[weekday][hour]`, Sunday first.
    public let heat: [[Int]]
    public let rhythmPractices: Int
    public let peak: Band?
    public let quiet: Band?
    /// The weekday with the most practice in the peak part of the day.
    public let busiestWeekday: Int?
    /// Mornings of the last 30 with a practice begun between 3 and 5 am.
    public let amritVelaMornings: Int
    /// The daily time that shows in full gold: most days of the last year with practice reach it.
    public let fullDay: Int
    private let days: [Int: Totals]
    private let quietIsQuiet: Bool

    public init(_ history: PracticeHistory, today: Int, firstWeekday: Int) {
        self.today = today
        self.firstWeekday = ((firstWeekday % 7) + 7) % 7
        var days: [Int: Totals] = [:]
        var all = Totals()
        var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var rhythmPractices = 0
        var amritVela = Set<Int>()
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
            }
            if (today - 29...today).contains(day) && (3...4).contains(record.start.hour) { amritVela.insert(day) }
        }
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
        func cycles(_ from: Int, _ to: Int) -> Int { (from...to).reduce(0) { $0 + (days[$1]?.cycles ?? 0) } }
        recent28 = span(today - 27, today)
        previous28 = span(today - 55, today - 28)
        recentCycles28 = cycles(today - 27, today)
        previousCycles28 = cycles(today - 55, today - 28)
        trend = Self.trend(recent28, previous28)
        cycleTrend = Self.trend(recentCycles28, previousCycles28)

        // A streak lives on through today until the day is over.
        var streak = 0
        var day = days[today] != nil ? today : today - 1
        while days[day] != nil {
            streak += 1
            day -= 1
        }
        currentStreak = streak
        var best = 0, run = 0, previous: Int?
        for active in days.keys.sorted() {
            run = previous.map { active == $0 + 1 } == true ? run + 1 : 1
            best = max(best, run)
            previous = active
        }
        bestStreak = best

        let thisWeek = today - (CivilDate.weekday(today) - self.firstWeekday + 7) % 7
        weekStarts = (0..<Self.weeksShown).map { thisWeek - 7 * (Self.weeksShown - 1 - $0) }
        weekTotals = weekStarts.map { span($0, $0 + 6) }

        // Each period runs to the day before the next begins; the last, to the end of its week or month.
        let current = CivilDate(dayNumber: today)
        let monthStarts = (0..<Self.monthsShown).map { index -> Int in
            let month = current.year * 12 + current.month - 1 - (Self.monthsShown - 1 - index)
            return CivilDate(year: month / 12, month: month % 12 + 1, day: 1)!.dayNumber
        }
        let nextMonth = current.month == 12 ? CivilDate(year: current.year + 1, month: 1, day: 1)
                                            : CivilDate(year: current.year, month: current.month + 1, day: 1)
        let firstDay = self.firstDay
        func makeSeries(_ scale: Scale, _ starts: [Int], end: Int) -> Series {
            let ends = starts.dropFirst().map { $0 - 1 } + [end]
            let practices = zip(starts, ends).map { start, end in
                (start...end).reduce(0) { $0 + (days[$1]?.practices ?? 0) }
            }
            // From the period with the first practice; none when there's no practice yet.
            let counted = firstDay.map { first in starts.count - (starts.lastIndex { $0 <= first } ?? 0) } ?? 0
            return Series(scale: scale, starts: starts, seconds: zip(starts, ends).map { span($0, $1) },
                          cycles: zip(starts, ends).map { cycles($0, $1) }, practices: practices,
                          counted: firstDay.map { $0 > today } == true ? 0 : counted)
        }
        series = [
            makeSeries(.days, (0..<Self.daysShown).map { today - (Self.daysShown - 1) + $0 }, end: today),
            makeSeries(.weeks, weekStarts, end: thisWeek + 6),
            makeSeries(.months, monthStarts, end: (nextMonth?.dayNumber ?? today + 1) - 1),
        ]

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

        // The 90th percentile of the last year's days with practice, and never under a minute.
        let year = days.filter { (today - 364...today).contains($0.key) }.map(\.value.seconds).sorted()
        fullDay = year.isEmpty ? 0 : max(60, year[(9 * year.count + 9) / 10 - 1])
    }

    public func totals(on day: Int) -> Totals { days[day] ?? Totals() }

    public func series(_ scale: Scale) -> Series { series.first { $0.scale == scale }! }

    private static func trend(_ recent: Int, _ previous: Int) -> Trend {
        if recent == 0 && previous == 0 { return .resting }
        if previous == 0 { return .beginning }
        let change = Double(recent - previous) / Double(previous)
        return change > 0.1 ? .rising : (change < -0.1 ? .easing : .steady)
    }

    /// How brightly a day shows on the calendar, from 0 (no practice) to 4 (a full day).
    public func level(forDay day: Int) -> Int {
        let seconds = totals(on: day).seconds
        guard seconds > 0, fullDay > 0 else { return 0 }
        return seconds >= fullDay ? 4 : 1 + 3 * seconds / fullDay
    }

    /// How brightly an hour of the week shows, from 0 to 4 (the hour with the most practice).
    public func heatLevel(weekday: Int, hour: Int) -> Int {
        let most = heat.joined().max() ?? 0
        let seconds = heat[weekday][hour]
        guard seconds > 0, most > 0 else { return 0 }
        return 1 + 3 * seconds / most
    }

    /// The day this week begins.
    public func weekStart(of day: Int) -> Int { day - (CivilDate.weekday(day) - firstWeekday + 7) % 7 }

    /// The seven weekdays in calendar order, starting with the first.
    public var weekdayOrder: [Int] { (0..<7).map { (firstWeekday + $0) % 7 } }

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

    /// Total practice time divided by completed cycles in practices begun today or in the six
    /// preceding calendar days. Includes manual and ended-early practices; no cycles means no average.
    public var averageCycleSeconds: Int? {
        guard last7Cycles > 0 else { return nil }
        return Int((Double(last7) / Double(last7Cycles)).rounded())
    }

    public func trend(_ measure: Measure) -> Trend { measure == .time ? trend : cycleTrend }

    /// What the trend card counts: "Trend · time practiced".
    public static func trendEyebrow(_ measure: Measure) -> String {
        measure == .time ? "Trend · time practiced" : "Trend · cycles completed"
    }

    public func trendTitle(_ measure: Measure) -> String {
        switch trend(measure) {
        case .rising: return "Rising"
        case .steady: return "Steady"
        case .easing: return "Easing off"
        case .beginning: return "Beginning"
        case .resting: return "Resting"
        }
    }

    /// The last four weeks against the four before, saying what's counted.
    public func trendDetail(_ measure: Measure) -> String {
        let (recent, previous) = measure == .time ? (recent28, previous28) : (recentCycles28, previousCycles28)
        let amount = measure == .time ? HistoryText.minutes(recent) + " practiced"
                                      : HistoryText.count(recent, "cycle") + " completed"
        let before = measure == .time ? HistoryText.minutes(previous) : "\(previous)"
        switch trend(measure) {
        case .rising, .easing:
            let change = Int((abs(Double(recent - previous)) / Double(previous) * 100).rounded())
            return "\(amount) in the last 4 weeks, \(recent > previous ? "up" : "down") \(change)% from \(before) in the 4 weeks before."
        case .steady: return "\(amount) in the last 4 weeks, about the same as the \(before) in the 4 weeks before."
        case .beginning: return "\(amount) in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here."
        case .resting:
            return measure == .time ? "No practice in the last 8 weeks. A single cycle begins again."
                                    : "No cycles completed in the last 8 weeks. A single cycle begins again."
        }
    }

    /// A few plain sentences about when the practitioner practices, and when they might.
    public var rhythmNotes: [String] {
        guard let peak, let busiestWeekday else {
            return ["Practice a few more times, and the hours you favor will show here."]
        }
        var notes = ["You practice most \(Self.phrase(peak)), especially on \(HistoryText.weekdays[busiestWeekday])s."]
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

    private static func phrase(_ band: Band) -> String {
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

extension PracticeInsights.Series {
    private var unit: String {
        switch scale {
        case .days: return "day"
        case .weeks: return "week"
        case .months: return "month"
        }
    }

    /// "Each day · last 30 days"
    public var title: String { "Each \(unit) · last \(HistoryText.count(starts.count, unit))" }

    /// Under the bars: the first period, the middle one, and the current one.
    public var labels: [String] {
        let first = starts[0], middle = starts[starts.count / 2]
        switch scale {
        case .days: return [HistoryText.shortDate(first), HistoryText.shortDate(middle), "Today"]
        case .weeks: return [HistoryText.shortDate(first), HistoryText.shortDate(middle), "This week"]
        case .months: return [HistoryText.shortMonth(first), HistoryText.shortMonth(middle), "This month"]
        }
    }

    /// One bar's period: "Wednesday, 18 November", "Week of 16 Nov", "November 2026".
    public func period(_ index: Int) -> String {
        switch scale {
        case .days: return HistoryText.dayTitle(starts[index])
        case .weeks: return "Week of \(HistoryText.shortDate(starts[index]))"
        case .months: return HistoryText.monthTitle(starts[index])
        }
    }

    /// "45 min" or "3 cycles".
    public static func amount(_ value: Int, _ measure: PracticeInsights.Measure) -> String {
        measure == .time ? HistoryText.minutes(value) : HistoryText.count(value, "cycle")
    }

    /// One bar, for its tooltip and VoiceOver: "Wednesday, 18 November: 45 min".
    public func bar(_ index: Int, _ measure: PracticeInsights.Measure) -> String {
        "\(period(index)): \(Self.amount(values(measure)[index], measure))"
    }

    /// The chart for VoiceOver: what it counts, then each bar, oldest first.
    public func spoken(_ measure: PracticeInsights.Measure) -> String {
        "\(measure == .time ? "Time practiced" : "Cycles completed") \(title.lowercased()), oldest first: "
            + starts.indices.map { bar($0, measure) }.joined(separator: "; ")
    }

    /// The four numbers under the chart, each a title, its value, and what it means: the total, the
    /// average, the best period, and the periods practiced.
    public func summary(_ measure: PracticeInsights.Measure) -> [(title: String, value: String, help: String)] {
        let total = total(measure), best = best(measure)
        let span = "the last \(HistoryText.count(starts.count, unit))"
        return [("Total", Self.amount(total, measure),
                 "\(measure == .time ? "Time practiced" : "Cycles completed") in \(span)"),
                ("Average a \(unit)", average(measure), "The total divided by \(countedNote)"),
                ("Best \(unit)", best > 0 ? Self.amount(best, measure) : "—", "The most in one \(unit) of \(span)"),
                ("\(unit.capitalized)s practiced", counted > 0 ? "\(practiced) of \(counted)" : "—",
                 "\(unit.capitalized)s with a practice, of \(countedNote)")]
    }

    /// The total over the periods counted, to the minute, or to a tenth of a cycle.
    public func average(_ measure: PracticeInsights.Measure) -> String {
        guard counted > 0 else { return "—" }
        let total = total(measure)
        if measure == .time { return HistoryText.minutes((2 * total + counted) / (2 * counted)) }
        let tenths = (20 * total + counted) / (2 * counted)
        return tenths % 10 == 0 ? HistoryText.count(tenths / 10, "cycle") : "\(tenths / 10).\(tenths % 10) cycles"
    }

    /// What the average and the count practiced are taken over.
    public var countedNote: String {
        counted == starts.count ? "the \(HistoryText.count(counted, unit)) shown"
                                : "the \(HistoryText.count(counted, unit)) since your first practice"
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
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }

    /// The shortest form, for a calendar day beside its cycles: "45m", "2h10", "2h"; "<1m" for a few
    /// seconds; empty for none.
    public static func compact(_ seconds: Int) -> String {
        let minutes = Int((Double(max(0, seconds)) / 60).rounded())
        if minutes == 0 { return seconds > 0 ? "<1m" : "" }
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(String(format: "%02d", minutes % 60))"
    }

    public static func count(_ number: Int, _ singular: String) -> String {
        "\(number) \(singular)\(number == 1 ? "" : "s")"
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

    /// "Nov 2026"
    public static func shortMonth(_ day: Int) -> String {
        let date = CivilDate(dayNumber: day)
        return "\(months[date.month - 1].prefix(3)) \(date.year)"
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
