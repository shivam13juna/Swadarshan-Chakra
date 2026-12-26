import AppKit
import Combine
import SwiftUI
import MeditationCore

@main
enum SwadarshanChakraApp {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class MeditationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The menu-bar item: the icon, then the cycles practiced today, as other menu-bar apps show a number
/// beside theirs. The number is golden yellow on a dark menu bar, and a deeper gold on a light one.
@MainActor
enum MenuBarItem {
    /// Figures of one width, so the item keeps its size as the number grows within a digit count.
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    private static let gold = NSColor(name: "MenuBarGold") { appearance in
        let dark = [.darkAqua, .vibrantDark].contains(appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]))
        return dark ? NSColor(srgbRed: 0.96, green: 0.76, blue: 0.31, alpha: 1)
                    : NSColor(srgbRed: 0.54, green: 0.38, blue: 0.04, alpha: 1)
    }

    static func style(_ button: NSButton, icon brandIcon: NSImage) {
        let icon = brandIcon.copy() as! NSImage
        icon.size = NSSize(width: 20, height: 20)
        icon.isTemplate = false
        button.image = icon
        button.imagePosition = .imageLeading
        button.imageScaling = .scaleProportionallyDown
        button.font = font
    }

    static func show(_ cycles: Int, on button: NSButton) {
        let today = "\(HistoryText.count(cycles, "cycle")) today"
        button.attributedTitle = NSAttributedString(string: "\(cycles)", attributes: [.font: font, .foregroundColor: gold])
        button.toolTip = "Swadarshan Chakra · \(today)"
        button.setAccessibilityLabel("Swadarshan Chakra, \(today)")
        button.setAccessibilityHelp("Opens the meditation")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var cyclesWatch: AnyCancellable?
    private var sessionWatch: AnyCancellable?
    private var window: MeditationWindow?
    private var model: SessionModel!
    private var artwork: ArtworkLibrary!
    private var keyboardMonitor: Any?
    private enum FullScreenTransition { case entering, exiting }
    private var fullScreenTransition: FullScreenTransition?
    private var wantsMeditationVisible = false
    /// A new practice can request full screen once. Opening setup or bringing an existing practice
    /// forward never makes that request; leaving full screen manually stays respected on refocus.
    private var fullScreenOnSessionStart = false
    private var sessionStartedWindowed: Bool?
    private var returnToWindowAfterSession = false
    private struct DisplayLayout: Equatable {
        let id: Int
        let frame: NSRect
        let scale: CGFloat
    }
    private var displayLayout: [DisplayLayout] = []
    private var currentDisplayLayout: [DisplayLayout] {
        NSScreen.screens.map {
            DisplayLayout(id: ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0,
                          frame: $0.frame, scale: $0.backingScaleFactor)
        }.sorted { $0.id < $1.id }
    }
    private var quitting = false
    /// Absences that can leave the window in front: each begins with its first notification and ends
    /// with its second. Screen locking is announced to every app; the others come from the workspace.
    private static let workspaceAbsences: [(begins: Notification.Name, ends: Notification.Name)] = [
        (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
        (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
        (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)
    ]
    private static let screenLock = (begins: Notification.Name("com.apple.screenIsLocked"),
                                     ends: Notification.Name("com.apple.screenIsUnlocked"))
    private var absences: Set<Notification.Name> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { artwork = try ArtworkLibrary() }
        catch {
            let alert = NSAlert(error: error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // Bundled launches use the composed AppIcon.icns for Finder and the Dock.
        // Give unbundled SwiftPM runs an icon without overriding the packaged one.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.applicationIconImage = artwork.brandIcon
        }
        if CommandLine.arguments.contains("--verify-resources") {
            for stage in Stage.all {
                print("\(stage.assetID): \(stage.fileName) → \(stage.label)")
            }
            print("All five supplied pictures decoded successfully from \(ArtworkLibrary.resourceBundle.bundlePath)")
            print("Supplied icon.png loaded for the header, dialogs, and menu bar.")
            print("Supplied yuga_chakra_v3.png and white_clock_hand.png decoded for the card between steps.")
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--verify-backup"),
           CommandLine.arguments.indices.contains(index + 1) {
            // Reads a backup as Import Backup does, and says what it holds; nothing is saved.
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            do {
                let (history, skipped) = try PracticeHistory.read(Data(contentsOf: url))
                let insights = PracticeInsights(history, today: PracticeTime(Date())?.dayNumber ?? 0)
                print("\(url.lastPathComponent): \(HistoryText.count(history.records.count, "practice")), \(skipped) left out")
                if let first = insights.firstDay {
                    print("Since \(HistoryText.date(first)) · \(HistoryText.minutes(insights.all.seconds)) in all · \(insights.all.cycles) cycles")
                }
                print("Today \(HistoryText.minutes(insights.todayTotals.seconds)) · last 7 days \(HistoryText.minutes(insights.last7)) · last 30 days \(HistoryText.minutes(insights.last30)) · streak \(insights.streakValue) · \(insights.series(.sevenDays).trendTitle(.time).lowercased())")
                exit(0)
            } catch let error as PracticeHistory.ReadError {
                fputs(error.message(for: url.lastPathComponent) + "\n", stderr)
            } catch {
                fputs("\(url.lastPathComponent) couldn't be opened: \(error.localizedDescription)\n", stderr)
            }
            exit(1)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-previews"),
           CommandLine.arguments.indices.contains(index + 1) {
            PreviewRenderer.render(artwork: artwork, directory: CommandLine.arguments[index + 1])
            return
        }
        if CommandLine.arguments.contains("--verify-google-sign-in") || CommandLine.arguments.contains("--verify-google-restore") {
            Task { @MainActor in
                do {
                    guard let config = AuthConfiguration.bundled else { throw AccountError.message("Configure Google sign-in first.") }
                    let auth = GoogleBrowserAuth(config: config)
                    if CommandLine.arguments.contains("--verify-google-sign-in") { try await auth.signIn() }
                    else { try auth.restore() }
                    guard let uid = auth.session?.uid else { throw AccountError.message("No account was restored.") }
                    try await FirestoreHistory(auth: auth, uid: uid).provision()
                    print("Google authentication and private Firestore account access passed. No practice history was uploaded.")
                    NSApp.terminate(nil)
                } catch { fputs("Google verification failed: \(error.localizedDescription)\n", stderr); exit(1) }
            }
            return
        }
        if CommandLine.arguments.contains("--verify-auth-emulator") {
            Task { @MainActor in
                do { try await verifyFirestoreIntegration(); NSApp.terminate(nil) }
                catch { fputs("Firestore verification failed: \(error.localizedDescription)\n", stderr); exit(1) }
            }
            return
        }
        if CommandLine.arguments.contains("--verify-auth") {
            Task { @MainActor in
                do { try await verifyAccountIntegration(); NSApp.terminate(nil) }
                catch { fputs("Auth verification failed: \(error.localizedDescription)\n", stderr); exit(1) }
            }
            return
        }
        if CommandLine.arguments.contains("--verify-history") {
            Task { @MainActor in
                do {
                    try verifyHistory()
                    print("Practice history verification passed.")
                    NSApp.terminate(nil)
                } catch {
                    fputs("Practice history verification failed: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            return
        }
        if CommandLine.arguments.contains("--verify-timer") {
            Task { @MainActor in
                do {
                    try await verifyLiveTimer()
                    print("Live timer verification passed.")
                    NSApp.terminate(nil)
                } catch {
                    fputs("Live timer verification failed: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            return
        }
        let smokeTest = CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--smoke-test-window")
        if smokeTest { UserDefaults.standard.removePersistentDomain(forName: "com.swadarshan.chakra.smoke") }
        // The smoke test keeps its practices in memory, away from the practitioner's own history.
        let defaults = smokeTest ? UserDefaults(suiteName: "com.swadarshan.chakra.smoke")! : UserDefaults.standard
        SessionPreferences.adoptFreestyleDefault(in: defaults)
        model = SessionModel(defaults: defaults, store: smokeTest ? nil : .standard())
        if !smokeTest { model.configureAccount() }
        // One meditation window; keep tab-bar items out of the View menu.
        NSWindow.allowsAutomaticWindowTabbing = false
        model.hideWindow = { [weak self] in self?.hideMeditation() }
        model.quitApplication = { [weak self] in self?.quitting = true; NSApp.terminate(nil) }
        model.didBeginSession = { [weak self] in
            guard let self else { return }
            self.sessionStartedWindowed = self.returnToWindowAfterSession || self.fullScreenTransition == .exiting
                || self.window?.styleMask.contains(.fullScreen) != true
            self.returnToWindowAfterSession = false
            self.fullScreenOnSessionStart = self.model.opensInFullScreen
            // Let the cycle card render before AppKit starts its asynchronous Space transition.
            DispatchQueue.main.async { [weak self] in self?.updateFullScreenPresentation() }
        }
        sessionWatch = model.$engine.map(\.phase).removeDuplicates().sink { [weak self] phase in
            guard phase == .ready || phase == .complete else { return }
            self?.sessionFinished()
        }
        configureStatusItem()
        configureApplicationMenu()
        observeLifecycle()
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.handleKey(event) == nil
            }
            return consumed ? nil : event
        }
        if !CommandLine.arguments.contains("--menu-bar-only") { showMeditation() }
        if smokeTest { runSmokeTest() }
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        MenuBarItem.style(button, icon: artwork.brandIcon)
        button.target = self
        button.action = #selector(statusItemClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        showCyclesToday()
        // A practice saved, added, or imported changes the number, and so does midnight, asleep or awake.
        cyclesWatch = model.$history.receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.showCyclesToday() }
        }
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.showCyclesToday()
                    self?.model?.beginNewDayIfNeeded()   // A history left open turns to the new day too.
                }
            }
        }
    }

    private func showCyclesToday() {
        guard let button = statusItem?.button, let model else { return }
        MenuBarItem.show(model.cyclesToday, on: button)
    }

    private func configureApplicationMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Open Meditation", action: #selector(showMeditation), keyEquivalent: "o").target = self
        appMenu.addItem(withTitle: "Close Meditation", action: #selector(closeMeditation), keyEquivalent: "w").target = self
        appMenu.addItem(withTitle: "Hide Swadarshan Chakra", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h").target = NSApp
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Swadarshan Chakra", action: #selector(requestQuit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu
        main.addItem(appItem)

        // The practice history travels between devices as a backup file.
        let fileItem = NSMenuItem()
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Export Backup…", action: #selector(exportBackup), keyEquivalent: "e")
            .keyEquivalentModifierMask = [.shift, .command]
        file.addItem(withTitle: "Import Backup…", action: #selector(importBackup), keyEquivalent: "i")
            .keyEquivalentModifierMask = [.shift, .command]
        file.items.forEach { $0.target = self }
        fileItem.submenu = file
        main.addItem(fileItem)

        // Keep native text editing and the standard shortcuts available in setup fields.
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        // The standard full-screen toggle. AppKit retitles it "Exit Full Screen" while in full screen.
        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Your Journey", action: #selector(showJourney), keyEquivalent: "j").target = self
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.control, .command]
        viewItem.submenu = view
        main.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    @objc private func statusItemClicked() {
        model?.accountController?.syncNow()
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Open Meditation", action: #selector(showMeditation), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Your Journey", action: #selector(showJourney), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Swadarshan Chakra", action: #selector(requestQuit), keyEquivalent: "q").target = self
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            showMeditation()
        }
    }

    @objc func showMeditation() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        wantsMeditationVisible = true
        // Own activation and the full-screen Space while a window is open, just like
        // a normal Mac app. Return to a menu-bar-only utility after closing it.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        let window: MeditationWindow
        if let existing = self.window {
            window = existing
        } else {
            // The standard window buttons stay available, as in any Mac app: the green one enters or
            // leaves full screen. Content runs under the transparent title bar; see topInset(for:).
            window = MeditationWindow(contentRect: screen.visibleFrame,
                                      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                      backing: .buffered, defer: false)
            window.title = "Swadarshan Chakra"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.backgroundColor = NSColor(calibratedRed: 0.025, green: 0.04, blue: 0.09, alpha: 1)
            window.collectionBehavior = [.fullScreenPrimary, .fullScreenDisallowsTiling]
            // The smallest layout the screens are designed and checked for.
            window.contentMinSize = NSSize(width: 1024, height: 640)
            window.delegate = self
            self.window = window
        }
        // Keep the window's size and position. Full screen is requested only when a practice begins.
        model.beginNewDayIfNeeded()
        updateWindowContent()
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        model.windowVisible = true
        // Remove text-field focus so Return can begin, while Tab still reaches every setup control.
        window.makeFirstResponder(window.contentView)
        // Finish activation before requesting the asynchronous Space transition.
        DispatchQueue.main.async { [weak self] in self?.updateFullScreenPresentation() }
    }

    /// Closing: the practice ends (see SessionModel.close), then the window goes and the app stays in the menu bar.
    @objc private func closeMeditation() { model.close() }

    /// History follows setup and the finished practice in the same scroll. Not during a practice.
    @objc private func showJourney() {
        guard model.engine.phase == .ready || model.engine.phase == .complete else { return }
        showMeditation()
        model.showJourney()
    }

    /// Backups are made and read with the journey in view, where what they did is shown.
    @objc private func exportBackup() {
        guard model.engine.phase == .ready || model.engine.phase == .complete else { return }
        showJourney()
        model.exportHistory()
    }

    @objc private func importBackup() {
        guard model.engine.phase == .ready || model.engine.phase == .complete else { return }
        showJourney()
        model.importHistory()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let model else { return true }
        let between = model.engine.phase == .ready || model.engine.phase == .complete
        switch menuItem.action {
        case #selector(showJourney), #selector(importBackup): return between
        case #selector(exportBackup): return between && !model.history.isEmpty
        default: return true
        }
    }

    @objc func hideMeditation() {
        wantsMeditationVisible = false
        model?.windowVisible = false
        updatePresence()
        fullScreenOnSessionStart = false
        returnToWindowAfterSession = false
        sessionStartedWindowed = nil
        guard let window, fullScreenTransition == nil else { return }
        if window.styleMask.contains(.fullScreen) {
            fullScreenTransition = .exiting
            window.toggleFullScreen(nil)
        } else {
            window.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func updateWindowContent() {
        guard let window else { return }
        let root = MeditationView(model: model, artwork: artwork, topInset: topInset(for: window))
        if let host = window.contentView as? NSHostingView<MeditationView> {
            host.rootView = root
        } else {
            window.contentView = NSHostingView(rootView: root)
        }
    }

    /// The top space controls keep clear: the camera housing in full screen, or the title bar
    /// with its window buttons in an ordinary window. The artwork itself still fills the window.
    private func topInset(for window: NSWindow) -> CGFloat {
        if window.styleMask.contains(.fullScreen) { return window.screen?.safeAreaInsets.top ?? 0 }
        return max(0, window.frame.height - window.contentLayoutRect.height)
    }

    private func sessionFinished() {
        guard let startedWindowed = sessionStartedWindowed else { return }
        sessionStartedWindowed = nil
        fullScreenOnSessionStart = false
        returnToWindowAfterSession = startedWindowed
        // @Published emits before the new phase is stored; apply window changes on the next turn.
        DispatchQueue.main.async { [weak self] in self?.updateFullScreenPresentation() }
    }

    private func updateFullScreenPresentation() {
        if returnToWindowAfterSession {
            guard wantsMeditationVisible, fullScreenTransition == nil, let window else { return }
            returnToWindowAfterSession = false
            if window.styleMask.contains(.fullScreen) {
                fullScreenTransition = .exiting
                window.toggleFullScreen(nil)
            }
            return
        }
        guard fullScreenOnSessionStart else { return }
        guard wantsMeditationVisible, model.engine.phase != .ready, model.engine.phase != .complete else {
            fullScreenOnSessionStart = false
            return
        }
        guard fullScreenTransition == nil, let window, window.isKeyWindow else { return }
        // Consume the request even if the practitioner already entered full screen manually.
        fullScreenOnSessionStart = false
        guard !window.styleMask.contains(.fullScreen) else { return }
        fullScreenTransition = .entering
        window.toggleFullScreen(nil)
    }

    func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions) -> NSApplication.PresentationOptions {
        // Let AppKit manage menu bar/Dock visibility for the full-screen Space. Do not
        // overwrite presentationOptions on focus changes, which can reveal Finder's menu.
        var options = proposedOptions.subtracting([.hideMenuBar, .hideDock])
        options.formUnion([.fullScreen, .autoHideMenuBar, .autoHideDock])
        return options
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        fullScreenOnSessionStart = false
        fullScreenTransition = .entering
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        fullScreenTransition = nil
        updateWindowContent()
        if !wantsMeditationVisible { hideMeditation() }
        else { updateFullScreenPresentation() }
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        // Closing exits through hideMeditation, which has already let the window go. Any other exit
        // (the green button, View ▸ Exit Full Screen, ⌃⌘F) keeps practicing in an ordinary window.
        fullScreenTransition = .exiting
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        fullScreenTransition = nil
        // Also honors a reopen requested while a close was already leaving full screen.
        if wantsMeditationVisible { showMeditation() }
        else {
            window?.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        // Stay in an ordinary window rather than retrying.
        fullScreenTransition = nil
        updateWindowContent()
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        fullScreenTransition = nil
        if !wantsMeditationVisible {
            window.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
    }

    @objc private func requestQuit() {
        if model.engine.phase == .running || model.engine.phase == .paused {
            showMeditation()
            model.request(.quit)
        } else if model.engine.phase != .confirming {
            quitting = true
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitting || model == nil { return .terminateNow }
        if model.engine.phase == .running || model.engine.phase == .paused {
            requestQuit()
            return .terminateCancel
        }
        return model.engine.phase == .confirming ? .terminateCancel : .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMeditation()
        return true
    }
    /// The red window button closes like the × buttons and ⌘W: any practice ends, and the window goes
    /// away while the app stays in the menu bar, which opens the setup screen again.
    func windowShouldClose(_ sender: NSWindow) -> Bool { model.close(); return false }
    /// Covered completely, minimized, or on another Space: nothing on screen needs to move.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        model?.windowVisible = wantsMeditationVisible && window?.occlusionState.contains(.visible) == true
    }
    func windowDidBecomeKey(_ notification: Notification) {
        updatePresence()
        model?.accountController?.syncNow()
        DispatchQueue.main.async { [weak self] in self?.updateFullScreenPresentation() }
    }
    func windowDidResignKey(_ notification: Notification) {
        logSmokeLifecycle("Window resigned key")
        updatePresence()
    }
    func applicationDidResignActive(_ notification: Notification) {
        logSmokeLifecycle("Application resigned active")
        updatePresence()
    }
    func applicationDidHide(_ notification: Notification) { updatePresence() }
    func applicationDidBecomeActive(_ notification: Notification) {
        if wantsMeditationVisible && window?.isVisible == true { window?.makeKeyAndOrderFront(nil) }
        updatePresence()
        DispatchQueue.main.async { [weak self] in self?.updateFullScreenPresentation() }
    }

    /// The practitioner is with the practice while its window is in front and the Mac is awake and
    /// unlocked. Leaving pauses a running practice; only timed modes count pauses while they're here.
    private func updatePresence() {
        model?.setPresent(wantsMeditationVisible && NSApp.isActive && window?.isKeyWindow == true && absences.isEmpty)
    }

    @objc private func absenceChanged(_ notification: Notification) {
        for (begins, ends) in Self.workspaceAbsences + [Self.screenLock] {
            if notification.name == begins { absences.insert(begins) }
            if notification.name == ends { absences.remove(begins) }
        }
        updatePresence()
        // Back at the Mac, practices finished on another device show in the menu bar at once.
        model?.accountController?.away = !absences.isEmpty
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let window, window.isKeyWindow else { return event }
        return routeKey(event)
    }

    private func routeKey(_ event: NSEvent) -> NSEvent? {
        // Sheets own Escape, Space and Return while entering practice or managing an account.
        if model.addingPractice || model.accountController?.showing == true { return event }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if modifiers.isEmpty && (typed == "s" || (event.keyCode == 1 && !typed.allSatisfy(\.isASCII))), model.canTogglePracticeUI {
            model.togglePracticeUI(isRepeat: event.isARepeat)
            return nil
        }
        if event.keyCode == 53 && modifiers.isEmpty {
            if !event.isARepeat { model.escape() }
            return nil
        }
        if event.keyCode == 49 && modifiers.isEmpty {
            // Space moves on; from a pause it resumes and moves on at once.
            if model.engine.phase == .running || model.engine.phase == .paused {
                model.nextStage(eventTime: event.timestamp, isRepeat: event.isARepeat)
                return nil
            }
            // Outside practice, Space belongs to the focused control or the scroll view, including
            // history's calendar, session disclosures, and backup menu. A question being asked ignores it.
            if model.engine.phase == .ready || model.engine.phase == .complete { return event }
            return nil
        }
        // ⌘Z goes back a step during practice; held down, it goes back only once. On setup and completion
        // it belongs to the focused control, and a finished practice stays finished.
        if modifiers == .command && !event.modifierFlags.contains(.shift) && Self.isZ(event) {
            switch model.engine.phase {
            case .running:
                model.previousStage(eventTime: event.timestamp, isRepeat: event.isARepeat)
                return nil
            case .paused, .confirming: return nil
            case .ready, .complete: return event
            }
        }
        return event
    }

    /// The Z this keyboard types, or the Z key's place where it types no Latin letters.
    private static func isZ(_ event: NSEvent) -> Bool {
        let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
        return typed == "z" || (event.keyCode == 6 && !typed.allSatisfy(\.isASCII))
    }

    private func observeLifecycle() {
        displayLayout = currentDisplayLayout
        let workspace = NSWorkspace.shared.notificationCenter
        for (begins, ends) in Self.workspaceAbsences {
            for name in [begins, ends] {
                workspace.addObserver(self, selector: #selector(absenceChanged(_:)), name: name, object: nil)
            }
        }
        for name in [Self.screenLock.begins, Self.screenLock.ends] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(absenceChanged(_:)),
                name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// A display change pauses as if the practitioner had been away, without changing whether they're here.
    private func pauseForAbsence() {
        model?.pause(reason: "Paused while you were away.", away: true)
    }

    private func logSmokeLifecycle(_ event: String) {
        guard CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--smoke-test-window") else { return }
        print("LIFECYCLE \(event)")
        fflush(stdout)
    }

    @objc private func screensChanged() {
        let next = currentDisplayLayout
        let displayChanged = next != displayLayout
        displayLayout = next
        guard let window, window.isVisible else { return }
        // Native full-screen entry also changes screen parameters when the menu bar/Dock hide.
        // Only a display, resolution, or scale change is an absence; entering practice is not.
        if displayChanged { pauseForAbsence() }
        // Keep an ordinary window's chosen size; only bring it back if its display went away.
        if fullScreenTransition == nil && !window.styleMask.contains(.fullScreen) && window.screen == nil,
           let screen = NSScreen.main {
            window.setFrame(screen.visibleFrame, display: true)
        }
        updateWindowContent()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyboardMonitor { NSEvent.removeMonitor(keyboardMonitor) }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    /// Practices run through a real SessionModel, as Space, End, Restart, and closing drive them, kept in a
    /// history file of their own in a temporary folder; the practitioner's history is never touched.
    private func verifyHistory() throws {
        let suiteName = "com.swadarshan.chakra.history-check"
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("swadarshan-history-check-\(UUID().uuidString)", isDirectory: true)
        let file = folder.appendingPathComponent("practice-history.json")
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: folder)
        }
        let probe = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .file(at: file))
        // These practices are timed; freestyle, the default, has a check of its own below.
        probe.setTimingMode(.perStep)
        func require(_ condition: Bool, _ name: String) throws {
            guard condition else {
                throw NSError(domain: "HistoryCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: name])
            }
            print("PASS \(name)")
        }
        func practice(cycles: Int) {
            probe.cyclesText = String(cycles)
            probe.minutesText = "0"
            probe.secondsText = "05"
            probe.begin()
        }
        /// Space through one whole cycle: the cycle card, then each step and the card before the next.
        func spinCycle() { for _ in 0..<10 { probe.nextStage() } }
        func onDisk() -> [PracticeRecord] {
            (try? PracticeHistory.read(Data(contentsOf: file)).history.records) ?? []
        }

        /// The practices kept with these cycles done, of these planned. Practices begun within the same
        /// second are ordered by id, so they're found by what they hold.
        func kept(_ cycles: Int, of planned: Int) -> Int {
            probe.history.records.filter { $0.cycles == cycles && $0.planned == planned }.count
        }
        try require(probe.history.isEmpty && !FileManager.default.fileExists(atPath: file.path), "A new history starts empty")
        let freshSuite = suiteName + ".fresh"
        defer { UserDefaults.standard.removePersistentDomain(forName: freshSuite) }
        let fresh = SessionModel(defaults: UserDefaults(suiteName: freshSuite)!, automaticTicks: false, store: .memory())
        try require(fresh.timingMode == .freestyle && fresh.configuration == (try? SessionConfiguration(cycles: 1, timing: .freestyle)),
                    "Setup opens in freestyle by default")
        // The display stays on from Begin until the practice ends, paused or not, while one is with it.
        try require(!fresh.keepsDisplayAwake, "The display may sleep on setup")
        fresh.begin()
        try require(fresh.keepsDisplayAwake, "The display stays on once a practice begins, from its first card")
        fresh.nextStage()
        fresh.pause()
        try require(fresh.engine.phase == .paused && fresh.keepsDisplayAwake, "The display stays on while paused")
        fresh.request(.end)
        try require(fresh.engine.phase == .confirming && fresh.keepsDisplayAwake, "The display stays on while End now asks first")
        fresh.cancelConfirmation()
        fresh.setPresent(false)
        try require(!fresh.keepsDisplayAwake, "Away from the practice, the display may sleep")
        fresh.setPresent(true)
        try require(fresh.engine.phase == .paused && fresh.keepsDisplayAwake, "Back with the paused practice, the display stays on again")
        fresh.request(.end)
        fresh.confirm()
        try require(fresh.engine.phase == .ready && !fresh.keepsDisplayAwake, "Once the practice ends, the display may sleep")
        let visibility = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .memory())
        visibility.setTimingMode(.perStep)
        func pressS(isRepeat: Bool = false, modifiers: NSEvent.ModifierFlags = []) {
            let previous: SessionModel? = model
            model = visibility
            defer { model = previous }
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: SessionModel.now, windowNumber: 0, context: nil, characters: "s",
                charactersIgnoringModifiers: "s", isARepeat: isRepeat, keyCode: 1)!
            _ = routeKey(event)
        }
        pressS()
        try require(visibility.showsPracticeUI, "S does not hide setup controls")
        visibility.cyclesText = "2"
        visibility.begin()
        pressS()
        try require(visibility.engine.isIntroducingCycle && visibility.practiceUIVisible && visibility.showsPracticeUI,
                    "S leaves the opening chakra and cycle number visible")
        visibility.nextStage()
        let transition = visibility.engine.transitionCount
        let remaining = visibility.engine.remainingSeconds
        pressS()
        pressS(isRepeat: true)
        try require(!visibility.practiceUIVisible && visibility.engine.phase == .running
                    && visibility.engine.transitionCount == transition && visibility.engine.remainingSeconds == remaining,
                    "Hiding UI and a held S leave the running timer and cycle unchanged")
        visibility.nextStage()
        pressS()
        try require(visibility.engine.isIntroducingStage && visibility.practiceUIVisible && !visibility.showsPracticeUI,
                    "The dial card stays visible and ignores S without changing the step preference")
        visibility.nextStage()
        try require(!visibility.practiceUIVisible, "The next artwork step restores the hidden-UI choice")
        for _ in 0..<7 { visibility.nextStage() }
        pressS()
        try require(visibility.engine.isIntroducingCycle && visibility.engine.currentCycle == 2
                    && visibility.practiceUIVisible && !visibility.showsPracticeUI,
                    "Cycle 2 and its chakra stay visible after completing hidden steps, including when S is pressed")
        visibility.nextStage()
        try require(!visibility.practiceUIVisible, "Cycle 2's first artwork step restores the hidden-UI choice")
        visibility.pause()
        try require(visibility.practiceUIVisible && !visibility.showsPracticeUI, "Pause reveals controls without losing the hidden-UI choice")
        visibility.resume()
        try require(!visibility.practiceUIVisible, "Resuming returns to the artwork without overlays")
        pressS()
        try require(visibility.practiceUIVisible, "Pressing S again restores the UI")
        pressS()
        visibility.request(.restart)
        try require(visibility.practiceUIVisible, "Confirmations remain visible with UI hidden")
        visibility.confirm()
        try require(visibility.showsPracticeUI, "Restart begins with visible controls")
        visibility.close()
        practice(cycles: 1)
        spinCycle()
        let first = probe.history.records.first
        try require(probe.engine.phase == .complete && probe.history.records.count == 1 && first?.cycles == 1
                    && first?.planned == 1 && first?.device == "mac", "A completed cycle is kept")
        try require(onDisk() == probe.history.records, "and written to the history file")
        try require(first?.cycleSteps?.count == 1 && first?.cycleSteps?.first?.count == 5
                    && first?.cycleSteps?.first == first?.steps && first?.cycleRows == first?.cycleSteps,
                    "with each cycle's time in each step, for the history's table")
        try require(probe.insights.todayTotals.practices == 1 && probe.insights.todayTotals.cycles == 1
                    && probe.insights.currentStreak == 1, "The completion screen's journey counts it")
        try require(probe.insights.lifetime.title(.cycles) == "1 cycle" && probe.insights.months.title(.cycles) == "Your first month"
                    && probe.insights.year().last?.totals.cycles == 1 && probe.insights.stepTrend.cycles == [1]
                    && probe.insights.sittings.totals.reduce(0) { $0 + $1.cycles } == 1,
                    "So do its running totals, its year, its steps over time, and its parts of the day")
        try require(first.map { [$0.id] } == probe.history.records(on: probe.insights.today).map(\.id)
                    && probe.finishedPracticeID == first?.id, "Completion lists it among today's practices, marked as this one")
        probe.backToHome()
        practice(cycles: 2)
        spinCycle()
        probe.request(.end)
        probe.confirm()
        try require(probe.engine.phase == .ready && probe.history.records.count == 2 && kept(1, of: 2) == 1,
                    "An ended practice is kept with the cycles done")
        practice(cycles: 3)
        spinCycle()
        probe.close()
        try require(probe.history.records.count == 3 && kept(1, of: 3) == 1, "Closing the window keeps the practice so far")
        practice(cycles: 2)
        spinCycle()
        probe.request(.restart)
        probe.confirm()
        try require(probe.engine.phase == .running && probe.history.records.count == 4 && kept(1, of: 2) == 2,
                    "Restarting keeps the practice it ends, and begins another")
        probe.nextStage()
        probe.close()
        try require(probe.history.records.count == 4, "A practice with no completed cycles is not kept")
        try require(Set(onDisk().map(\.id)).count == 4 && PracticeStore.file(at: file).initial == probe.history,
                    "Each practice is on disk once, and reads back the same")

        // Going back a step lets go of what both steps had practiced. A practice kept for its whole cycle
        // has no completed cycles once it goes back into the cycle: it leaves the history, and
        // returns under the same entry when the cycle is complete again.
        let earlier = Set(probe.history.records.map(\.id))
        practice(cycles: 2)
        spinCycle()
        let entry = probe.history.records.map(\.id).first { !earlier.contains($0) }
        try require(entry != nil && probe.history.records.count == 5 && probe.engine.isIntroducingCycle,
                    "A practice is kept as its first cycle completes")
        probe.previousStage()
        try require(probe.engine.completedCycles == 0 && probe.engine.stageIndex == 4 && !probe.engine.isIntroducing
                    && probe.history.records.count == 4 && onDisk().count == 4,
                    "Going back from the next cycle's card undoes that cycle, and the practice leaves the history")
        probe.nextStage()
        try require(probe.history.records.count == 5 && probe.history.records.contains { $0.id == entry }
                    && onDisk().count == 5 && kept(1, of: 2) == 3,
                    "Completing the cycle again keeps the practice once more, under the same entry")
        probe.previousStage()
        probe.close()
        try require(probe.history.records.count == 4 && onDisk().count == 4 && Set(probe.history.records.map(\.id)) == earlier,
                    "Closing after going back keeps nothing of a practice with no completed cycles")

        try require(probe.insights.todayTotals.practices == 4 && probe.insights.todayTotals.cycles == 4,
                    "Setup's today counts every practice and cycle kept today")
        try require(probe.cyclesToday == 4, "The menu bar counts the same cycles today")
        // The same history on a window left open past midnight.
        var tonight = Date()
        let overnight = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .memory(probe.history), clock: { tonight })
        try require(overnight.insights.todayTotals.cycles == 4, "A window open before midnight shows the day so far")
        tonight = tonight.addingTimeInterval(86_400)
        overnight.beginNewDayIfNeeded()
        try require(overnight.cyclesToday == 0 && overnight.insights.todayTotals.practices == 0
                    && overnight.insights.series(.sevenDays).cycles.suffix(2) == [4, 0],
                    "Left open past midnight, it turns to the new day, and yesterday keeps its cycles")
        probe.showJourney()
        try require(probe.journeyRequested, "Setup can be taken down to the journey")
        probe.journeyRequested = false
        practice(cycles: 1)
        probe.showJourney()
        try require(!probe.journeyRequested, "but not during a practice")
        probe.close()

        let kept = probe.history.records[0]
        let other = PracticeRecord(id: "from-the-web", start: PracticeTime("2026-11-17T06:00:00+05:30")!, seconds: 900,
                                   cycles: 3, planned: 3, timing: .total, steps: nil, device: "web")!
        let backup = folder.appendingPathComponent("backup.json")
        try PracticeHistory([kept, other]).document(exported: PracticeTime(Date())).write(to: backup)
        probe.importHistory(from: backup)
        try require(probe.history.records.count == 5 && probe.backupMessage == "Added 1 practice from “backup.json”. 1 was already here.",
                    "Import adds what's new and says so")
        try require(onDisk().count == 5, "and keeps it")
        try Data("{\"format\": \"something-else\"}".utf8).write(to: backup)
        probe.importHistory(from: backup)
        try require(probe.history.records.count == 5 && probe.backupMessage == "“backup.json” isn't a Swadarshan Chakra backup.",
                    "A file that isn't a backup changes nothing")

        let previousWeek = probe.insights.last7
        let previousCount = probe.insights.last7Cycles
        let manual = try probe.addPractice(start: probe.currentDate.addingTimeInterval(-10), cycles: 3, seconds: 600)
        try require(manual.manual && manual.steps == nil && manual.averageSecondsPerStep == 40,
                    "Practice elsewhere records completed cycles and their average, without inventing form times")
        try require(probe.engine.phase == .ready && onDisk() == probe.history.records
                    && PracticeStore.file(at: file).initial.records.contains(manual),
                    "A manual practice persists and reloads without starting the timer")
        try require(probe.insights.last7 == previousWeek + 600 && probe.insights.last7Cycles == previousCount + 3,
                    "Manual practice contributes its completed cycles to the weekly cycle average")
        let old = try probe.addPractice(start: probe.currentDate.addingTimeInterval(-10 * 86_400), cycles: 2, seconds: 900)
        try require(probe.history.records(on: old.day).contains(old) && probe.insights.last7Cycles == previousCount + 3,
                    "Backdated practice belongs to its own day and stays outside this week's average")
        try PracticeHistory([manual, old]).document().write(to: backup)
        probe.importHistory(from: backup)
        try require(probe.history.records.count == 7 && onDisk().count == 7,
                    "Importing a manual practice backup again does not duplicate entries")
        // The backdated practice, timed on the web as well as added here by hand: the same sitting.
        let timedThere = PracticeRecord(id: "timed-on-the-web", start: PracticeTime(probe.currentDate.addingTimeInterval(-10 * 86_400 + 120))!,
                                        seconds: 600, cycles: 2, planned: 2, timing: .perStep, steps: [120, 120, 120, 120, 120], device: "web")!
        try PracticeHistory([old, timedThere]).document().write(to: backup)
        probe.importHistory(from: backup)
        try require(probe.history.records.count == 7 && onDisk().count == 7 && probe.backupMessage
                    == "Nothing was added from “backup.json”. 1 was already here. 1 overlaps a practice already here and was left out.",
                    "Import leaves out a practice that overlaps one already here, so a sitting isn't counted twice")
        func rejects(_ name: String, action: () throws -> PracticeRecord) throws {
            var rejected = false
            do { _ = try action() } catch is SessionModel.AddPracticeError { rejected = true }
            try require(rejected, name)
        }
        try rejects("Future manual practice dates are rejected") {
            try probe.addPractice(start: probe.currentDate.addingTimeInterval(3600), cycles: 1, seconds: 60)
        }
        try rejects("Zero cycles are rejected") { try probe.addPractice(start: probe.currentDate, cycles: 0, seconds: 60) }
        try rejects("Zero practice time is rejected") { try probe.addPractice(start: probe.currentDate, cycles: 1, seconds: 0) }
        practice(cycles: 1)
        try rejects("Manual entry cannot interrupt an active practice") {
            try probe.addPractice(start: probe.currentDate, cycles: 1, seconds: 60)
        }
        probe.close()
        probe.addingPractice = true
        probe.begin()
        try require(probe.engine.phase == .ready, "The manual entry sheet prevents starting the timer underneath it")
        probe.addingPractice = false
        let blockedFile = folder.appendingPathComponent("blocked-parent")
        try Data("a file, not a directory".utf8).write(to: blockedFile)
        let unwritable = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false,
                                      store: .file(at: blockedFile.appendingPathComponent("history.json")))
        try rejects("A failed manual save reports an error") {
            try unwritable.addPractice(start: unwritable.currentDate, cycles: 1, seconds: 60)
        }
        try require(unwritable.history.isEmpty && onDisk().count == 7, "A failed save changes neither totals nor the existing history")
        unwritable.setTimingMode(.freestyle)
        unwritable.cyclesText = "1"
        unwritable.begin()
        for _ in 0..<10 { unwritable.nextStage() }
        unwritable.redo()
        try require(unwritable.engine.phase == .complete && unwritable.hasUnsavedHistory,
                    "Redo waits while the practice before it can't be saved, as Begin does")

        // Redo: from a finished practice straight into another with the same cycles and time.
        for mode in [TimingMode.perStep, .total, .freestyle] {
            let again = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .memory())
            again.setFreestyleCycles(false)
            again.cyclesText = "2"
            again.setTimingMode(mode)
            again.minutesText = "10"
            again.secondsText = "00"
            var begun = 0
            again.didBeginSession = { begun += 1 }
            again.redo()
            try require(again.engine.phase == .ready && begun == 0, "\(mode): there is nothing to redo on setup")
            again.begin()
            let plan = again.engine.configuration
            again.nextStage()
            again.togglePracticeUI()
            again.redo()
            try require(again.engine.stageIndex == 0 && !again.engine.isIntroducing && begun == 1, "\(mode): nor during a practice")
            again.endAfterCurrentCycle()
            for _ in 0..<9 { again.nextStage() }
            try require(again.engine.phase == .complete && again.engine.completedCycles == 1, "\(mode): a practice of two cycles, ended after one")
            again.redo()
            try require(again.engine.isIntroducingCycle && again.engine.currentCycle == 1 && again.engine.configuration == plan
                        && again.engine.endingAfterCycle == nil && again.engine.activeSeconds == 0 && again.showsPracticeUI && begun == 2,
                        "\(mode): Redo opens the first cycle's card again, with the same two cycles and time, its text shown")
            for _ in 0..<20 { again.nextStage() }
            try require(again.engine.phase == .complete && again.history.records.map(\.cycles).sorted() == [1, 2]
                        && again.history.records.allSatisfy { $0.planned == 2 && $0.timing == mode }
                        && again.history.records.first { $0.id == again.finishedPracticeID }?.cycles == 2,
                        "\(mode): both practices are kept, the second marked as this one")
            again.backToHome()
            try require(again.engine.phase == .ready && again.configuration == plan, "\(mode): and setup still holds the same settings")
        }

        for mode in [TimingMode.perStep, .total, .freestyle] {
            let endingFile = folder.appendingPathComponent("ending-\(mode.rawValue).json")
            let ending = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false,
                                      store: .file(at: endingFile))
            ending.cyclesText = "3"
            ending.setTimingMode(mode)
            ending.minutesText = "1"
            ending.secondsText = "00"
            ending.begin()
            for _ in 0..<13 { ending.nextStage() }
            ending.pause()
            let step = ending.engine.stageIndex
            let remaining = ending.engine.remainingSeconds
            let plan = ending.engine.configuration
            ending.endAfterCurrentCycle()
            try require(ending.engine.phase == .running && ending.engine.stageIndex == step
                        && ending.engine.remainingSeconds == remaining && ending.engine.endingAfterCycle == 2,
                        "\(mode): scheduling an end from pause resumes the same step")
            for _ in 0..<10 { ending.nextStage() }
            let record = ending.history.records.first
            try require(ending.engine.phase == .complete && ending.engine.completedCycles == 2
                        && ending.engine.stepSeconds.count == 2 && ending.engine.configuration == plan,
                        "\(mode): two of three cycles finish without opening the third")
            try require(ending.history.records.count == 1 && record?.cycles == 2 && record?.planned == 3
                        && ending.finishedPracticeID == record?.id
                        && PracticeStore.file(at: endingFile).initial == ending.history,
                        "\(mode): early completion is saved once and reloads with the original plan")
            ending.backToHome()
            ending.begin()
            try require(ending.engine.endingAfterCycle == nil, "\(mode): a new practice clears the scheduled end")
            ending.nextStage()
            ending.request(.end)
            ending.confirm()
            try require(ending.history.records.count == 1 && ending.finishedPracticeID == nil,
                        "\(mode): ending the first incomplete cycle adds no history entry")
            ending.begin()
            for _ in 0..<10 { ending.nextStage() }
            let checkpoint = ending.history
            for _ in 0..<3 { ending.nextStage() }
            ending.request(.end)
            ending.confirm()
            try require(ending.history == checkpoint && PracticeStore.file(at: endingFile).initial == checkpoint,
                        "\(mode): ending mid-cycle leaves only the completed-cycle checkpoint on disk")
        }

        // Freestyle cycles: one after another until the practitioner ends them, kept with those completed.
        for mode in [TimingMode.perStep, .freestyle] {
            let openFile = folder.appendingPathComponent("open-\(mode.rawValue).json")
            let open = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .file(at: openFile))
            open.setFreestyleCycles(false)
            open.cyclesText = "3"
            open.setTimingMode(.total)
            open.minutesText = "10"
            open.secondsText = "00"
            open.setFreestyleCycles(true)
            open.setTimingMode(.total)
            try require(open.timingMode == .perStep && open.minutesText == "0" && open.secondsText == "40"
                        && open.configuration?.isOpenEnded == true && open.configuration?.secondsPerStage == 40,
                        "\(mode): freestyle cycles take a total as the same pace per step, and offer no total")
            open.setTimingMode(mode)
            open.cyclesText = "0"
            try require(open.cyclesValid && open.configuration?.isOpenEnded == true, "\(mode): the number waiting in its field doesn't matter")
            open.cyclesText = "3"
            open.begin()
            for _ in 0..<20 { open.nextStage() }
            try require(open.engine.phase == .running && open.engine.isIntroducingCycle && open.cycleTitle == "Cycle 3"
                        && open.engine.cyclesCompleted == "2 cycles completed"
                        && open.history.records.map { [$0.cycles, $0.planned] } == [[2, 2]],
                        "\(mode): freestyle cycles go on, kept as they complete")
            open.endBetweenCycles()
            try require(open.engine.phase == .complete && open.engine.completedCycles == 2 && open.engine.stepSeconds.count == 2
                        && open.history.records.map { [$0.cycles, $0.planned] } == [[2, 2]] && open.history.records[0].completed
                        && open.finishedPracticeID == open.history.records[0].id && PracticeStore.file(at: openFile).initial == open.history,
                        "\(mode): End now, on the card that opens another cycle, finishes with the two completed")
            let openPlan = open.engine.configuration
            open.redo()
            try require(open.engine.isIntroducingCycle && open.cycleTitle == "Cycle 1" && open.engine.configuration == openPlan,
                        "\(mode): Redo begins freestyle cycles again, with no number")
            open.close()
            open.begin()
            for _ in 0..<13 { open.nextStage() }
            open.endAfterCurrentCycle()
            open.cancelCycleEnd()
            for _ in 0..<10 { open.nextStage() }
            try require(open.engine.phase == .running && open.engine.completedCycles == 2, "\(mode): a cancelled end goes on to another cycle")
            open.pause()
            open.endAfterCurrentCycle()
            for _ in 0..<10 { open.nextStage() }
            try require(open.engine.phase == .complete && open.engine.completedCycles == 3
                        && open.history.records.map(\.cycles).sorted() == [2, 3] && open.history.records.allSatisfy(\.completed),
                        "\(mode): End after this cycle finishes it, and is no early end")
            let reopened = SessionModel(defaults: UserDefaults(suiteName: suiteName)!, automaticTicks: false, store: .memory())
            try require(reopened.freestyleCycles && reopened.timingMode == mode && reopened.cyclesText == "3" && reopened.secondsText == "40",
                        "\(mode): setup opens with freestyle cycles again, and the number last entered")
            reopened.setFreestyleCycles(false)
            try require(reopened.configuration?.cycles == 3, "\(mode): choosing a number brings it back")
        }
        try Data("not json".utf8).write(to: file)
        let reopened = PracticeStore.file(at: file)
        let setAside = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .contains { $0.hasPrefix("practice-history (unreadable") } == true
        try require(reopened.initial.isEmpty && setAside, "An unreadable history file is set aside, not written over")
    }

    /// Native integration checks without Accessibility permissions. The long timer probe uses a
    /// separate model so the user can switch apps while it runs; actual focus safeguards stay on.
    private func verifyLiveTimer() async throws {
        let suiteName = "com.swadarshan.chakra.timer-check"
        let probe = SessionModel(defaults: UserDefaults(suiteName: suiteName)!)
        probe.setTimingMode(.perStep)
        // The probe's screens, in a window of their own off screen, so the step bar runs live as well.
        let screens = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1024, height: 640),
                               styleMask: .borderless, backing: .buffered, defer: false)
        screens.isReleasedWhenClosed = false
        screens.contentView = NSHostingView(rootView: MeditationView(model: probe, artwork: artwork))
        screens.orderFront(nil)
        probe.windowVisible = true
        defer {
            probe.pause()
            screens.close()
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        func failure(_ code: Int, _ message: String) -> NSError {
            NSError(domain: "TimerCheck", code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        /// Polls while the main run loop keeps delivering the live timer; returns the seconds waited.
        func wait(upTo limit: TimeInterval, until condition: () -> Bool) async throws -> TimeInterval {
            let start = SessionModel.now
            while !condition() {
                if SessionModel.now - start > limit { break }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            return SessionModel.now - start
        }
        // On setup, the header's chakra turns once a minute and the one in the circle, the larger, four times.
        func chakras(in view: NSView) -> [TurningImageView] {
            view.subviews.reduce((view as? TurningImageView).map { [$0] } ?? []) { $0 + chakras(in: $1) }
        }
        if let host = screens.contentView, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            try await Task.sleep(nanoseconds: 500_000_000)
            let views = chakras(in: host).sorted { $0.bounds.width < $1.bounds.width }
            let firstTime = SessionModel.now, first = views.map(\.shownTurn)
            try await Task.sleep(nanoseconds: 1_000_000_000)
            let seconds = SessionModel.now - firstTime
            let speeds = zip(first, views.map(\.shownTurn)).map { from, to in from.flatMap { from in to.map { ($0 - from) / seconds } } ?? 0 }
            guard speeds.count == 2, abs(speeds[0] - 6) < 0.6, abs(speeds[1] - 24) < 2.4 else {
                throw failure(9, "Setup's chakras did not turn at 6 and 24 degrees a second (\(speeds))")
            }
            probe.windowVisible = false
            try await Task.sleep(nanoseconds: 200_000_000)
            guard views.allSatisfy({ $0.shownTurn == nil }) else { throw failure(9, "Setup's chakras turn out of sight") }
            probe.windowVisible = true
            print("PASS Setup's two chakras turn clockwise, once a minute and once every fifteen seconds, only while in sight")
        }
        probe.cyclesText = "1"
        probe.minutesText = "0"
        probe.secondsText = "12"
        probe.begin()
        guard probe.engine.isIntroducingCycle && probe.engine.currentCycle == 1 else {
            throw failure(1, "Practice did not open with the Cycle 1 card")
        }
        print("PASS Practice opens with the Cycle 1 card")
        let card = try await wait(upTo: 5) { !probe.engine.isIntroducingCycle }
        guard card >= 2.9 && card < 3.6, probe.engine.isIntroducingStage, probe.engine.stageIndex == 0 else {
            throw failure(2, "The cycle card did not last three seconds before the first step's own card (\(card) s)")
        }
        print("PASS The cycle card lasts three seconds, then the first step's card shows the cycle of ages")
        let firstCard = try await wait(upTo: 5) { !probe.engine.isIntroducing }
        guard firstCard >= 2.9 && firstCard < 3.6, probe.engine.phase == .running, probe.engine.stageIndex == 0,
              probe.engine.remainingSeconds > 11.7 else {
            throw failure(2, "The first step's card did not last three seconds before a full first step (\(firstCard) s)")
        }
        print("PASS That card lasts three seconds, then the first step starts with its full time")
        let step = try await wait(upTo: 14) { probe.engine.stageIndex != 0 }
        guard step >= 11.7 && step < 12.6, probe.engine.isIntroducingStage, probe.engine.stageIndex == 1,
              probe.engine.completedCycles == 0 else {
            throw failure(3, "Live timer did not advance exactly one stage after 12 seconds (\(step) s)")
        }
        print("PASS Live timer advances exactly one stage after 12 seconds, to the card that turns the dial")
        let turn = try await wait(upTo: 5) { !probe.engine.isIntroducingStage }
        guard turn >= 2.9 && turn < 3.6, probe.engine.phase == .running, probe.engine.stageIndex == 1,
              probe.engine.remainingSeconds > 11.5 && probe.engine.remainingSeconds <= 12 else {
            throw failure(4, "The card between steps did not last three seconds before a fresh full countdown (\(turn) s)")
        }
        print("PASS The card between steps lasts three seconds, then the second step starts with its full time")
        // Let the step screen come in after the card.
        try await Task.sleep(nanoseconds: 200_000_000)

        func stepMeter(in view: NSView) -> StepMeterView? {
            if let found = view as? StepMeterView { return found }
            for subview in view.subviews { if let found = stepMeter(in: subview) { return found } }
            return nil
        }
        guard let host = screens.contentView, let meter = stepMeter(in: host) else {
            throw failure(5, "The step screen has no bar along its bottom edge")
        }
        let firstTime = SessionModel.now, first = meter.shownFraction
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let laterTime = SessionModel.now, later = meter.shownFraction
        // Per second, the bar should lose one step's worth of its length divided by the step's seconds.
        let rate = (first - later) / (laterTime - firstTime) * probe.engine.configuration.secondsPerStage
        guard first > 0.95, abs(rate - 1) < 0.05, abs(later - (1 - probe.engine.progress)) < 0.03 else {
            throw failure(5, "The step bar did not empty with the live timer (from \(first) to \(later), rate \(rate))")
        }
        probe.pause()
        try await Task.sleep(nanoseconds: 300_000_000)
        let held = meter.shownFraction
        try await Task.sleep(nanoseconds: 500_000_000)
        guard held == meter.shownFraction, abs(held - (1 - probe.engine.progress)) < 0.001 else {
            throw failure(6, "The step bar did not hold still while paused")
        }
        print("PASS The step bar empties with the live timer and holds still while paused")

        // The halves of the screen, clicked as a pointer would, starting from the pause above: the left
        // one waits, the right one resumes and moves on, then the left goes back and the right moves on.
        func click(across fraction: CGFloat) async throws {
            let point = NSPoint(x: screens.frame.width * fraction, y: screens.frame.height * 0.55)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: SessionModel.now,
                                                     windowNumber: screens.windowNumber, context: nil, eventNumber: 0,
                                                     clickCount: 1, pressure: 1) else { continue }
                screens.sendEvent(event)
            }
            try await Task.sleep(nanoseconds: 700_000_000)
        }
        let onStep = probe.engine.stageIndex
        try await click(across: 0.25)
        guard probe.engine.phase == .paused, probe.engine.stageIndex == onStep else {
            throw failure(7, "A click on the left half of a paused step changed the practice")
        }
        try await click(across: 0.75)
        guard probe.engine.phase == .running, probe.engine.stageIndex == onStep + 1, probe.engine.isIntroducingStage else {
            throw failure(8, "A click on the right half of a paused step did not resume and move on to the next step's card")
        }
        try await click(across: 0.25)
        guard probe.engine.phase == .running, probe.engine.stageIndex == onStep, !probe.engine.isIntroducing else {
            throw failure(9, "A click on the left half of that card did not go back to the step before")
        }
        try await click(across: 0.75)
        guard probe.engine.stageIndex == onStep + 1, probe.engine.isIntroducingStage else {
            throw failure(10, "A click on the right half of a step did not move on")
        }
        print("PASS Clicks: the right half resumes from a pause and moves on; the left goes back")

        // To the end, then ⌘R on the finished screen's own button.
        for _ in 0..<9 where probe.engine.phase == .running { probe.nextStage() }
        try await Task.sleep(nanoseconds: 700_000_000)
        guard probe.engine.phase == .complete, let press = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: SessionModel.now, windowNumber: screens.windowNumber, context: nil, characters: "r",
            charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15) else {
            throw failure(11, "The practice did not finish")
        }
        let plan = probe.engine.configuration
        guard screens.performKeyEquivalent(with: press), probe.engine.isIntroducingCycle, probe.engine.configuration == plan else {
            throw failure(12, "⌘R on the finished screen did not begin the same practice again")
        }
        print("PASS Redo this session (⌘R) begins the same practice again")
    }

    private func runSmokeTest() {
        Task { @MainActor in
            func require(_ condition: Bool, _ name: String) throws {
                if !condition { throw NSError(domain: "SmokeTest", code: 1, userInfo: [NSLocalizedDescriptionKey: name]) }
                print("PASS \(name)")
                fflush(stdout)
            }
            func settle(_ milliseconds: UInt64 = 150) async throws {
                try await Task.sleep(nanoseconds: milliseconds * 1_000_000)
            }
            @MainActor func awaitFullScreen() async throws {
                for _ in 0..<60 {
                    if window?.isKeyWindow == true, window?.styleMask.contains(.fullScreen) == true,
                       fullScreenTransition == nil { return }
                    try await settle(100)
                }
                throw NSError(domain: "SmokeTest", code: 2, userInfo: [NSLocalizedDescriptionKey:
                    "Native full-screen entry timed out (active=\(NSApp.isActive), key=\(window?.isKeyWindow == true), fullScreen=\(window?.styleMask.contains(.fullScreen) == true))"])
            }
            @MainActor func awaitWindowed() async throws {
                for _ in 0..<60 {
                    if window?.isKeyWindow == true, NSApp.isActive, window?.styleMask.contains(.fullScreen) == false,
                       fullScreenTransition == nil, !fullScreenOnSessionStart, !returnToWindowAfterSession { return }
                    try await settle(100)
                }
                throw NSError(domain: "SmokeTest", code: 4, userInfo: [NSLocalizedDescriptionKey: "Leaving full screen timed out"])
            }
            @MainActor func awaitHidden() async throws {
                for _ in 0..<60 {
                    if window?.isVisible == false && fullScreenTransition == nil {
                        // Let the accessory-policy activation change finish before simulating a reopen.
                        try await settle(400)
                        return
                    }
                    try await settle(100)
                }
                throw NSError(domain: "SmokeTest", code: 3, userInfo: [NSLocalizedDescriptionKey: "Native full-screen close timed out"])
            }
            @MainActor func key(_ code: UInt16, _ characters: String, repeatKey: Bool = false, modifiers: NSEvent.ModifierFlags = [], posted: Bool = false) {
                guard let window = self.window,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                          timestamp: SessionModel.now, windowNumber: window.windowNumber, context: nil,
                          characters: characters, charactersIgnoringModifiers: characters, isARepeat: repeatKey, keyCode: code) else { return }
                if posted { NSApp.postEvent(event, atStart: false) }
                else { _ = routeKey(event) }
            }
            do {
                try await awaitWindowed()
                try await settle(800)
                try require(model.opensInFullScreen && model.engine.phase == .ready
                            && window?.styleMask.contains(.fullScreen) == false,
                            "Launch opens setup in a window even with session full screen enabled")
                let windowedFrame = window?.frame
                model.cyclesText = "1"
                model.setTimingMode(.perStep)
                model.minutesText = "1"
                model.secondsText = "00"
                model.begin()
                try await awaitFullScreen()
                try require(model.engine.phase == .running && model.engine.currentCycle == 1,
                            "Begin enters full screen with the practice running (phase=\(model.engine.phase), introduction=\(model.engine.introductionRemaining), present=\(model.engine.isPresent))")
                try await settle(400)
                print("Full-screen state: active=\(NSApp.isActive), appOptions=\(NSApp.presentationOptions.rawValue), systemOptions=\(NSApp.currentSystemPresentationOptions.rawValue), menuVisible=\(NSMenu.menuBarVisible())")
                try require(window?.isKeyWindow == true, "Full-screen window becomes key")
                try require(window?.styleMask.contains(.fullScreen) == true && NSApp.currentSystemPresentationOptions.contains(.fullScreen),
                            "Window enters native macOS full-screen mode")
                // In native full screen, currentSystemPresentationOptions reports .fullScreen
                // without the auto-hide bits. Check the menu's actual visibility instead.
                try require(!NSMenu.menuBarVisible(), "macOS menu bar is hidden in the full-screen Space")
                try require(NSApp.presentationOptions.contains(.autoHideDock), "Full-screen presentation auto-hides the Dock")
                if let window, let screen = window.screen {
                    try require(window.frame.width == screen.frame.width && window.frame.height >= screen.visibleFrame.height,
                                "Full-screen window fills the display's usable area")
                }
                try require(window?.standardWindowButton(.zoomButton)?.isHidden == false,
                            "The window keeps its standard full-screen button")
                // The green button, View ▸ Exit Full Screen, and ⌃⌘F all send toggleFullScreen.
                window?.toggleFullScreen(nil)
                try await awaitWindowed()
                try require(wantsMeditationVisible && window?.isKeyWindow == true,
                            "Leaving full screen keeps meditation open in an ordinary window")
                try require(window?.frame == windowedFrame, "Leaving full screen restores the setup window's size and position")
                window?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                try await settle(800)
                try require(window?.styleMask.contains(.fullScreen) == false,
                            "Focus changes do not force full screen back")
                model.pause()
                model.resume()
                model.request(.restart)
                model.confirm()
                showMeditation()
                try await settle(800)
                try require(model.engine.phase == .running && window?.styleMask.contains(.fullScreen) == false,
                            "Resume, Restart, and bringing a practice forward respect a manual full-screen exit")
                window?.toggleFullScreen(nil)
                try await awaitFullScreen()
                model.opensInFullScreen = false
                model.close()
                try await awaitHidden()
                showMeditation()
                try await awaitWindowed()
                model.begin()
                try await settle(800)
                try require(model.engine.phase == .running && window?.styleMask.contains(.fullScreen) == false,
                            "With session full screen unticked, Begin keeps the practice in its window (phase=\(model.engine.phase), active=\(NSApp.isActive), key=\(window?.isKeyWindow == true))")
                for _ in 0..<10 { model.nextStage() }
                try await awaitWindowed()
                try require(model.engine.phase == .complete && !returnToWindowAfterSession,
                            "A windowed practice also finishes in its window")
                model.close()
                try await awaitHidden()
                model.opensInFullScreen = true
                statusItem.button?.performClick(nil)
                try await awaitWindowed()
                try await settle(400)
                try require(model.engine.phase == .ready && window?.styleMask.contains(.fullScreen) == false,
                            "The menu bar opens setup in a window with session full screen ticked")

                model.begin()
                try await awaitFullScreen()
                for _ in 0..<10 { model.nextStage() }
                try await awaitWindowed()
                try require(model.engine.phase == .complete && window?.frame == windowedFrame,
                            "Finishing a full-screen session restores the original window and shows completion")
                model.backToHome()
                model.cyclesText = "3"
                model.begin()
                try await awaitFullScreen()
                model.endAfterCurrentCycle()
                for _ in 0..<10 { model.nextStage() }
                try await awaitWindowed()
                try require(model.engine.phase == .complete && model.engine.completedCycles == 1,
                            "End after this cycle returns to the original window")
                model.backToHome()
                model.begin()
                try await awaitFullScreen()
                model.request(.end)
                model.confirm()
                try await awaitWindowed()
                try require(model.engine.phase == .ready,
                            "End now returns to the original window")
                model.backToHome()
                model.cyclesText = "1"
                window?.toggleFullScreen(nil)
                try await awaitFullScreen()
                model.begin()
                for _ in 0..<10 { model.nextStage() }
                try await settle(400)
                try require(model.engine.phase == .complete && window?.styleMask.contains(.fullScreen) == true,
                            "A session begun from an already-fullscreen window preserves that mode")
                model.backToHome()
                window?.toggleFullScreen(nil)
                try await awaitWindowed()

                // A close before the queued entry runs must not create a fullscreen setup window later.
                model.begin()
                model.close()
                try await awaitHidden()
                showMeditation()
                try await awaitWindowed()
                try require(model.engine.phase == .ready && !fullScreenOnSessionStart && !returnToWindowAfterSession,
                            "Closing before full-screen entry cancels both pending presentation requests")
                if CommandLine.arguments.contains("--smoke-test-window") {
                    model.close()
                    try await awaitHidden()
                    print("Native window lifecycle smoke test passed.")
                    UserDefaults.standard.removePersistentDomain(forName: "com.swadarshan.chakra.smoke")
                    quitting = true
                    NSApp.terminate(nil)
                    return
                }
                // Setup passes Space to its focused control; check the router without activating
                // whichever button SwiftUI has focused after the preceding reopen.
                key(49, " ")
                try await settle()
                try require(model.engine.phase == .ready, "Space does not start setup")
                model.cyclesText = "0"
                model.begin()
                try require(model.engine.phase == .ready, "Invalid setup cannot begin")
                model.cyclesText = "1"
                model.minutesText = "0"
                model.secondsText = "00"
                model.begin()
                try require(model.engine.phase == .ready && !model.durationValid, "A zero-length step cannot begin")
                model.secondsText = "60"
                model.begin()
                try require(model.engine.phase == .ready && !model.secondsValid, "Seconds outside 0–59 are rejected")
                try await settle(400)
                try require(!fullScreenOnSessionStart && window?.styleMask.contains(.fullScreen) == false,
                            "Invalid Begin attempts never request full screen")
                model.minutesText = "1"
                model.secondsText = "00"
                key(36, "\r", posted: true)
                try await awaitFullScreen()
                try require(model.engine.phase == .running, "Return activates Begin")
                try require(model.engine.isIntroducingCycle && model.engine.currentCycle == 1,
                            "Practice opens with the Cycle 1 card")
                try require(model.engine.configuration.secondsPerStage == 60 && model.engine.configuration.plannedSeconds == 300,
                            "One minute per step produces a five-minute cycle")
                model.pause()
                model.backToHome()
                try await awaitWindowed()
                model.cyclesText = "3"
                model.setTimingMode(.total)
                try require(model.minutesText == "15" && model.secondsText == "00",
                            "Switching to total time keeps the same practice")
                model.minutesText = "10"
                model.begin()
                try await awaitFullScreen()
                try require(model.engine.configuration.secondsPerStage == 40 && model.engine.configuration.plannedSeconds == 600,
                            "Ten minutes for three cycles gives each step 40 seconds")
                model.pause()
                model.backToHome()
                try await awaitWindowed()
                model.setTimingMode(.perStep)
                try require(model.minutesText == "0" && model.secondsText == "40", "Switching back shows 40 seconds per step")
                model.setTimingMode(.freestyle)
                model.begin()
                try await awaitFullScreen()
                try require(model.engine.phase == .running && !model.engine.configuration.isTimed,
                            "Freestyle begins a practice with no timer")
                model.pause()
                model.backToHome()
                try await awaitWindowed()
                model.setTimingMode(.perStep)
                try require(model.minutesText == "0" && model.secondsText == "40",
                            "Choosing a timer after freestyle brings the same time back")
                model.minutesText = "1"
                model.secondsText = "00"
                model.cyclesText = "2"
                model.begin()
                try await awaitFullScreen()
                key(49, " ")
                try await settle()
                try require(!model.engine.isIntroducingCycle && model.engine.stageIndex == 0 && model.engine.remainingSeconds == 60,
                            "Space on the cycle card begins the first step with its full time")
                key(49, " ")
                try await settle()
                try require(model.engine.stageIndex == 1 && model.engine.isIntroducingStage,
                            "Native Space handler advances one stage, to the card that turns the dial")
                for _ in 0..<4 { key(49, " ", repeatKey: true) }
                try await settle()
                try require(model.engine.stageIndex == 1 && model.engine.isIntroducingStage, "Native key repeats are consumed")
                key(6, "z", modifiers: .command)
                for _ in 0..<3 { key(6, "z", repeatKey: true, modifiers: .command) }
                try await settle()
                try require(model.engine.stageIndex == 0 && !model.engine.isIntroducing && model.engine.remainingSeconds > 59,
                            "⌘Z goes back once to the step before, with its full time and no card")
                key(49, " ")
                try await settle()
                try require(model.engine.stageIndex == 1 && model.engine.isIntroducingStage, "Space moves on again")
                key(49, " ")
                try await settle()
                try require(!model.engine.isIntroducing, "Pause timing is checked on step artwork, after its card")
                let practicedBeforePause = model.engine.activeSeconds
                key(53, "\u{1b}")
                try await settle()
                try require(model.engine.phase == .paused, "Escape pauses")
                key(53, "\u{1b}", repeatKey: true)
                try await settle()
                try require(model.engine.phase == .paused, "Holding Escape down pauses only once")
                key(6, "z", modifiers: .command)
                try await settle()
                try require(model.engine.phase == .paused && model.engine.stageIndex == 1, "⌘Z stays inactive while paused")
                key(53, "\u{1b}")
                try await settle()
                try require(model.engine.phase == .running && model.engine.stageIndex == 1,
                            "Escape again resumes the same step")
                try require(model.engine.activeSeconds - practicedBeforePause >= 0.4,
                            "Time paused with the window in front counts as practice")
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
                try require(model.engine.phase == .paused && !model.engine.isPresent, "Mac sleep notification pauses practice")
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
                try require(model.engine.isPresent, "After waking, a pause counts as practice again")
                model.resume()
                // Exercise the lock handlers locally; never broadcast a fake lock to other apps.
                absenceChanged(Notification(name: Self.screenLock.begins))
                try require(model.engine.phase == .paused && !model.engine.isPresent, "Screen-lock handler pauses practice")
                absenceChanged(Notification(name: Self.screenLock.ends))
                try require(model.engine.isPresent, "After unlocking, a pause counts as practice again")
                model.resume()
                // Transfer real keyboard focus to another window in this app's Space.
                // Programmatic app deactivation cannot grant the subsequent activation
                // request a user gesture, so it isn't a reliable app-switch simulation.
                let focusProbe = MeditationWindow(contentRect: NSRect(x: 40, y: 40, width: 120, height: 60),
                                                  styleMask: .borderless, backing: .buffered, defer: false)
                focusProbe.isReleasedWhenClosed = false
                focusProbe.collectionBehavior = [.fullScreenAuxiliary]
                focusProbe.makeKeyAndOrderFront(nil)
                try await settle()
                try require(focusProbe.isKeyWindow && model.engine.phase == .paused && !model.engine.isPresent,
                            "Losing the key window pauses practice and stops counting the pause")
                focusProbe.close()
                showMeditation()
                try await awaitFullScreen()
                try require(model.engine.isPresent, "The window back in front counts the pause again")
                model.request(.restart)
                try require(model.engine.phase == .confirming, "Restart asks before discarding progress")
                key(53, "\u{1b}")
                try await settle()
                try require(model.engine.phase == .paused && model.engine.stageIndex == 1,
                            "Escape cancels restart and preserves progress")
                model.request(.restart)
                try await settle()
                model.confirm()
                try require(model.engine.phase == .running && model.engine.stageIndex == 0 && model.engine.isIntroducingCycle,
                            "Confirmed restart returns to the Cycle 1 card")
                model.pause()
                key(49, " ")
                try await settle()
                try require(model.engine.phase == .running && model.engine.stageIndex == 1 && model.engine.isIntroducingStage,
                            "Space from a pause resumes and moves on to the next step's card")
                // Closing (a × button, the red window button, or ⌘W) ends the practice at once and leaves
                // the app in the menu bar, which opens the setup screen again.
                window?.performClose(nil)
                try await awaitHidden()
                try require(model.engine.phase == .ready && NSApp.activationPolicy() == .accessory,
                            "Closing during a practice ends it and leaves the menu-bar-only utility")
                statusItem.button?.performClick(nil)
                try await awaitWindowed()
                try require(window?.isVisible == true && model.engine.phase == .ready,
                            "The menu bar reopens setup in an ordinary window after closing a full-screen practice")
                model.begin()
                try await awaitFullScreen()
                try require(model.engine.isIntroducingCycle && model.engine.currentCycle == 1,
                            "A new practice begins with the Cycle 1 card")
                key(49, " ")
                try await settle(70)
                for index in 1...10 {
                    key(49, " ")
                    try await settle(70)
                    try require(model.engine.completedCycles == index / 5, "Manual step \(index) counts cycles correctly")
                    if index % 5 != 0 {
                        try require(model.engine.isIntroducingStage, "Step \(index) is followed by the card that turns the dial")
                        key(49, " ")
                        try await settle(70)
                    }
                    if index == 5 {
                        try require(model.engine.isIntroducingCycle && model.engine.currentCycle == 2,
                                    "Completing a cycle shows the Cycle 2 card")
                        key(49, " ")
                        try await settle(70)
                    }
                }
                try require(model.engine.phase == .complete, "Final Stage 5 completes the session")
                try await awaitWindowed()
                try require(model.engine.activeSeconds < model.engine.configuration.plannedSeconds ?? 0,
                            "Completion reports shortened active practice time")
                key(49, " ")
                try await settle()
                try require(model.engine.phase == .complete, "Space stays inactive after completion")
                key(6, "z", modifiers: .command)
                try await settle()
                try require(model.engine.phase == .complete, "⌘Z leaves a finished practice finished")
                model.backToHome()
                try require(model.engine.phase == .ready, "Back to home screen returns to setup")
                window?.toggleFullScreen(nil)
                try await awaitFullScreen()
                hideMeditation()
                showMeditation()
                try await awaitWindowed()
                try require(model.engine.phase == .ready && window?.isVisible == true,
                            "Reopening during a full-screen exit restores setup in a window")
                // Esc on setup closes too; the menu bar brings the window back.
                key(53, "\u{1b}")
                try await awaitHidden()
                try require(NSApp.activationPolicy() == .accessory, "Esc on setup closes to the menu bar")
                statusItem.button?.performClick(nil)
                try await awaitWindowed()
                try require(window?.isVisible == true && model.engine.phase == .ready,
                            "The menu bar reopens setup after Esc")
                // A click into a setup field selects its whole value, so typing replaces it.
                model.cyclesText = "12"
                try await settle()
                @MainActor func textFields(in view: NSView) -> [NSTextField] {
                    ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(textFields)
                }
                guard let window, let content = window.contentView,
                      let field = textFields(in: content).first(where: { $0.isEditable && $0.stringValue == "12" }) else {
                    throw NSError(domain: "SmokeTest", code: 5, userInfo: [NSLocalizedDescriptionKey: "The cycles field was not found"])
                }
                let center = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let click = NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: SessionModel.now,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                      clickCount: 1, pressure: 1) {
                        NSApp.postEvent(click, atStart: false)
                    }
                }
                try await settle(300)
                let editor = window.firstResponder as? NSTextView
                try require(editor?.string == "12" && editor?.selectedRange() == NSRange(location: 0, length: 2),
                            "Clicking into a setup field selects its whole value")
                window.makeFirstResponder(content)
                hideMeditation()
                try await awaitHidden()

                try await verifyLiveTimer()
                print("Native smoke test passed.")
                UserDefaults.standard.removePersistentDomain(forName: "com.swadarshan.chakra.smoke")
                quitting = true
                NSApp.terminate(nil)
            } catch {
                fputs("Native smoke test failed: \(error.localizedDescription)\n", stderr)
                UserDefaults.standard.removePersistentDomain(forName: "com.swadarshan.chakra.smoke")
                exit(1)
            }
        }
    }
}
