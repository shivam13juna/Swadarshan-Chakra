import SwiftUI
import MeditationCore

/// The finished practice, above history on the completion screen: that it's complete, its time
/// against the plan, and the way on. Below, side by side: today's practices so far, this one marked, with
/// when each began, its cycles, its average per cycle, and its time, then the day together; and, wider,
/// how this practice's time was spent: for each cycle, the time practiced in each of its five steps, the
/// average per step, and the cycle's total, then all cycles together. Timed practice includes pauses with
/// a step; freestyle excludes all pauses.
struct TimeSummaryPanel: View {
    @ObservedObject var model: SessionModel
    /// The panel's whole width. Today's practices take the narrower share, beside this practice's time.
    let width: CGFloat
    let compact: Bool

    /// Wide enough for both tables side by side, each title on one line.
    static let maximumWidth: CGFloat = 1240

    private var rowHeight: CGFloat { compact ? 24 : 27 }
    /// A longer table scrolls within itself, so the whole panel stays on screen.
    private var visibleRows: Int { compact ? 6 : 8 }
    private var padding: CGFloat { compact ? 22 : 28 }
    private var spacing: CGFloat { compact ? 12 : 18 }
    private var columnGap: CGFloat { compact ? 28 : 40 }

    var body: some View {
        let engine = model.engine
        let today = model.history.records(on: model.insights.today)
        let content = width - 2 * padding
        let todayWidth = ((content - columnGap) * 0.38).rounded()
        VStack(alignment: .leading, spacing: spacing) {
            completion(engine)

            rule

            if today.isEmpty {
                VStack(alignment: .leading, spacing: spacing) {
                    timeIntro(engine)
                    timeTable(engine)
                }
            } else {
                // The intros share a row, and so do the tables, so their column titles line up. VoiceOver
                // reads today's intro and table, then this practice's.
                Grid(alignment: .topLeading, horizontalSpacing: columnGap, verticalSpacing: spacing) {
                    GridRow {
                        todayIntro.frame(width: todayWidth, alignment: .leading)
                            .accessibilitySortPriority(4)
                        timeIntro(engine).frame(width: content - columnGap - todayWidth, alignment: .leading)
                            .accessibilitySortPriority(2)
                    }
                    GridRow {
                        todayTable(today).frame(width: todayWidth)
                            .accessibilitySortPriority(3)
                        timeTable(engine).frame(width: content - columnGap - todayWidth)
                            .accessibilitySortPriority(1)
                    }
                }
                .accessibilityElement(children: .contain)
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
        .accessibilityLabel("Your practice")
        .accessibilityIdentifier("time-summary")
    }

    /// Complete: the cycles done, the time practiced against the time planned, and the way on.
    /// Timed practice includes pauses with a step; freestyle excludes pauses and has no planned time.
    private func completion(_ engine: SessionEngine) -> some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 18) {
            HStack(alignment: .center, spacing: compact ? 12 : 14) {
                Image(systemName: "checkmark.seal")
                    .font(.system(size: compact ? 28 : 34, weight: .ultraLight)).foregroundColor(Palette.gold)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Meditation complete")
                        .font(.system(size: compact ? 25 : 30, weight: .regular, design: .serif))
                        .foregroundColor(Palette.ivory).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(engine.completedCycles) \(engine.completedCycles == 1 ? "cycle" : "cycles") completed")
                        .font(.system(size: 13)).foregroundColor(Palette.muted)
                }
            }
            HStack(spacing: 22) {
                completionTime("PRACTICED", TimeText.elapsed(engine.activeSeconds))
                if engine.configuration.isTimed {
                    Rectangle().fill(Palette.gold.opacity(0.25)).frame(width: 1, height: 32)
                    completionTime("PLANNED", TimeText.elapsed(engine.configuration.plannedSeconds))
                }
            }
            HStack(spacing: 10) {
                Button("Practice again", action: model.practiceAgain).buttonStyle(GoldButtonStyle())
                    .keyboardShortcut(.return, modifiers: [])
                    .accessibilityIdentifier("practice-again")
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
    private var totalRule: some View { Rectangle().fill(Palette.gold.opacity(0.22)).frame(height: 0.7).padding(.top, 4) }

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

    // MARK: Your time

    private func timeIntro(_ engine: SessionEngine) -> some View {
        intro("YOUR TIME", "How you spent it.",
              note: "The time practiced in each step, with each cycle's total and its average per step. " +
                (engine.configuration.isTimed
                 ? "Pauses with a step count; the cards and time away don't."
                 : "Paused time, the cards, and time away don't count."))
    }

    /// For each cycle, the time practiced in each step, its average per step, and its total; then all together.
    private func timeTable(_ engine: SessionEngine) -> some View {
        let cycles = engine.stepSeconds
        let inset = scrollBarInset(scrolls: cycles.count > visibleRows)
        return VStack(spacing: 0) {
            header(cycleTitles, shares: cycleShares, help: Self.cycleHelp, steps: 1...Stage.all.count)
                .padding(.trailing, inset)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(cycles.indices, id: \.self) { index in
                        row(String(format: "%02d", index + 1), Self.stepValues(cycles[index], steps: Stage.all.count),
                            shares: cycleShares)
                            .accessibilityLabel(spoken("Cycle \(index + 1)", cycles[index], steps: Stage.all.count))
                    }
                }
            }
            .frame(height: CGFloat(min(cycles.count, visibleRows)) * rowHeight)
            if cycles.count > 1 {
                let together = (0..<Stage.all.count).map { step in cycles.map { $0[step] }.reduce(0, +) }
                totalRule
                row("ALL", Self.stepValues(together, steps: Stage.all.count * cycles.count), shares: cycleShares, emphasis: true)
                    .padding(.trailing, inset)
                    .accessibilityLabel(spoken("All \(cycles.count) cycles", together, steps: Stage.all.count * cycles.count))
            }
        }
    }

