import Foundation
import MeditationCore

/// The practice history, its backup file, and the insights drawn from it. Tests/web/history-checks.mjs
/// asserts the same numbers and words on the same fixture, so the Mac and the web read each other's backups.
struct PracticeHistoryTests {
    private static let fixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("fixtures/history-v1.json")
    private let today = 20775   // Wednesday, 18 November 2026

    private func fixture() throws -> Data { try Data(contentsOf: Self.fixtureURL) }
    private func time(_ text: String) -> PracticeTime { PracticeTime(text)! }
    private func record(_ id: String, _ start: String, _ seconds: Int, cycles: Int = 1, planned: Int? = nil) -> PracticeRecord {
        PracticeRecord(id: id, start: time(start), seconds: seconds, cycles: cycles, planned: planned ?? cycles,
                       timing: .perStep, steps: nil, device: nil)!
    }
    private func dayRecord(_ offset: Int, _ seconds: Int) -> PracticeRecord {
        let date = CivilDate(dayNumber: today - offset)
        return record("d\(offset)", String(format: "%04d-%02d-%02dT07:00:00+05:30", date.year, date.month, date.day), seconds)
    }

    func testCalendarDays() {
        Check.equal(CivilDate(year: 1970, month: 1, day: 1)!.dayNumber, 0)
        Check.equal(CivilDate(year: 2026, month: 11, day: 18)!.dayNumber, today)
        Check.equal(CivilDate.weekday(0), 4)
        Check.equal(CivilDate.weekday(today), 3)
        Check.equal(CivilDate.days(inMonth: 2, year: 2024), 29)
        Check.equal(CivilDate.days(inMonth: 2, year: 2100), 28)
        Check.equal(CivilDate.days(inMonth: 2, year: 2000), 29)
        var roundTrips = true
        for day in stride(from: 0, to: 40000, by: 37) where CivilDate(dayNumber: day).dayNumber != day { roundTrips = false }
        Check.isTrue(roundTrips)
        Check.equal(CivilDate(dayNumber: 20513), CivilDate(year: 2026, month: 3, day: 1)!)
        Check.isNil(CivilDate(year: 2026, month: 2, day: 29))
    }

    func testPracticeTimes() {
        let india = time("2026-11-18T06:42:10+05:30")
        Check.equal([india.dayNumber, india.hour, india.minute, india.second, india.offset], [today, 6, 42, 10, 330])
        Check.equal(india.instant, today * 86400 + 6 * 3600 + 42 * 60 + 10 - 330 * 60)
        Check.equal(time("2026-11-18T01:12:10Z").instant, india.instant)
        Check.equal(time("2026-10-25T06:30:00-07:00").offset, -420)
        for bad in ["2026-11-18T06:42:10", "2026-11-18 06:42:10Z", "2026-13-01T00:00:00Z", "2026-11-18T24:00:00Z",
                    "2026-11-18T06:42:10+15:00", "2026-02-29T00:00:00Z", "1969-12-31T23:59:59Z", "2026-11-18T06:42:10.5Z",
                    "2026-11-18T06:42:10+0530", ""] {
            Check.isNil(PracticeTime(bad), bad)
        }
        for text in ["2026-11-18T06:42:10+05:30", "2026-11-18T01:12:10Z", "2026-10-25T06:30:00-07:00", "2024-02-29T23:59:59+14:00"] {
            Check.equal(time(text).text, text)
        }
        let moment = Date(timeIntervalSince1970: Double(india.instant))
        Check.equal(PracticeTime(moment, in: TimeZone(identifier: "Asia/Kolkata")!)?.text, "2026-11-18T06:42:10+05:30")
        Check.equal(PracticeTime(moment, in: TimeZone(secondsFromGMT: 0)!)?.text, "2026-11-18T01:12:10Z")
        Check.equal(PracticeTime(Date(timeIntervalSince1970: Double(time("2026-10-25T06:30:00-07:00").instant)),
                                 in: TimeZone(identifier: "America/Los_Angeles")!)?.text, "2026-10-25T06:30:00-07:00")
        Check.equal(PracticeTime(moment)?.instant, india.instant)
    }

    func testReadingTheSharedBackup() throws {
        let (history, skipped) = try PracticeHistory.read(fixture())
        Check.equal(skipped, 12)
        Check.equal(history.records.map(\.id).joined(separator: " "),
                    "a20 a19 a18 b05 b06 b07 b08 b09 b10 a17 a09 a08 a07 a06 a05 a04 a03 a01 a02")
        func kept(_ id: String) -> PracticeRecord { history.records.first { $0.id == id }! }
        Check.equal([kept("a06").seconds, kept("a06").cycles], [900, 2])
        Check.equal(kept("a03").seconds, 1500)
        Check.isNil(kept("a08").steps)
        Check.isNil(kept("a08").device)
        Check.equal(kept("a02").steps, [60, 70, 50, 80, 70])
        Check.equal(kept("a09").day, CivilDate(year: 2026, month: 10, day: 25)!.dayNumber)
        Check.equal(history.records(on: today).map(\.id), ["a01", "a02"])
    }

    func testInsightsFromTheSharedBackup() throws {
        let insights = PracticeInsights(try PracticeHistory.read(fixture()).history, today: today)
        Check.equal(insights.all, .init(seconds: 18150, practices: 19, cycles: 59))
        Check.equal(insights.firstDay, 20393)
        Check.equal(insights.activeDays, 18)
        Check.equal(insights.todayTotals, .init(seconds: 1230, practices: 2, cycles: 4))
        Check.equal([insights.last7, insights.previous7, insights.last30, insights.previous30], [5430, 3600, 10950, 5400])
        Check.equal([insights.currentStreak, insights.bestStreak], [4, 6])
        Check.equal(insights.rhythmPractices, 18)
        Check.equal(insights.peak, .earlyMorning)
        Check.equal(insights.quiet, .afternoon)
        Check.equal(insights.busiestWeekday, 1)
        Check.equal([insights.amritVelaMornings, insights.fullDay], [2, 1800])
        Check.equal([insights.heat[1][6], insights.heat[0][1], insights.heat[2][21]], [2400, 720, 3600])
        Check.equal([insights.heatLevel(weekday: 1, hour: 6), insights.heatLevel(weekday: 0, hour: 1),
                     insights.heatLevel(weekday: 2, hour: 21), insights.heatLevel(weekday: 2, hour: 2)], [3, 1, 4, 0])
        let days = [today, today - 2, today - 8, today - 4]
        Check.equal(days.map { insights.level(forDay: $0) }, [3, 2, 4, 0])
        Check.equal(insights.fullCycles, 6)
        Check.equal(days.map { insights.level(forDay: $0, .cycles) }, [3, 2, 4, 0])
        // Weeks run from Monday to Sunday, whatever the Mac's region says.
        Check.equal(PracticeInsights.weekdayOrder, [1, 2, 3, 4, 5, 6, 0])
        Check.equal([today, 20773, 20772, 20766].map(PracticeInsights.weekStart(of:)), [20773, 20773, 20766, 20766])
        Check.equal(insights.todayDetail, "2 practices · 4 cycles")
        Check.equal(insights.weekComparison, .init(direction: .up, text: "Up 51% on the 7 days before"))
        Check.equal(insights.monthComparison, .init(direction: .up, text: "Up 103% on the 30 days before"))
        Check.equal([insights.streakValue, insights.streakDetail], ["4 days", "Best: 6 days"])
        Check.equal(insights.last7Cycles, 17)
        Check.equal(insights.averageCycleSeconds, 319)
        Check.equal(insights.rhythmNotes, [
            "You practice most in the early morning, especially on Mondays.",
            "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day.",
            "Amrit vela, 3 to 5 am: 2 of the last 30 mornings."
        ])
    }

    func testAnEmptyHistory() {
        let insights = PracticeInsights(PracticeHistory(), today: today)
        Check.equal([insights.all.seconds, insights.currentStreak, insights.bestStreak], [0, 0, 0])
        Check.isNil(insights.firstDay)
        for span in PracticeInsights.Span.allCases {
            let series = insights.series(span)
            Check.equal([series.trend(.time), series.trend(.pace)], [.resting, .resting])
            Check.equal(series.levels.compactMap { $0 }.count, 0)
            Check.equal([series.counted, series.starts.count], [0, span.count])
        }
        Check.equal(insights.series(.sevenDays).trendTitle(.time), "Resting")
        Check.equal(insights.series(.sevenDays).trendDetail(.time), "No practice in the last 7 days. A single cycle begins again.")
        Check.equal(insights.series(.twelveWeeks).trendDetail(.cycles), "No cycles completed in the last 12 weeks. A single cycle begins again.")
        Check.equal(insights.series(.sevenWeeks).summary(.time).map(\.value), ["0 min", "—", "—", "—"])
        Check.equal(insights.series(.sevenWeeks).summary(.pace).map(\.value), ["—", "—", "—", "—"])
        Check.equal(insights.series(.sevenWeeks).summary(.pace)[2].help, "No cycles in the last 7 weeks")
        Check.equal([insights.todayDetail, insights.streakDetail], ["Not yet today", "Practice on days in a row"])
        Check.equal(insights.last7Cycles, 0)
        Check.isNil(insights.averageCycleSeconds)
        Check.equal(insights.weekComparison, .init(direction: .none, text: "None in the 7 days before either"))
        Check.equal(insights.rhythmNotes, ["Practice a few more times, and the hours you favor will show here."])
        Check.equal([insights.level(forDay: today), insights.heatLevel(weekday: 3, hour: 6)], [0, 0])
    }

