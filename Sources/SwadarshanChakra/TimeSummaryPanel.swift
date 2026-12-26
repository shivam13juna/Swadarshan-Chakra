import SwiftUI
import MeditationCore

/// The finished practice, on the completion screen: that it's complete, its time against the plan, and
/// the way on. Below, side by side and of one height, so their rows and totals line up: this session's
/// time, cycle by cycle, and, wider, today's practices so far, this one marked, with when each began, its
/// cycles, its average per cycle, and its time, then the day together. Step by step, each cycle's time
/// follows below the screen, before history (`Part.steps`). Timed practice includes pauses with a step;
/// freestyle excludes all pauses.
struct TimeSummaryPanel: View {
    /// The panel on the completion screen, or the one below it, step by step.
    enum Part { case summary, steps }

    @ObservedObject var model: SessionModel
    /// The panel's whole width. This session's cycles take the narrower share, beside today's practices.
    let width: CGFloat
    let compact: Bool
    var part: Part = .summary

    static let maximumWidth: CGFloat = 900

    private var parts: TableParts { TableParts(compact: compact) }
    private var rowHeight: CGFloat { parts.rowHeight }
    /// Side by side, the tables show this many rows at once and a longer one scrolls within itself, so the
    /// completion screen stays on one screen.
    private let sideRows = 6
    /// Step by step, a longer table scrolls within itself too.
    private var stepRows: Int { compact ? 6 : 8 }
    private var padding: CGFloat { compact ? 22 : 28 }
    private var spacing: CGFloat { compact ? 12 : 18 }
    private var columnGap: CGFloat { compact ? 28 : 40 }

