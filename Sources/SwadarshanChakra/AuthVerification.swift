import AppKit
import CryptoKit
import MeditationCore

/// An isolated packaged-app check. No Google account, production history, or real credential is used.
@MainActor
func verifyAccountIntegration() async throws {
    var checks = 0
    func check(_ condition: Bool, _ label: String) throws {
        checks += 1
        if !condition { throw AccountError.message("Auth check failed: \(label)") }
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chakra-auth-\(UUID().uuidString)")
    if Bundle.main.bundleURL.pathExtension == "app", let configured = AuthConfiguration.bundled {
        try check(configured.desktopClientSecret?.isEmpty == false, "packaged OAuth configuration uses embedded resources")
    }
    defer { try? FileManager.default.removeItem(at: folder) }
    let installation = UUID().uuidString
    let store = try PracticeStore.account(uid: "fixture/alice", installation: installation, directory: folder)
    let record = PracticeRecord.manuallyAdded(id: "cycle/चक्र", start: PracticeTime("2026-12-10T06:30:00+05:30")!, seconds: 300, cycles: 1)!
    try check(store.save(PracticeHistory([record])), "atomic record and queue save")
    let reopened = try PracticeStore.account(uid: "fixture/alice", installation: installation, directory: folder)
    try check(reopened.current.records == [record] && reopened.account?.pending.count == 1, "queue survives restart")
    let bob = try PracticeStore.account(uid: "fixture/bob", installation: installation, directory: folder)
    try check(bob.current.isEmpty, "account boundary")
    try check(reopened.save(PracticeHistory()), "rewind persists")
    try check(reopened.account?.pending.values.first?.deleted == true, "tombstone survives restart")
    let config = AuthConfiguration(enabled: true, firebase: .init(apiKey: "fixture", authDomain: "fixture.invalid", projectId: "fixture", appId: "fixture"), desktopClientId: "fixture.apps.googleusercontent.com", desktopClientSecret: nil)
    let service = "com.swadarshan.chakra.test-\(UUID().uuidString)"
    let auth = GoogleBrowserAuth(config: config, keychainService: service)
    defer { try? auth.signOut() }
    try auth.keep(FirebaseSession(uid: "fixture", email: "fixture@example.invalid", idToken: "not-a-token", refreshToken: "not-a-credential", expires: Date()))
    let restored = GoogleBrowserAuth(config: config, keychainService: service)
    try restored.restore()
    try check(restored.session?.uid == "fixture", "Keychain restore in packaged app")
    try auth.signOut(); let signedOut = GoogleBrowserAuth(config: config, keychainService: service); try signedOut.restore()
    try check(signedOut.session == nil, "Keychain sign out")
    let loopback = OAuthLoopback()
    var authorization: URL?
    let grant = try await loopback.authorize(clientID: "fixture.apps.googleusercontent.com", openURL: { url in
        authorization = url
        Task { @MainActor in
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            let redirect = q.first { $0.name == "redirect_uri" }!.value!
            let state = q.first { $0.name == "state" }!.value!
            // An invalid state is rejected without consuming the legitimate callback.
            _ = try? await AccountHTTP.session.data(from: URL(string: redirect + "?state=wrong&code=wrong")!)
            _ = try? await AccountHTTP.session.data(from: URL(string: redirect + "?state=\(state)&code=fixture-code")!)
        }
        return true
    })
    let query = URLComponents(url: authorization!, resolvingAgainstBaseURL: false)!.queryItems!
    let expected = Data(SHA256.hash(data: Data(grant.verifier.utf8))).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    try check(grant.code == "fixture-code", "valid callback after rejected state")
    try check(query.first { $0.name == "code_challenge" }?.value == expected, "PKCE S256")
    try check(query.first { $0.name == "nonce" }?.value == grant.nonce, "OIDC nonce")
    try check(grant.redirect.hasPrefix("http://127.0.0.1:"), "loopback-only redirect")
    // In the menu bar alone, every two minutes; in front, every thirty seconds; never with the Mac locked or
    // offline. A sync that failed is tried again soon, three times, and then at the usual pace.
    func due(_ seconds: Int?, front: Bool = false, away: Bool = false, online: Bool = true, failures: Int = 0) -> Bool {
        AccountController.isDue(front: front, away: away, online: online, waited: seconds.map { .seconds($0) }, failures: failures)
    }
    try check(due(nil) && !due(90) && due(118) && due(28, front: true) && !due(8, front: true), "how often the cloud is asked")
    try check(!due(nil, away: true) && !due(600, away: true) && !due(600, online: false), "nothing is asked while away or offline")
    try check((1...3).allSatisfy { due(28, failures: $0) } && !due(28, failures: 4) && due(118, failures: 4), "failed syncs are retried, and not for ever")
    print("\(checks) packaged auth checks passed.")
}

@MainActor
func verifyFirestoreIntegration() async throws {
    guard let session = try await AccountHTTP.request(URL(string: "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo")!, json: ["returnSecureToken": true]) as? [String: Any],
          let uid = session["localId"] as? String, let token = session["idToken"] as? String else { throw AccountError.message("Start the Firebase Auth emulator first.") }
    let config = AuthConfiguration(enabled: true, firebase: .init(apiKey: "demo", authDomain: "localhost", projectId: "demo-chakra", appId: "demo"), desktopClientId: "fixture.apps.googleusercontent.com", desktopClientSecret: nil)
    let auth = GoogleBrowserAuth(config: config, keychainService: "com.swadarshan.chakra.emulator-\(UUID().uuidString)")
    defer { try? auth.signOut() }
    try auth.keep(FirebaseSession(uid: uid, email: "fixture@example.invalid", idToken: token, refreshToken: "unused", expires: Date().addingTimeInterval(3600)))
    let cloud = FirestoreHistory(auth: auth, uid: uid, endpoint: "http://127.0.0.1:8080")
    try await cloud.provision()
    var profile = AccountHistory(uid: uid)
    let installation = UUID().uuidString
    let record = PracticeRecord.manuallyAdded(id: "native/session/चक्र", start: PracticeTime("2026-12-10T06:30:00+05:30")!, seconds: 600, cycles: 2)!
    try profile.change(to: PracticeHistory([record]), installation: installation)
    let first = profile.pending.values.first!
    _ = try await cloud.upload(first)
    let read = try await cloud.changes(since: nil)
    guard read.operations == [first], read.timestamp != nil else { throw AccountError.message("Native REST round trip failed.") }
    try profile.change(to: PracticeHistory(), installation: installation)
    let tombstone = profile.pending.values.first!
    _ = try await cloud.upload(tombstone)
    let stale = try await cloud.upload(first)
    guard stale.deleted, stale.writerRevision == tombstone.writerRevision else { throw AccountError.message("A stale native write restored a discarded cycle.") }
    let changed = try await cloud.changes(since: read.timestamp)
    guard changed.operations.first?.deleted == true else { throw AccountError.message("Incremental native sync missed the rewind.") }
    try await verifyBackgroundSync(auth: auth, config: config, cloud: cloud)
    try await cloud.markDeleted()
    var forbidden = tombstone; forbidden.writerRevision += 1
    do { _ = try await cloud.upload(forbidden); throw AccountError.message("A deleted account accepted an upload.") }
    catch AccountError.http(403) { }
    try await cloud.erasePractices()
    guard try await cloud.changes(since: nil).operations.isEmpty else { throw AccountError.message("Cloud deletion did not finish.") }
    print("Native Firestore round trip, incremental sync, background sync, stale write, tombstone and deletion checks passed.")
}

/// Practice on another device, with this Mac's window closed: the number in the menu bar keeps up by itself.
/// The account's file is in a temporary folder and its cloud is the emulator.
@MainActor
private func verifyBackgroundSync(auth: GoogleBrowserAuth, config: AuthConfiguration, cloud: FirestoreHistory) async throws {
    func check(_ condition: Bool, _ label: String) throws {
        if !condition { throw AccountError.message("Background sync check failed: \(label)") }
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chakra-background-\(UUID().uuidString)")
    let suite = "com.swadarshan.chakra.background-check"
    defer { try? FileManager.default.removeItem(at: folder); UserDefaults.standard.removePersistentDomain(forName: suite) }
    let model = SessionModel(defaults: UserDefaults(suiteName: suite)!, automaticTicks: false)
    let account = AccountController(model: model, guestStore: .memory(), config: config, auth: auth,
                                    endpoint: "http://127.0.0.1:8080", accountsFolder: folder)
    func wait(_ label: String, until condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(nanoseconds: 50_000_000) }
        try check(condition(), label)
    }
    let tablet = UUID().uuidString
    func practiceOnTablet(cycles: Int) async throws {
        let record = PracticeRecord(id: UUID().uuidString, start: PracticeTime(Date())!, seconds: cycles * 300, cycles: cycles,
                                    planned: cycles, timing: .freestyle, steps: nil, device: "web")!
        var history = AccountHistory(uid: cloud.uid)
        try history.change(to: PracticeHistory([record]), installation: tablet)
        for operation in history.pending.values { _ = try await cloud.upload(operation) }
    }
    func file() throws -> Date? {
        let url = folder.appendingPathComponent(PracticeOperation.key(cloud.uid) + ".json")
        return try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
    try await wait("signed in and synced") { account.receivedServer }
    try check(model.cyclesToday == 0 && !model.windowVisible, "nothing practiced yet, and no window")
    try await practiceOnTablet(cycles: 3)
    await account.tick()
    try check(model.cyclesToday == 0, "it was asked a moment ago")
    await account.tick(now: .now.advanced(by: .seconds(120)))
    try check(model.cyclesToday == 3, "two minutes later the number has caught up: \(model.cyclesToday)")
    // Nothing new: nothing is written, counted or drawn again.
    let written = try file()
    try await Task.sleep(nanoseconds: 20_000_000)
    await account.tick(now: .now.advanced(by: .seconds(120)))
    try check(try written != nil && file() == written && account.status == "Synced", "a sync with nothing new leaves the file alone")
    // Locked, it waits; unlocked, it asks at once.
    account.away = true
    try await practiceOnTablet(cycles: 2)
    await account.tick(now: .now.advanced(by: .seconds(3600)))
    try check(model.cyclesToday == 3, "nothing is asked while the Mac is locked")
    account.away = false
    try await wait("back at the Mac, the number has caught up") { model.cyclesToday == 5 }
}
