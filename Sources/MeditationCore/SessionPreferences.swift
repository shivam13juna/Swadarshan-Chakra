import Foundation

public enum SessionPreferences {
    /// The practice last begun: freestyle, or timed as last entered. Freestyle until a timed practice is begun.
    /// Its cycles are the number last entered or, once a practice has begun with them, freestyle too.
    public static func load(from defaults: UserDefaults) -> SessionConfiguration {
        let timed = loadTimed(from: defaults)
        let saved = defaults.object(forKey: "freestyle") as? Bool ?? true ? timed.expressed(as: .freestyle) : timed
        return defaults.bool(forKey: "freestyleCycles") ? saved.openEnded : saved
    }

    /// Freestyle became the default in 1.8.4. Settings saved before then return to it once, keeping their
    /// cycles and the time last entered; a timer chosen afterwards is remembered as before.
    public static func adoptFreestyleDefault(in defaults: UserDefaults) {
        guard defaults.object(forKey: freestyleDefaultKey) == nil else { return }
        defaults.removeObject(forKey: "freestyle")
        defaults.set(true, forKey: freestyleDefaultKey)
    }

    private static let freestyleDefaultKey = "freestyleIsDefault"

    /// The time last entered, per step or in total, and the number of cycles. Freestyle keeps each for when a
    /// timer, or a number, is chosen again.
    public static func loadTimed(from defaults: UserDefaults) -> SessionConfiguration {
        let savedCycles = defaults.integer(forKey: "cycles")
        let cycles = SessionConfiguration.cycleRange.contains(savedCycles) ? savedCycles : 1
        if defaults.string(forKey: "timingMode") == TimingMode.total.rawValue {
            let total = defaults.integer(forKey: "totalDurationSeconds")
            if let configuration = try? SessionConfiguration(cycles: cycles, totalMinutes: total / 60,
                                                              totalSeconds: total % 60) {
                return configuration
            }
        }
        let savedDuration = defaults.integer(forKey: "stepDurationSeconds")
        let oldCycleMinutes = defaults.integer(forKey: "minutesPerCycle")
        let duration: Int
        if SessionConfiguration.durationRange.contains(savedDuration) {
            duration = savedDuration
        } else if (1...120).contains(oldCycleMinutes) {
            // Preserve the original practice pace exactly, including e.g. 7 min / 5 = 1:24.
            duration = oldCycleMinutes * 12
        } else {
            duration = SessionConfiguration.standard.enteredSeconds
        }
        return try! SessionConfiguration(cycles: cycles, minutesPerStep: duration / 60,
                                         secondsPerStep: duration % 60)
    }

    /// Freestyle saves its cycles and leaves the time last entered as it is. Freestyle cycles leave the number.
    public static func save(_ configuration: SessionConfiguration, to defaults: UserDefaults) {
        if let cycles = configuration.cycles { defaults.set(cycles, forKey: "cycles") }
        defaults.set(configuration.isOpenEnded, forKey: "freestyleCycles")
        defaults.set(!configuration.isTimed, forKey: "freestyle")
        guard configuration.isTimed else { return }
        defaults.set(configuration.timing.rawValue, forKey: "timingMode")
        let key = configuration.timing == .perStep ? "stepDurationSeconds" : "totalDurationSeconds"
        defaults.set(configuration.enteredSeconds, forKey: key)
    }
}
