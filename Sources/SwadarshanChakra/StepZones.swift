import SwiftUI
import MeditationCore

/// Which half of a practice screen: the left goes back a step, the right moves on.
enum StepSide { case previous, next }

/// The two halves of a practice screen, beneath its controls: a click on the right half moves on, as
/// Space does, and a click on the left half goes back a step, as ⌘Z does. Pointing at a half fades in a
/// cue along its edge that says what a click there does; it fades away again once the pointer has
/// rested for two seconds, so the picture stays clear. The halves work only while the practice runs,
/// and the left one only when there is a step to go back to.
struct StepZones: View {
    let model: SessionModel
    /// The screen's own engine, as it draws it (see FullScreenStageView).
    let engine: SessionEngine
    /// How far the cue keeps from the window's edge: the screen's own margin.
    let inset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.shownStepCue) private var shownCue
    /// The half the pointer is moving in, until it rests.
    @State private var pointedAt: StepSide?
    /// Counts the pointer's moves: each one starts the two seconds again.
    @State private var moves = 0

    var body: some View {
        if engine.phase == .running {
            HStack(spacing: 0) {
                zone(.previous, enabled: engine.hasPreviousStage)
                zone(.next, enabled: true)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: pointedAt)
            .task(id: moves) {
                guard moves > 0 else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if !Task.isCancelled { pointedAt = nil }
            }
        }
    }

    private func zone(_ side: StepSide, enabled: Bool) -> some View {
        Button {
            if side == .next { model.nextStage() } else { model.previousStage() }
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(StepZoneStyle(side: side, inset: inset, cued: (shownCue ?? pointedAt) == side))
        .disabled(!enabled)
        .onContinuousHover { phase in
            switch phase {
            case .active:
                guard enabled else { return }
                pointedAt = side
                moves &+= 1
            case .ended:
                if pointedAt == side { pointedAt = nil }
            }
        }
        .accessibilityLabel(side == .next ? "Next step" : "Previous step")
        .accessibilityIdentifier(side == .next ? "next-stage" : "previous-stage")
    }
}

/// A half of the screen: clear, with its cue along its edge while it is pointed at or focused, and,
/// dimmed, while it is pressed.
private struct StepZoneStyle: ButtonStyle {
    let side: StepSide
    let inset: CGFloat
    let cued: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(alignment: side == .next ? .trailing : .leading) {
                StepCue(side: side, inset: inset)
                    .opacity(!enabled ? 0 : configuration.isPressed ? 0.65 : (cued || focused ? 1 : 0))
            }
    }
}

/// Along a half's edge: a soft shade and, halfway up, an arrow in a dark disc above what a click
/// there does, in the style of the screen's own buttons.
private struct StepCue: View {
    let side: StepSide
    let inset: CGFloat

    var body: some View {
        let next = side == .next
        ZStack(alignment: next ? .trailing : .leading) {
            LinearGradient(colors: [.black.opacity(0.42), .clear],
                           startPoint: next ? .trailing : .leading, endPoint: next ? .leading : .trailing)
                .frame(width: 260)
            VStack(spacing: 11) {
                Image(systemName: next ? "chevron.right" : "chevron.left")
                    .font(.system(size: 19, weight: .medium))
                    .frame(width: 52, height: 52)
                    .background(.black.opacity(0.32), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 0.7))
                Text(next ? "Next step" : "Previous step")
                    .font(.system(size: 12, weight: .medium))
                    .shadow(color: .black.opacity(0.55), radius: 5, y: 1)
            }
            .foregroundColor(.white)
            .padding(next ? .trailing : .leading, inset)
        }
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

private struct ShownStepCueKey: EnvironmentKey {
    static let defaultValue: StepSide? = nil
}

extension EnvironmentValues {
    /// A cue shown without a pointer, for the layout captures.
    var shownStepCue: StepSide? {
        get { self[ShownStepCueKey.self] }
        set { self[ShownStepCueKey.self] = newValue }
    }
}
