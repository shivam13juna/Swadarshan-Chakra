import SwiftUI
import MeditationCore

/// The two halves of a practice screen, beneath its controls: a click anywhere on the right half moves
/// on, as Space does, and a click anywhere on the left half goes back a step, as ⌘Z does. Nothing marks
/// them, pointed at or pressed: the picture stays as it is. From a pause the right half resumes and moves
/// on, as Space does there too; the left half works only while the practice runs and there is a step to
/// go back to.
struct StepZones: View {
    let model: SessionModel
    /// The screen's own engine, as it draws it (see FullScreenStageView).
    let engine: SessionEngine

    var body: some View {
        if engine.phase == .running || engine.phase == .paused {
            HStack(spacing: 0) {
                zone("Previous step", identifier: "previous-stage",
                     enabled: engine.phase == .running && engine.hasPreviousStage) {
                    model.previousStage()
                }
                zone("Next step", identifier: "next-stage", enabled: true) { model.nextStage() }
            }
        }
    }

    private func zone(_ label: String, identifier: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(UnmarkedButtonStyle())
            .disabled(!enabled)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }
}

/// Draws nothing of its own, whether pressed or not.
private struct UnmarkedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
