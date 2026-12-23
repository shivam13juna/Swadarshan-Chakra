import SwiftUI
import MeditationCore

/// A chart with its numbers, beside it when there's room, or under it when there isn't. The web's `.trend-body`.
private struct ChartAndNumbers<Chart: View>: View {
    let stats: [(title: String, value: String, help: String)]
    let width: CGFloat
    let dense: Bool
    /// The chart, at the width it has.
    @ViewBuilder let chart: (CGFloat) -> Chart

    private static var statsWidth: CGFloat { 264 }

    var body: some View {
        let beside = width >= 760
        let gap: CGFloat = dense ? 32 : 44
        let chartWidth = beside ? width - gap - Self.statsWidth : width
        let layout = beside ? AnyLayout(HStackLayout(alignment: .center, spacing: gap))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        layout {
            chart(chartWidth).frame(width: chartWidth)
            StatGrid(stats: stats, columns: beside ? 2 : (width >= 520 ? 4 : 2), width: beside ? Self.statsWidth : width, dense: dense)
                .accessibilityIdentifier("trend-summary")
        }
    }
}

/// The dates under a chart's places, the current one's brighter: on one line where there's room, or the month or
/// year under each; and no more of them than fit, counting back from the current one. Then what each place comes
/// to, for a chart that says. The web's `renderTicks` and `fitTicks`.
private struct ChartTicks: View {
    let ticks: [(main: String, sub: String)]
    var figures: [String] = []
    let current: Int
    let slot: CGFloat
    var inline = true
    /// The room a date needs: a month's name, or a day's number.
    var least: CGFloat = 22

    var body: some View {
        let inline = inline && slot >= 48
        let every = max(1, Int((least / slot).rounded(.up)))
        let shown = ticks.indices.map { (current - $0) % every == 0 ? ticks[$0] : (main: " ", sub: "") }
        HStack(alignment: .top, spacing: 0) {
            ForEach(shown.indices, id: \.self) { index in
                let tick = shown[index]
                VStack(spacing: 3) {
                    Text(inline && !tick.sub.isEmpty ? "\(tick.main) \(tick.sub)" : tick.main)
                        .font(.system(size: 10.5, weight: index == current ? .semibold : .regular))
                        .foregroundColor(index == current ? Palette.ivory : Palette.muted)
                    if !inline, shown.contains(where: { !$0.sub.isEmpty }) {
                        Text(tick.sub.isEmpty ? " " : tick.sub).font(.system(size: 9.5)).foregroundColor(Palette.muted)
                    }
                    if figures.contains(where: { !$0.isEmpty }) {
                        Text(figures[index].isEmpty ? " " : figures[index])
                            .font(.system(size: 11, weight: .medium)).foregroundColor(Palette.ivory.opacity(0.88))
                    }
                }
                .monospacedDigit().lineLimit(1).fixedSize()
                .frame(width: slot)
            }
        }
    }
}

/// The trend's chart and its numbers: a bar for each day, week or month, this period's dimmer as it isn't
/// over; the trend line over them; and under every bar its date and what it comes to. The web draws it as
/// `.trend-plot`.
struct TrendChart: View {
    let series: PracticeInsights.Series
    let measure: PracticeInsights.Measure
    let width: CGFloat
    let dense: Bool

    var body: some View {
        ChartAndNumbers(stats: series.summary(measure), width: width, dense: dense) { chart($0) }
    }

