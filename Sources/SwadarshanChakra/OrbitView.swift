import SwiftUI
import MeditationCore

/// The five forms in their circle, and in the middle the cycle card's chakra, turning the same way, once every
/// fifteen seconds for as long as setup is on view.
struct OrbitView: View {
    @ObservedObject var model: SessionModel
    let artwork: ArtworkLibrary

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let cardWidth = min(202, max(96, min(width * 0.225, height * 0.275)))
            let cardHeight = cardWidth * 0.565 + 61
            let radiusX = max(60, (width - cardWidth - 22) / (2 * sin(.pi * 2 / 5)))
            let radiusY = max(60, (height - cardHeight - 16) / (1 + cos(.pi / 5)))
            let centerY = (height + radiusY * (1 - cos(.pi / 5))) / 2
            let chakra = Self.chakra(radiusX: radiusX, radiusY: radiusY, card: CGSize(width: cardWidth, height: cardHeight))

            ZStack {
                Ellipse().stroke(Palette.gold.opacity(0.18), lineWidth: 0.7)
                    .frame(width: radiusX * 2, height: radiusY * 2)
                    .position(x: width / 2, y: centerY)
                Ellipse().stroke(Palette.gold.opacity(0.055), style: StrokeStyle(lineWidth: 0.6, dash: [2, 7]))
                    .frame(width: radiusX * 2 + 22, height: radiusY * 2 + 22)
                    .position(x: width / 2, y: centerY)

                ForEach(0..<5, id: \.self) { index in
                    let angle = Double(index) * 2 * .pi / 5 - .pi / 2 + .pi / 5
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .light)).foregroundColor(Palette.gold.opacity(0.3))
                        .rotationEffect(.radians(atan2(radiusY * cos(angle), -radiusX * sin(angle))))
                        .position(x: width / 2 + cos(angle) * radiusX, y: centerY + sin(angle) * radiusY)
                        .accessibilityHidden(true)
                }

                // Before the cards, so that its aura stays behind them.
                SpinningBrandMark(image: artwork.brandIcon, size: chakra.size, active: model.windowVisible,
                                  secondsPerTurn: 15, mirrored: true)
                    .position(x: width / 2, y: centerY + chakra.y)

                ForEach(Stage.all) { stage in
                    let angle = Double(stage.id - 1) * 2 * .pi / 5 - .pi / 2
                    StageCard(stage: stage, image: artwork.image(for: stage), width: cardWidth,
                              active: model.engine.currentStage.id == stage.id)
                        .frame(width: cardWidth, height: cardHeight)
                        .position(x: width / 2 + cos(angle) * radiusX, y: centerY + sin(angle) * radiusY)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Five spiritual forms, in clockwise order")
    }

    /// The chakra's size, and how far below the circle's centre it sits (above it, when negative): as far from the
    /// first card as from the two at the foot of the circle, with a fifth of the room to the nearest card left
    /// around it. The same sums as the web's layoutOrbit.
    private static func chakra(radiusX: CGFloat, radiusY: CGFloat, card: CGSize) -> (size: CGFloat, y: CGFloat) {
        let places = (0..<5).map { index -> CGPoint in
            let angle = Double(index) * 2 * .pi / 5 - .pi / 2
            return CGPoint(x: max(0, abs(cos(angle) * radiusX) - card.width / 2), y: sin(angle) * radiusY)
        }
        let above = radiusY - card.height / 2
        let below = places[2].y - card.height / 2
        let y = (places[2].x * places[2].x + below * below - above * above) / (2 * (above + below))
        let clear = places.map { hypot($0.x, max(0, abs($0.y - y) - card.height / 2)) }.min() ?? 0
        return (min(300, clear * 1.6), y)
    }
}

private struct StageCard: View {
    let stage: Stage
    let image: NSImage
    let width: CGFloat
    let active: Bool

    var body: some View {
        VStack(spacing: 7) {
            Image(nsImage: image)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: width - 8, height: width * 0.565)
                .background(Palette.background)
                .padding(4)
                .background(Palette.background)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7)
                    .stroke(active ? Palette.gold : Palette.ivory.opacity(0.19), lineWidth: active ? 1.5 : 0.7))
                .shadow(color: active ? Palette.gold.opacity(0.14) : .clear, radius: 14)

            VStack(spacing: 1) {
                HStack(spacing: 5) {
                    Text(String(format: "%02d", stage.id)).font(.system(size: 9, weight: .medium)).monospacedDigit()
                        .foregroundColor(active ? Palette.gold : Palette.muted)
                    Text(stage.title).font(Palette.hindi(width < 145 ? 14 : 17))
                        .foregroundColor(active ? Palette.ivory : Palette.ivory.opacity(0.85))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Text(stage.context.isEmpty ? " " : stage.context)
                    .font(Palette.hindi(width < 145 ? 11 : 13)).foregroundColor(Palette.muted)
                    .lineLimit(1)
            }.frame(height: 40)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stage \(stage.id) of 5, \(stage.label)\(active ? ", current stage" : "")")
        .accessibilityIdentifier(stage.assetID)
    }
}
