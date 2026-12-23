import Foundation
import MeditationCore

/// The practice history, its backup file, and the insights drawn from it. Tests/web/history-checks.mjs
/// asserts the same numbers and words on the same fixture, so the Mac and the web read each other's backups.
struct PracticeHistoryTests {
    private static let fixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("fixtures/history-v1.json")
    private let today = 20775   // Wednesday, 18 November 2026
    private let monday = 1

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
        let insights = PracticeInsights(try PracticeHistory.read(fixture()).history, today: today, firstWeekday: monday)
        Check.equal(insights.all, .init(seconds: 18150, practices: 19, cycles: 59))
        Check.equal(insights.firstDay, 20393)
        Check.equal(insights.activeDays, 18)
        Check.equal(insights.todayTotals, .init(seconds: 1230, practices: 2, cycles: 4))
        Check.equal([insights.last7, insights.previous7, insights.last30, insights.previous30], [5430, 3600, 10950, 5400])
        Check.equal([insights.currentStreak, insights.bestStreak], [4, 6])
        Check.equal([insights.recent28, insights.previous28], [10650, 5700])
        Check.equal(insights.trend, .rising)
        Check.equal(insights.weekStarts, [20696, 20703, 20710, 20717, 20724, 20731, 20738, 20745, 20752, 20759, 20766, 20773])
        Check.equal(insights.weekTotals, [0, 0, 1200, 0, 1800, 3600, 0, 1200, 720, 0, 5700, 3330])
        Check.equal(insights.rhythmPractices, 18)
        Check.equal(insights.peak, .earlyMorning)
        Check.equal(insights.quiet, .afternoon)
        Check.equal(insights.busiestWeekday, 1)
        Check.equal([insights.amritVelaMornings, insights.fullDay], [2, 1800])
        Check.equal([insights.heat[1][6], insights.heat[0][1], insights.heat[2][21]], [2400, 720, 3600])
        Check.equal([insights.heatLevel(weekday: 1, hour: 6), insights.heatLevel(weekday: 0, hour: 1),
                     insights.heatLevel(weekday: 2, hour: 21), insights.heatLevel(weekday: 2, hour: 2)], [3, 1, 4, 0])
        Check.equal([today, today - 2, today - 8, today - 4].map(insights.level(forDay:)), [3, 2, 4, 0])
        Check.equal(insights.weekdayOrder, [1, 2, 3, 4, 5, 6, 0])
        Check.equal(insights.todayDetail, "2 practices · 4 cycles")
        Check.equal(insights.weekComparison, .init(direction: .up, text: "Up 51% on the 7 days before"))
        Check.equal(insights.monthComparison, .init(direction: .up, text: "Up 103% on the 30 days before"))
        Check.equal([insights.streakValue, insights.streakDetail], ["4 days", "Best: 6 days"])
        Check.equal(insights.last7Cycles, 17)
        Check.equal(insights.averageCycleSeconds, 319)
        Check.equal([insights.trendTitle(.time), insights.trendDetail(.time)],
                    ["Rising", "2 hr 58 min practiced in the last 4 weeks, up 87% from 1 hr 35 min in the 4 weeks before."])
        Check.equal([insights.recentCycles28, insights.previousCycles28], [34, 19])
        Check.equal(insights.cycleTrend, .rising)
        Check.equal([insights.trendTitle(.cycles), insights.trendDetail(.cycles)],
                    ["Rising", "34 cycles completed in the last 4 weeks, up 79% from 19 in the 4 weeks before."])
        Check.equal([PracticeInsights.trendEyebrow(.time), PracticeInsights.trendEyebrow(.cycles)],
                    ["Trend · time practiced", "Trend · cycles completed"])
        Check.equal(insights.rhythmNotes, [
            "You practice most in the early morning, especially on Mondays.",
            "Your afternoons are quiet. A short cycle after lunch could carry the calm through the day.",
            "Amrit vela, 3 to 5 am: 2 of the last 30 mornings."
        ])
        Check.equal(PracticeInsights(PracticeHistory(), today: today, firstWeekday: 0).weekStart(of: today), 20772)
    }

    func testAnEmptyHistory() {
        let insights = PracticeInsights(PracticeHistory(), today: today, firstWeekday: monday)
        Check.equal([insights.all.seconds, insights.currentStreak, insights.bestStreak], [0, 0, 0])
        Check.isNil(insights.firstDay)
        Check.equal(insights.trend, .resting)
        Check.equal(insights.trendTitle(.time), "Resting")
        Check.equal(insights.trendDetail(.cycles), "No cycles completed in the last 8 weeks. A single cycle begins again.")
        Check.equal(insights.weekTotals, Array(repeating: 0, count: 12))
        Check.equal(insights.series.map(\.counted), [0, 0, 0])
        Check.equal(insights.series(.weeks).summary(.time).map(\.value), ["0 min", "—", "—", "—"])
        Check.equal([insights.todayDetail, insights.streakDetail], ["Not yet today", "Practice on days in a row"])
        Check.equal(insights.last7Cycles, 0)
        Check.isNil(insights.averageCycleSeconds)
        Check.equal(insights.weekComparison, .init(direction: .none, text: "None in the 7 days before either"))
        Check.equal(insights.rhythmNotes, ["Practice a few more times, and the hours you favor will show here."])
        Check.equal([insights.level(forDay: today), insights.heatLevel(weekday: 3, hour: 6)], [0, 0])
    }

    func testTrendsAndStreaks() {
        let steady = PracticeInsights(PracticeHistory([dayRecord(3, 1000), dayRecord(40, 1050)]), today: today, firstWeekday: monday)
        Check.equal(steady.trend, .steady)
        Check.equal(steady.trendDetail(.time), "17 min practiced in the last 4 weeks, about the same as the 18 min in the 4 weeks before.")
        Check.equal([steady.cycleTrend == .steady ? "steady" : "", steady.trendDetail(.cycles)],
                    ["steady", "1 cycle completed in the last 4 weeks, about the same as the 1 in the 4 weeks before."])
        let easing = PracticeInsights(PracticeHistory([dayRecord(3, 800), dayRecord(40, 1000)]), today: today, firstWeekday: monday)
        Check.equal(easing.trend, .easing)
        Check.equal([easing.trendTitle(.time), easing.trendDetail(.time)],
                    ["Easing off", "13 min practiced in the last 4 weeks, down 20% from 17 min in the 4 weeks before."])
        let beginning = PracticeInsights(PracticeHistory([dayRecord(1, 600), dayRecord(2, 600)]), today: today, firstWeekday: monday)
        Check.equal(beginning.trend, .beginning)
        Check.equal(beginning.currentStreak, 2)
        Check.equal(beginning.streakDetail, "Practice today to keep it")
        Check.equal(beginning.trendDetail(.time), "20 min practiced in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here.")
        Check.equal(beginning.trendDetail(.cycles), "2 cycles completed in the last 4 weeks, and none in the 4 weeks before. Keep going, and your trend will show here.")
        let resting = PracticeInsights(PracticeHistory([dayRecord(80, 600)]), today: today, firstWeekday: monday)
        Check.equal(resting.trend, .resting)
        Check.equal(resting.trendDetail(.time), "No practice in the last 8 weeks. A single cycle begins again.")
        Check.equal(resting.currentStreak, 0)
        Check.equal(resting.streakDetail, "Best: 1 day")
        let lapsed = PracticeInsights(PracticeHistory([dayRecord(2, 600), dayRecord(3, 600)]), today: today, firstWeekday: monday)
        Check.equal(lapsed.currentStreak, 0)
    }

    func testTrendCharts() throws {
        let insights = PracticeInsights(try PracticeHistory.read(fixture()).history, today: today, firstWeekday: monday)
        Check.equal(insights.series.map(\.scale), [.days, .weeks, .months])
        let days = insights.series(.days), weeks = insights.series(.weeks), months = insights.series(.months)
        Check.equal(days.starts, Array(20746...20775))
        Check.equal(days.seconds, [300, 0, 0, 0, 0, 900, 0, 0, 0, 0, 0, 0, 720, 0, 0, 0, 0, 0, 0, 0, 0, 3600, 0, 900, 0, 0, 1200, 600, 1500, 1230])
        Check.equal(days.cycles, [1, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 12, 0, 2, 0, 0, 4, 2, 5, 4])
        Check.equal([days.total(.time), days.practiced, days.counted], [insights.last30, 9, 30])
        Check.equal(weeks.starts, insights.weekStarts)
        Check.equal(weeks.seconds, insights.weekTotals)
        Check.equal(weeks.cycles, [0, 0, 4, 0, 6, 12, 0, 4, 2, 0, 18, 11])
        Check.equal(weeks.practices, [0, 0, 1, 0, 1, 6, 0, 2, 1, 0, 3, 4])
        Check.equal(months.starts, [20423, 20454, 20485, 20513, 20544, 20574, 20605, 20635, 20666, 20697, 20727, 20758])
        Check.equal(months.seconds, [0, 0, 0, 0, 0, 0, 0, 0, 0, 3000, 4800, 9750])
        Check.equal(months.cycles, [0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 16, 31])
        Check.equal(months.practices, [0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 8, 8])
        Check.equal([days.title, weeks.title, months.title],
                    ["Each day · last 30 days", "Each week · last 12 weeks", "Each month · last 12 months"])
        Check.equal(days.labels, ["20 Oct", "4 Nov", "Today"])
        Check.equal(weeks.labels, ["31 Aug", "12 Oct", "This week"])
        Check.equal(months.labels, ["Dec 2025", "Jun 2026", "This month"])
        Check.equal([days.bar(0, .time), weeks.bar(11, .cycles), months.bar(11, .cycles)],
                    ["Tuesday, 20 October: 5 min", "Week of 16 Nov: 11 cycles", "November 2026: 31 cycles"])
        Check.equal(days.summary(.time).map(\.title), ["Total", "Average a day", "Best day", "Days practiced"])
        Check.equal(days.summary(.time).map(\.value), ["3 hr 3 min", "6 min", "1 hr", "9 of 30"])
        Check.equal(days.summary(.cycles).map(\.value), ["35 cycles", "1.2 cycles", "12 cycles", "9 of 30"])
        Check.equal(weeks.summary(.time).map(\.title), ["Total", "Average a week", "Best week", "Weeks practiced"])
        Check.equal(weeks.summary(.time).map(\.value), ["4 hr 53 min", "24 min", "1 hr 35 min", "7 of 12"])
        Check.equal(weeks.summary(.cycles).map(\.value), ["57 cycles", "4.8 cycles", "18 cycles", "7 of 12"])
        Check.equal(months.summary(.time).map(\.title), ["Total", "Average a month", "Best month", "Months practiced"])
        Check.equal(months.summary(.time).map(\.value), ["4 hr 53 min", "24 min", "2 hr 43 min", "3 of 12"])
        Check.equal(months.summary(.cycles).map(\.value), ["57 cycles", "4.8 cycles", "31 cycles", "3 of 12"])
        Check.equal(weeks.countedNote, "the 12 weeks shown")
        Check.equal(weeks.summary(.cycles).map(\.help), ["Cycles completed in the last 12 weeks", "The total divided by the 12 weeks shown",
                                                          "The most in one week of the last 12 weeks", "Weeks with a practice, of the 12 weeks shown"])
        Check.isTrue(weeks.spoken(.time).hasPrefix("Time practiced each week · last 12 weeks, oldest first: Week of 31 Aug: 0 min; Week of 7 Sep: 0 min; Week of 14 Sep: 20 min;"))
        // A newer practitioner's averages and counts run from their first practice, not from before it.
        let newer = PracticeInsights(PracticeHistory([dayRecord(9, 600), dayRecord(2, 1500), dayRecord(0, 300)]),
                                     today: today, firstWeekday: monday)
        Check.equal(newer.series.map(\.counted), [10, 2, 1])
        Check.equal(newer.series(.days).summary(.time).map(\.value), ["40 min", "4 min", "25 min", "3 of 10"])
        Check.equal(newer.series(.days).countedNote, "the 10 days since your first practice")
        Check.equal(newer.series(.days).summary(.time)[0].help, "Time practiced in the last 30 days")
        Check.equal(newer.series(.weeks).summary(.cycles).map(\.value), ["3 cycles", "1.5 cycles", "2 cycles", "2 of 2"])
        Check.equal(newer.series(.months).summary(.cycles).map(\.value), ["3 cycles", "3 cycles", "3 cycles", "1 of 1"])
        // Whole cycles read whole, a single one too.
        let single = PracticeInsights(PracticeHistory([dayRecord(0, 300)]), today: today, firstWeekday: monday)
        Check.equal(single.series(.days).average(.cycles), "1 cycle")
        Check.equal([HistoryText.shortMonth(today), HistoryText.monthTitle(today)], ["Nov 2026", "November 2026"])
        // Sunday first, the weeks begin on Sundays; December rolls into a new year.
        let december = PracticeInsights(PracticeHistory(), today: CivilDate(year: 2026, month: 12, day: 31)!.dayNumber, firstWeekday: 0)
        Check.equal(december.series(.months).labels, ["Jan 2026", "Jul 2026", "This month"])
        Check.equal(december.series(.weeks).starts.last, CivilDate(year: 2026, month: 12, day: 27)!.dayNumber)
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
        let insights = PracticeInsights(history, today: today, firstWeekday: monday)
        Check.equal(insights.last7Cycles, 10)
        Check.equal(insights.last7, 5400)
        Check.equal(insights.averageCycleSeconds, 540)
        // Six cycles and three cycles contribute nine cycles, not two equally weighted sessions.
        let differentLengths = PracticeInsights(PracticeHistory([history.records.first { $0.id == "today" }!, freestyle]), today: today, firstWeekday: monday)
        Check.equal(differentLengths.averageCycleSeconds, 267)
        let endedEarly = record("partial", "2026-11-17T06:00:00+05:30", 600, cycles: 0, planned: 3)
        let withPartial = PracticeInsights(PracticeHistory(history.records + [endedEarly]), today: today, firstWeekday: 0)
        Check.equal(withPartial.last7Cycles, 10)
        Check.equal(withPartial.averageCycleSeconds, 600)
        Check.isNil(PracticeInsights(PracticeHistory([endedEarly]), today: today, firstWeekday: monday).averageCycleSeconds)
        let old = PracticeInsights(PracticeHistory([dayRecord(7, 600)]), today: today, firstWeekday: monday)
        Check.isNil(old.averageCycleSeconds)
        let zero = PracticeInsights(PracticeHistory([dayRecord(0, 0)]), today: today, firstWeekday: monday)
        Check.equal(zero.averageCycleSeconds, 0)
        let rounded = PracticeInsights(PracticeHistory([dayRecord(0, 60), dayRecord(1, 61)]), today: today, firstWeekday: monday)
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
        let insights = PracticeInsights(PracticeHistory(history.records + [regular]), today: today, firstWeekday: monday)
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
                       try SessionConfiguration(freestyleCycles: 3)] {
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
            let insights = PracticeInsights(PracticeHistory([ended]), today: start.dayNumber, firstWeekday: 0)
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
    }
}