    /// With scroll bars always shown, as with a mouse, rows that scroll give up the scroll bar's width. The
    /// titles and the row that adds them up give it up too, so the columns stay in line.
    private func scrollBarInset(scrolls: Bool) -> CGFloat {
        guard scrolls, NSScroller.preferredScrollerStyle == .legacy else { return 0 }
        return NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    // MARK: Today

    private var todayIntro: some View {
        intro("TODAY", "\(HistoryText.count(model.insights.todayTotals.cycles, "cycle")) so far.",
              note: "Each practice begun today, with its cycles and time. This one is in gold.")
            .accessibilityIdentifier("today-title")
    }

    /// Today's practices so far, oldest first, the one just finished marked; then the day together. A busy
    /// day scrolls, showing the latest.
    private func todayTable(_ records: [PracticeRecord]) -> some View {
        let totals = model.insights.todayTotals
        let inset = scrollBarInset(scrolls: records.count > visibleRows)
        return VStack(spacing: 0) {
            header(todayTitles, shares: todayShares, help: Self.todayHelp)
                .padding(.trailing, inset)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            let marked = record.id == model.finishedPracticeID
                            row(String(format: "%02d", index + 1), Self.sessionValues(record), shares: todayShares, marked: marked)
                                .help(marked ? "This practice" : "")
                                .accessibilityLabel(spokenSession(index + 1, record, marked: marked))
                                .id(record.id)
                        }
                    }
                }
                .frame(height: CGFloat(min(records.count, visibleRows)) * rowHeight)
                .onAppear {
                    guard records.count > visibleRows, let latest = records.last?.id else { return }
                    DispatchQueue.main.async { proxy.scrollTo(latest, anchor: .bottom) }
                }
            }
            if records.count > 1 {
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

    // MARK: Tables

    /// Cycle, the five steps, the average per step, and the cycle's total, in shares of the width. The
    /// wide panel gives the last two their titles on one line; the compact one sets them on two.
    private var cycleShares: [CGFloat] {
        compact ? [0.1, 0.104, 0.104, 0.104, 0.104, 0.104, 0.19, 0.19]
                : [0.075, 0.093, 0.093, 0.093, 0.093, 0.093, 0.23, 0.23]
    }
    private var cycleTitles: [String] {
        ["CYCLE", "01", "02", "03", "04", "05"]
            + (compact ? ["AVERAGE\nPER STEP", "TOTAL\nTHIS CYCLE"] : ["AVERAGE PER STEP", "TOTAL THIS CYCLE"])
    }
    private static let cycleHelp = ["The cycle"] + Stage.all.map { "Step \($0.id): \($0.label)" }
        + ["This cycle's average time per step", "The time practiced in this cycle, in all"]

    /// Session, when it began, its cycles, its average per cycle, and its time, in the narrower column.
    private var todayShares: [CGFloat] {
        compact ? [0.14, 0.19, 0.15, 0.26, 0.26] : [0.13, 0.18, 0.15, 0.29, 0.25]
    }
    private var todayTitles: [String] {
        ["SESSION", "STARTED", "CYCLES"]
            + (compact ? ["AVERAGE\nPER CYCLE", "TIME\nPRACTICED"] : ["AVERAGE PER CYCLE", "TIME PRACTICED"])
    }
    private static let todayHelp = ["Each practice begun today, in order", "When it began", "The cycles it completed",
                                    "Its time practiced divided by its cycles", "The time practiced in it, in all"]

    /// Every title sits on the row below it. The steps' numbers are in gold.
    private func header(_ titles: [String], shares: [CGFloat], help: [String], steps: ClosedRange<Int>? = nil) -> some View {
        GeometryReader { geometry in
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(titles.indices, id: \.self) { column in
                    let step = steps?.contains(column) == true
                    Text(titles[column])
                        .font(.system(size: 9, weight: .medium)).tracking(step ? 1.1 : 0.6)
                        .lineSpacing(2)
                        .multilineTextAlignment(column == 0 ? .leading : .trailing)
                        .foregroundColor(step ? Palette.gold.opacity(0.85) : Palette.muted)
                        .lineLimit(compact && column >= titles.count - 2 ? 2 : 1).minimumScaleFactor(0.7)
                        // A little room before each title, so neighbours never touch.
                        .frame(maxWidth: geometry.size.width * shares[column] - (column == 0 ? 0 : 6),
                               alignment: column == 0 ? .leading : .trailing)
                        .frame(width: geometry.size.width * shares[column], alignment: column == 0 ? .leading : .trailing)
                        .help(help[column])
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, compact ? 5 : 6)
        }
        .frame(height: rowHeight + (compact ? 14 : 4))
        .accessibilityHidden(true)
    }

    /// The row's name, then its values: the last two are its average, in gold, and its total. A marked
    /// row is the practice just finished.
    private func row(_ name: String, _ values: [String], shares: [CGFloat], emphasis: Bool = false,
                     marked: Bool = false) -> some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                Text(name)
                    .font(.system(size: emphasis ? 9 : (compact ? 11 : 12), weight: .medium)).tracking(emphasis ? 0.6 : 0)
                    .monospacedDigit().foregroundColor(marked ? Palette.gold : Palette.muted)
                    .frame(width: geometry.size.width * shares[0], alignment: .leading)
                ForEach(values.indices, id: \.self) { index in
                    let average = index == values.count - 2
                    let total = index == values.count - 1
                    Text(values[index])
                        .font(.system(size: compact ? 11 : 12, weight: average || total || emphasis ? .medium : .regular))
                        .monospacedDigit()
                        .foregroundColor(average ? Palette.gold : Palette.ivory.opacity(total ? 1 : 0.86))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: geometry.size.width * shares[index + 1], alignment: .trailing)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: rowHeight)
        .background(marked ? Palette.gold.opacity(0.07) : Color.clear)
        .overlay(alignment: .bottom) {
            if !emphasis { Rectangle().fill(Palette.ivory.opacity(0.06)).frame(height: 0.5) }
        }
        .accessibilityElement(children: .ignore)
    }

    /// Each step's time, then the average per step and the total.
    private static func stepValues(_ seconds: [TimeInterval], steps: Int) -> [String] {
        let total = seconds.reduce(0, +)
        return seconds.map(clock) + [clock(total / Double(steps)), clock(total)]
    }

    /// Like the practiced time, without the leading zero of the minutes ("1:05", "0:38"), so the
    /// numbers stay clear of each other in narrow columns.
    private static func clock(_ seconds: TimeInterval) -> String {
        let text = TimeText.elapsed(seconds)
        return text.count == 5 && text.hasPrefix("0") ? String(text.dropFirst()) : text
    }

    private func spoken(_ name: String, _ seconds: [TimeInterval], steps: Int) -> String {
        let total = seconds.reduce(0, +)
        let parts = seconds.indices.map { "step \($0 + 1), \(TimeText.duration(seconds[$0]))" }
        return "\(name): \(TimeText.duration(total)) in all, \(TimeText.duration(total / Double(steps))) per step on average. "
            + parts.joined(separator: "; ")
    }

    private func spokenSession(_ number: Int, _ record: PracticeRecord, marked: Bool) -> String {
        let cycles = record.completed ? HistoryText.count(record.cycles, "cycle") : "\(record.cycles) of \(record.planned) cycles"
        return "Session \(number)\(marked ? ", this practice" : ""): began \(HistoryText.time(hour: record.start.hour, minute: record.start.minute)), "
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
