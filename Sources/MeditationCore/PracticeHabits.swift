import Foundation

// The year at a glance, how long sittings run in each part of the day, and how each step's time has changed.
// Everything here has its like in web/history.js, with the same numbers and words.

// MARK: A year at a glance

extension PracticeInsights {
    /// One month of the calendar's year.
    public struct Month: Equatable, Sendable {
        /// Its first day, and how many it has.
        public let start: Int
        public let length: Int
        public let totals: Totals
        /// Days with a practice.
        public let practiced: Int

        /// "Nov"; "Jan 2027" where a year begins, or a page does.
        public func name(first: Bool) -> String {
            let (month, year) = Scale.months.tick(start, first: first)
            return year.isEmpty ? month : "\(month) \(year)"
        }

        /// What it comes to, in the calendar's short form: "5h12", "42"; empty for none.
        public func figure(_ measure: Measure) -> String {
            measure == .cycles ? (totals.cycles > 0 ? HistoryText.grouped(totals.cycles) : "") : HistoryText.compact(totals.seconds)
        }

        /// "November 2026: 5 hr 12 min, 42 cycles, 18 days practiced"
        public var spoken: String {
            let title = HistoryText.monthTitle(start)
            guard practiced > 0 else { return "\(title): no practice" }
            return "\(title): \(HistoryText.minutes(totals.seconds)), \(HistoryText.count(totals.cycles, "cycle")), \(HistoryText.count(practiced, "day")) practiced"
        }
    }

    /// The twelve months that end `pages` years before this one, oldest first.
    public func year(back pages: Int = 0) -> [Month] {
        (0..<12).map { index in
            let offset = index - 11 - 12 * pages
            let start = Self.start(.months, of: today, offset: offset), end = Self.start(.months, of: today, offset: offset + 1)
            let active = (start..<end).map(totals(on:)).filter { $0.practices > 0 }
            return Month(start: start, length: end - start, totals: active.reduce(into: Totals()) { sum, day in
                sum.seconds += day.seconds
                sum.practices += day.practices
                sum.cycles += day.cycles
            }, practiced: active.count)
        }
    }

    /// The page of the year a month falls on, counting back from this one.
    public func yearPage(of month: Int) -> Int {
        func index(_ day: Int) -> Int { CivilDate(dayNumber: day).year * 12 + CivilDate(dayNumber: day).month }
        return max(0, index(today) - index(month)) / 12
    }

    /// "Last 12 months", then "Dec 2024 – Nov 2025"
    public func yearTitle(back pages: Int) -> String {
        guard pages > 0 else { return "Last 12 months" }
        func name(_ offset: Int) -> String {
            let date = CivilDate(dayNumber: Self.start(.months, of: today, offset: offset - 12 * pages))
            return "\(HistoryText.months[date.month - 1].prefix(3)) \(date.year)"
        }
        return "\(name(-11)) – \(name(0))"
    }

    /// Under the year: "62 days practiced · 26 hr 40 min"
    public static func yearSummary(_ months: [Month], _ measure: Measure) -> String {
        let amount = months.reduce(0) { $0 + $1.totals.amount(measure) }
        return "\(HistoryText.count(months.reduce(0) { $0 + $1.practiced }, "day")) practiced · \(Series.amount(amount, measure))"
    }
}

// MARK: Parts of the day

extension PracticeInsights.Band {
    /// As the list has them, from before dawn round to midnight and past it.
    public static let fromDawn: [Self] = [.earlyMorning, .morning, .afternoon, .evening, .night, .lateNight]

    public var title: String {
        switch self {
        case .lateNight: return "Late night"
        case .earlyMorning: return "Early morning"
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }

    public var hours: String {
        switch self {
        case .lateNight: return "midnight–4 am"
        case .earlyMorning: return "4–7 am"
        case .morning: return "7 am–noon"
        case .afternoon: return "noon–5 pm"
        case .evening: return "5–9 pm"
        case .night: return "9 pm–midnight"
        }
    }
}

extension PracticeInsights {
    /// How long sittings run in each part of the day, over the last twelve weeks.
    public struct Sittings: Equatable, Sendable {
        /// The practices begun in each part of the day, in `Band` order: their time, count and cycles.
        public let totals: [Totals]

