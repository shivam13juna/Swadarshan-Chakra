import AppKit
import Combine
import MeditationCore
import Network

@MainActor
final class AccountController: ObservableObject {
    @Published var showing = false
    @Published private(set) var email: String?
    @Published private(set) var status = "Practice stays on this Mac until you sign in."
    @Published private(set) var busy = false
    @Published private(set) var state: AccountHistory?
    @Published private(set) var receivedServer = false
    private weak var model: SessionModel?
    private let auth: GoogleBrowserAuth
    private let guestStore: PracticeStore
    private var accountStore: PracticeStore?
    private let installation: String
    private var generation = 0
    private var syncing = false
    private var timer: Timer?
    private let network = NWPathMonitor()
    private var online = true
    /// When the cloud was last asked, on a clock that runs on through sleep, and how many times in a row it
    /// couldn't answer.
    private var lastAttempt: ContinuousClock.Instant?
    private var failures = 0
    private let endpoint: String
    private let accountsFolder: URL?
    /// The Mac is asleep or locked, or its screen is off. The menu bar's number can't be seen, so nothing is
    /// asked of the cloud until this ends; then it's asked at once.
    var away = false {
        didSet { if oldValue && !away { syncNow() } }
    }
    /// In front, the history keeps up with the other devices; behind other windows, or with only the number in
    /// the menu bar, a look every two minutes is enough. Each asks for only what's new.
    static let frontInterval = 30, backgroundInterval = 120
    private var restorePending = false
    private var migrationShown = false
    var guest: PracticeHistory { guestStore.current }
    var canChange: Bool { model?.canChangeAccount == true && !busy }
    var pendingCount: Int { state?.pending.count ?? 0 }
    var conflicts: PracticeHistory { PracticeHistory(state?.conflicts.values.compactMap { $0.record?.practice } ?? []) }

