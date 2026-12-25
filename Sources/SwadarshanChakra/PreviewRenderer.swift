import AppKit
import SwiftUI
import MeditationCore

/// Native, reproducible layout captures. This mode never starts a timer or writes user preferences.
@MainActor
enum PreviewRenderer {
    static func render(artwork: ArtworkLibrary, directory: String) {
        Task { @MainActor in
            do {
                let output = URL(fileURLWithPath: directory, isDirectory: true)
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                let scenarios: [(String, CGFloat, CGFloat)] = [
                    ("ready", 1440, 900), ("running", 1440, 900), ("paused", 1280, 800),
                    ("complete", 1440, 900), ("confirming", 1280, 800),
                    ("ending-running", 1024, 640), ("ending-paused", 1024, 640),
                    ("ending-card", 1440, 900), ("ending-complete", 1440, 900),
                    ("ending-confirm", 1024, 640), ("ending-confirm-empty", 1024, 640),
                    ("compact-ready", 1024, 640), ("compact-running", 1024, 640),
                    ("invalid", 1024, 640), ("fourth-form", 1440, 900), ("compact-fourth-form", 1024, 640),
                    ("first-form", 1440, 900), ("third-form", 1440, 900), ("fifth-form", 1440, 900),
                    ("wide-second-form", 2560, 1080), ("portrait-second-form", 1024, 1440),
                    ("portrait-fourth-form", 1024, 1440), ("portrait-fifth-form", 1024, 1440),
                    ("long-duration", 1024, 640), ("zero-duration", 1024, 640),
                    ("cycle-intro", 1440, 900), ("next-cycle-intro", 1440, 900), ("compact-cycle-intro", 1024, 640),
                    ("second-cycle-paused", 1440, 900), ("total-time", 1440, 900),
                    ("compact-total-time", 1024, 640), ("total-time-too-short", 1024, 640),
                    ("freestyle", 1440, 900), ("compact-freestyle", 1024, 640), ("freestyle-running", 1440, 900),
                    ("freestyle-paused", 1024, 640), ("freestyle-complete", 1440, 900),
                    ("open-setup", 1440, 900), ("compact-open-setup", 1024, 640), ("open-timed-setup", 1440, 900),
                    ("open-running", 1440, 900), ("open-ending", 1024, 640), ("open-paused", 1024, 640),
                    ("open-card", 1440, 900), ("compact-open-card", 1024, 640), ("open-complete", 1440, 900),
                    ("no-countdown-bar", 1440, 900), ("between-steps", 1440, 900), ("turning-hand", 1440, 900),
                    ("wide-between-steps", 2560, 1080), ("compact-between-steps", 1024, 640),
                    ("portrait-between-steps", 900, 1440), ("first-step-card", 1440, 900),
                    ("summary", 1440, 900), ("compact-summary", 1024, 640), ("busy-summary", 1440, 900),
                    ("medium-summary", 1280, 800), ("wide-summary", 2560, 1440), ("steps-summary", 1440, 900),
                    ("menu-bar", 420, 64),
                    ("journey", 1440, 900), ("compact-journey", 1024, 640), ("wide-journey", 2560, 1440),
                    ("compact-journey-busy", 1024, 900),
                    ("journey-full", 1440, 2000), ("compact-journey-full", 1024, 1840), ("wide-journey-full", 1920, 2000),
                    ("months-journey-full", 1440, 1800), ("compact-lifetime-journey-full", 1024, 1700),
                    ("journey-empty", 1440, 900), ("ready-empty", 1440, 900), ("manual-practice", 520, 560),
                    ("account-welcome", 480, 406), ("account-migration", 480, 698),
                    ("account-synced", 480, 336), ("account-settings", 480, 568),
                    ("quiet-running", 1440, 900), ("quiet-cycle-intro", 1440, 900),
                    ("quiet-between-steps", 1440, 900), ("quiet-paused", 1280, 800)
                ]
                // The sample the captures show, as the app would export it: the web version imports it too.
                try sampleHistory.document(exported: PracticeTime(sampleNow))
                    .write(to: output.appendingPathComponent("sample-backup.json"))
                for (name, width, height) in scenarios {
                    if let index = CommandLine.arguments.firstIndex(of: "--preview-filter"), CommandLine.arguments.indices.contains(index + 1),
                       !CommandLine.arguments[index + 1].split(separator: ",").contains(where: { name.hasPrefix($0) }) { continue }
                    let base = name == "quiet-paused" ? "running" : name.hasPrefix("quiet-") ? String(name.dropFirst(6)) : name
                    let cardWithHiddenSteps = name == "quiet-cycle-intro" || name == "quiet-between-steps"
                    let model = makeModel(cardWithHiddenSteps ? "cycle-intro" : base)
                    if cardWithHiddenSteps {
                        model.cyclesText = "3"
                        model.begin(); model.nextStage(); model.togglePracticeUI()
                        for _ in 0..<(name == "quiet-cycle-intro" ? 9 : 1) { model.nextStage() }
                    } else if name.hasPrefix("quiet-") {
                        model.togglePracticeUI(); if name == "quiet-paused" { model.pause() }
                    }
                    let root: AnyView
                    if name.hasPrefix("account-") {
                        let records = Array(sampleHistory.records.prefix(8))
                        let data = name == "account-welcome" ? AccountPanelData() : AccountPanelData(email: "alex@example.com", status: "Synced",
                            needsMigration: name == "account-migration", practices: records)
                        root = AnyView(AccountPanel(data: data, image: artwork.brandIcon, selected: .constant(Set(records.map(\.id))),
                            initiallyExpanded: name == "account-settings", action: { _ in }).frame(width: width, height: height).background(Palette.panel))
                    } else if name.hasSuffix("journey-full") {
                        // The whole history at once: a practice open, its table, and the patterns below; or, for the
                        // months and the lifetime, each card's other view. The compact one opens a practice kept
                        // before each cycle's times were.
                        let records = model.history.records
                        let opening: JourneyOpening
                        switch name {
                        case "compact-journey-full": opening = .init(expanded: records.last { $0.cycleSteps == nil && $0.cycles > 1 }?.id)
                        case "wide-journey-full": opening = .init(expanded: records.last?.id, measure: .cycles, chart: .span(.twelveWeeks))
                        case "months-journey-full": opening = .init(chart: .months, year: .time, stepsOverTime: true, sittings: true)
                        case "compact-lifetime-journey-full": opening = .init(measure: .cycles, chart: .lifetime, year: .cycles, stepsOverTime: true, sittings: true)
                        default: opening = .init(expanded: records.last?.id)
                        }
                        let padding: CGFloat = name.hasPrefix("compact") ? 24 : 32
                        root = AnyView(JourneyView(model: model, width: min(width - 2 * padding, 1424), compact: name.hasPrefix("compact"), opening: opening)
                            .padding(padding).frame(width: width, height: height, alignment: .top).background(Palette.background))
                    } else if name == "manual-practice" {
                        root = AnyView(ManualPracticeView(model: model, onSave: { _ in }).frame(width: width, height: height).background(Palette.panel))
                    } else { root = AnyView(MeditationView(model: model, artwork: artwork)) }
                    let host: NSView = name == "menu-bar" ? menuBar(artwork: artwork, width: width, height: height)
                                                          : NSHostingView(rootView: root)
                    let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                                          styleMask: .borderless, backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.contentView = host
                    window.orderFront(nil)
                    host.layoutSubtreeIfNeeded()
                    // A card between steps is captured once its hand has turned, or, for "turning-hand",
                    // partway through the two-second turn from Sat Yuga to Dwapar Yuga.
                    let settle: UInt64 = name == "turning-hand" ? 1_200 : (Self.turns[name] == nil ? 350 : 2_600)
                    try await Task.sleep(nanoseconds: settle * 1_000_000)
                    if name == "steps-summary" {
                        // Scrolled down past the completion screen, to the session step by step.
                        scrollOverview(in: host, by: height - 280)
                        try await Task.sleep(nanoseconds: 350_000_000)
                    }
                    guard host.bounds.size == NSSize(width: width, height: height) else {
                        throw NSError(domain: "Preview", code: 1, userInfo: [NSLocalizedDescriptionKey: "Layout exceeded the requested display size for \(name): \(host.bounds.size), expected \(width) × \(height)"])
                    }
                    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    guard let data = bitmap.representation(using: .png, properties: [:]) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    let destination = output.appendingPathComponent("\(name).png")
                    try data.write(to: destination)
                    print("Rendered \(name): \(Int(width)) × \(Int(height)) → \(destination.path)")
                    window.close()
                }
                NSApp.terminate(nil)
            } catch {
                fputs("Preview rendering failed: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    /// The menu-bar item at a few counts, on a dark menu bar above a light one.
    private static func menuBar(artwork: ArtworkLibrary, width: CGFloat, height: CGFloat) -> NSView {
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        for dark in [true, false] {
            let bar = NSView(frame: NSRect(x: 0, y: dark ? height / 2 : 0, width: width, height: height / 2))
            bar.wantsLayer = true
            bar.layer?.backgroundColor = NSColor(white: dark ? 0.17 : 0.92, alpha: 1).cgColor
            bar.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            var x: CGFloat = 14
            for cycles in [0, 7, 24, 108] {
                // A plain button, styled as the status item's: a status-bar button lays out only in the menu bar.
                let button = NSButton(frame: .zero)
                button.isBordered = false
                MenuBarItem.style(button, icon: artwork.brandIcon)
                MenuBarItem.show(cycles, on: button)
                let size = button.fittingSize
                button.frame = NSRect(x: x, y: ((height / 2 - size.height) / 2).rounded(), width: size.width, height: size.height)
                bar.addSubview(button)
                x += button.frame.width + 26
            }
            canvas.addSubview(bar)
        }
        return canvas
    }

    /// Scrolls the screen's own scroll view, the tallest, down by `distance`.
    private static func scrollOverview(in view: NSView, by distance: CGFloat) {
        func scrollViews(_ view: NSView) -> [NSScrollView] {
            [view as? NSScrollView].compactMap { $0 } + view.subviews.flatMap(scrollViews)
        }
        guard let scroll = scrollViews(view).max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }),
              let document = scroll.documentView else { return }
        let y = document.isFlipped ? distance : document.frame.height - scroll.contentView.bounds.height - distance
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// A finished practice of a minute per step whose steps took different times: most their full
    /// minute, some moved on early with Space, some paused 45 s longer with the practitioner there.
    private static func finishedPractice(cycles: Int) -> SessionEngine {
        var engine = SessionEngine(introductionDuration: 0)
        engine.begin(try! SessionConfiguration(cycles: cycles, minutesPerStep: 1), at: 0)
        var now = 0.0
        for step in 0..<(cycles * Stage.all.count) {
            switch step % 7 {
            case 2, 6:
                now += step % 7 == 2 ? 38 : 51
                engine.nextStage(at: now)
            case 4:
                engine.pause(at: now + 20)
                engine.resume(at: now + 65)
                now += 105
                engine.tick(at: now)
            default:
                now += 60
                engine.tick(at: now)
            }
        }
        return engine
    }

    /// The cards between steps, by the step each one turns the dial to.
    private static let turns = ["between-steps": 1, "turning-hand": 2, "wide-between-steps": 2,
                                "compact-between-steps": 3, "portrait-between-steps": 4]

    /// Midday on Wednesday, 18 November 2026, in UTC: the same day in nearly every time zone.
    private static let sampleNow = Date(timeIntervalSince1970: Double(20775 * 86400 + 12 * 3600))

    /// Fourteen weeks of a morning practice that grows more regular, longer practices at weekends, and
    /// some evenings; the afternoons stay free. The same every time.
    static let sampleHistory: PracticeHistory = {
        let today = 20775
        var seed: UInt64 = 108
        func random(_ range: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(range))
        }
        var records: [PracticeRecord] = []
        func add(_ day: Int, hour: Int, cycles: Int, perStep: Int, device: String) {
            let date = CivilDate(dayNumber: day)
            let start = String(format: "%04d-%02d-%02dT%02d:%02d:%02d+05:30", date.year, date.month, date.day,
                               hour, random(60), random(60))
            // Each step takes its own share of the time, the fourth more of it as the weeks go by and the second
            // less, and a little more or less each cycle, each cycle's total as planned. Only the last three weeks
            // keep each cycle's times, as practices do since 1.8.4.
            let drift = (97 - (today - day)) / 5
            let shifts = [18, -12, 7, -20, 7], leanings = [-14, 14 - drift, -4, 12 + drift, -8]
            let cycleSteps = (0..<cycles).map { cycle in
                (0..<5).map { step in perStep + leanings[step] * perStep / 60 + shifts[(step + cycle + records.count) % 5] }
            }
            let rows = today - day < 21 ? cycleSteps : nil
            let steps = (0..<5).map { step in cycleSteps.reduce(0) { $0 + $1[step] } }
            records.append(PracticeRecord(id: "sample-\(records.count + 1)", start: PracticeTime(start)!,
                                          seconds: cycles * 5 * perStep, cycles: cycles, planned: cycles, timing: .perStep,
                                          steps: steps, cycleSteps: rows, device: device)!)
        }
        for offset in stride(from: 97, through: 0, by: -1) {
            let day = today - offset
            let weekday = CivilDate.weekday(day)
            if offset < 12 || random(100) < 40 + (97 - offset) * 55 / 97 {
                add(day, hour: 4 + random(3), cycles: 2 + random(3), perStep: 60 * (2 + random(2)),
                    device: random(3) == 0 ? "web" : "mac")
            }
            if (weekday == 0 || weekday == 6) && random(100) < 55 {
                add(day, hour: 8 + random(2), cycles: 4 + random(5), perStep: 120, device: "mac")
            }
            if offset > 0 && random(100) < 18 {
                add(day, hour: 20 + random(2), cycles: 1 + random(2), perStep: 60, device: "web")
            }
        }
        return PracticeHistory(records)
    }()

    /// The journey captures show setup scrolled down to it.
    private static func makeModel(_ name: String) -> SessionModel {
        let model = makeSessionModel(name)
        if name.contains("journey") { model.showJourney() }
        return model
    }

    private static func makeSessionModel(_ name: String) -> SessionModel {
        let setupScreens = ["ready", "compact-ready", "invalid", "long-duration", "zero-duration",
                            "total-time", "compact-total-time", "total-time-too-short", "freestyle", "compact-freestyle",
                            "open-setup", "compact-open-setup", "open-timed-setup",
                            "journey", "compact-journey", "compact-journey-busy", "wide-journey", "journey-empty", "ready-empty",
                            "journey-full", "compact-journey-full", "wide-journey-full", "months-journey-full", "compact-lifetime-journey-full"]
        // Every capture starts from a new install's settings: freestyle, one cycle, a minute per step entered.
        UserDefaults.standard.removePersistentDomain(forName: "com.swadarshan.chakra.previews")
        let defaults = UserDefaults(suiteName: "com.swadarshan.chakra.previews")!
        // Every capture shows the same history, on the same day.
        var history = name.hasSuffix("-empty") ? PracticeHistory() : sampleHistory
        if name == "compact-journey-busy" {
            // A three-digit cycle total exercises the calendar's narrow-cell fallback; nearby
            // two-digit counts and long durations must still fit without touching each other.
            for (offset, cycles) in [(0, 108), (1, 18), (2, 16)] {
                let start = PracticeTime(sampleNow.addingTimeInterval(Double(-offset * 86400)))!
                history.upsert(PracticeRecord(id: "calendar-busy-\(offset)", start: start,
                    seconds: cycles * 150, cycles: cycles, planned: cycles, timing: .freestyle,
                    steps: nil, device: "mac")!)
            }
        }
        if name == "compact-journey-full", let older = history.records.dropLast(2).last {
            // A recent practice as an older version kept it: all its cycles together, not each one.
            history.upsert(PracticeRecord(id: older.id, start: older.start, seconds: older.seconds, cycles: older.cycles,
                                          planned: older.planned, timing: older.timing, steps: older.steps, device: older.device)!)
        }
        func SessionModel(defaults: UserDefaults, automaticTicks: Bool, initialEngine: SessionEngine) -> SwadarshanChakra.SessionModel {
            // A finished practice is kept as the app keeps it, ending a minute and a half ago, among the day's others.
            var kept = history
            var finished: String?
            if name == "busy-summary" {
                // Eight more practices before this one: more than today's table shows at once.
                for index in 0..<8 {
                    let start = PracticeTime(String(format: "2026-11-18T%02d:%02d:00+05:30", 7 + index, 5 * index))!
                    kept.upsert(PracticeRecord(id: "busy-\(index + 1)", start: start, seconds: 540 + 75 * index,
                                               cycles: 1 + index % 3, planned: 1 + index % 3, timing: .perStep,
                                               steps: nil, device: index % 3 == 0 ? "web" : "mac")!)
                }
            }
            if initialEngine.phase == .complete,
               let start = PracticeTime(sampleNow.addingTimeInterval(-initialEngine.activeSeconds.rounded() - 90),
                                        in: TimeZone(secondsFromGMT: 19_800)!),
               let record = PracticeRecord(id: "this-practice", start: start, engine: initialEngine, device: "mac") {
                kept.upsert(record)
                finished = record.id
            }
            return .init(defaults: defaults, automaticTicks: automaticTicks, initialEngine: initialEngine,
                         store: .memory(kept), clock: { sampleNow }, finishedPracticeID: finished)
        }
        if name.hasPrefix("ending-") {
            var engine = SessionEngine(introductionDuration: name == "ending-card" ? 3 : 0)
            engine.begin(try! SessionConfiguration(cycles: 3, minutesPerStep: 1), at: 0)
            if name != "ending-confirm-empty" {
                for step in 1...5 { engine.nextStage(at: Double(step) * 20) }
            }
            engine.endAfterCurrentCycle(at: 101)
            if name == "ending-paused" { engine.pause(at: 110) }
            if name.hasPrefix("ending-confirm") { engine.requestConfirmation(.end, at: 110) }
            if name == "ending-complete" {
                for step in 6...10 { engine.nextStage(at: Double(step) * 20) }
            }
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        if let stage = turns[name] {
            var engine = SessionEngine()
            engine.begin(try! SessionConfiguration(cycles: 3, minutesPerStep: 1), at: 0)
            // Space begins the step on each card, then moves on to the next step's card.
            for now in 1...(2 * stage) { engine.nextStage(at: Double(now)) }
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        if name == "first-step-card" {
            var engine = SessionEngine()
            engine.begin(try! SessionConfiguration(cycles: 3, minutesPerStep: 1), at: 0)
            engine.tick(at: 3.5)   // The cycle card has given way to step 1's own card.
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        if name.hasSuffix("summary") {
            return SessionModel(defaults: defaults, automaticTicks: false,
                                initialEngine: finishedPractice(cycles: name == "compact-summary" ? 30 : 3))
        }
        if name.hasPrefix("freestyle-") {
            // Freestyle steps, without the card that opens each cycle: no countdown, and no bar.
            var engine = SessionEngine(introductionDuration: 0)
            engine.begin(try! SessionConfiguration(cycles: name == "freestyle-complete" ? 1 : 3, timing: .freestyle), at: 0)
            engine.nextStage(at: 95)
            if name == "freestyle-paused" { engine.pause(at: 200) }
            if name == "freestyle-complete" {
                for now in [260.0, 410, 530, 702] { engine.nextStage(at: now) }
            }
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        if name.contains("open-"), !setupScreens.contains(name) {
            // Freestyle cycles, four completed: on a step of the fifth, or on the card that opens it, where the
            // practice can end at once.
            var engine = SessionEngine()
            engine.begin(try! SessionConfiguration(cycles: nil, minutesPerStep: 1), at: 0)
            var now = 0.0
            for step in 0..<20 {
                engine.nextStage(at: now + 1)
                now += 40 + Double(step % 5) * 4
                engine.nextStage(at: now)
            }
            if name.hasSuffix("open-card") { return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine) }
            if name == "open-complete" {
                engine.endBetweenCycles()
                return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
            }
            for later in [1.0, 40, 41] { engine.nextStage(at: now + later) }
            engine.tick(at: now + 54)
            if name == "open-ending" { engine.endAfterCurrentCycle(at: now + 54) }
            if name == "open-paused" { engine.pause(at: now + 54) }
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        if name.hasSuffix("cycle-intro") || name == "second-cycle-paused" {
            var engine = SessionEngine()
            engine.begin(try! SessionConfiguration(cycles: 3, minutesPerStep: 1), at: 0)
            if name != "cycle-intro" && name != "compact-cycle-intro" {
                // Cycle 1, each step begun from its card by Space, then the next cycle's card.
                for now in 1...10 { engine.nextStage(at: Double(now)) }
            }
            if name == "second-cycle-paused" {
                engine.nextStage(at: 11)
                engine.tick(at: 26)
                engine.pause(at: 26)
            }
            return SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        }
        // The remaining screens show steps directly, without the card that opens each cycle.
        var engine = SessionEngine(introductionDuration: 0)
        let config = try! SessionConfiguration(cycles: name == "complete" ? 1 : 3, minutesPerStep: 1)
        if !setupScreens.contains(name) {
            engine.begin(config, at: 0)
            if name != "first-form" { engine.nextStage(at: 24) }
            engine.tick(at: 37)
            if name == "third-form" { engine.nextStage(at: 40) }
            if name.contains("fourth-form") {
                engine.nextStage(at: 40)
                engine.nextStage(at: 43)
            }
            if name.hasSuffix("fifth-form") {
                for now in [40.0, 43, 46] { engine.nextStage(at: now) }
            }
            if name == "paused" { engine.pause(at: 37) }
            if name == "confirming" { engine.requestConfirmation(.restart, at: 37) }
            if name == "complete" {
                for now in [70.0, 96, 132, 169] { engine.nextStage(at: now) }
            }
        }
        let model = SessionModel(defaults: defaults, automaticTicks: false, initialEngine: engine)
        // Setup opens in freestyle; these captures show the time entered for each step.
        if ["invalid", "long-duration", "zero-duration"].contains(name) { model.setTimingMode(.perStep) }
        if name == "invalid" { model.cyclesText = "0"; model.minutesText = "1.5" }
        if name == "long-duration" { model.cyclesText = "107"; model.minutesText = "119"; model.secondsText = "59" }
        if name == "zero-duration" { model.minutesText = "0"; model.secondsText = "00" }
        if name.contains("total-time") {
            model.cyclesText = name == "compact-total-time" ? "7" : (name == "total-time-too-short" ? "108" : "3")
            model.setTimingMode(.total)
            model.minutesText = name == "total-time-too-short" ? "5" : "10"
            model.secondsText = "00"
        }
        if name.hasSuffix("open-setup") { model.setFreestyleCycles(true) }
        if name == "open-timed-setup" {
            // Ten minutes for three cycles becomes forty seconds a step, for as many as one likes.
            model.cyclesText = "3"
            model.setTimingMode(.total)
            model.minutesText = "10"
            model.setFreestyleCycles(true)
        }
        if name.hasSuffix("freestyle") {
            model.cyclesText = "3"
            model.setTimingMode(.freestyle)
        }
        if name == "no-countdown-bar" {
            model.showsCountdownBar = false
            defaults.removeObject(forKey: "showsCountdownBar")   // Only this capture goes without it.
        }
        return model
    }
}