        public init(totals: [Totals]) { self.totals = totals }

        /// A part of the day is compared once it has this many sittings: one long one doesn't make a habit.
        static let enough = 3

        /// Its average sitting, in seconds; nil without one.
        public func average(_ band: Band) -> Int? {
            let (seconds, count) = (totals[band.rawValue].seconds, totals[band.rawValue].practices)
            return count > 0 ? (2 * seconds + count) / (2 * count) : nil
        }

        /// "32 min", or "—"
        public func value(_ band: Band) -> String { average(band).map(HistoryText.minutes) ?? "—" }

        /// "14 sittings"; empty for none.
        public func count(_ band: Band) -> String {
            totals[band.rawValue].practices > 0 ? HistoryText.count(totals[band.rawValue].practices, "sitting") : ""
        }

        /// Its bar, against the longest.
        public func length(_ band: Band) -> Double {
            let longest = Band.allCases.compactMap(average).max() ?? 0
            return longest > 0 ? Double(average(band) ?? 0) / Double(longest) : 0
        }

        /// The parts of the day with enough sittings, and which of them have the longest and the shortest.
        private var compared: [Band] { Band.fromDawn.filter { totals[$0.rawValue].practices >= Self.enough } }
        private var most: Band? { compared.max { average($0)! < average($1)! } }
        private var least: Band? { compared.min { average($0)! < average($1)! } }

        /// The part of the day with the longest sittings; nil until two can be compared, or when they're within a
        /// twentieth of each other.
        public var longest: Band? {
            guard let most, let least, (average(most)! - average(least)!) * 20 > average(most)! else { return nil }
            return most
        }

        /// What the bars say: "You sit longest in the early morning: 32 min on average, against 18 min in the evening."
        public var note: String {
            guard let most, let least else { return "Practice a few more times, and when you sit longest will show here." }
            if compared.count == 1 { return "You sit \(value(most)) on average \(PracticeInsights.phrase(most))." }
            guard longest != nil else { return "You sit about as long whatever the time of day, \(value(most)) on average." }
            return "You sit longest \(PracticeInsights.phrase(most)): \(value(most)) on average, against \(value(least)) \(PracticeInsights.phrase(least))."
        }

        /// The sittings the averages are from.
        public var source: String {
            "Averages over \(HistoryText.count(totals.reduce(0) { $0 + $1.practices }, "sitting")), by when each began."
        }

        /// One row, for its tooltip and VoiceOver: "Early morning, 4–7 am: 32 min on average over 14 sittings"
        public func spoken(_ band: Band) -> String {
            "\(band.title), \(band.hours): \(average(band) == nil ? "no practice" : "\(value(band)) on average over \(count(band))")"
        }
    }
}

// MARK: Each step's time, over the whole practice

extension PracticeInsights {
    /// Each step's average time in a cycle, period by period since the first practice whose step times were kept.
    public struct StepTrend: Equatable, Sendable {
        public let timeline: Timeline
        /// Each period's time in each of the five steps, over its cycles whose step times were kept.
        public let seconds: [[Int]]
        public let cycles: [Int]
        private let today: Int

        init(_ records: [PracticeRecord], today: Int) {
            self.today = today
            let timed = records.filter { $0.steps != nil && $0.cycles > 0 && $0.day <= today }
            timeline = Timeline(from: timed.map(\.day).min() ?? today, to: today)
            var seconds = Array(repeating: Array(repeating: 0, count: Stage.all.count), count: timeline.count)
            var cycles = Array(repeating: 0, count: timeline.count)
            for record in timed {
                let place = timeline.place(of: record.day)
                cycles[place] += record.cycles
                for (step, time) in record.steps!.enumerated() { seconds[place][step] += time }
            }
            self.seconds = seconds
            self.cycles = cycles
        }

        /// The periods with a cycle in them.
        private var known: [Int] { cycles.indices.filter { cycles[$0] > 0 } }
        public var isEmpty: Bool { known.isEmpty }
        /// "August"; and "in November", "on 18 Nov"
        private var first: String { timeline.scale.name(timeline.bounds[known.first!], today: today) }
        private var last: String { timeline.scale.when(timeline.bounds[known.last!], today: today) }

