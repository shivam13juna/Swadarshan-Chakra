import Foundation

/// A chart whose lines only ever rise, as practice adds up day by day: this month's beside last month's
/// (`MonthComparison`), or all practice so far (`Lifetime`). The trend card shows either in place of its bars.
/// Everything here has its like in web/history.js, with the same numbers and words.
public protocol RunningTotals: Sendable {
    /// The places along the chart, each with a date under it and a tooltip, and the one under way.
    var places: Int { get }
    var current: Int { get }
    /// What each line is, when there's more than one.
    var names: [String] { get }
    /// The lines, the one that's growing first.
    func lines(_ measure: PracticeInsights.Measure) -> [[RunningPoint]]
    func tick(_ place: Int) -> (main: String, sub: String)
    /// One place's tooltip; empty where no line has reached.
    func tooltip(_ place: Int, _ measure: PracticeInsights.Measure) -> String

    func eyebrow(_ measure: PracticeInsights.Measure) -> String
    func trend(_ measure: PracticeInsights.Measure) -> PracticeInsights.Trend
    func title(_ measure: PracticeInsights.Measure) -> String
    func detail(_ measure: PracticeInsights.Measure) -> String
    /// The four numbers beside the chart, each a title, its value, and what it means.
    func summary(_ measure: PracticeInsights.Measure) -> [(title: String, value: String, help: String)]
    /// The chart for VoiceOver.
    func spoken(_ measure: PracticeInsights.Measure) -> String
}

/// How far along the chart, from 0 to 1, and the total there.
public struct RunningPoint: Equatable, Sendable {
    public let x: Double
    public let value: Int

    public init(x: Double, value: Int) {
        self.x = x
        self.value = value
    }
}

extension RunningTotals {
    /// The top of the chart: the most any of its lines reaches.
    public func top(_ measure: PracticeInsights.Measure) -> Int {
        max(1, lines(measure).joined().map(\.value).max() ?? 0)
    }

    /// Round amounts to rule the chart at, no more than four: every 30 min, say, or every 50 cycles.
    public func rules(_ measure: PracticeInsights.Measure) -> [(value: Int, label: String)] {
        let top = top(measure), minutes = measure == .time ? [60, 120, 300, 600, 900, 1800] : []
        var step = minutes.first { top / $0 <= 4 }, unit = measure == .time ? 3600 : 1
        while step == nil {
            step = [unit, 2 * unit, 5 * unit].first { top / $0 <= 4 }
            unit *= 10
        }
        return stride(from: step!, through: top, by: step!).map { ($0, PracticeInsights.Series.amount($0, measure)) }
    }
}

extension PracticeInsights {
    /// What the trend card's drop-down offers: a chart of days, weeks or months, or a running total.
    public enum Chart: Hashable, Sendable {
        case span(Span), months, lifetime

        public var title: String {
            switch self {
            case .span(let span): return span.title
            case .months: return "This month and last"
            case .lifetime: return "Lifetime"
            }
        }

        /// The drop-down's two parts, each under its heading.
        public static let groups: [(title: String, charts: [Chart])] = [
            ("Trend", Span.allCases.map(Chart.span)), ("Running totals", [.months, .lifetime])
        ]
    }

    /// The running total a chart shows; nil for the charts of days, weeks and months.
    public func running(_ chart: Chart) -> (any RunningTotals)? {
        switch chart {
        case .span: return nil
        case .months: return months
        case .lifetime: return lifetime
        }
    }

    /// The running total at the end of each of these days.
    fileprivate static func adding(_ days: [Int: Totals], from first: Int, through last: Int) -> [Totals] {
        var sum = Totals()
        return stride(from: first, through: last, by: 1).map { day in
            sum.seconds += days[day]?.seconds ?? 0
            sum.practices += days[day]?.practices ?? 0
            sum.cycles += days[day]?.cycles ?? 0
            return sum
        }
    }

    /// A line through each day's total, from nothing: only the days where it bends, and its ends.
    fileprivate static func line(from start: Double, _ totals: [Totals], _ measure: Measure, at x: (Int) -> Double) -> [RunningPoint] {
        let values = totals.map { $0.amount(measure) }
        return [RunningPoint(x: start, value: 0)] + values.indices.filter { index in
            index == 0 || index == values.count - 1 || values[index - 1] != values[index] || values[index] != values[index + 1]
        }.map { RunningPoint(x: x($0), value: values[$0]) }
    }