    func testStreaks() {
        let two = PracticeInsights(PracticeHistory([dayRecord(1, 600), dayRecord(2, 600)]), today: today)
        Check.equal([two.currentStreak, two.bestStreak], [2, 2])
        Check.equal(two.streakDetail, "Practice today to keep it")
        let resting = PracticeInsights(PracticeHistory([dayRecord(80, 600)]), today: today)
        Check.equal(resting.currentStreak, 0)
        Check.equal(resting.streakDetail, "Best: 1 day")
        let lapsed = PracticeInsights(PracticeHistory([dayRecord(2, 600), dayRecord(3, 600)]), today: today)
        Check.equal(lapsed.currentStreak, 0)
    }

    private func ticks(_ series: PracticeInsights.Series) -> String {
        series.starts.indices.map { index in
            let tick = series.tick(index)
            return tick.sub.isEmpty ? tick.main : "\(tick.main) \(tick.sub)"
        }.joined(separator: "|")
    }
    private func figures(_ series: PracticeInsights.Series, _ measure: PracticeInsights.Measure) -> String {
        series.starts.indices.map { series.figure($0, measure) }.joined(separator: "|")
    }
    /// A practice on each of these days back from today.
    private func daily(_ offsets: ClosedRange<Int>, cycles: Int = 1, _ seconds: (Int) -> Int) -> PracticeHistory {
        PracticeHistory(offsets.map { offset in
            let date = CivilDate(dayNumber: today - offset)
            return record("day\(offset)", String(format: "%04d-%02d-%02dT07:00:00+05:30", date.year, date.month, date.day),
                          seconds(offset), cycles: cycles)
        })
    }
    private func shared() throws -> PracticeInsights {
        PracticeInsights(try PracticeHistory.read(fixture()).history, today: today)
    }

    func testCharts() throws {
        let insights = try shared()
        Check.equal(PracticeInsights.Span.allCases.map(\.title),
                    ["Last 7 days", "Last 30 days", "Last 7 weeks", "Last 12 weeks", "Last 7 months", "Last 12 months"])
        Check.equal(insights.series.map(\.span), PracticeInsights.Span.allCases)
        Check.equal(PracticeInsights.Measure.allCases.map(\.title), ["Time", "Cycles", "Time per cycle"])
        Check.equal(PracticeInsights.Measure.allCases.map(\.eyebrow),
                    ["Trend · time practiced", "Trend · cycles completed", "Trend · time per cycle"])
        let week = insights.series(.sevenDays), days = insights.series(.thirtyDays)
        let sevenWeeks = insights.series(.sevenWeeks), weeks = insights.series(.twelveWeeks)
        let sevenMonths = insights.series(.sevenMonths), months = insights.series(.twelveMonths)
        Check.equal(week.starts, Array(20769...20775))
        Check.equal(week.seconds, [900, 0, 0, 1200, 600, 1500, 1230])
        Check.equal(days.starts, Array(20746...20775))
        Check.equal(days.seconds, [300, 0, 0, 0, 0, 900, 0, 0, 0, 0, 0, 0, 720, 0, 0, 0, 0, 0, 0, 0, 0, 3600, 0, 900, 0, 0, 1200, 600, 1500, 1230])
        Check.equal(days.cycles, [1, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 12, 0, 2, 0, 0, 4, 2, 5, 4])
        Check.equal([days.total(.time), days.practiced, days.counted], [insights.last30, 9, 30])
        Check.equal(weeks.starts, [20696, 20703, 20710, 20717, 20724, 20731, 20738, 20745, 20752, 20759, 20766, 20773])
        Check.equal(weeks.seconds, [0, 0, 1200, 0, 1800, 3600, 0, 1200, 720, 0, 5700, 3330])
        Check.equal(weeks.cycles, [0, 0, 4, 0, 6, 12, 0, 4, 2, 0, 18, 11])
        Check.equal(weeks.practices, [0, 0, 1, 0, 1, 6, 0, 2, 1, 0, 3, 4])
        Check.equal([sevenWeeks.starts, sevenWeeks.seconds], [Array(weeks.starts.suffix(7)), Array(weeks.seconds.suffix(7))])
        Check.equal(months.starts, [20423, 20454, 20485, 20513, 20544, 20574, 20605, 20635, 20666, 20697, 20727, 20758])
        Check.equal(months.seconds, [0, 0, 0, 0, 0, 0, 0, 0, 0, 3000, 4800, 9750])
        Check.equal(months.cycles, [0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 16, 31])
        Check.equal(months.practices, [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 8, 8])
        Check.equal([sevenMonths.starts, sevenMonths.cycles], [Array(months.starts.suffix(7)), Array(months.cycles.suffix(7))])
        // Every bar has its date under it, and, but for thirty days, what it comes to.
        Check.equal(ticks(week), "Thu 12 Nov|Fri 13 Nov|Sat 14 Nov|Sun 15 Nov|Mon 16 Nov|Tue 17 Nov|Today 18 Nov")
        Check.equal(ticks(days), "20 Oct|21|22|23|24|25|26|27|28|29|30|31|1 Nov|2|3|4|5|6|7|8|9|10|11|12|13|14|15|16|17|18")
        Check.equal(ticks(weeks), "31 Aug|7 Sep|14 Sep|21 Sep|28 Sep|5 Oct|12 Oct|19 Oct|26 Oct|2 Nov|9 Nov|16 Nov")
        Check.equal(ticks(sevenMonths), "May 2026|Jun|Jul|Aug|Sep|Oct|Nov")
        Check.equal(ticks(months), "Dec 2025|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov")
        Check.equal(figures(week, .time), "15m|||20m|10m|25m|21m")
        Check.equal(figures(days, .time), String(repeating: "|", count: 29))
        Check.equal(figures(weeks, .time), "||20m||30m|1h||20m|12m||1h35|56m")
        Check.equal(figures(weeks, .cycles), "||4||6|12||4|2||18|11")
        Check.equal([days.bar(0, .time), weeks.bar(11, .cycles), months.bar(11, .cycles)],
                    ["Tuesday, 20 October: 5 min", "Week of 16 Nov: 11 cycles", "November 2026: 31 cycles"])
        Check.equal(week.summary(.time).map(\.title), ["Total", "Average a day", "Best day", "Days practiced"])
        Check.equal(week.summary(.time).map(\.value), ["1 hr 31 min", "13 min", "25 min", "5 of 7"])
        Check.equal(days.summary(.time).map(\.value), ["3 hr 3 min", "6 min", "1 hr", "9 of 30"])
        Check.equal(days.summary(.cycles).map(\.value), ["35 cycles", "1.2 cycles", "12 cycles", "9 of 30"])
        Check.equal(weeks.summary(.time).map(\.title), ["Total", "Average a week", "Best week", "Weeks practiced"])
        Check.equal(weeks.summary(.time).map(\.value), ["4 hr 53 min", "24 min", "1 hr 35 min", "7 of 12"])
        Check.equal(weeks.summary(.cycles).map(\.value), ["57 cycles", "4.8 cycles", "18 cycles", "7 of 12"])
        Check.equal(months.summary(.time).map(\.title), ["Total", "Average a month", "Best month", "Months practiced"])
        Check.equal(months.summary(.time).map(\.value), ["4 hr 53 min", "24 min", "2 hr 43 min", "3 of 12"])
        Check.equal(sevenMonths.summary(.cycles).map(\.value), ["57 cycles", "8.1 cycles", "31 cycles", "3 of 7"])
        Check.equal(weeks.countedNote, "the 12 weeks shown")
        Check.equal(weeks.summary(.cycles).map(\.help), ["Cycles completed in the last 12 weeks", "The total divided by the 12 weeks shown",
                                                          "The most in one week of the last 12 weeks", "Weeks with a practice, of the 12 weeks shown"])
        Check.isTrue(weeks.spoken(.time).hasPrefix("Time practiced each week, the last 12 weeks, oldest first: Week of 31 Aug: 0 min; Week of 7 Sep: 0 min; Week of 14 Sep: 20 min;"))
        // A newer practitioner's averages and counts run from their first practice, not from before it.
        let newer = PracticeInsights(PracticeHistory([dayRecord(9, 600), dayRecord(2, 1500), dayRecord(0, 300)]),
                                     today: today)
        Check.equal(newer.series.map(\.counted), [7, 10, 2, 2, 1, 1])
        Check.equal(newer.series(.thirtyDays).summary(.time).map(\.value), ["40 min", "4 min", "25 min", "3 of 10"])
        Check.equal(newer.series(.thirtyDays).countedNote, "the 10 days since your first practice")
        Check.equal(newer.series(.thirtyDays).summary(.time)[0].help, "Time practiced in the last 30 days")
        Check.equal(newer.series(.sevenWeeks).summary(.cycles).map(\.value), ["3 cycles", "1.5 cycles", "2 cycles", "2 of 2"])
        Check.equal(newer.series(.sevenMonths).summary(.cycles).map(\.value), ["3 cycles", "3 cycles", "3 cycles", "1 of 1"])
        // Whole cycles read whole, a single one too.
        Check.equal(PracticeInsights(PracticeHistory([dayRecord(0, 300)]), today: today)
            .series(.sevenDays).average(.cycles), "1 cycle")
        Check.equal([HistoryText.cycles(tenths: 34), HistoryText.cycles(tenths: 10), HistoryText.cycles(tenths: 0)], ["3.4 cycles", "1 cycle", "0 cycles"])
        Check.equal(HistoryText.monthTitle(today), "November 2026")
        // Months run into a new year, and over a leap day.
        let december = PracticeInsights(PracticeHistory(), today: CivilDate(year: 2026, month: 12, day: 31)!.dayNumber)
        Check.equal(ticks(december.series(.twelveMonths)), "Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec")
        Check.equal(december.series(.twelveWeeks).starts.last, CivilDate(year: 2026, month: 12, day: 28)!.dayNumber)
        let leap = PracticeInsights(PracticeHistory(), today: CivilDate(year: 2028, month: 3, day: 31)!.dayNumber)
        Check.equal(ticks(leap.series(.sevenMonths)), "Sep 2027|Oct|Nov|Dec|Jan 2028|Feb|Mar")
        Check.equal(leap.series(.sevenMonths).starts[5], CivilDate(year: 2028, month: 2, day: 1)!.dayNumber)
    }