        /// A step's average in one period, in seconds; nil without a cycle.
        public func average(_ step: Int, _ place: Int) -> Int? {
            cycles[place] > 0 ? (2 * seconds[place][step] + cycles[place]) / (2 * cycles[place]) : nil
        }

        /// A step's averages, the first period's to the last's.
        private func averages(_ step: Int) -> [Int] { known.map { average(step, $0)! } }
        private func change(_ step: Int) -> Int { averages(step).last! - averages(step).first! }

        /// A step's average now: "1:02".
        public func now(_ step: Int) -> String { isEmpty ? "—" : TimeText.brief(Double(averages(step).last!)) }

        /// And how that's changed since the first: "+0:18", "−0:04", "same".
        public func difference(_ step: Int) -> String {
            guard known.count > 1 else { return "" }
            let change = change(step)
            return change == 0 ? "same" : "\(change > 0 ? "+" : "−")\(TimeText.brief(Double(abs(change))))"
        }

        /// A step's line: how far along the chart each period is and how high, both from 0 to 1. Every step's is
        /// drawn to one scale, about its own middle, so the one that changed most is the one that moves most; a
        /// change of less than a tenth of the longest step stays small.
        public func line(_ step: Int) -> [(x: Double, y: Double)] {
            guard !isEmpty else { return [] }
            let all = Stage.all.indices.map(averages)
            let reach = max(1, all.map { Double($0.max()! - $0.min()!) }.max()!, Double(all.joined().max()!) / 10)
            let middle = Double(all[step].max()! + all[step].min()!) / 2
            return zip(known, all[step]).map { place, value in
                ((Double(place) + 0.5) / Double(timeline.count), 0.5 + (Double(value) - middle) / reach)
            }
        }

        /// Which step has grown the most, or else shortened the most, or that they all have, each by at least half as
        /// much; a twentieth either way is much the same.
        public var note: String {
            guard !isEmpty else { return "Finish a cycle in the app, and how you spend it will show here." }
            guard known.count > 1 else {
                return "This is your first \(timeline.scale.unit) of step times. From the next, how each step changes will show here."
            }
            let steps = Stage.all.indices
            func told(_ step: Int, _ verb: String) -> String {
                "Step \(step + 1) has \(verb) the most since \(first): \(TimeText.brief(Double(averages(step).first!))) to \(now(step)) a cycle."
            }
            func cycle(_ place: Int) -> String {
                let total = seconds[place].reduce(0, +), count = cycles[place]
                return TimeText.brief(Double((2 * total + count) / (2 * count)))
            }
            let whole = "since \(first): a cycle took \(cycle(known.first!)) then, and \(cycle(known.last!)) \(last)."
            func matters(_ step: Int) -> Bool { abs(change(step)) * 20 > averages(step).first! }
            let most = steps.map(change).max()!, least = steps.map(change).min()!
            if let step = steps.first(where: { change($0) == most }), most > 0, matters(step) {
                return least * 2 >= most ? "Every step has grown \(whole)" : told(step, "grown")
            }
            if let step = steps.first(where: { change($0) == least }), least < 0, matters(step) {
                return most * 2 <= least ? "Every step has shortened \(whole)" : told(step, "shortened")
            }
            return "Much the same \(whole)"
        }

        /// What the numbers at the end of each row are.
        public var source: String {
            guard known.count > 1 else { return "Average times \(last)." }
            return "Average times \(last), and the change since \(first)."
        }

        /// One place on a step's line: "November 2026: 1:02 a cycle"
        public func tooltip(_ step: Int, _ place: Int) -> String {
            "\(timeline.scale.period(timeline.bounds[place])): \(average(step, place).map { "\(TimeText.brief(Double($0))) a cycle" } ?? "no step times")"
        }

        /// A step's row for VoiceOver: "1:20 a cycle in November, +0:18 since August"
        public func spoken(_ step: Int) -> String {
            guard !isEmpty else { return "no step times" }
            let now = "\(now(step)) a cycle \(last)"
            return known.count > 1 ? "\(now), \(difference(step)) since \(first)" : now
        }
    }
}