    // MARK: This month and last

    /// This month's practice so far beside last month's, each adding up day by day, to show whether there's more
    /// of it than there was by the same day.
    public struct MonthComparison: Equatable, Sendable {
        /// The first day of this month, and of last month.
        public let start: Int
        public let lastStart: Int
        /// The days in this month.
        public let length: Int
        public let today: Int
        /// The running total at the end of each day of this month so far. Today counts once there's a practice in it,
        /// as it isn't over.
        public let now: [Totals]
        /// The same for every day of last month.
        public let last: [Totals]
        /// This month's days with a practice, and the days so far, from the first practice when that was this month.
        public let practiced: Int
        public let counted: Int
        /// Practice began this month, so there's no month to compare it with.
        public let isFirst: Bool

        init(days: [Int: Totals], today: Int, firstDay: Int?) {
            let start = PracticeInsights.start(.months, of: today), lastStart = PracticeInsights.start(.months, of: today, offset: -1)
            let through = days[today] == nil ? today - 1 : today
            self.today = today
            self.start = start
            self.lastStart = lastStart
            length = PracticeInsights.start(.months, of: today, offset: 1) - start
            now = PracticeInsights.adding(days, from: start, through: through)
            last = PracticeInsights.adding(days, from: lastStart, through: start - 1)
            practiced = (start...today).filter { days[$0] != nil }.count
            counted = max(0, through - max(start, firstDay ?? start) + 1)
            isFirst = firstDay.map { (start...today).contains($0) } ?? false
        }

        /// The day of last month this one is compared with: as many days in, or its last.
        private var day: Int { min(max(now.count, 1), last.count) }
        private var total: Totals { now.last ?? Totals() }
        private var then: Totals { last[day - 1] }
        private var lastTotal: Totals { last[last.count - 1] }
        private var month: String { HistoryText.months[CivilDate(dayNumber: start).month - 1] }
        private var lastMonth: String { HistoryText.months[CivilDate(dayNumber: lastStart).month - 1] }

        /// How much more there is than by the same day last month, in cycles or in whole minutes, as the words
        /// have them; less than nothing when there's less.
        private func lead(_ measure: Measure) -> Int {
            func shown(_ totals: Totals) -> Int {
                measure == .cycles ? totals.cycles : Int((Double(totals.seconds) / 60).rounded())
            }
            return shown(total) - shown(then)
        }
    }

    // MARK: Lifetime

    /// All practice so far, adding up day by day since the first.
    public struct Lifetime: Equatable, Sendable {
        public let timeline: Timeline
        /// The day of the first practice.
        public let first: Int
        /// The running total at the end of each day, from the first practice's through today.
        public let totals: [Totals]
        /// Days with a practice.
        public let practiced: Int
        /// The last 30 days'.
        public let recent: Totals

        init(days: [Int: Totals], today: Int, firstDay: Int?) {
            first = min(firstDay ?? today, today)
            timeline = Timeline(from: first, to: today)
            totals = PracticeInsights.adding(days, from: first, through: today)
            practiced = days.keys.filter { $0 <= today }.count
            recent = PracticeInsights.adding(days, from: today - 29, through: today).last!
        }

        private var total: Totals { totals[totals.count - 1] }
        private var today: Int { first + totals.count - 1 }

        /// The total by the end of a period, and what the period added to it.
        private func period(_ place: Int, _ measure: Measure) -> (total: Int, added: Int) {
            func total(through day: Int) -> Int { day < first ? 0 : totals[min(day, today) - first].amount(measure) }
            let end = total(through: timeline.bounds[place + 1] - 1)
            return (end, end - total(through: timeline.bounds[place] - 1))
        }
    }

    /// Days cut into a chart's places: one for each day for up to two weeks, then for each week, month, quarter or
    /// year, whichever is the first to make no more than fourteen.
    public struct Timeline: Equatable, Sendable {
        public let scale: Scale
        /// The first day of each period, then the day after the last one.
        public let bounds: [Int]