    func testTrendLines() throws {
        let insights = try shared()
        func rounded(_ series: PracticeInsights.Series) -> [Int?] { series.levels.map { $0.map { Int($0.seconds.rounded()) } } }
        // Every day since the start of the first practice's week counts, half as much for each three weeks since,
        // scaled to a week: worked out here the long way, as of each week's end, or today.
        let weeks = insights.series(.sevenWeeks)
        let expected = (weeks.starts.map { min($0 + 6, today) }).map { end -> Int in
            var sum = 0.0, weight = 0.0
            for day in 20388...end {
                let share = pow(0.5, Double(end - day) / 21)
                sum += share * Double(insights.totals(on: day).seconds)
                weight += share
            }
            return Int((sum / weight * 7).rounded())
        }
        Check.equal(rounded(weeks), expected)
        Check.equal(rounded(weeks), [1112, 883, 963, 928, 736, 1736, 2310])
        Check.equal(Int(weeks.before!.seconds.rounded()), 481)
        Check.equal(rounded(insights.series(.twelveWeeks)), [0, 0, 231, 184, 481] + rounded(weeks))
        Check.equal(rounded(insights.series(.sevenDays)), [574, 483, 406, 532, 543, 695, 780])
        Check.equal(insights.series(.sevenDays).levels.map { Int(($0!.cycles * 100).rounded()) }, [174, 147, 123, 167, 173, 225, 253])
        Check.equal(rounded(insights.series(.twelveMonths)), [240, 140, 86, 66, 46, 35, 26, 20, 16, 714, 1612, 3602])
        // The words say where it is and where it was as the chart began.
        Check.equal(PracticeInsights.Span.allCases.map { insights.series($0).trendDetail(.time) }, [
            "13 min a day, up from 9 min a week ago.", "13 min a day, up from 2 min a month ago.",
            "39 min a week, up from 8 min seven weeks ago.", "39 min a week, up from 0 min twelve weeks ago.",
            "1 hr a month, up from 1 min seven months ago.", "1 hr a month, up from 9 min a year ago."])
        Check.equal(PracticeInsights.Span.allCases.map { insights.series($0).trend(.cycles) }, Array(repeating: .rising, count: 6))
        Check.equal([weeks.trendTitle(.cycles), weeks.trendDetail(.cycles)], ["Rising", "7.4 cycles a week, up from 1.6 seven weeks ago."])
        Check.equal(weeks.tooltip(6, .cycles), "Week of 16 Nov: 11 cycles\nTrend: 7.4 cycles a week")
        Check.equal(weeks.trendHelp, "The trend line: a running average that counts recent days most. A day counts half as much as one three weeks later.")

        // Ten minutes every day reads as ten minutes, and the week under way as a whole one, not as three days.
        let same = PracticeInsights(daily(0...100) { _ in 600 }, today: today)
        Check.equal([same.series(.sevenDays).trendTitle(.time), same.series(.sevenDays).trendDetail(.time)],
                    ["Steady", "About 10 min a day, much as it was a week ago."])
        Check.equal(same.series(.sevenWeeks).trendDetail(.time), "About 1 hr 10 min a week, much as it was seven weeks ago.")
        Check.equal([same.series(.sevenWeeks).seconds.last!, rounded(same.series(.sevenWeeks)).last!!], [1800, 4200])
        Check.equal([same.series(.sevenWeeks).top(.time), weeks.top(.time)], [4200, 5700])
        let easing = PracticeInsights(daily(0...60) { $0 < 7 ? 600 : 1200 }, today: today).series(.sevenDays)
        Check.equal([easing.trendTitle(.time), easing.trendDetail(.time)], ["Easing off", "13 min a day, down from 20 min a week ago."])
        // A day without practice yet doesn't lower the line until it's over; then it does.
        let morning = PracticeInsights(daily(1...20) { _ in 600 }, today: today)
        Check.equal(rounded(morning.series(.sevenDays)).last!, 600)
        let missed = PracticeInsights(daily(1...20) { _ in 600 }, today: today + 1)
        Check.equal(rounded(missed.series(.sevenDays)).suffix(2).map { $0! }, [502, 502])

        // A new practitioner's line begins with their first practice, and is compared once there's enough of it.
        let newer = PracticeInsights(daily(0...2) { _ in 900 }, today: today)
        Check.equal(rounded(newer.series(.sevenDays)), [nil, nil, nil, nil, 900, 900, 900])
        Check.equal([newer.series(.sevenDays).trendTitle(.time), newer.series(.sevenDays).trendDetail(.time)],
                    ["Beginning", "15 min a day so far. Keep going, and your trend will show here."])
        let weekLong = PracticeInsights(daily(0...7) { _ in 900 }, today: today)
        Check.equal(weekLong.series(.sevenDays).trend(.time), .steady)
        Check.equal(weekLong.series(.thirtyDays).trend(.time), .beginning)
        let monthLong = PracticeInsights(daily(0...20) { $0 > 10 ? 600 : 1200 }, today: today)
        Check.equal(monthLong.series(.thirtyDays).trendDetail(.time), "19 min a day, up from 10 min on 1 Nov.")
        // From Thursday, 29 October: a short first week, and its line sits by its short bar.
        Check.equal(rounded(monthLong.series(.sevenWeeks)), [nil, nil, nil, 2518, 3824, 5712, 6175])
        Check.equal(monthLong.series(.sevenWeeks).trendDetail(.time), "1 hr 43 min a week, up from 42 min in the week of 26 Oct.")
        Check.equal(monthLong.series(.sevenMonths).trend(.time), .beginning)
        let monthsLong = PracticeInsights(daily(0...100) { $0 > 45 ? 300 : 900 }, today: today)
        Check.isTrue(monthsLong.series(.twelveMonths).trendDetail(.time).hasSuffix(" in August."))

        // Practice that stopped: resting once the chart is empty, easing off until then.
        let stopped = PracticeInsights(daily(20...60) { _ in 600 }, today: today)
        Check.equal(stopped.series(.sevenDays).trendTitle(.time), "Resting")
        Check.equal(stopped.series(.thirtyDays).trendTitle(.time), "Easing off")
        // Practices dated only after today: no line, and nothing to say.
        let future = PracticeInsights(daily(-2...(-1)) { _ in 600 }, today: today).series(.sevenWeeks)
        Check.equal([future.trend(.time), future.trend(.cycles)], [.resting, .resting])
        Check.equal(future.levels.compactMap { $0 }.count, 0)
        Check.equal(future.tooltip(0, .time), "Week of 5 Oct: 0 min")
    }

    func testPacePerCycle() throws {
        let weeks = try shared().series(.twelveWeeks)
        Check.equal(weeks.values(.pace), [0, 0, 300, 0, 300, 300, 0, 300, 360, 0, 317, 303])
        Check.equal(figures(weeks, .pace), "||5:00||5:00|5:00||5:00|6:00||5:17|5:03")
        Check.equal(weeks.trendLine(.pace).map { Int($0!.rounded()) }, [300, 300, 300, 300, 300, 300, 300, 300, 309, 309, 314, 311])
        Check.equal([weeks.trendTitle(.pace), weeks.trendDetail(.pace)], ["Steady", "About 5:11 a cycle, much as it was twelve weeks ago."])
        Check.equal([weeks.bar(0, .pace), weeks.tooltip(8, .pace)],
                    ["Week of 31 Aug: no cycles", "Week of 26 Oct: 6:00 a cycle\nTrend: 5:09 a cycle"])
        let summary = weeks.summary(.pace)
        Check.equal(summary.map(\.title), ["Average", "This week", "Longest", "Shortest"])
        Check.equal(summary.map(\.value), ["5:08", "5:03", "6:00", "5:00"])
        Check.equal(summary.map(\.help), ["The time practiced in the last 12 weeks, divided by its cycles",
                                          "The time practiced this week, divided by its cycles",
                                          "Week of 26 Oct: the longest cycles, on average",
                                          "Week of 19 Oct: the shortest cycles, on average"])
        Check.equal(try shared().series(.sevenDays).summary(.pace).map(\.title), ["Average", "Today", "Longest", "Shortest"])
        let slower = PracticeInsights(daily(0...80, cycles: 2) { $0 < 21 ? 800 : 600 }, today: today).series(.sevenWeeks)
        Check.equal([slower.trendTitle(.pace), slower.trendDetail(.pace)],
                    ["Lengthening", "5:54 a cycle, up from 5:00 seven weeks ago."])
        let quicker = PracticeInsights(daily(0...80, cycles: 2) { $0 < 21 ? 600 : 800 }, today: today).series(.sevenWeeks)
        Check.equal([quicker.trendTitle(.pace), quicker.trendDetail(.pace)],
                    ["Shortening", "5:46 a cycle, down from 6:40 seven weeks ago."])
    }

