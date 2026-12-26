import SwiftUI
import MeditationCore

/// The short card that opens every cycle: "Cycle 1", then "Cycle 2", and so on. After three
/// seconds the cycle's first step starts by itself; Space or a click on the right half starts it
/// sooner, ⌘Z or a click on the left half goes back into the last cycle, and Esc pauses.
struct CycleIntroductionView: View {
    @ObservedObject var model: SessionModel
    /// Drawn from this value rather than `model.engine`, like FullScreenStageView, so the card keeps its
    /// cycle as it fades out, even when the practice ends on it.
    let engine: SessionEngine
    let icon: NSImage
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turned = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let compact = size.width < 1100 || size.height < 720
            let padding: CGFloat = compact ? 24 : 38
            let chakraSize: CGFloat = (compact ? 92 : 120) * 1.3
            ZStack {
                MeditationBackground()

                VStack(spacing: compact ? 22 : 30) {
                    BrandMark(image: icon)
                        .frame(width: chakraSize, height: chakraSize)
                        // Mirror the artwork before rotating so the turn keeps its direction.
                        .scaleEffect(x: -1, y: 1)
                        // The chakra turns one fifth, one form, while the card is shown.
                        .rotationEffect(.degrees(turned ? 72 : 0))
                        .background { BrandHalo(size: chakraSize) }
                    Text("Cycle \(engine.currentCycle)")
                        .font(.system(size: compact ? 46 : 60, weight: .regular, design: .serif))
                        .foregroundColor(Palette.ivory)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(engine.cycleTitle)
                .accessibilityIdentifier("cycle-introduction")

                // As on the steps: a click on the right half begins the cycle, on the left goes back.
                StepZones(model: model, engine: engine)

                // Same corner placement as the step screens, so the cycle box stays put as the card fades.
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        CycleCounter(engine: engine).fixedSize().allowsHitTesting(false)
                        Spacer()
                        Button(action: model.close) {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .medium))
                                .frame(width: 15, height: 17)
                        }
                        .buttonStyle(ArtworkButtonStyle())
                        .help("End this practice and close to the menu bar (⌘W)")
                        .accessibilityLabel("End practice and close")
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        CycleEndControl(model: model, engine: engine)
                    }
                }
                .padding(.horizontal, padding)
                .padding(.top, max(padding, topInset + 12))
                .padding(.bottom, padding)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: SessionEngine.standardIntroduction)) { turned = true }
        }
    }
}
