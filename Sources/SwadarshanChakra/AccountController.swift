import AppKit
import Combine
import MeditationCore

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
    private var restorePending = false
    private var migrationShown = false
    var guest: PracticeHistory { guestStore.current }
    var canChange: Bool { model?.canChangeAccount == true && !busy }
    var pendingCount: Int { state?.pending.count ?? 0 }
    var conflicts: PracticeHistory { PracticeHistory(state?.conflicts.values.compactMap { $0.record?.practice } ?? []) }

    init(model: SessionModel, guestStore: PracticeStore, config: AuthConfiguration) {
        self.model = model; self.guestStore = guestStore; auth = GoogleBrowserAuth(config: config)
        if let existing = UserDefaults.standard.string(forKey: "syncInstallationID") { installation = existing }
        else { installation = UUID().uuidString; UserDefaults.standard.set(installation, forKey: "syncInstallationID") }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in
            guard let self else { return }
            if self.restorePending && self.canChange { await self.restoreAccount() }
            else if self.model?.windowVisible == true && NSApp.isActive { await self.sync() }
        } }
        Task { await restoreAccount() }
    }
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
        generation += 1; receivedServer = false; migrationShown = false
        let store = try PracticeStore.account(uid: session.uid, installation: installation)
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
        syncing = true; let epoch = generation
        defer { syncing = false }
        do {
            let cloud = FirestoreHistory(auth: auth, uid: uid)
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
            try store.updateAccount { profile in
                for op in changes.operations { try profile.accept(op) }
                profile.cursor = changes.timestamp
            }
            state = store.account; receivedServer = true
            status = pendingCount == 0 ? "Synced" : "Saved on this Mac · syncing"
            model?.reloadAccountHistory()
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
                let cloud = FirestoreHistory(auth: auth, uid: uid)
                try await cloud.markDeleted(); try await cloud.erasePractices(); try await auth.deleteUser()
                try auth.signOut()
                if let url = accountStore?.url { try FileManager.default.removeItem(at: url) }
                accountStore?.onSave = nil; accountStore = nil; state = nil; email = nil
                model?.useHistoryStore(guestStore); status = "Account and cloud history deleted. Guest history is kept."
            } catch { status = error.localizedDescription }
        }
    }
}
