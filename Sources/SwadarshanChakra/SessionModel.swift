import AppKit
import Combine
import MeditationCore
import UniformTypeIdentifiers

@MainActor
final class SessionModel: NSObject, ObservableObject {
    /// Cycle after cycle until the practitioner ends the practice, rather than the number in `cyclesText`,
    /// which waits for when a number is chosen again.
    @Published private(set) var freestyleCycles: Bool
    @Published var cyclesText: String
    /// Per step or for the whole practice, as the minutes and seconds are entered, or freestyle, with no timer.
    @Published private(set) var timingMode: TimingMode
    @Published var minutesText: String
    @Published var secondsText: String
    @Published private(set) var engine = SessionEngine()
    @Published private(set) var pauseReason = "Your practice is paused."
    /// Whether a new practice enters full screen. Opening setup always uses an ordinary window.
    /// Keep the existing defaults key so saved choices carry over. The green button and ⌃⌘F
    /// still switch at any time without changing this preference.
    @Published var opensInFullScreen: Bool {
        didSet { defaults.set(opensInFullScreen, forKey: "opensInFullScreen") }
    }
    /// Whether each step shows the countdown bar along its bottom edge. Freestyle has no countdown to show.
    @Published var showsCountdownBar: Bool {
        didSet { defaults.set(showsCountdownBar, forKey: "showsCountdownBar") }
    }
    /// Step artwork only: cards and pauses always show their labels and controls.
    @Published private(set) var showsPracticeUI = true
    var canTogglePracticeUI: Bool { engine.phase == .running && !engine.isIntroducing }
    var practiceUIVisible: Bool { showsPracticeUI || !canTogglePracticeUI }
    func togglePracticeUI(isRepeat: Bool = false) {
        guard canTogglePracticeUI, !isRepeat else { return }
        showsPracticeUI.toggle()
    }
    /// Whether any of the meditation window is on screen. Decorative motion runs only while it is.
    @Published var windowVisible = false
    /// Every practice kept on this Mac, and what it says.
    @Published private(set) var history: PracticeHistory
    @Published private(set) var insights: PracticeInsights
    /// Asks setup or completion to scroll down to practice history.
    /// The screen showing it sets it back.
    @Published var journeyRequested = false
    @Published var addingPractice = false
    @Published private(set) var accountController: AccountController?
    /// What the last export or import did, shown with the journey's backup buttons.
    @Published private(set) var backupMessage: String?
    /// The practice that ended last, as the history keeps it: completion marks it among today's.
    @Published private(set) var finishedPracticeID: String?