    func testWhereTheTimeGoes() throws {
        let steps = try shared().stepTimes
        // a08 has no step times; everything before 20 October is out of the 30 days.
        Check.equal(steps, .init(seconds: [2020, 2070, 2030, 2070, 2040], cycles: 33, untimed: 2))
        Check.equal((0..<5).map(steps.average), ["1:01", "1:03", "1:02", "1:03", "1:02"])
        Check.equal((0..<5).map(steps.share), ["20%", "20%", "20%", "20%", "20%"])
        Check.equal(steps.note, "A cycle takes 5:10 on average, shared about equally by its five steps.")
        Check.equal(steps.source, "Averages over 33 cycles; 2 more had no step times.")
        let uneven = PracticeInsights(PracticeHistory([
            PracticeRecord(id: "u1", start: time("2026-11-17T06:00:00+05:30"), seconds: 600, cycles: 2, planned: 2,
                           timing: .freestyle, steps: [60, 120, 100, 200, 120], device: "mac")!,
            PracticeRecord(id: "u2", start: time("2026-11-18T06:00:00+05:30"), seconds: 300, cycles: 1, planned: 1,
                           timing: .freestyle, steps: [30, 60, 50, 100, 60], device: "web")!,
        ]), today: today).stepTimes
        Check.equal((0..<5).map(uneven.average), ["0:30", "1:00", "0:50", "1:40", "1:00"])
        Check.equal((0..<5).map(uneven.share), ["10%", "20%", "17%", "33%", "20%"])
        Check.equal((0..<5).map(uneven.length), [0.3, 0.6, 0.5, 1, 0.6])
        Check.equal(uneven.note, "A cycle takes 5:00 on average. Step 4 gets the most of it, step 1 the least.")
        Check.equal(uneven.source, "Averages over 3 cycles.")
        let manual = PracticeInsights(PracticeHistory([
            PracticeRecord.manuallyAdded(id: "m", start: time("2026-11-18T06:00:00+05:30"), seconds: 900, cycles: 3)!
        ]), today: today).stepTimes
        Check.isTrue(manual.isEmpty)
        Check.equal([manual.note, manual.average(0), manual.share(0)],
                    ["Finish a cycle in the app, and how you spend it will show here.", "—", "—"])
    }

    func testPersonalBests() throws {
        func words(_ insights: PracticeInsights) -> [String] { insights.bests.map { "\($0.title): \($0.value) (\($0.detail))" } }
        Check.equal(words(try shared()), ["Longest sitting: 1 hr (10 Nov 2026 · 12 cycles)",
                                          "Most in a sitting: 12 cycles (10 Nov 2026 · 1 hr)",
                                          "Best week: 1 hr 35 min (Week of 9 Nov 2026 · 18 cycles)",
                                          "Longest streak: 6 days (5–10 Oct 2026)"])
        // They may come today and this week; on a tie, the latest counts.
        let now = PracticeInsights(PracticeHistory([dayRecord(0, 900), dayRecord(1, 900), dayRecord(2, 300), dayRecord(9, 900),
                                                    dayRecord(10, 900), dayRecord(11, 300)]), today: today)
        Check.equal(words(now), ["Longest sitting: 15 min (Today · 1 cycle)", "Most in a sitting: 1 cycle (Today · 15 min)",
                                 "Best week: 35 min (This week so far · 3 cycles)",
                                 "Longest streak: 3 days (Since 16 Nov 2026, and still going)"])
        // Yesterday's streak lives on through today; the day after, it's over.
        let yesterday = PracticeHistory([dayRecord(1, 600), dayRecord(2, 600)])
        Check.equal(PracticeInsights(yesterday, today: today).bests.last!.detail,
                    "Since 16 Nov 2026, and still going")
        Check.equal(PracticeInsights(yesterday, today: today + 1).bests.last!.detail, "16–17 Nov 2026")
        Check.equal(PracticeInsights(PracticeHistory(), today: today).bests, [])
        Check.equal([HistoryText.dates(today...today), HistoryText.dates(20724...20730), HistoryText.dates(20450...20456)],
                    ["18 Nov 2026", "28 Sep – 4 Oct 2026", "28 Dec 2025 – 3 Jan 2026"])
    }

    /// A running total's numbers beside the chart, and the last point of each of its lines.
    private func values(_ chart: any RunningTotals, _ measure: PracticeInsights.Measure) -> [String] { chart.summary(measure).map(\.value) }
    private func words(_ chart: any RunningTotals, _ measure: PracticeInsights.Measure = .time) -> [String] { [chart.title(measure), chart.detail(measure)] }
    private func dates(_ chart: any RunningTotals) -> String {
        (0..<chart.places).map { "\(chart.tick($0).main) \(chart.tick($0).sub)".trimmingCharacters(in: .whitespaces) }.joined(separator: "|")
    }

    func testThisMonthAndLast() throws {
        // November's practices add up to 9,750 seconds and 31 cycles; October had 3,600 and 12 by the 18th.
        let shared = try shared().months
        Check.equal([shared.places, shared.current, shared.length], [31, 17, 30])
        Check.equal(shared.names, ["November", "October"])
        Check.equal(words(shared), ["1 hr 43 min ahead", "2 hr 43 min so far in November, against 1 hr by 18 October."])
        Check.equal(words(shared, .cycles), ["19 cycles ahead", "31 cycles so far in November, against 12 cycles by 18 October."])
        Check.equal([shared.eyebrow(.time), shared.eyebrow(.cycles)], ["This month and last · time practiced", "This month and last · cycles completed"])
        Check.equal(shared.summary(.time).map(\.title), ["November so far", "By 18 October", "All of October", "Days practiced"])
        Check.equal(values(shared, .time), ["2 hr 43 min", "1 hr", "1 hr 20 min", "7 of 18"])
        Check.equal(values(shared, .cycles), ["31 cycles", "12 cycles", "16 cycles", "7 of 18"])
        Check.equal(shared.summary(.time).map(\.help), ["Time practiced since 1 November", "Time practiced last month by the same day",
                                                        "Time practiced in the whole of last month", "Days with a practice this month, of the 18 days so far"])
        Check.equal(dates(shared), (1...31).map(String.init).joined(separator: "|"))
        // Each line rises from nothing, through the days it bends on, this month's to today and last month's to its end.
        let lines = shared.lines(.cycles)
        Check.equal(lines[0].map(\.value), [0, 2, 2, 14, 14, 16, 16, 20, 22, 27, 31])
        Check.equal(lines[1].map(\.value), [0, 0, 0, 2, 4, 6, 8, 10, 12, 12, 13, 13, 16, 16])
        Check.equal([lines[0].last!.x * 62, lines[1].last!.x * 62].map { Int($0.rounded()) }, [35, 61])
        Check.equal([shared.tooltip(0, .time), shared.tooltip(17, .cycles), shared.tooltip(30, .time)],
                    ["By 1 November: 12 min\nBy 1 October: 0 min", "By 18 November: 31 cycles\nBy 18 October: 12 cycles", "By 31 October: 1 hr 20 min"])
        Check.equal([shared.top(.time), shared.top(.cycles)], [9750, 31])
        Check.equal(shared.rules(.time).map(\.label), ["1 hr", "2 hr"])
        Check.equal(shared.rules(.cycles).map(\.value), [10, 20, 30])
        Check.equal(shared.spoken(.time), "Time practiced, adding up day by day. November so far: 2 hr 43 min; By 18 October: 1 hr; All of October: 1 hr 20 min")

        // Half as long a day as last month, and as many cycles.
        let slower = PracticeInsights(daily(0...60) { $0 < 18 ? 300 : 600 }, today: today).months
        Check.equal(words(slower), ["1 hr 30 min behind", "1 hr 30 min so far in November, against 3 hr by 18 October."])
        Check.equal(words(slower, .cycles), ["Level with last month", "18 cycles so far in November, against 18 cycles by 18 October."])
        Check.equal([slower.trend(.time), slower.trend(.cycles)], [.easing, .steady])
        // Today isn't over: until it's practiced, last month is counted to the day before too.
        let morning = PracticeInsights(daily(1...60) { _ in 600 }, today: today).months
        Check.equal(words(morning), ["Level with last month", "2 hr 50 min so far in November, against 2 hr 50 min by 17 October."])
        Check.equal([morning.current, morning.lines(.time)[0].count], [17, 2 + 16])
        // A month that began today, and the last day of a longer month than the one before.
        let begun = PracticeInsights(daily(0...60) { _ in 600 }, today: today + 13).months
        Check.equal(words(begun), ["A new month", "November came to 3 hr. Your next cycle begins December."])
        Check.equal(values(begun, .time), ["0 min", "10 min", "3 hr", "—"])
        Check.equal(begun.lines(.time)[0], [.init(x: 0, value: 0)])
        let full = PracticeInsights(daily(-43...30) { _ in 600 }, today: today + 43).months
        Check.equal(words(full), ["10 min ahead", "5 hr 10 min so far in December, against 5 hr in all of November."])
        Check.equal([full.tooltip(29, .time), full.tooltip(30, .time)], ["By 30 December: 5 hr\nBy 30 November: 5 hr", "By 31 December: 5 hr 10 min"])
        // None by the same day; none at all; and practice that began this month, which has nothing beside it.
        let late = PracticeInsights(PracticeHistory([dayRecord(0, 600), dayRecord(24, 600)]), today: today).months
        Check.equal(late.detail(.time), "10 min so far in November, against none by 18 October.")
        let resting = PracticeInsights(PracticeHistory([dayRecord(80, 600)]), today: today).months
        Check.equal(words(resting), ["Resting", "No practice this month or last. A single cycle begins again."])
        let first = PracticeInsights(daily(0...8) { _ in 600 }, today: today).months
        Check.equal(words(first), ["Your first month", "1 hr 30 min so far. From next month, the two will show side by side."])
        Check.equal([first.names.count, first.lines(.time).count], [1, 1])
        Check.equal(values(first, .cycles), ["9 cycles", "—", "—", "9 of 9"])
        Check.equal(first.summary(.time)[3].help, "Days with a practice this month, of the 9 days since your first")
        Check.equal(first.tooltip(17, .time), "By 18 November: 1 hr 30 min")
        // In minutes as the words have them, so the lead always adds up: 10 min less 9 min is 1 min.
        let close = PracticeInsights(PracticeHistory([dayRecord(0, 570), dayRecord(31, 569)]), today: today).months
        Check.equal(words(close), ["1 min ahead", "10 min so far in November, against 9 min by 18 October."])
    }