    init(model: SessionModel, guestStore: PracticeStore, config: AuthConfiguration, auth: GoogleBrowserAuth? = nil,
         endpoint: String = "https://firestore.googleapis.com", accountsFolder: URL? = nil) {
        self.model = model; self.guestStore = guestStore; self.auth = auth ?? GoogleBrowserAuth(config: config)
        self.endpoint = endpoint; self.accountsFolder = accountsFolder
        if let existing = UserDefaults.standard.string(forKey: "syncInstallationID") { installation = existing }
        else { installation = UUID().uuidString; UserDefaults.standard.set(installation, forKey: "syncInstallationID") }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(Self.frontInterval), repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        timer?.tolerance = 5   // Lets macOS wake the Mac once for this and whatever else is due.
        // Waking or changing networks, the connection can take a few seconds: sync as soon as it's there.
        network.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(online: online) }
        }
        network.start(queue: DispatchQueue(label: "com.swadarshan.chakra.network"))
        Task { await restoreAccount() }
    }
    private func networkChanged(online: Bool) {
        let returned = online && !self.online
        self.online = online
        if returned && !away { syncNow() }
    }
    func tick(now: ContinuousClock.Instant = .now) async {
        if restorePending && canChange { await restoreAccount(); return }
        let front = model?.windowVisible == true && NSApp.isActive
        let waited = lastAttempt.map { $0.duration(to: now) }
        guard Self.isDue(front: front, away: away, online: online, waited: waited, failures: failures) else { return }
        await sync()
    }
    /// Whether a tick of the clock should sync. One that failed is tried again on the next tick, three times,
    /// then at the usual pace: the Mac has just woken, say, and the network isn't quite there.
    static func isDue(front: Bool, away: Bool, online: Bool, waited: Duration?, failures: Int) -> Bool {
        guard !away, online else { return false }
        guard let waited else { return true }
        // A little early is as good as on time: ticks don't fall on the second.
        let interval = front || (1...3).contains(failures) ? frontInterval : backgroundInterval
        return waited >= .seconds(interval - 10)
    }
    deinit { timer?.invalidate(); network.cancel() }
    private func restoreAccount() async {
        guard canChange else { restorePending = true; return }
        restorePending = false; busy = true
        defer { busy = false }
        do {
            try auth.restore()
            if auth.session != nil { try activate(); await sync() }
        } catch { status = error.localizedDescription }
    }
    func signIn() {
        guard canChange else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await auth.signIn(); try activate(); await sync() }
            catch { status = error.localizedDescription }
        }
    }
    func cancelSignIn() { auth.cancel() }
    private func activate() throws {
        guard let session = auth.session, model?.canChangeAccount == true else { return }
        generation += 1; receivedServer = false; migrationShown = false; lastAttempt = nil; failures = 0
        let store = try PracticeStore.account(uid: session.uid, installation: installation, directory: accountsFolder)
        accountStore?.onSave = nil; accountStore = store
        email = session.email; state = store.account
        model?.useHistoryStore(store)
        store.onSave = { [weak self] in
            guard let self else { return }
            self.state = self.accountStore?.account; self.status = "Saved on this Mac · syncing"
            Task { await self.sync() }
        }
    }
    func syncNow() { Task { await sync() } }
    private func sync() async {
        guard !syncing, model?.hasUnsavedHistory == false, let store = accountStore, store.acceptsWrites,
              let uid = store.account?.uid, auth.session?.uid == uid else { return }
        syncing = true; lastAttempt = .now; let epoch = generation
        defer { syncing = false }
        do {
            let cloud = FirestoreHistory(auth: auth, uid: uid, endpoint: endpoint)
            try await cloud.provision()
            guard epoch == generation else { return }
            for op in Array(store.account?.pending.values ?? [:].values) {
                let remote = try await cloud.upload(op)
                guard epoch == generation, model?.hasUnsavedHistory == false else { return }
                try store.updateAccount { try $0.accept(remote, acknowledgement: op.operationId) }
                model?.reloadAccountHistory()
            }
            let changes = try await cloud.changes(since: store.account?.cursor)
            guard epoch == generation, model?.hasUnsavedHistory == false else { return }
            // Asking again from the last practice's own time always brings that one back. When that's all there
            // is, there's nothing to write, count or draw again.
            if store.account?.hasAll(changes.operations, through: changes.timestamp) != true {
                try store.updateAccount { profile in
                    for op in changes.operations { try profile.accept(op) }
                    profile.cursor = changes.timestamp
                }
                model?.reloadAccountHistory()
            }
            if state != store.account { state = store.account }
            if !receivedServer { receivedServer = true }
            failures = 0
            let next = pendingCount == 0 ? "Synced" : "Saved on this Mac · syncing"
            if status != next { status = next }
            if !migrationShown, state?.migration == nil, !guest.isEmpty, model?.canChangeAccount == true {
                migrationShown = true; showing = true
            }
        } catch AccountError.deleted {
            if epoch == generation {
                store.acceptsWrites = false
                try? store.updateAccount { $0 = AccountHistory(uid: uid) }
                if let url = store.url { try? FileManager.default.removeItem(at: url) }
                state = store.account; receivedServer = false; model?.reloadAccountHistory()
                status = AccountError.deleted.localizedDescription
            }
        } catch {
            failures += 1
            if epoch == generation { status = error.localizedDescription; state = store.account }
        }
    }
    func signOut(removeCache: Bool = false) {
        guard canChange else { return }
        do {
            let old = accountStore
            try auth.signOut(); generation += 1; accountStore?.onSave = nil
            accountStore = nil; state = nil; email = nil; receivedServer = false
            model?.useHistoryStore(guestStore); status = "Signed out. Guest history stays on this Mac."
            if removeCache, let url = old?.url, FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } catch { status = error.localizedDescription }
    }
    func keepGuest() { decideMigration("kept") }
    private func decideMigration(_ decision: String) {
        do { try accountStore?.updateAccount { $0.migration = decision }; state = accountStore?.account }
        catch { status = error.localizedDescription }
    }
    func attachGuest(ids: Set<String>) {
        guard canChange, receivedServer, let store = accountStore else { return }
        do {
            if let folder = store.url?.deletingLastPathComponent() {
                try guest.document().write(to: folder.appendingPathComponent("guest-before-\(PracticeOperation.key(store.account!.uid)).json"), options: .atomic)
            }
            var history = store.current
            for record in guest.records where ids.contains(record.id) && store.account?.documents[PracticeOperation.key(record.id)] == nil { history.upsert(record) }
            guard store.save(history) else { throw AccountError.message("The practices could not be saved. Please retry.") }
            decideMigration("added"); model?.reloadAccountHistory(); syncNow()
        } catch { status = error.localizedDescription }
    }
    func exportConflicts() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "Swadarshan Chakra copies for review.json"
        if panel.runModal() == .OK, let url = panel.url {
            do { try conflicts.document().write(to: url, options: .atomic) }
            catch { status = error.localizedDescription }
        }
    }
    func deleteAccount() {
        guard canChange, let uid = state?.uid else { return }
        busy = true; generation += 1
        Task {
            defer { busy = false }
            do {
                // Reauthenticate the same Firebase UID, never delete a newly selected Google account.
                try await auth.signIn()
                guard auth.session?.uid == uid else {
                    try auth.signOut()
                    throw AccountError.message("A different Google account was selected. Sign in with the original account to delete it.")
                }
                let cloud = FirestoreHistory(auth: auth, uid: uid, endpoint: endpoint)
                try await cloud.markDeleted(); try await cloud.erasePractices(); try await auth.deleteUser()
                try auth.signOut()
                if let url = accountStore?.url { try FileManager.default.removeItem(at: url) }
                accountStore?.onSave = nil; accountStore = nil; state = nil; email = nil
                model?.useHistoryStore(guestStore); status = "Account and cloud history deleted. Guest history is kept."
            } catch { status = error.localizedDescription }
        }
    }
}