    /// Puts the window away, leaving the app in the menu bar. Closing goes through close() instead.
    var hideWindow: () -> Void = {}
    var quitApplication: () -> Void = {}
    /// Called only after Begin succeeds, never when opening setup, resuming, or changing steps.
    var didBeginSession: () -> Void = {}
    private var timer: Timer?
    /// Keeps the display from sleeping while `keepsDisplayAwake`.
    private var displayActivity: NSObjectProtocol?
    private let defaults: UserDefaults
    private let automaticTicks: Bool
    private let maximumUnobservedGap: TimeInterval = 2.5
    /// How the minutes and seconds are entered: per step or in total. Freestyle leaves them as they
    /// are, so choosing a timer again brings the same time back.
    private var fieldTiming: TimingMode
    private var store: PracticeStore
    private(set) var hasUnsavedHistory = false
    private var historyRetry: Timer?
    var canChangeAccount: Bool { (engine.phase == .ready || engine.phase == .complete) && !addingPractice && !hasUnsavedHistory }
    func configureAccount() {
        guard let config = AuthConfiguration.bundled else { return }
        accountController = AccountController(model: self, guestStore: store, config: config)
    }
    func useHistoryStore(_ next: PracticeStore) {
        guard canChangeAccount else { return }
        store = next; history = next.current; finishedPracticeID = nil; refreshInsights()
    }
    func reloadAccountHistory() { guard !hasUnsavedHistory else { return }; history = store.current; refreshInsights() }
    private func persistAutomaticHistory() {
        guard store.acceptsWrites else {
            hasUnsavedHistory = false; historyRetry?.invalidate(); historyRetry = nil
            history = store.current
            backupMessage = "This account was deleted. Sign out to keep new practices on this Mac."
            return
        }
        hasUnsavedHistory = !store.save(history)
        if hasUnsavedHistory {
            backupMessage = "Practice could not be saved. Keep the app open and export a backup. Saving will retry."
            if historyRetry == nil {
                historyRetry = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.persistAutomaticHistory() }
                }
            }
        } else { historyRetry?.invalidate(); historyRetry = nil }
    }
    private let clock: () -> Date
    /// The practice under way: its own id, and when it began on this Mac's clock.
    private var practice: (id: String, start: PracticeTime)?
    /// Its steps, cycles, and pauses when it was last saved.
    private var savedState: [Int]?

    /// The history is kept in `store`: on disk for the app itself, in memory everywhere else. `clock` is this
    /// Mac's; previews fix it, and name the practice an `initialEngine` has already finished, when the history
    /// holds it.
    init(defaults: UserDefaults = .standard, automaticTicks: Bool = true, initialEngine: SessionEngine = SessionEngine(),
         store: PracticeStore? = nil, clock: @escaping () -> Date = Date.init,
         finishedPracticeID: String? = nil) {
        self.defaults = defaults
        self.finishedPracticeID = finishedPracticeID
        self.automaticTicks = automaticTicks
        self.store = store ?? .memory()
        self.clock = clock
        history = self.store.initial
        insights = PracticeInsights(self.store.initial, today: PracticeTime(clock())?.dayNumber ?? 0)
        let saved = initialEngine.phase == .ready ? SessionPreferences.load(from: defaults) : initialEngine.configuration
        // With freestyle chosen, the fields still hold the time, and the number of cycles, last entered.
        let entered = SessionPreferences.loadTimed(from: defaults)
        let time = saved.isTimed ? saved : entered
        freestyleCycles = saved.isOpenEnded
        cyclesText = String(saved.cycles ?? entered.cycles ?? 1)
        timingMode = saved.timing
        fieldTiming = time.timing
        minutesText = String(time.enteredMinutes)
        secondsText = String(format: "%02d", time.enteredSecondsComponent)
        engine = initialEngine
        opensInFullScreen = defaults.object(forKey: "opensInFullScreen") as? Bool ?? true
        showsCountdownBar = defaults.object(forKey: "showsCountdownBar") as? Bool ?? true
        super.init()
    }

    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var cycles: Int? { SessionConfiguration.integer(cyclesText, in: SessionConfiguration.cycleRange) }
    var configuration: SessionConfiguration? {
        guard cyclesValid else { return nil }
        let cycles = freestyleCycles ? nil : cycles
        return timingMode == .freestyle ? try? SessionConfiguration(cycles: cycles, timing: .freestyle) : entered(cycles)
    }
    /// The number of cycles and the time as the fields hold them, even while either is freestyle.
    private var enteredTime: SessionConfiguration? { cycles.flatMap { entered($0) } }
    private func entered(_ cycles: Int?) -> SessionConfiguration? {
        guard let minutes = SessionConfiguration.integer(minutesText, in: SessionConfiguration.minuteRange(for: fieldTiming)),
              let seconds = SessionConfiguration.integer(secondsText, in: SessionConfiguration.secondRange) else { return nil }
        return try? SessionConfiguration(cycles: cycles, timing: fieldTiming, minutes: minutes, seconds: seconds)
    }
    var cyclesValid: Bool { freestyleCycles || cycles != nil }
    var secondsValid: Bool { SessionConfiguration.integer(secondsText, in: SessionConfiguration.secondRange) != nil }
    var durationValid: Bool { durationProblem == nil }

    /// Why the entered time cannot be used, or nil. An invalid cycle count is reported by its own field.
    var durationProblem: String? {
        guard timingMode != .freestyle else { return nil }
        let minuteRange = SessionConfiguration.minuteRange(for: timingMode)
        guard let minutes = SessionConfiguration.integer(minutesText, in: minuteRange) else {
            return "Enter whole minutes from 0 to \(minuteRange.upperBound)."
        }
        guard let seconds = SessionConfiguration.integer(secondsText, in: SessionConfiguration.secondRange) else {
            return "Enter whole seconds from 0 to 59."
        }
        let entered = minutes * 60 + seconds
        switch timingMode {
        case .perStep:
            return SessionConfiguration.durationRange.contains(entered) ? nil : "Choose 1 second to 120 minutes per step."
        case .total:
            if entered > SessionConfiguration.maximumTotalSeconds { return "Choose up to 600 minutes in total." }
            guard let cycles else { return entered == 0 ? "Allow at least 1 second for each step." : nil }
            let minimum = cycles * Stage.all.count
            guard entered < minimum else { return nil }
            return "For \(cycles) \(cycles == 1 ? "cycle" : "cycles"), allow at least \(TimeText.duration(Double(minimum))) (1 sec per step)."
        case .freestyle:
            return nil
        }
    }

    /// Switching only changes how the time is entered: the fields are converted so the practice stays the
    /// same. Freestyle leaves them as they are, so choosing a timer again brings the same time back.
    func setTimingMode(_ mode: TimingMode) {
        guard mode != timingMode, mode != .total || !freestyleCycles else { return }
        if mode != .freestyle {
            if mode != fieldTiming, let converted = enteredTime?.expressed(as: mode) {
                minutesText = String(converted.enteredMinutes)
                secondsText = String(format: "%02d", converted.enteredSecondsComponent)
            }
            fieldTiming = mode
        }
        timingMode = mode
    }

    /// Freestyle cycles have no number to share a total among: it becomes the time it gave each step.
    func setFreestyleCycles(_ freestyle: Bool) {
        if freestyle, timingMode == .total { setTimingMode(.perStep) }
        freestyleCycles = freestyle
    }

    func begin() {
        if let configuration { start(configuration) }
    }

    /// From a finished practice straight into another with the same cycles and time, without setup in between.
    func redo() {
        if engine.phase == .complete { start(engine.configuration) }
    }

    private func start(_ configuration: SessionConfiguration) {
        if hasUnsavedHistory { persistAutomaticHistory() }
        guard !hasUnsavedHistory, !addingPractice, accountController?.busy != true,
              accountController?.showing != true else { return }
        // Freestyle saves the fields too, for when a timer or a number of cycles is chosen again.
        if let enteredTime, enteredTime != configuration { SessionPreferences.save(enteredTime, to: defaults) }
        SessionPreferences.save(configuration, to: defaults)
        backupMessage = nil
        engine.begin(configuration, at: Self.now)
        startPractice()
        updateTimer()
        announce("Practice started. \(cycleTitle)")
        didBeginSession()
    }

    var cycleTitle: String { engine.cycleTitle }

    func nextStage(eventTime: TimeInterval? = nil, isRepeat: Bool = false) {
        let transitioned = engine.nextStage(at: Self.now, eventTime: eventTime, isRepeat: isRepeat,
                                            maximumGap: maximumUnobservedGap)
        updateTimer()
        if transitioned { announceStage() }
    }

    /// ⌘Z, or a click on the left half of a step or its card: back to the step before, which begins
    /// again with its full time. What it and the step being left had practiced is let go.
    func previousStage(eventTime: TimeInterval? = nil, isRepeat: Bool = false) {
        let wentBack = engine.previousStage(at: Self.now, eventTime: eventTime, isRepeat: isRepeat,
                                            maximumGap: maximumUnobservedGap)
        updateTimer()
        if wentBack { announceStage() }
    }

    func pause(reason: String = "Your practice is paused.", away: Bool = false) {
        pauseReason = reason
        if away { engine.pauseAtLastSample(at: Self.now) }
        else { engine.pause(at: Self.now) }
        updateTimer()
    }

    /// Whether the practitioner is with the practice: the window is in front, and the Mac is awake and
    /// unlocked. Leaving pauses a running practice; only timed modes count pauses while they're here.
    func setPresent(_ present: Bool) {
        let wasActive = engine.phase == .running || engine.phase == .confirming
        engine.setPresent(present, at: Self.now)
        if !present && wasActive { pauseReason = "Paused while you were away." }
        updateTimer()
    }

    func resume() {
        engine.resume(at: Self.now)
        updateTimer()
    }

    func endAfterCurrentCycle() {
        engine.endAfterCurrentCycle(at: Self.now)
        updateTimer()
        if let cycle = engine.endingAfterCycle { announce("Practice will end after cycle \(cycle).") }
    }

    func cancelCycleEnd() {
        engine.cancelCycleEnd()
        updateTimer()
        announce(engine.configuration.isOpenEnded ? "Going on after this cycle." : "Continuing all planned cycles.")
    }

    /// Freestyle cycles, on the cards that open another: ends here, with those completed.
    func endBetweenCycles() {
        engine.endBetweenCycles()
        updateTimer()
        announceStage()
    }

    func request(_ confirmation: SessionEngine.Confirmation) {
        engine.requestConfirmation(confirmation, at: Self.now)
        updateTimer()
    }

    func cancelConfirmation() {
        engine.cancelConfirmation(at: Self.now)
        updateTimer()
    }

    func confirm() {
        // Restarting, ending, and quitting keep only completed cycles and their time.
        if engine.phase == .confirming { savePractice(ending: true) }
        let action = engine.confirm(at: Self.now)
        if action == .restart { startPractice() }
        updateTimer()
        if action == .quit { quitApplication() }
    }

    /// From a finished practice back to setup, the home screen, ready for another.
    func backToHome() {
        savePractice(ending: true)
        engine.reset()
        updateTimer()
    }

    /// Every way of closing the window: the × buttons, Close on the completion screen, the red window
    /// button, ⌘W, and Esc on setup or completion. Any practice ends at once, without asking, and the app
    /// stays in the menu bar, which opens setup again. Only completed cycles and their time are kept.
    func close() {
        savePractice(ending: true)
        guard !hasUnsavedHistory else { return }
        backupMessage = nil
        engine.reset()
        updateTimer()
        hideWindow()
    }

    /// Esc pauses a running practice and, pressed again, resumes it with the same time left, so a step
    /// can be given longer. It also cancels a confirmation, and on setup or completion it closes.
    func escape() {
        switch engine.phase {
        case .running: pause()
        case .paused: resume()
        case .confirming: cancelConfirmation()
        case .ready, .complete: close()
        }
    }

    // MARK: History

    /// History, below setup and the finished practice: scrolls to it. Not during a practice.
    func showJourney() {
        guard engine.phase == .ready || engine.phase == .complete else { return }
        refreshInsights()
        journeyRequested = true
    }

    /// Today on this Mac's clock.
    var today: Int { PracticeTime(clock())?.dayNumber ?? insights.today }

    /// The cycles of every practice begun today on this Mac's clock, imported and added ones too: the
    /// number beside the menu-bar icon. Unlike `insights`, it turns to the new day at midnight.
    var cyclesToday: Int { history.records(on: today).reduce(0) { $0 + $1.cycles } }
    var currentDate: Date { clock() }

    enum AddPracticeError: LocalizedError {
        case duringPractice, invalidStart, invalidCounts, saveFailed
        var errorDescription: String? {
            switch self {
            case .duringPractice: return "Finish this practice before adding another."
            case .invalidStart: return "Choose a start date and time in the past."
            case .invalidCounts: return "Enter 1–108 completed cycles and a total time from 1 second to 24 hours."
            case .saveFailed: return "This practice couldn’t be saved. Please try again."
            }
        }
    }

    /// Save a completed practice elsewhere without changing the session engine. The form retains its
    /// values on failure; on success the new record lets history reveal this exact entry, even far back.
    func addPractice(start: Date, cycles: Int, seconds: Int) throws -> PracticeRecord {
        guard engine.phase == .ready || engine.phase == .complete else { throw AddPracticeError.duringPractice }
        guard start <= clock(), let time = PracticeTime(start) else { throw AddPracticeError.invalidStart }
        guard let record = PracticeRecord.manuallyAdded(id: UUID().uuidString, start: time, seconds: seconds, cycles: cycles) else {
            throw AddPracticeError.invalidCounts
        }
        var updated = history
        updated.upsert(record)
        guard store.save(updated) else { throw AddPracticeError.saveFailed }
        history = updated
        refreshInsights()
        backupMessage = "Added \(HistoryText.count(cycles, "cycle")) · \(HistoryText.minutes(seconds)) of practice."
        return record
    }

    /// A window opened on a new day, or left open past midnight, begins it: Today and the journey count from midnight.
    func beginNewDayIfNeeded() {
        if insights.today != today { refreshInsights() }
    }

    /// Saves every practice kept on this Mac to a backup file, to import on another Mac or on the web.
    func exportHistory() {
        let panel = NSSavePanel()
        panel.title = "Export Backup"
        panel.message = "Save your practice history to a file. Import it into Swadarshan Chakra on another Mac or on the web."
        panel.nameFieldStringValue = PracticeHistory.backupName(on: today)
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        present(panel) { [weak self] url in
            guard let self else { return }
            do {
                try self.history.document(exported: PracticeTime(self.clock())).write(to: url, options: .atomic)
                self.backupMessage = "Saved \(HistoryText.count(self.history.records.count, "practice")) to “\(url.lastPathComponent)”."
            } catch {
                self.backupMessage = "The backup couldn't be saved: \(error.localizedDescription)"
            }
        }
    }

    /// Adds the practices in a backup, from this Mac, another, or the web, that this Mac doesn't have yet,
    /// leaving out any that overlap a practice already here: the same sitting, kept on both.
    func importHistory() {
        let panel = NSOpenPanel()
        panel.title = "Import Backup"
        panel.message = "Choose a Swadarshan Chakra backup, saved on this Mac, another Mac, or the web."
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        present(panel) { [weak self] url in self?.importHistory(from: url) }
    }

    func importHistory(from url: URL) {
        let file = url.lastPathComponent
        do {
            let (incoming, skipped) = try PracticeHistory.read(Data(contentsOf: url))
            var updated = history
            let merge: PracticeHistory.Merge
            if let account = store.account {
                let additions = incoming.records.filter { account.documents[PracticeOperation.key($0.id)] == nil }
                additions.forEach { updated.upsert($0) }
                merge = .init(added: additions.count, unchanged: incoming.records.count - additions.count)
            } else { merge = updated.mergeBackup(incoming.records) }
            if merge.added + merge.updated > 0, !store.save(updated) { throw AddPracticeError.saveFailed }
            history = updated
            refreshInsights()
            backupMessage = merge.summary(of: file, skipped: skipped)
        } catch let error as PracticeHistory.ReadError {
            backupMessage = error.message(for: file)
        } catch {
            backupMessage = PracticeHistory.ReadError.unreadable.message(for: file)
        }
    }

    /// As a sheet on the meditation window, which stays in full screen.
    private func present(_ panel: NSSavePanel, then use: @escaping (URL) -> Void) {
        let finish = { (response: NSApplication.ModalResponse) in
            guard response == .OK, let url = panel.url else { return }
            use(url)
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { response in MainActor.assumeIsolated { finish(response) } }
        } else {
            finish(panel.runModal())
        }
    }

    private func refreshInsights() {
        insights = PracticeInsights(history, today: today)
    }

    private func startPractice() {
        showsPracticeUI = true
        practice = PracticeTime(clock()).map { (UUID().uuidString, $0) }
        savedState = nil
    }

    /// Save only completed cycles, as the practice progresses and however it ends. Going back into
    /// a completed cycle removes it from history until it completes again; zero cycles leaves no entry.
    private func savePractice(ending: Bool = false) {
        guard let practice else { return }
        let ending = ending || engine.phase == .complete
        let state = [engine.transitionCount, engine.completedCycles, engine.phase == .running ? 1 : 0]
        let kept = savedState != nil
        if ending {
            self.practice = nil
            savedState = nil
            finishedPracticeID = PracticeRecord.isWorthKeeping(engine) ? practice.id : nil
        }
        guard PracticeRecord.isWorthKeeping(engine) else {
            if kept {
                savedState = nil
                history.remove(id: practice.id)
                persistAutomaticHistory()
                refreshInsights()
            }
            return
        }
        guard ending || state != savedState,
              let record = PracticeRecord(id: practice.id, start: practice.start, engine: engine, device: "mac") else { return }
        if !ending { savedState = state }
        history.upsert(record)
        persistAutomaticHistory()
        refreshInsights()
    }

    @objc private func pulse() {
        let changed = engine.tick(at: Self.now, maximumGap: maximumUnobservedGap)
        if engine.phase == .paused { pauseReason = "Paused while you were away." }
        updateTimer()
        if changed { announceStage() }
    }

    private func updateTimer() {
        savePractice()
        if engine.phase == .running && automaticTicks {
            if timer == nil {
                let timer = Timer(timeInterval: 0.2, target: self, selector: #selector(pulse), userInfo: nil, repeats: true)
                timer.tolerance = 0.035
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
        updateDisplayActivity()
    }

    /// The display stays on from Begin until the practice ends, paused or not, while the practitioner is
    /// with it, as on the phone and the website: a long step must never end with the screen going dark,
    /// which would also pause it. Away, the display sleeps as it usually would.
    var keepsDisplayAwake: Bool {
        (engine.phase == .running || engine.phase == .paused || engine.phase == .confirming) && engine.isPresent
    }

    /// Only a live practice holds the display awake; previews and off-screen checks without ticks don't.
    private func updateDisplayActivity() {
        let wanted = keepsDisplayAwake && automaticTicks
        if wanted, displayActivity == nil {
            displayActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "A Swadarshan Chakra practice is under way")
        } else if !wanted, let activity = displayActivity {
            ProcessInfo.processInfo.endActivity(activity)
            displayActivity = nil
        }
    }

    private func announceStage() {
        if engine.phase == .complete { announce("Meditation complete.") }
        else if engine.isIntroducingCycle { announce(cycleTitle) }
        // The card between steps says where the hand turns; the step is announced as it begins.
        else if !engine.isIntroducingStage { announce(engine.currentStage.label) }
    }

    private func announce(_ text: String) {
        guard let window = NSApp.keyWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }
}