    func testLifetime() throws {
        // Every practice since 1 November 2025, 18,150 seconds and 59 cycles over thirteen months.
        let shared = try shared().lifetime
        Check.equal(words(shared), ["5 hr 3 min", "Since 1 November 2025: 19 practices on 18 days."])
        Check.equal(shared.title(.cycles), "59 cycles")
        Check.equal(shared.eyebrow(.cycles), "Lifetime · cycles completed")
        Check.equal(dates(shared), "Nov 2025|Dec|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov")
        Check.equal([shared.places, shared.current], [13, 12])
        Check.equal(shared.summary(.time).map(\.title), ["Last 30 days", "Average sitting", "Practices", "Days practiced"])
        Check.equal(values(shared, .time), ["3 hr 3 min", "16 min", "19", "18 of 383"])
        Check.equal(values(shared, .cycles), ["35 cycles", "3.1 cycles", "19", "18 of 383"])
        Check.equal([shared.tooltip(0, .cycles), shared.tooltip(11, .time), shared.tooltip(12, .time)],
                    ["November 2025: 2 cycles\nIn all by then: 2 cycles", "October 2026: 1 hr 20 min\nIn all by then: 2 hr 20 min",
                     "November 2026: 2 hr 43 min\nIn all so far: 5 hr 3 min"])
        Check.isTrue(shared.spoken(.cycles).hasPrefix("Cycles completed in all, month by month, oldest first: November 2025: 2 cycles; December 2025: 2 cycles;"))
        // One line, from nothing on the morning of the first practice to the middle of today, always rising.
        let line = shared.lines(.time)[0]
        Check.equal(shared.lines(.time).count, 1)
        Check.equal([line.first!, line.last!], [.init(x: 0, value: 0), .init(x: (12 + 17.5 / 30) / 13, value: 18150)])
        Check.isTrue(zip(line, line.dropFirst()).allSatisfy { $0.x < $1.x && $0.value <= $1.value })
        Check.equal([shared.rules(.time).map(\.label), shared.rules(.cycles).map(\.label)], [["2 hr", "4 hr"], ["20 cycles", "40 cycles"]])

        // A first day, a long practice, and practices dated only after today.
        let newer = PracticeInsights(PracticeHistory([dayRecord(0, 300)]), today: today).lifetime
        Check.equal(words(newer), ["5 min", "Since 18 November 2026: 1 practice on 1 day."])
        Check.equal(dates(newer), "18 Nov")
        Check.equal(newer.lines(.time)[0], [.init(x: 0, value: 0), .init(x: 0.5, value: 300)])
        Check.equal(newer.rules(.time).map(\.label), ["2 min", "4 min"])
        Check.equal(newer.rules(.cycles).map(\.label), ["1 cycle"])
        let long = PracticeInsights(daily(0...1499, cycles: 4) { _ in 1200 }, today: today).lifetime
        Check.equal([long.title(.time), long.title(.cycles)], ["500 hr", "6,000 cycles"])
        Check.equal(values(long, .cycles), ["120 cycles", "4 cycles", "1,500", "1,500 of 1,500"])
        Check.equal(dates(long), "2022|2023|2024|2025|2026")
        let future = PracticeInsights(daily(-2...(-1)) { _ in 600 }, today: today).lifetime
        Check.equal(words(future), ["Resting", "No practice yet. A single cycle begins it."])
        Check.equal(values(future, .time), ["0 min", "—", "0", "—"])

        // A place for each day for two weeks, then for each week, month, quarter and year, no more than fourteen.
        let spans = [1, 14, 15, 90, 100, 400, 500, 1200, 1300].map { PracticeInsights.Timeline(from: today - $0 + 1, to: today) }
        Check.equal(spans.map { "\($0.count) \($0.scale.rawValue)" }, ["1 days", "14 days", "3 weeks", "14 weeks", "4 months", "14 months",
                                                                       "6 quarters", "14 quarters", "4 years"])
        Check.equal(spans.map(\.pace).last!, "year by year")
        Check.equal((0..<6).map { "\(spans[6].tick($0).main) \(spans[6].tick($0).sub)" }, ["Jul 2025", "Oct ", "Jan 2026", "Apr ", "Jul ", "Oct "])
        Check.equal([spans[6].bounds.first!, spans[6].bounds.last!], [CivilDate(year: 2025, month: 7, day: 1)!.dayNumber, CivilDate(year: 2027, month: 1, day: 1)!.dayNumber])
        Check.equal([spans[2].position(today - 14), spans[2].position(today, through: 0.5)], [2.0 / 21, (14 + 2.5) / 21])
    }

    func testAYearAtAGlance() throws {
        let shared = try shared()
        let year = shared.year()
        Check.equal(year.enumerated().map { $1.name(first: $0 == 0) }.joined(separator: "|"), "Dec 2025|Jan 2026|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov")
        Check.equal(year.map { $0.figure(.time) }.joined(separator: "|"), "|||||||||50m|1h20|2h43")
        Check.equal(year.map { $0.figure(.cycles) }.joined(separator: "|"), "|||||||||10|16|31")
        Check.equal([year[11].start, year[11].length, year[11].practiced, year[2].length], [20758, 30, 7, 28])
        Check.equal([year[11].spoken, year[0].spoken], ["November 2026: 2 hr 43 min, 31 cycles, 7 days practiced", "December 2025: no practice"])
        Check.equal([PracticeInsights.yearSummary(year, .time), PracticeInsights.yearSummary(year, .cycles)],
                    ["17 days practiced · 4 hr 53 min", "17 days practiced · 57 cycles"])
        // Twelve months further back: only the first practice, on 1 November 2025.
        let before = shared.year(back: 1)
        Check.equal([shared.yearTitle(back: 0), shared.yearTitle(back: 1)], ["Last 12 months", "Dec 2024 – Nov 2025"])
        Check.equal([before[11].name(first: false), before[11].figure(.time), PracticeInsights.yearSummary(before, .cycles)],
                    ["Nov", "10m", "1 day practiced · 2 cycles"])
        Check.equal([year[11], year[0], before[11], before[0]].map { shared.yearPage(of: $0.start) }, [0, 0, 1, 1])
        // An hour for one cycle, and ten minutes for six: each fills its day in its own measure.
        let two = PracticeInsights(PracticeHistory([record("long", "2026-11-17T06:00:00+05:30", 3600),
                                                    record("many", "2026-11-18T06:00:00+05:30", 600, cycles: 6)]), today: today)
        Check.equal([today - 1, today].map { two.level(forDay: $0) }, [4, 1])
        Check.equal([today - 1, today].map { two.level(forDay: $0, .cycles) }, [1, 4])
    }

    func testPartsOfTheDay() throws {
        let shared = try shared().sittings
        // Eleven sittings before 7 am come to 9,300 seconds; no other part of the day has three to compare.
        Check.equal(shared.spoken(.earlyMorning), "Early morning, 4–7 am: 14 min on average over 11 sittings")
        Check.equal([shared.spoken(.night), shared.spoken(.lateNight)], ["Night, 9 pm–midnight: 1 hr on average over 1 sitting",
                                                                         "Late night, midnight–4 am: 16 min on average over 2 sittings"])
        Check.equal(shared.note, "You sit 14 min on average in the early morning.")
        Check.equal(shared.source, "Averages over 18 sittings, by when each began.")
        Check.isNil(shared.longest)
        Check.equal(PracticeInsights.Band.fromDawn.map { Int((shared.length($0) * 100).rounded()) }, [23, 25, 8, 21, 100, 27])
        func at(_ hour: Int, _ day: Int, _ seconds: Int) -> PracticeRecord {
            record("h\(hour)-\(day)", String(format: "2026-11-%02dT%02d:00:00+05:30", day, hour), seconds)
        }
        // Long mornings against short evenings; one long night doesn't count.
        let mornings = PracticeInsights(PracticeHistory((1...3).flatMap { [at(5, $0, 1800), at(18, $0, 600)] } + [at(22, 4, 7200)]), today: today)
        Check.equal(mornings.sittings.note, "You sit longest in the early morning: 30 min on average, against 10 min in the evening.")
        Check.equal(mornings.rhythmNotes[1], "You sit longest in the early morning, 30 min on average.")
        let even = PracticeInsights(PracticeHistory((1...3).flatMap { [at(5, $0, 1200), at(18, $0, 1170)] }), today: today)
        Check.equal(even.sittings.note, "You sit about as long whatever the time of day, 20 min on average.")
        Check.equal(even.rhythmNotes.filter { $0.hasPrefix("You sit") }, [])
        let few = PracticeInsights(PracticeHistory([at(5, 1, 1200)]), today: today).sittings
        Check.equal([few.note, few.value(.morning), few.spoken(.morning)],
                    ["Practice a few more times, and when you sit longest will show here.", "—", "Morning, 7 am–noon: no practice"])
    }