    var body: some View {
        let content = width - 2 * padding
        VStack(alignment: .leading, spacing: spacing) {
            switch part {
            case .summary: summary(content)
            case .steps: steps(model.engine)
            }
        }
        .frame(width: content, alignment: .leading)
        .padding(padding)
        .background {
            RoundedRectangle(cornerRadius: 17)
                .fill(LinearGradient(colors: [Palette.panel.opacity(0.85), Palette.panel.opacity(0.45)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(Palette.gold.opacity(0.17), lineWidth: 0.7))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(part == .summary ? "Your practice" : "Step by step")
        .accessibilityIdentifier(part == .summary ? "time-summary" : "step-summary")
    }

    /// Complete, then this session's cycles beside today's practices. With nothing begun today (this one
    /// began before midnight), this session's stand alone.
    @ViewBuilder
    private func summary(_ content: CGFloat) -> some View {
        let engine = model.engine
        let cycles = engine.stepSeconds.map { $0.reduce(0, +) }
        let today = model.history.records(on: model.insights.today)
        let sessionWidth = ((content - columnGap) * 0.3).rounded()
        let todayWidth = content - columnGap - sessionWidth
        // One height for both tables, rows and totals in line; past six rows the longer one scrolls.
        let rows = min(max(cycles.count, today.count), sideRows)
        let totals = cycles.count > 1 || today.count > 1
        completion(engine)

        rule

        // The intros share a row, and so do the tables. VoiceOver reads this session's, then today's.
        Grid(alignment: .topLeading, horizontalSpacing: columnGap, verticalSpacing: spacing) {
            GridRow {
                sessionIntro.frame(width: sessionWidth, alignment: .leading)
                    .accessibilitySortPriority(4)
                if !today.isEmpty {
                    todayIntro.frame(width: todayWidth, alignment: .leading)
                        .accessibilitySortPriority(2)
                }
            }
            GridRow {
                sessionTable(cycles, rows: rows, totals: totals).frame(width: sessionWidth)
                    .accessibilitySortPriority(3)
                if !today.isEmpty {
                    todayTable(today, rows: rows, totals: totals).frame(width: todayWidth)
                        .accessibilitySortPriority(1)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Complete: the cycles done, the time practiced against the time planned, and the way on.
    /// Timed practice includes pauses with a step; freestyle excludes pauses. With no timer, or freestyle
    /// cycles, no time was planned.
    private func completion(_ engine: SessionEngine) -> some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 18) {
            HStack(alignment: .center, spacing: compact ? 12 : 14) {
                Image(systemName: "checkmark.seal")
                    .font(.system(size: compact ? 28 : 34, weight: .ultraLight)).foregroundColor(Palette.gold)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Meditation complete")
                        .font(.system(size: compact ? 25 : 30, weight: .regular, design: .serif))
                        .foregroundColor(Palette.ivory).lineLimit(1).minimumScaleFactor(0.8)
                    // This session's, apart from the day's below.
                    Text("\(HistoryText.count(engine.completedCycles, "cycle")) completed this session")
                        .font(.system(size: 13)).foregroundColor(Palette.muted)
                }
            }
            HStack(spacing: 22) {
                completionTime("PRACTICED", TimeText.elapsed(engine.activeSeconds))
                if let planned = engine.configuration.plannedSeconds {
                    Rectangle().fill(Palette.gold.opacity(0.25)).frame(width: 1, height: 32)
                    completionTime("PLANNED", TimeText.elapsed(planned))
                }
            }
            HStack(spacing: 10) {
                Button("Back to home screen", action: model.backToHome).buttonStyle(GoldButtonStyle())
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityIdentifier("back-to-home")
                Button("Redo this session", action: model.redo).buttonStyle(QuietButtonStyle())
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Begin again at once, with the same cycles and time (⌘R)")
                    .accessibilityIdentifier("redo-session")
                Button("View history", action: model.showJourney).buttonStyle(QuietButtonStyle())
                Button("Close", action: model.close).buttonStyle(QuietButtonStyle())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("completion")
    }

    private func completionTime(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.system(size: 9, weight: .medium)).tracking(1.5).foregroundColor(Palette.muted)
            Text(value).font(.system(size: compact ? 20 : 24, weight: .light)).monospacedDigit().foregroundColor(Palette.ivory)
        }
        .accessibilityElement(children: .combine)
    }

    private var rule: some View { Rectangle().fill(Palette.gold.opacity(0.17)).frame(height: 1) }
    /// Above the row that adds up the rest.
    private var totalRule: some View { parts.totalRule }

    private func intro(_ eyebrow: String, _ title: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            Eyebrow(text: eyebrow)
            Text(title)
                .font(.system(size: compact ? 21 : 25, weight: .regular, design: .serif))
                .foregroundColor(Palette.ivory).fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note)
                    .font(.system(size: compact ? 11 : 12)).foregroundColor(Palette.muted)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func scrollBarInset(scrolls: Bool) -> CGFloat { parts.scrollBarInset(scrolls: scrolls) }

    // MARK: This session

    private var sessionIntro: some View {
        intro("THIS SESSION", "How you spent it.", note: "Each cycle's time; each step's is below.")
    }

    /// Each cycle's time, then all together, as tall as today's table beside it.
    private func sessionTable(_ cycles: [TimeInterval], rows: Int, totals: Bool) -> some View {
        let inset = scrollBarInset(scrolls: cycles.count > rows)
        let total = cycles.reduce(0, +)
        return VStack(spacing: 0) {
            header(Self.sessionTitles, shares: Self.sessionShares, help: Self.sessionHelp)
                .padding(.trailing, inset)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(cycles.indices, id: \.self) { index in
                        row(String(format: "%02d", index + 1), [Self.clock(cycles[index])], shares: Self.sessionShares)
                            .accessibilityLabel("Cycle \(index + 1): \(TimeText.duration(cycles[index]))")
                    }
                }
            }
            .frame(height: CGFloat(rows) * rowHeight)
            if totals {
                totalRule
                row("ALL", [Self.clock(total)], shares: Self.sessionShares, emphasis: true)
                    .padding(.trailing, inset)
                    .accessibilityLabel("All \(HistoryText.count(cycles.count, "cycle")): \(TimeText.duration(total))")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session-summary")
    }

    // MARK: Today

    private var todayIntro: some View {
        intro("TODAY", "\(HistoryText.count(model.insights.todayTotals.cycles, "cycle")) so far.",
              note: "Each practice begun today. This session is in gold.")
            .accessibilityIdentifier("today-title")
    }

    /// Today's practices so far, oldest first, the one just finished marked; then the day together. A busy
    /// day scrolls, showing the latest.
    private func todayTable(_ records: [PracticeRecord], rows: Int, totals showsTotal: Bool) -> some View {
        let totals = model.insights.todayTotals
        let inset = scrollBarInset(scrolls: records.count > rows)
        return VStack(spacing: 0) {
            header(todayTitles, shares: todayShares, help: Self.todayHelp)
                .padding(.trailing, inset)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            let marked = record.id == model.finishedPracticeID
                            row(String(format: "%02d", index + 1), Self.sessionValues(record), shares: todayShares, marked: marked)
                                .help(marked ? "This session" : "")
                                .accessibilityLabel(spokenSession(index + 1, record, marked: marked))
                                .id(record.id)
                        }
                    }
                }
                .frame(height: CGFloat(rows) * rowHeight)
                .onAppear {
                    guard records.count > rows, let latest = records.last?.id else { return }
                    DispatchQueue.main.async { proxy.scrollTo(latest, anchor: .bottom) }
                }
            }
            if showsTotal {
                totalRule
                row("TODAY", ["", "\(totals.cycles)", Self.perCycle(totals.seconds, totals.cycles),
                              Self.clock(TimeInterval(totals.seconds))], shares: todayShares, emphasis: true)
                    .padding(.trailing, inset)
                    .accessibilityLabel(spokenToday(totals))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-summary")
    }

    /// When it began, its cycles ("2 of 3" when it ended early), its average per cycle, and its time.
    private static func sessionValues(_ record: PracticeRecord) -> [String] {
        [HistoryText.time(hour: record.start.hour, minute: record.start.minute),
         record.completed ? "\(record.cycles)" : "\(record.cycles) of \(record.planned)",
         perCycle(record.seconds, record.cycles),
         clock(TimeInterval(record.seconds))]
    }

    private static func perCycle(_ seconds: Int, _ cycles: Int) -> String {
        cycles > 0 ? clock(Double(seconds) / Double(cycles)) : "—"
    }

    // MARK: Step by step

    /// Below the screen: for each cycle, the time practiced in each step, its average per step, and its
    /// total; then all together.
    @ViewBuilder
    private func steps(_ engine: SessionEngine) -> some View {
        intro("THIS SESSION", "Step by step.",
              note: "The time practiced in each step, with each cycle's total and its average per step. " +
                (engine.configuration.isTimed
                 ? "Pauses with a step count; the cards and time away don't."
                 : "Paused time, the cards, and time away don't count."))
        stepTable(engine)
    }

    private func stepTable(_ engine: SessionEngine) -> some View {
        StepTable(cycles: engine.stepSeconds, compact: compact, visibleRows: stepRows)
    }

    // MARK: Tables

    /// The cycle and its time, in shares of the narrower column.
    private static let sessionShares: [CGFloat] = [0.4, 0.6]
    private static let sessionTitles = ["CYCLE", "TIME"]
    private static let sessionHelp = ["The cycle", "The time practiced in this cycle"]

    /// Session, when it began, its cycles, its average per cycle, and its time, in the wider column.
    private var todayShares: [CGFloat] {
        compact ? [0.14, 0.19, 0.15, 0.26, 0.26] : [0.13, 0.18, 0.15, 0.29, 0.25]
    }
    private var todayTitles: [String] {
        ["SESSION", "STARTED", "CYCLES"]
            + (compact ? ["AVERAGE\nPER CYCLE", "TIME\nPRACTICED"] : ["AVERAGE PER CYCLE", "TIME PRACTICED"])
    }
    private static let todayHelp = ["Each practice begun today, in order", "When it began", "The cycles it completed",
                                    "Its time practiced divided by its cycles", "The time practiced in it, in all"]

    private func header(_ titles: [String], shares: [CGFloat], help: [String]) -> some View {
        parts.header(titles, shares: shares, help: help)
    }

    private func row(_ name: String, _ values: [String], shares: [CGFloat], emphasis: Bool = false,
                     marked: Bool = false) -> some View {
        parts.row(name, values, shares: shares, emphasis: emphasis, marked: marked)
    }

    private static func clock(_ seconds: TimeInterval) -> String { TimeText.brief(seconds) }

    private func spokenSession(_ number: Int, _ record: PracticeRecord, marked: Bool) -> String {
        let cycles = record.completed ? HistoryText.count(record.cycles, "cycle") : "\(record.cycles) of \(record.planned) cycles"
        return "Session \(number)\(marked ? ", this session" : ""): began \(HistoryText.time(hour: record.start.hour, minute: record.start.minute)), "
            + "\(cycles), \(TimeText.duration(Double(record.seconds))) in all" + perCycleSpoken(record.seconds, record.cycles)
    }

    private func spokenToday(_ totals: PracticeInsights.Totals) -> String {
        "Today: \(HistoryText.count(totals.cycles, "cycle")) in \(HistoryText.count(totals.practices, "session")), "
            + "\(TimeText.duration(Double(totals.seconds))) in all" + perCycleSpoken(totals.seconds, totals.cycles)
    }

    private func perCycleSpoken(_ seconds: Int, _ cycles: Int) -> String {
        cycles > 0 ? ", \(TimeText.duration(Double(seconds) / Double(cycles))) per cycle on average" : ""
    }
}