    private func chart(_ width: CGFloat) -> some View {
        let values = series.values(measure), top = series.top(measure)
        let slot = width / CGFloat(values.count)
        let height: CGFloat = dense ? 132 : 156
        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(values.indices, id: \.self) { index in
                    ChartBar(height: values[index] == 0 ? 0 : max(3, height * CGFloat(Double(values[index]) / top)),
                             width: min(36, (slot * 0.62).rounded()), current: index == values.count - 1)
                        .frame(width: slot, height: height, alignment: .bottom)
                        .help(series.tooltip(index, measure))
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.ivory.opacity(0.14)).frame(height: 0.7) }
            .overlay { TrendOverlay(levels: series.trendLine(measure), top: top).allowsHitTesting(false) }
            ChartTicks(ticks: series.starts.indices.map(series.tick), figures: series.starts.indices.map { series.figure($0, measure) },
                       current: values.count - 1, slot: slot, inline: series.scale != .days, least: series.span == .thirtyDays ? 13 : 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(series.spoken(measure))
        .accessibilityIdentifier("trend-chart")
    }
}

/// A running total's chart and its numbers: the line that's growing in gold, over a wash of it, and last month's
/// in gray behind; round amounts ruled across, named at the left, where the lines are still low; and a date under
/// each place. The web draws it as `.trend-plot.is-running`.
struct RunningChart: View {
    let running: any RunningTotals
    let measure: PracticeInsights.Measure
    let width: CGFloat
    let dense: Bool
    @State private var hovered: Int?

    var body: some View {
        ChartAndNumbers(stats: running.summary(measure), width: width, dense: dense) { chart($0) }
    }

    private func chart(_ width: CGFloat) -> some View {
        let lines = running.lines(measure), top = CGFloat(running.top(measure))
        let slot = width / CGFloat(running.places)
        let height: CGFloat = dense ? 132 : 156
        return VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                ForEach(running.rules(measure), id: \.value) { rule in
                    let y = height * (1 - CGFloat(rule.value) / top)
                    Rectangle().fill(Palette.ivory.opacity(0.08)).frame(width: width, height: 0.7).offset(y: y)
                    Text(rule.label).font(.system(size: 9.5)).monospacedDigit().foregroundColor(Palette.muted)
                        .fixedSize().offset(y: y - 13)
                }
                if let hovered {
                    Rectangle().fill(Palette.ivory.opacity(0.28)).frame(width: 0.7, height: height)
                        .offset(x: slot * (CGFloat(hovered) + 0.5))
                }
                RunningArea(points: lines[0], top: top).fill(Palette.gold.opacity(0.12))
                ForEach(lines.indices.reversed(), id: \.self) { index in
                    let color = index == 0 ? Palette.gold : Palette.before
                    let line = RunningLine(points: lines[index], top: top)
                    line.stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if lines[index].count > 1 {
                        Circle().fill(color).frame(width: 8, height: 8)
                            .background(Circle().fill(Palette.panel).frame(width: 12, height: 12))
                            .position(line.end(in: CGSize(width: width, height: height)))
                    }
                }
                HStack(spacing: 0) {
                    ForEach(0..<running.places, id: \.self) { place in
                        Color.clear.contentShape(Rectangle()).frame(width: slot, height: height)
                            .onHover { inside in hovered = inside ? place : (hovered == place ? nil : hovered) }
                            .help(running.tooltip(place, measure))
                    }
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.ivory.opacity(0.14)).frame(height: 0.7) }
            ChartTicks(ticks: (0..<running.places).map(running.tick), current: running.current, slot: slot, least: running.names.isEmpty ? 22 : 13)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(running.spoken(measure))
        .accessibilityIdentifier("trend-chart")
    }
}

/// Straight from day to day, so a day without practice is level.
private struct RunningLine: Shape {
    let points: [RunningPoint]
    let top: CGFloat

    func end(in size: CGSize) -> CGPoint { place(points[points.count - 1], in: CGRect(origin: .zero, size: size)) }

    func place(_ point: RunningPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * CGFloat(point.x), y: rect.maxY - rect.height * CGFloat(point.value) / top)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        path.addLines(points.map { place($0, in: rect) })
        return path
    }
}

/// The same, down to the baseline.
private struct RunningArea: Shape {
    let points: [RunningPoint]
    let top: CGFloat