    func testStepsOverTime() throws {
        // Two cycles of five minutes in November 2025; 29 whose times were kept in November 2026, 9,030 seconds.
        let shared = try shared().stepTrend
        Check.equal([shared.timeline.count, shared.cycles[0], shared.cycles[12]], [13, 2, 29])
        Check.equal(shared.note, "Much the same since November 2025: a cycle took 5:00 then, and 5:11 in November.")
        Check.equal(shared.source, "Average times in November, and the change since November 2025.")
        Check.equal((0..<5).map(shared.now), ["1:02", "1:02", "1:02", "1:03", "1:02"])
        Check.equal((0..<5).map(shared.difference), ["+0:02", "+0:02", "+0:02", "+0:03", "+0:02"])
        Check.equal(shared.spoken(3), "1:03 a cycle in November, +0:03 since November 2025")
        Check.equal([shared.tooltip(3, 12), shared.tooltip(3, 1)], ["November 2026: 1:03 a cycle", "December 2025: no step times"])

        /// A cycle a day for these days back from today, each step's time by the day.
        func practice(_ days: ClosedRange<Int>, _ steps: (Int) -> [Int]) -> PracticeInsights.StepTrend {
            PracticeInsights(PracticeHistory(days.map { offset in
                let kept = dayRecord(offset, 1), steps = steps(offset)
                return PracticeRecord(id: kept.id, start: kept.start, seconds: steps.reduce(0, +), cycles: 1, planned: 1,
                                      timing: .freestyle, steps: steps, device: "mac")!
            }), today: today).stepTrend
        }
        // Eight weeks in which the fourth step grows from a minute to a minute and a half.
        let growing = practice(0...55) { [60, 60, 60, $0 < 28 ? 90 : 60, 58] }
        Check.equal([growing.timeline.count, growing.timeline.scale == .weeks ? 1 : 0], [9, 1])
        Check.equal(growing.note, "Step 4 has grown the most since the week of 21 Sep: 1:00 to 1:30 a cycle.")
        Check.equal((0..<5).map(growing.difference), ["same", "same", "same", "+0:30", "same"])
        // Drawn to one scale, about each step's own middle: the fourth climbs the whole height, the others stay level.
        // In the week it changed, three days of 60 seconds and four of 90 make 77.
        Check.equal(growing.line(3).map { Int(($0.y * 100).rounded()) }, [0, 0, 0, 0, 57, 100, 100, 100, 100])
        Check.equal(growing.line(0).map(\.y), Array(repeating: 0.5, count: 9))
        Check.equal(growing.line(0).map(\.x), (0..<9).map { (Double($0) + 0.5) / 9 })
        Check.equal(practice(0...9) { [60, $0 < 5 ? 40 : 60, 60, 60, 60] }.note, "Step 2 has shortened the most since 9 Nov: 1:00 to 0:40 a cycle.")
        Check.equal(practice(0...9) { Array(repeating: $0 < 5 ? 75 : 60, count: 5) }.note,
                    "Every step has grown since 9 Nov: a cycle took 5:00 then, and 6:15 on 18 Nov.")
        Check.equal(practice(0...9) { Array(repeating: $0 < 5 ? 45 : 60, count: 5) }.note,
                    "Every step has shortened since 9 Nov: a cycle took 5:00 then, and 3:45 on 18 Nov.")
        let first = practice(0...0) { _ in [60, 60, 60, 60, 60] }
        Check.equal(first.note, "This is your first day of step times. From the next, how each step changes will show here.")
        Check.equal([first.now(0), first.difference(0), first.source, first.spoken(0)], ["1:00", "", "Average times on 18 Nov.", "1:00 a cycle on 18 Nov"])
        let manual = PracticeInsights(PracticeHistory([PracticeRecord.manuallyAdded(id: "m", start: time("2026-11-18T06:00:00+05:30"), seconds: 900, cycles: 3)!]),
                                      today: today).stepTrend
        Check.equal([manual.note, manual.now(0)], ["Finish a cycle in the app, and how you spend it will show here.", "—"])
        Check.equal(manual.line(0).count, 0)
    }