        public init(from first: Int, to last: Int) {
            var scale = Scale.days, bounds: [Int] = []
            for candidate in Scale.allCases {
                scale = candidate
                bounds = [PracticeInsights.start(scale, of: first)]
                while bounds.last! <= last, bounds.count <= 14 || scale == .years {
                    bounds.append(PracticeInsights.start(scale, of: bounds.last!, offset: 1))
                }
                if bounds.last! > last { break }
            }
            self.scale = scale
            self.bounds = bounds
        }

        public var count: Int { bounds.count - 1 }

        /// The period a day falls in.
        public func place(of day: Int) -> Int { max(0, (bounds.dropLast().lastIndex { $0 <= day } ?? 0)) }

        /// How far along the chart a day begins, or, with `share`, how far through it.
        public func position(_ day: Int, through share: Double = 0) -> Double {
            let place = place(of: day)
            let length = Double(bounds[place + 1] - bounds[place])
            return (Double(place) + (Double(day - bounds[place]) + share) / length) / Double(count)
        }

        /// The date under a place, in its shortest form.
        public func tick(_ place: Int) -> (main: String, sub: String) { scale.tick(bounds[place], first: place == 0) }

        /// "day by day", "week by week"
        public var pace: String { "\(scale.unit) by \(scale.unit)" }
    }
}

extension PracticeInsights.Totals {
    /// Its time in seconds, or its cycles.
    func amount(_ measure: PracticeInsights.Measure) -> Int { measure == .cycles ? cycles : seconds }
}

// MARK: This month and last, in words

extension PracticeInsights.MonthComparison: RunningTotals {
    public var places: Int { max(length, last.count) }
    public var current: Int { today - start }
    public var names: [String] { isFirst ? [month] : [month, lastMonth] }

    public func lines(_ measure: PracticeInsights.Measure) -> [[RunningPoint]] {
        (isFirst ? [now] : [now, last]).map { totals in
            PracticeInsights.line(from: 0, totals, measure) { (Double($0) + 0.5) / Double(places) }
        }
    }

    public func tick(_ place: Int) -> (main: String, sub: String) { ("\(place + 1)", "") }

    public func tooltip(_ place: Int, _ measure: PracticeInsights.Measure) -> String {
        [(now, month), (isFirst ? [] : last, lastMonth)].filter { place < $0.0.count }.map { totals, month in
            "By \(place + 1) \(month): \(PracticeInsights.Series.amount(totals[place].amount(measure), measure))"
        }.joined(separator: "\n")
    }

    public func eyebrow(_ measure: PracticeInsights.Measure) -> String { "This month and last · \(measure.words.lowercased())" }

    /// Rising when it's ahead of last month by the same day, easing when it's behind.
    public func trend(_ measure: PracticeInsights.Measure) -> PracticeInsights.Trend {
        if total.amount(measure) == 0 && lastTotal.amount(measure) == 0 { return .resting }
        if isFirst || now.isEmpty { return .beginning }
        let lead = lead(measure)
        return lead == 0 ? .steady : (lead > 0 ? .rising : .easing)
    }

    /// "1 hr 10 min ahead", "3 cycles behind", "Level with last month"
    public func title(_ measure: PracticeInsights.Measure) -> String {
        let lead = abs(lead(measure))
        let amount = PracticeInsights.Series.amount(measure == .cycles ? lead : lead * 60, measure)
        switch trend(measure) {
        case .rising: return "\(amount) ahead"
        case .steady: return "Level with last month"
        case .easing: return "\(amount) behind"
        case .beginning: return isFirst ? "Your first month" : "A new month"
        case .resting: return "Resting"
        }
    }

    /// "5 hr 30 min so far in November, against 4 hr 20 min by 18 October."
    public func detail(_ measure: PracticeInsights.Measure) -> String {
        func amount(_ totals: PracticeInsights.Totals) -> String { PracticeInsights.Series.amount(totals.amount(measure), measure) }
        switch trend(measure) {
        case .resting:
            return "\(measure == .time ? "No practice" : "No cycles completed") this month or last. A single cycle begins again."
        case .beginning:
            return isFirst ? "\(amount(total)) so far. From next month, the two will show side by side."
                           : "\(lastMonth) came to \(amount(lastTotal)). Your next cycle begins \(month)."
        default:
            return "\(amount(total)) so far in \(month), against \(then.amount(measure) == 0 ? "none" : amount(then)) "
                + (now.count >= last.count ? "in all of \(lastMonth)." : "by \(day) \(lastMonth).")
        }
    }