    func path(in rect: CGRect) -> Path {
        let line = RunningLine(points: points, top: top)
        var path = line.path(in: rect)
        guard points.count > 1 else { return path }
        path.addLine(to: CGPoint(x: line.end(in: rect.size).x + rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// What a running total's lines are: "November", "October".
struct RunningKey: View {
    let names: [String]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(names.indices, id: \.self) { index in
                HStack(spacing: 7) {
                    Capsule().fill(index == 0 ? Palette.gold : Palette.before).frame(width: 18, height: 2)
                    Text(names[index]).font(.system(size: 12)).foregroundColor(Palette.ivory.opacity(0.86))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A switch between two or three views of a card, the one shown in gold.
struct ViewSwitch<Value: Hashable>: View {
    let choices: [(value: Value, title: String, help: String)]
    @Binding var selection: Value
    /// Each choice's accessibility identifier is this and its place: "calendar-view-0".
    let identifier: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices.indices, id: \.self) { index in
                let choice = choices[index], selected = selection == choice.value
                Button { selection = choice.value } label: {
                    Text(choice.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(selected ? Palette.gold : Palette.muted)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(selected ? Palette.gold.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help(choice.help)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("\(identifier)-\(index)")
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.ivory.opacity(0.14), lineWidth: 0.7))
        .fixedSize()
    }
}

/// The trend line's key: a short piece of it, before what it says.
struct TrendKey: View {
    var body: some View {
        Capsule().fill(Palette.ivory).frame(width: 18, height: 2).accessibilityHidden(true)
    }
}

/// A bar that rises from the baseline with a rounded end, and brightens under the pointer.
private struct ChartBar: View {
    let height: CGFloat
    let width: CGFloat
    let current: Bool
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            UnevenRoundedRectangle(topLeadingRadius: min(4, width / 3), topTrailingRadius: min(4, width / 3))
                .fill(Palette.gold.opacity(current ? (hovered ? 0.62 : 0.45) : (hovered ? 1 : 0.8)))
                .frame(width: width, height: height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

/// The trend line over the bars, in ivory with a dark edge so it reads against both the gold and the card,
/// and a dot where it is now.
private struct TrendOverlay: View {
    let levels: [Double?]
    let top: Double

    var body: some View {
        GeometryReader { geometry in
            let line = TrendLine(levels: levels, top: top)
            line.stroke(Palette.panel.opacity(0.9), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
            line.stroke(Palette.ivory, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let end = line.points(in: CGRect(origin: .zero, size: geometry.size)).last {
                Circle().fill(Palette.ivory).frame(width: 8, height: 8)
                    .background(Circle().fill(Palette.panel).frame(width: 12, height: 12))
                    .position(end)
            }
        }
    }
}

/// Through the middle of each bar's place, curving between them and never past them.
struct TrendLine: Shape {
    let levels: [Double?]
    let top: Double

    func points(in rect: CGRect) -> [CGPoint] {
        let slot = rect.width / CGFloat(max(levels.count, 1))
        return levels.indices.compactMap { index in
            levels[index].map { CGPoint(x: rect.minX + slot * (CGFloat(index) + 0.5), y: rect.maxY - rect.height * CGFloat($0 / top)) }
        }
    }

    func path(in rect: CGRect) -> Path {
        let points = points(in: rect)
        var path = Path()
        guard points.count > 1 else { return path }
        path.move(to: points[0])
        for index in 1..<(points.count - 1) {
            let (point, next) = (points[index], points[index + 1])
            path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }
}

/// Rows of equal columns.
private struct Columns<Item: View>: View {
    let count: Int
    let columns: Int
    let width: CGFloat
    let gap: CGFloat
    let rowGap: CGFloat
    @ViewBuilder let item: (Int) -> Item

    var body: some View {
        let columnWidth = ((width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
        VStack(alignment: .leading, spacing: rowGap) {
            ForEach(Array(stride(from: 0, to: count, by: columns)), id: \.self) { first in
                HStack(alignment: .top, spacing: gap) {
                    ForEach(first..<min(first + columns, count), id: \.self) { index in
                        item(index).frame(width: columnWidth, alignment: .topLeading)
                    }
                }
            }
        }
        .frame(width: width, alignment: .topLeading)
    }
}

/// A chart's numbers: each a small title over its value, in rows of two or four.
struct StatGrid: View {
    let stats: [(title: String, value: String, help: String)]
    let columns: Int
    let width: CGFloat
    let dense: Bool

    var body: some View {
        Columns(count: stats.count, columns: columns, width: width, gap: 14, rowGap: dense ? 12 : 16) { index in
            VStack(alignment: .leading, spacing: 3) {
                Text(stats[index].title.uppercased())
                    .font(.system(size: 8.5, weight: .medium)).tracking(1.1).foregroundColor(Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(stats[index].value)
                    .font(.system(size: dense ? 14 : 15, weight: .regular, design: .rounded)).monospacedDigit()
                    .foregroundColor(Palette.ivory).lineLimit(1).minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help(stats[index].help)
            .accessibilityElement(children: .combine)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Personal bests: the longest sitting, the most cycles in one, the best week and the longest streak, each
/// with when it was. Four in a row, or two by two.
struct BestsCard: View {
    let bests: [PracticeInsights.Best]
    let width: CGFloat
    let dense: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: dense ? 12 : 14) {
            Eyebrow(text: "PERSONAL BESTS")
            Columns(count: bests.count, columns: width >= 700 ? 4 : 2, width: width, gap: dense ? 16 : 22, rowGap: 16) { index in
                let best = bests[index]
                VStack(alignment: .leading, spacing: dense ? 5 : 6) {
                    Text(best.title.uppercased()).font(.system(size: 9, weight: .medium)).tracking(1.4)
                        .foregroundColor(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                    Text(best.value).font(.system(size: dense ? 20 : 24, weight: .light, design: .rounded))
                        .foregroundColor(Palette.ivory).lineLimit(1).minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(best.detail).font(.system(size: 12)).foregroundColor(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bests")
    }
}

/// Where the time goes. Over the last 30 days: each step's average time in a cycle and its share, a bar each.
/// Over time: a line each, from the first practice to now, with the average now and how it's changed. Given more
/// height than it needs, beside a taller card, the rows spread out.
struct StepTimesCard: View {
    let times: PracticeInsights.StepTimes
    let trend: PracticeInsights.StepTrend
    @Binding var overTime: Bool

    private var isEmpty: Bool { overTime ? trend.isEmpty : times.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Eyebrow(text: "WHERE YOUR TIME GOES")
                Spacer(minLength: 0)
                ViewSwitch(choices: [(false, "Last 30 days", "Show each step's average time and its share of the last 30 days"),
                                     (true, "Over time", "Show how each step's time has changed since your first practice")],
                           selection: $overTime, identifier: "step-times-view")
            }
            Text(overTime ? trend.note : times.note).font(.system(size: 12)).foregroundColor(Palette.muted)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("step-times-note")
            if !isEmpty {
                VStack(spacing: 0) {
                    ForEach(Stage.all) { stage in
                        row(stage).frame(maxHeight: .infinity)
                    }
                    if overTime { dates }
                }
                .frame(minHeight: 150)
                Text(overTime ? trend.source : times.source).font(.system(size: 11)).foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("step-times-source")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("step-times")
    }

    private func row(_ stage: Stage) -> some View {
        let step = stage.id - 1
        return HStack(spacing: 12) {
            Text(String(format: "%02d", stage.id)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundColor(Palette.gold.opacity(0.85)).frame(width: 18, alignment: .leading)
            Text(stage.title).font(Palette.hindi(15)).foregroundColor(Palette.ivory)
                .lineLimit(1).minimumScaleFactor(0.75).frame(width: 124, alignment: .leading)
                .help("Step \(stage.id): \(stage.label)")
            GeometryReader { track in
                if overTime { line(step, track.size) } else {
                    UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                        .fill(Palette.gold.opacity(0.8))
                        .frame(width: times.seconds[step] == 0 ? 0 : max(3, track.size.width * CGFloat(times.length(step))), height: 10)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            Text(overTime ? trend.now(step) : times.average(step)).font(.system(size: 14, weight: .regular, design: .rounded)).monospacedDigit()
                .foregroundColor(Palette.ivory).frame(width: 50, alignment: .trailing)
            Text(overTime ? trend.difference(step) : times.share(step)).font(.system(size: 12)).monospacedDigit()
                .foregroundColor(Palette.muted).frame(width: overTime ? 40 : 34, alignment: .trailing)
        }
        .frame(minHeight: 26)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(overTime ? "Step \(stage.id), \(stage.title): \(trend.spoken(step))"
            : "Step \(stage.id), \(stage.title): \(times.average(step)) in a cycle on average, \(times.share(step)) of the time")
    }

    /// A step's line, a dot for each day, week or month with a cycle in it, the last one's larger.
    private func line(_ step: Int, _ size: CGSize) -> some View {
        let height = min(size.height - 8, 30), inset = (size.height - height) / 2
        let points = trend.line(step).map { CGPoint(x: size.width * CGFloat($0.x), y: inset + height * CGFloat(1 - $0.y)) }
        return ZStack(alignment: .topLeading) {
            Path { path in path.addLines(points) }
                .stroke(Palette.gold.opacity(0.8), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            ForEach(points.indices, id: \.self) { index in
                let last = index == points.count - 1
                Circle().fill(Palette.gold).frame(width: last ? 8 : 4, height: last ? 8 : 4)
                    .background(Circle().fill(Palette.panel).frame(width: last ? 12 : 6, height: last ? 12 : 6))
                    .position(points[index])
            }
            HStack(spacing: 0) {
                ForEach(0..<trend.timeline.count, id: \.self) { place in
                    Color.clear.contentShape(Rectangle()).help(trend.tooltip(step, place))
                }
            }
        }
    }

    /// The dates under the lines, in the same columns.
    private var dates: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 18 + 12 + 124, height: 1)
            GeometryReader { track in
                ChartTicks(ticks: (0..<trend.timeline.count).map(trend.timeline.tick), current: trend.timeline.count - 1,
                           slot: track.size.width / CGFloat(trend.timeline.count), inline: false)
            }
            Color.clear.frame(width: 50 + 12 + 40, height: 1)
        }
        .frame(height: 30).padding(.top, 4)
        .accessibilityHidden(true)
    }
}

/// How long sittings run in each part of the day: the average, a bar each, and how many there were.
struct SittingRows: View {
    let sittings: PracticeInsights.Sittings

    var body: some View {
        VStack(spacing: 0) {
            ForEach(PracticeInsights.Band.fromDawn, id: \.self) { band in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(band.title).font(.system(size: 12.5)).foregroundColor(Palette.ivory)
                        Text(band.hours).font(.system(size: 10)).foregroundColor(Palette.muted)
                    }
                    .lineLimit(1).fixedSize().frame(width: 92, alignment: .leading)
                    GeometryReader { track in
                        UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                            .fill(Palette.gold.opacity(0.8))
                            .frame(width: sittings.length(band) == 0 ? 0 : max(3, track.size.width * CGFloat(sittings.length(band))), height: 10)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }
                    Text(sittings.value(band)).font(.system(size: 14, weight: .regular, design: .rounded)).monospacedDigit()
                        .foregroundColor(sittings.average(band) == nil ? Palette.muted : Palette.ivory)
                        .lineLimit(1).minimumScaleFactor(0.8).frame(width: 72, alignment: .trailing)
                    Text(sittings.count(band)).font(.system(size: 11)).monospacedDigit()
                        .foregroundColor(Palette.muted).lineLimit(1).frame(width: 62, alignment: .trailing)
                }
                .frame(minHeight: 36, maxHeight: .infinity)
                .contentShape(Rectangle())
                .help(sittings.spoken(band))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(sittings.spoken(band))
            }
        }
        .accessibilityIdentifier("sittings")
    }
}

/// The calendar's year: twelve months, four across, each with its name, what it comes to, and its days shaded as
/// the month's are. A month opens on the calendar with a click.
struct YearGrid: View {
    let insights: PracticeInsights
    let months: [PracticeInsights.Month]
    let measure: PracticeInsights.Measure
    let selectedDay: Int?
    let dense: Bool
    let open: (Int) -> Void

    var body: some View {
        VStack(spacing: dense ? 8 : 10) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: dense ? 12 : 14) {
                    ForEach(0..<4, id: \.self) { column in
                        let index = row * 4 + column
                        MonthButton(insights: insights, month: months[index], name: months[index].name(first: index == 0),
                                    measure: measure, selectedDay: selectedDay, open: open)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("year")
    }
}

private struct MonthButton: View {
    let insights: PracticeInsights
    let month: PracticeInsights.Month
    let name: String
    let measure: PracticeInsights.Measure
    let selectedDay: Int?
    let open: (Int) -> Void
    @State private var hovered = false

    var body: some View {
        let days = 0..<month.length, today = insights.today - month.start
        let current = days.contains(today)
        // Months before the first practice stay quiet, and open nothing.
        let known = month.start + month.length > insights.firstDay ?? insights.today
        Button { open(month.start) } label: {
            VStack(spacing: 4) {
                HStack(spacing: 2) {
                    Text(name).font(.system(size: 10, weight: current ? .semibold : .medium))
                        .foregroundColor(hovered && known ? Palette.gold : (current ? Palette.ivory : Palette.muted))
                    Spacer(minLength: 0)
                    Text(month.figure(measure)).font(.system(size: 9, weight: .medium)).monospacedDigit()
                        .foregroundColor(measure == .cycles ? Palette.cycles : Palette.ivory.opacity(0.75))
                }
                .lineLimit(1).fixedSize(horizontal: false, vertical: true).frame(height: 13)
                ZStack {
                    DayCells(month: month, days: days.filter { $0 > today }).fill(Palette.ivory.opacity(0.02))
                    ForEach(0...4, id: \.self) { level in
                        DayCells(month: month, days: days.filter { $0 <= today && insights.level(forDay: month.start + $0, measure) == level })
                            .fill(Journey.heatColor(level))
                    }
                    DayCells(month: month, days: days.filter { $0 == today }).stroke(Palette.gold, lineWidth: 1)
                    DayCells(month: month, days: days.filter { month.start + $0 == selectedDay }).stroke(Palette.ivory, lineWidth: 1.2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!known)
        .onHover { hovered = $0 }
        .help(month.spoken)
        .accessibilityLabel(month.spoken)
        .accessibilityHint(known ? "Shows this month" : "")
    }
}

/// Some of a month's days, each in its place: seven columns from Monday, six weeks.
private struct DayCells: Shape {
    let month: PracticeInsights.Month
    let days: [Int]

    func path(in rect: CGRect) -> Path {
        let gap: CGFloat = 2
        let size = CGSize(width: (rect.width - 6 * gap) / 7, height: (rect.height - 5 * gap) / 6)
        let leading = (CivilDate.weekday(month.start) - PracticeInsights.firstWeekday + 7) % 7
        var path = Path()
        for day in days {
            let place = leading + day
            let origin = CGPoint(x: rect.minX + CGFloat(place % 7) * (size.width + gap), y: rect.minY + CGFloat(place / 7) * (size.height + gap))
            path.addRoundedRect(in: CGRect(origin: origin, size: size), cornerSize: CGSize(width: 2, height: 2))
        }
        return path
    }
}