    func testEachCyclesStepTimes() throws {
        let start = time("2026-11-18T06:00:00+05:30")
        let rows = [[61, 52, 48, 57, 30], [58, 50, 49, 55, 31]]
        let detailed = PracticeRecord(id: "detailed", start: start, seconds: 491, cycles: 2, planned: 3, timing: .freestyle,
                                      steps: [119, 102, 97, 112, 61], cycleSteps: rows, device: "mac")!
        Check.equal(detailed.cycleRows, rows)
        Check.equal(detailed.json, "{\"id\":\"detailed\",\"start\":\"2026-11-18T06:00:00+05:30\",\"seconds\":491,\"cycles\":2,\"planned\":3,\"timing\":\"freestyle\",\"steps\":[119,102,97,112,61],\"cycleSteps\":[61,52,48,57,30,58,50,49,55,31],\"device\":\"mac\"}")
        Check.equal(try PracticeHistory.read(PracticeHistory([detailed]).document()).history.records, [detailed])
        // A single cycle's steps are its row; several cycles kept before 1.8.4 have no rows.
        let single = PracticeRecord(id: "single", start: start, seconds: 300, cycles: 1, planned: 1, timing: .perStep,
                                    steps: [60, 60, 60, 60, 60], device: "web")!
        Check.equal(single.cycleRows, [[60, 60, 60, 60, 60]])
        Check.isNil(record("older", start.text, 600, cycles: 2).cycleRows)
        Check.isNil(PracticeRecord.manuallyAdded(id: "manual", start: start, seconds: 600, cycles: 2)!.cycleRows)
        // A row for each complete cycle, five steps each, never on a manual entry.
        for bad in [[[61, 52, 48, 57, 30]], [[61, 52, 48, 57], [58, 50, 49, 55]], [[61, 52, 48, 57, 30], [58, 50, 49, 55, -1]]] {
            Check.isNil(PracticeRecord(id: "bad", start: start, seconds: 491, cycles: 2, planned: 3, timing: .freestyle,
                                       steps: nil, cycleSteps: bad, device: nil))
        }
        Check.isNil(PracticeRecord(id: "none", start: start, seconds: 0, cycles: 0, planned: 1, timing: .freestyle,
                                   steps: nil, cycleSteps: [], device: nil))
        Check.isNil(PracticeRecord(id: "manual", start: start, seconds: 600, cycles: 2, planned: 2, timing: .freestyle,
                                   steps: nil, cycleSteps: [[60, 60, 60, 60, 60], [60, 60, 60, 60, 60]], device: nil, manual: true))
        // Files: five numbers a cycle; anything else leaves the practice out, as a wrong "steps" does.
        func read(_ cycleSteps: String) throws -> Int {
            let text = "{\"format\": \"swadarshan-chakra-history\", \"version\": 1, \"practices\": [{\"id\": \"x\", \"start\": \"2026-11-18T06:00:00+05:30\", \"seconds\": 491, \"cycles\": 2, \"planned\": 3, \"timing\": \"freestyle\", \"cycleSteps\": \(cycleSteps)}]}"
            return try PracticeHistory.read(Data(text.utf8)).history.records.count
        }
        Check.equal(try read("[61,52,48,57,30,58,50,49,55,31]"), 1)
        Check.equal(try read("null"), 1)
        for bad in ["[61,52,48,57,30]", "[[61,52,48,57,30],[58,50,49,55,31]]", "[61,52,48,57,30,58,50,49,55,31.5]",
                    "[61,52,48,57,30,58,50,49,55,true]", "[]", "\"61\""] {
            Check.equal(try read(bad), 0)
        }
        // Account sync carries the rows flat, and reads them back.
        let synced = SyncedRecord(detailed)
        Check.equal(synced.cycleSteps, [61, 52, 48, 57, 30, 58, 50, 49, 55, 31])
        Check.equal(synced.practice, detailed)
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SyncedRecord(single))) as! [String: Any]
        Check.isNil(plain["cycleSteps"])
        var broken = synced
        broken.cycleSteps = [61, 52]
        Check.isNil(broken.practice)
    }

    func testWeeklyCycleAverage() {
        let freestyle = PracticeRecord(id: "freestyle", start: time("2026-11-18T20:00:00+05:30"),
                                       seconds: 1800, cycles: 6, planned: 6, timing: .freestyle, steps: nil, device: "web")!
        let history = PracticeHistory([
            record("today", "2026-11-18T07:00:00+05:30", 600, cycles: 3), freestyle, dayRecord(6, 3000),
            dayRecord(7, 9000), dayRecord(-1, 9000) // just outside either boundary
        ])
        let insights = PracticeInsights(history, today: today)
        Check.equal(insights.last7Cycles, 10)
        Check.equal(insights.last7, 5400)
        Check.equal(insights.averageCycleSeconds, 540)
        // Six cycles and three cycles contribute nine cycles, not two equally weighted sessions.
        let differentLengths = PracticeInsights(PracticeHistory([history.records.first { $0.id == "today" }!, freestyle]), today: today)
        Check.equal(differentLengths.averageCycleSeconds, 267)
        let endedEarly = record("partial", "2026-11-17T06:00:00+05:30", 600, cycles: 0, planned: 3)
        let withPartial = PracticeInsights(PracticeHistory(history.records + [endedEarly]), today: today)
        Check.equal(withPartial.last7Cycles, 10)
        Check.equal(withPartial.averageCycleSeconds, 600)
        Check.isNil(PracticeInsights(PracticeHistory([endedEarly]), today: today).averageCycleSeconds)
        let old = PracticeInsights(PracticeHistory([dayRecord(7, 600)]), today: today)
        Check.isNil(old.averageCycleSeconds)
        let zero = PracticeInsights(PracticeHistory([dayRecord(0, 0)]), today: today)
        Check.equal(zero.averageCycleSeconds, 0)
        let rounded = PracticeInsights(PracticeHistory([dayRecord(0, 60), dayRecord(1, 61)]), today: today)
        Check.equal(rounded.averageCycleSeconds, 61)
    }

    func testMergingAnotherDevicesPractices() throws {
        let incoming = try PracticeHistory.read(fixture()).history.records
        var local = PracticeHistory([record("a01", "2026-11-18T04:12:00+05:30", 600, cycles: 2, planned: 3),
                                     record("local-1", "2026-11-14T06:00:00Z", 1200, cycles: 4)])
        Check.equal(local.merge(incoming), .init(added: 18, updated: 1, unchanged: 0))
        Check.equal(local.records.count, 20)
        Check.equal(local.records.first { $0.id == "a01" }?.seconds, 900)
        Check.equal(local.merge(incoming), .init(added: 0, updated: 0, unchanged: 19))
        local.upsert(record("a01", "2026-11-18T04:12:00+05:30", 300))
        Check.equal(local.records.count, 20)
        Check.equal(local.records.first { $0.id == "a01" }?.seconds, 300)
        let india = record("i", "2026-11-18T06:00:00+05:30", 600)
        let utc = record("u", "2026-11-18T01:00:00Z", 600)
        Check.equal(PracticeHistory([utc, india]).records.map(\.id), ["i", "u"])
        Check.equal(PracticeHistory.Merge(added: 18, updated: 1, unchanged: 0).summary(of: "b.json", skipped: 12),
                    "Added 18 practices from “b.json”. Brought 1 practice up to date. 12 couldn't be read and were left out.")
        Check.equal(PracticeHistory.Merge(added: 0, updated: 0, unchanged: 19).summary(of: "b.json", skipped: 0),
                    "Everything in “b.json” was already here.")
        Check.equal(PracticeHistory.Merge(added: 0, updated: 1, unchanged: 1).summary(of: "b.json", skipped: 1),
                    "Brought 1 practice up to date from “b.json”. 1 was already here. 1 couldn't be read and was left out.")
        Check.equal(PracticeHistory.backupName(on: today), "Swadarshan Chakra backup 2026-11-18.json")
    }

    func testImportLeavesOutTheSameSittingKeptTwice() {
        // On this Mac: a sitting added by hand, 7:00 for 21 minutes, and a timed practice at 9:00.
        let byHand = PracticeRecord.manuallyAdded(id: "by-hand", start: time("2026-11-18T07:00:00+05:30"), seconds: 1260, cycles: 3)!
        let mac = record("mac", "2026-11-18T09:00:00+05:30", 900)
        // From the iPad: that sitting, timed there (7:04:13 in India, kept in UTC), and practices around it.
        let sameSitting = record("ipad-same", "2026-11-18T01:34:13Z", 1200, cycles: 3)
        let backup = [sameSitting,
                      record("ipad-next", "2026-11-18T07:20:00+05:30", 600),      // shares just a minute with by-hand
                      record("ipad-restart", "2026-11-18T07:29:59+05:30", 300),   // begun as ipad-next ended
                      record("ipad-twice", "2026-11-18T07:33:00+05:30", 420),     // shares 119 seconds with ipad-restart
                      mac,
                      record("ipad-after", "2026-11-18T09:13:59+05:30", 600)]     // shares 61 seconds with mac
        Check.equal(byHand.overlap(with: sameSitting), 1007)
        Check.equal(sameSitting.overlap(with: byHand), 1007)
        Check.equal(mac.overlap(with: record("touching", "2026-11-18T09:15:00+05:30", 60)), 0)
        Check.equal(mac.overlap(with: record("later", "2026-11-18T10:00:00+05:30", 60)), 0)

        var history = PracticeHistory([byHand, mac])
        Check.equal(history.mergeBackup(backup), .init(added: 2, updated: 0, unchanged: 1, overlapping: 3))
        Check.equal(history.records.map(\.id), ["by-hand", "ipad-next", "ipad-restart", "mac"])
        Check.equal(history.mergeBackup(backup), .init(added: 0, updated: 0, unchanged: 3, overlapping: 3))
        Check.equal(history.records.count, 4)
        // A longer copy of a practice already here is that practice, not an overlap.
        Check.equal(history.mergeBackup([record("ipad-next", "2026-11-18T07:20:00+05:30", 660)]), .init(updated: 1))

        // Only an import leaves practices out: a history as kept, or merged, keeps them all.
        Check.equal(PracticeHistory([byHand, sameSitting]).records.count, 2)
        var kept = PracticeHistory([byHand])
        Check.equal(kept.merge([sameSitting]), .init(added: 1))
        Check.equal(try? PracticeHistory.read(PracticeHistory([byHand, sameSitting]).document()).history.records.count, 2)

        Check.equal(PracticeHistory.Merge(added: 2, updated: 0, unchanged: 1, overlapping: 3).summary(of: "b.json", skipped: 0),
                    "Added 2 practices from “b.json”. 1 was already here. 3 overlap practices already here and were left out.")
        Check.equal(PracticeHistory.Merge(added: 0, updated: 0, unchanged: 3, overlapping: 3).summary(of: "b.json", skipped: 0),
                    "Nothing was added from “b.json”. 3 were already here. 3 overlap practices already here and were left out.")
        Check.equal(PracticeHistory.Merge(overlapping: 1).summary(of: "b.json", skipped: 1),
                    "Nothing was added from “b.json”. 1 overlaps a practice already here and was left out. 1 couldn't be read and was left out.")
    }

    func testManuallyAddedPractices() throws {
        let fixture = Self.fixtureURL.deletingLastPathComponent().appendingPathComponent("history-manual-v1.json")
        let (history, skipped) = try PracticeHistory.read(Data(contentsOf: fixture))
        Check.equal(skipped, 3)
        Check.equal(history.records.map(\.id), ["manual-old", "manual-new"])
        let start = time("2026-11-18T06:00:00+05:30")
        let manual = PracticeRecord.manuallyAdded(id: "manual-new", start: start, seconds: 600, cycles: 3)!
        Check.equal(history.records.last, manual)
        Check.isTrue(manual.completed && manual.manual)
        Check.isNil(manual.steps)
        Check.isNil(manual.device)
        Check.equal(manual.averageSecondsPerStep, 40)
        Check.equal(manual.json, "{\"id\":\"manual-new\",\"start\":\"2026-11-18T06:00:00+05:30\",\"seconds\":600,\"cycles\":3,\"planned\":3,\"timing\":\"freestyle\",\"manual\":true}")
        let regular = record("regular", start.text, 1200)
        Check.isNil(regular.averageSecondsPerStep)
        Check.isTrue(!regular.json.contains("manual"))
        let insights = PracticeInsights(PracticeHistory(history.records + [regular]), today: today)
        Check.equal(insights.last7Cycles, 4)
        Check.equal(insights.averageCycleSeconds, 450)
        Check.equal(insights.todayTotals.cycles, 4)
        Check.equal(try PracticeHistory.read(history.document()).history, history)
        var merged = history
        Check.equal(merged.merge(history.records).unchanged, 2)
        Check.equal(merged.records.count, 2)
        for (seconds, cycles) in [(0, 3), (-1, 3), (86401, 3), (600, 0), (600, 109)] {
            Check.isNil(PracticeRecord.manuallyAdded(id: "bad", start: start, seconds: seconds, cycles: cycles))
        }
        Check.equal(PracticeRecord.manuallyAdded(id: "tiny", start: start, seconds: 1, cycles: 1)?.averageSecondsPerStep, 0.2)
        Check.equal(PracticeRecord.manuallyAdded(id: "maximum", start: start, seconds: 86400, cycles: 108)?.seconds, 86400)
    }

    func testWritingAndReadingABackup() throws {
        let history = try PracticeHistory.read(fixture()).history
        let text = String(decoding: history.document(exported: time("2026-11-18T20:05:00+05:30")), as: UTF8.self)
        let lines = text.components(separatedBy: "\n")
        Check.equal(Array(lines.prefix(6)), ["{", "  \"format\": \"swadarshan-chakra-history\",", "  \"version\": 1,",
                                             "  \"app\": \"Swadarshan Chakra\",", "  \"exported\": \"2026-11-18T20:05:00+05:30\",",
                                             "  \"practices\": ["])
        Check.equal(lines[6], "    {\"id\":\"a20\",\"start\":\"2025-11-01T06:00:00+05:30\",\"seconds\":600,\"cycles\":2,\"planned\":2,\"timing\":\"perStep\",\"steps\":[120,120,120,120,120],\"device\":\"mac\"},")
        let back = try PracticeHistory.read(Data(text.utf8))
        Check.equal(back.skipped, 0)
        Check.equal(back.history, history)
        Check.equal(String(decoding: PracticeHistory().document(), as: UTF8.self),
                    "{\n  \"format\": \"swadarshan-chakra-history\",\n  \"version\": 1,\n  \"app\": \"Swadarshan Chakra\",\n  \"practices\": []\n}\n")
        // An id or device with quotes or slashes still reads back exactly.
        let odd = PracticeRecord(id: "a \"quoted\" / id", start: time("2026-11-18T06:00:00Z"), seconds: 60, cycles: 0,
                                 planned: 1, timing: .freestyle, steps: nil, device: "mac/2")!
        Check.equal(try PracticeHistory.read(PracticeHistory([odd]).document()).history.records, [odd])
    }

    func testFilesThatArentBackups() {
        func error(_ text: String) -> PracticeHistory.ReadError? {
            do { _ = try PracticeHistory.read(Data(text.utf8)); return nil } catch { return error as? PracticeHistory.ReadError }
        }
        Check.equal(error("not json"), .unreadable)
        Check.equal(error("[]"), .unreadable)
        Check.equal(error("{\"format\": \"something-else\", \"version\": 1, \"practices\": []}"), .notABackup)
        Check.equal(error("{\"format\": \"swadarshan-chakra-history\", \"version\": 1}"), .notABackup)
        Check.equal(error("{\"format\": \"swadarshan-chakra-history\", \"version\": \"1\", \"practices\": []}"), .notABackup)
        Check.equal(error("{\"format\": \"swadarshan-chakra-history\", \"version\": 2, \"practices\": []}"), .newerVersion(2))
        Check.isNil(error("{\"format\": \"swadarshan-chakra-history\", \"version\": 1, \"practices\": []}"))
        Check.equal(PracticeHistory.ReadError.unreadable.message(for: "b.json"),
                    "“b.json” couldn't be read. Choose a backup saved by Swadarshan Chakra.")
        Check.equal(PracticeHistory.ReadError.notABackup.message(for: "b.json"), "“b.json” isn't a Swadarshan Chakra backup.")
        Check.equal(PracticeHistory.ReadError.newerVersion(2).message(for: "b.json"),
                    "“b.json” comes from a newer version of Swadarshan Chakra. Update this one to import it.")
    }

    func testPracticesFromTheEngine() throws {
        var engine = SessionEngine(introductionDuration: 0)
        engine.begin(try SessionConfiguration(cycles: 2, minutesPerStep: 0, secondsPerStep: 30), at: 0)
        for now in stride(from: 30.0, through: 300, by: 30) { engine.tick(at: now) }
        Check.equal(engine.phase, .complete)
        let start = time("2026-11-18T06:00:00+05:30")
        let finished = PracticeRecord(id: "x", start: start, engine: engine, device: "mac")!
        Check.equal([finished.seconds, finished.cycles, finished.planned], [300, 2, 2])
        Check.equal(finished.timing, .perStep)
        Check.equal(finished.steps, [60, 60, 60, 60, 60])
        Check.equal(finished.cycleSteps, [[30, 30, 30, 30, 30], [30, 30, 30, 30, 30]])
        Check.equal(finished.device, "mac")
        Check.equal(finished.start.text, "2026-11-18T06:00:00+05:30")
        Check.isTrue(finished.completed)
        var short = SessionEngine(introductionDuration: 0)
        short.begin(try SessionConfiguration(cycles: 3, minutesPerStep: 1), at: 0)
        short.tick(at: 20)
        Check.isFalse(PracticeRecord.isWorthKeeping(short))
        short.tick(at: 40)
        short.tick(at: 60)
        Check.isFalse(PracticeRecord.isWorthKeeping(short))
        Check.isNil(PracticeRecord(id: "y", start: start, engine: short, device: "mac"))
        var quick = SessionEngine(introductionDuration: 0)
        quick.begin(try SessionConfiguration(cycles: 1, minutesPerStep: 0, secondsPerStep: 2), at: 0)
        for now in stride(from: 2.0, through: 10, by: 2) { quick.tick(at: now) }
        Check.equal(quick.phase, .complete)
        Check.isTrue(PracticeRecord.isWorthKeeping(quick))
        // Going back into a completed cycle removes it until its fifth step completes again.
        var undone = SessionEngine(introductionDuration: 0)
        undone.begin(try SessionConfiguration(cycles: 2, minutesPerStep: 1), at: 0)
        for now in stride(from: 60.0, through: 300, by: 60) { undone.tick(at: now) }
        Check.isTrue(PracticeRecord.isWorthKeeping(undone))
        var kept = PracticeHistory([finished])
        kept.upsert(PracticeRecord(id: "z", start: start, engine: undone, device: "mac")!)
        undone.previousStage(at: 301)
        Check.isFalse(PracticeRecord.isWorthKeeping(undone))
        kept.remove(id: "z")
        kept.remove(id: "not-here")
        Check.equal(kept.records.map(\.id), ["x"])
        undone.tick(at: 361)
        kept.upsert(PracticeRecord(id: "z", start: start, engine: undone, device: "mac")!)
        Check.equal(kept.records.map(\.id), ["x", "z"])
        Check.equal(kept.records.last?.seconds, 300)
    }

    func testUnfinishedCyclesNeverEnterHistory() throws {
        let start = time("2026-11-18T06:00:00+05:30")
        for config in [try SessionConfiguration(cycles: 3, minutesPerStep: 1),
                       try SessionConfiguration(cycles: 3, totalMinutes: 15),
                       try SessionConfiguration(cycles: 3, timing: .freestyle)] {
            var engine = SessionEngine(introductionDuration: 0)
            engine.begin(config, at: 0)
            for step in 1...5 { engine.nextStage(at: Double(step) * 30) }
            let completed = PracticeRecord(id: "kept", start: start, engine: engine, device: "mac")!
            Check.equal(completed.seconds, 150)
            Check.equal(completed.steps, [30, 30, 30, 30, 30])
            engine.nextStage(at: 180)
            engine.pause(at: 200)
            engine.resume(at: 400)
            engine.nextStage(at: 410)
            engine.requestConfirmation(.end, at: 420)
            let ended = PracticeRecord(id: "kept", start: start, engine: engine, device: "mac")!
            Check.equal(ended, completed)
            Check.equal(ended.planned, 3)
            Check.equal(ended.cycles, 1)
            let insights = PracticeInsights(PracticeHistory([ended]), today: start.dayNumber)
            Check.equal(insights.last7, 150)
            Check.equal(insights.averageCycleSeconds, 150)
            engine.cancelConfirmation(at: 500)
            engine.endAfterCurrentCycle(at: 501)
            for step in 1...3 { engine.nextStage(at: 501 + Double(step)) }
            Check.equal(engine.phase, .complete)
            let finished = PracticeRecord(id: "kept", start: start, engine: engine, device: "mac")!
            Check.equal(finished.cycles, 2)
            Check.equal(finished.seconds, Int(engine.activeSeconds.rounded()))

            engine.begin(config, at: 1000)
            engine.pause(at: 1040)
            engine.resume(at: 1640)
            engine.requestConfirmation(.end, at: 1650)
            Check.isNil(PracticeRecord(id: "discarded", start: start, engine: engine, device: "mac"))
            Check.isFalse(PracticeRecord.isWorthKeeping(engine))
        }
    }

    func testFreestyleCyclesInHistory() throws {
        let start = time("2026-11-18T06:00:00+05:30")
        for config in [try SessionConfiguration(cycles: nil, minutesPerStep: 1), try SessionConfiguration(cycles: nil, timing: .freestyle)] {
            var engine = SessionEngine()
            engine.begin(config, at: 0)
            Check.isNil(PracticeRecord(id: "open", start: start, engine: engine, device: "mac"))
            var now = 0.0
            for cycle in 1...3 {
                for _ in 0..<5 {
                    engine.nextStage(at: now + 1)
                    engine.nextStage(at: now + 31)
                    now += 31
                }
                // As it goes, and however it ends, what was completed is the whole practice: never "1 of" anything.
                let record = PracticeRecord(id: "open", start: start, engine: engine, device: "mac")!
                Check.equal([record.cycles, record.planned, record.seconds], [cycle, cycle, cycle * 150])
                Check.isTrue(record.completed)
                Check.equal(record.timing, config.timing)
                Check.equal(record.cycleSteps?.count, cycle)
            }
            let checkpoint = PracticeRecord(id: "open", start: start, engine: engine, device: "mac")
            var unfinished = engine
            unfinished.nextStage(at: now + 1)
            unfinished.nextStage(at: now + 20)
            Check.equal(PracticeRecord(id: "open", start: start, engine: unfinished, device: "mac"), checkpoint)
            engine.endBetweenCycles()
            Check.equal(engine.phase, .complete)
            Check.equal(PracticeRecord(id: "open", start: start, engine: engine, device: "mac"), checkpoint)
        }
    }

    func testWordsAndNumbers() {
        Check.equal([0, 29, 30, 89, 90, 3600, 3630, 7800].map(HistoryText.minutes),
                    ["0 min", "< 1 min", "1 min", "1 min", "2 min", "1 hr", "1 hr 1 min", "2 hr 10 min"])
        Check.equal([0, 20, 2700, 7800, 7200, 7500].map(HistoryText.compact), ["", "<1m", "45m", "2h10", "2h", "2h05"])
        Check.equal([HistoryText.time(hour: 0, minute: 5), HistoryText.time(hour: 12, minute: 0), HistoryText.time(hour: 19, minute: 40)],
                    ["12:05 am", "12:00 pm", "7:40 pm"])
        Check.equal([0, 3, 12, 15].map(HistoryText.hourMark), ["12a", "3a", "12p", "3p"])
        Check.equal([HistoryText.date(today), HistoryText.dayTitle(today), HistoryText.shortDate(20696)],
                    ["18 November 2026", "Wednesday, 18 November", "31 Aug"])
        Check.equal([HistoryText.count(1, "day"), HistoryText.count(2, "day")], ["1 day", "2 days"])
        Check.equal([HistoryText.count(1200, "cycle"), HistoryText.grouped(1_050_007), HistoryText.minutes(1200 * 3600)],
                    ["1,200 cycles", "1,050,007", "1,200 hr"])
    }
}