    public func summary(_ measure: PracticeInsights.Measure) -> [(title: String, value: String, help: String)] {
        func amount(_ totals: PracticeInsights.Totals) -> String {
            isFirst ? "—" : PracticeInsights.Series.amount(totals.amount(measure), measure)
        }
        return [("\(month) so far", PracticeInsights.Series.amount(total.amount(measure), measure), "\(measure.words) since 1 \(month)"),
                ("By \(day) \(lastMonth)", amount(then), "\(measure.words) last month by the same day"),
                ("All of \(lastMonth)", amount(lastTotal), "\(measure.words) in the whole of last month"),
                ("Days practiced", counted > 0 ? "\(practiced) of \(counted)" : "—",
                 "Days with a practice this month, of the \(HistoryText.count(counted, "day")) \(isFirst ? "since your first" : "so far")")]
    }

    public func spoken(_ measure: PracticeInsights.Measure) -> String {
        "\(measure.words), adding up day by day. "
            + summary(measure).prefix(isFirst ? 1 : 3).map { "\($0.title): \($0.value)" }.joined(separator: "; ")
    }
}

// MARK: Lifetime, in words

extension PracticeInsights.Lifetime: RunningTotals {
    public var places: Int { timeline.count }
    public var current: Int { timeline.count - 1 }
    public var names: [String] { [] }

    public func lines(_ measure: PracticeInsights.Measure) -> [[RunningPoint]] {
        [PracticeInsights.line(from: timeline.position(first), totals, measure) { timeline.position(first + $0, through: 0.5) }]
    }

    public func tick(_ place: Int) -> (main: String, sub: String) { timeline.tick(place) }

    public func tooltip(_ place: Int, _ measure: PracticeInsights.Measure) -> String {
        let (total, added) = period(place, measure)
        return "\(timeline.scale.period(timeline.bounds[place])): \(PracticeInsights.Series.amount(added, measure))\n"
            + "In all \(place == current ? "so far" : "by then"): \(PracticeInsights.Series.amount(total, measure))"
    }

    public func eyebrow(_ measure: PracticeInsights.Measure) -> String { "Lifetime · \(measure.words.lowercased())" }

    public func trend(_ measure: PracticeInsights.Measure) -> PracticeInsights.Trend { total.amount(measure) > 0 ? .rising : .resting }

    /// All of it: "26 hr 40 min", "302 cycles"
    public func title(_ measure: PracticeInsights.Measure) -> String {
        trend(measure) == .resting ? "Resting" : PracticeInsights.Series.amount(total.amount(measure), measure)
    }

    public func detail(_ measure: PracticeInsights.Measure) -> String {
        guard trend(measure) != .resting else {
            return "\(measure == .time ? "No practice" : "No cycles completed") yet. A single cycle begins it."
        }
        return "Since \(HistoryText.date(first)): \(HistoryText.count(total.practices, "practice")) on \(HistoryText.count(practiced, "day"))."
    }

    public func summary(_ measure: PracticeInsights.Measure) -> [(title: String, value: String, help: String)] {
        let practices = total.practices
        let average = measure == .cycles ? HistoryText.cycles(tenths: practices > 0 ? (20 * total.cycles + practices) / (2 * practices) : 0)
                                         : HistoryText.minutes(practices > 0 ? (2 * total.seconds + practices) / (2 * practices) : 0)
        return [("Last 30 days", PracticeInsights.Series.amount(recent.amount(measure), measure), "\(measure.words) in the last 30 days"),
                ("Average sitting", practices > 0 ? average : "—", "The total divided by the practices"),
                ("Practices", HistoryText.grouped(practices), "Practices since \(HistoryText.date(first))"),
                ("Days practiced", practices > 0 ? "\(HistoryText.grouped(practiced)) of \(HistoryText.grouped(totals.count))" : "—",
                 "Days with a practice, of the \(HistoryText.count(totals.count, "day")) since your first")]
    }

    public func spoken(_ measure: PracticeInsights.Measure) -> String {
        "\(measure.words) in all, \(timeline.pace), oldest first: " + (0..<places).map { place in
            "\(timeline.scale.period(timeline.bounds[place])): \(PracticeInsights.Series.amount(period(place, measure).total, measure))"
        }.joined(separator: "; ")
    }
}
