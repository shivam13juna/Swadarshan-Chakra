import SwiftUI
import AppKit
import MeditationCore

/// The completion screen's tables and the history's, drawn alike: titles that sit on the row below them,
/// rows of figures, and a gold rule above the row that adds them up. The web draws them as `.time-table`.
struct TableParts {
    let compact: Bool

    var rowHeight: CGFloat { compact ? 24 : 27 }

    /// Above the row that adds up the rest.
    var totalRule: some View { Rectangle().fill(Palette.gold.opacity(0.22)).frame(height: 0.7).padding(.top, 4) }

    /// With scroll bars always shown, as with a mouse, rows that scroll give up the scroll bar's width. The
    /// titles and the row that adds them up give it up too, so the columns stay in line.
    func scrollBarInset(scrolls: Bool) -> CGFloat {
        guard scrolls, NSScroller.preferredScrollerStyle == .legacy else { return 0 }
        return NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    /// Every title sits on the row below it. The steps' numbers are in gold.
    func header(_ titles: [String], shares: [CGFloat], help: [String], steps: ClosedRange<Int>? = nil) -> some View {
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
    func row(_ name: String, _ values: [String], shares: [CGFloat], emphasis: Bool = false,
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

    /// Like the practiced time, without the leading zero of the minutes ("1:05", "0:38"), so the
    /// numbers stay clear of each other in narrow columns.
    static func clock(_ seconds: TimeInterval) -> String {
        let text = TimeText.elapsed(seconds)
        return text.count == 5 && text.hasPrefix("0") ? String(text.dropFirst()) : text
    }
}

/// Step by step: for each cycle, the time practiced in each step, its average per step, and its total;
/// then all cycles together. Below the completion screen, and in each practice of the history. A practice
/// kept before each cycle's times were has only the row that adds them up.
struct StepTable: View {
    /// A row for each cycle, five step times each.
    let cycles: [[TimeInterval]]
    /// All cycles together, when each cycle's own times weren't kept.
    var together: [TimeInterval]? = nil
    /// The cycles `together` stands for.
    var cycleCount: Int? = nil
    let compact: Bool
    /// Rows shown at once; a longer table scrolls within itself.
    let visibleRows: Int

    private var parts: TableParts { TableParts(compact: compact) }

    var body: some View {
        let steps = Stage.all.count
        let count = cycleCount ?? cycles.count
        let inset = parts.scrollBarInset(scrolls: cycles.count > visibleRows)
        let sums = together ?? (0..<steps).map { step in cycles.map { $0[step] }.reduce(0, +) }
        VStack(spacing: 0) {
            parts.header(titles, shares: shares, help: Self.help, steps: 1...steps)
                .padding(.trailing, inset)
            if !cycles.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(cycles.indices, id: \.self) { index in
                            parts.row(String(format: "%02d", index + 1), Self.values(cycles[index], steps: steps), shares: shares)
                                .accessibilityLabel(Self.spoken("Cycle \(index + 1)", cycles[index], steps: steps))
                        }
                    }
                }
                .frame(height: CGFloat(min(cycles.count, visibleRows)) * parts.rowHeight)
            }
            if together != nil || cycles.count > 1 {
                parts.totalRule
                parts.row("ALL", Self.values(sums, steps: steps * max(count, 1)), shares: shares, emphasis: true)
                    .padding(.trailing, inset)
                    .accessibilityLabel(Self.spoken("All \(HistoryText.count(count, "cycle"))", sums, steps: steps * max(count, 1)))
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Cycle, the five steps, the average per step, and the cycle's total, in shares of the width. The
    /// wide table gives the last two their titles on one line; the compact one sets them on two.
    private var shares: [CGFloat] {
        compact ? [0.1, 0.104, 0.104, 0.104, 0.104, 0.104, 0.19, 0.19]
                : [0.075, 0.093, 0.093, 0.093, 0.093, 0.093, 0.23, 0.23]
    }
    private var titles: [String] {
        ["CYCLE", "01", "02", "03", "04", "05"]
            + (compact ? ["AVERAGE\nPER STEP", "TOTAL\nTHIS CYCLE"] : ["AVERAGE PER STEP", "TOTAL THIS CYCLE"])
    }
    private static let help = ["The cycle"] + Stage.all.map { "Step \($0.id): \($0.label)" }
        + ["This cycle's average time per step", "The time practiced in this cycle, in all"]

    /// Each step's time, then the average per step and the total.
    private static func values(_ seconds: [TimeInterval], steps: Int) -> [String] {
        let total = seconds.reduce(0, +)
        return seconds.map(TableParts.clock) + [TableParts.clock(total / Double(steps)), TableParts.clock(total)]
    }

    private static func spoken(_ name: String, _ seconds: [TimeInterval], steps: Int) -> String {
        let total = seconds.reduce(0, +)
        let parts = seconds.indices.map { "step \($0 + 1), \(TimeText.duration(seconds[$0]))" }
        return "\(name): \(TimeText.duration(total)) in all, \(TimeText.duration(total / Double(steps))) per step on average. "
            + parts.joined(separator: "; ")
    }
}
