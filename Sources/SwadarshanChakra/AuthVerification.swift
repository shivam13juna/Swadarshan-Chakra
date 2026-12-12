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
    try await cloud.markDeleted()
    var forbidden = tombstone; forbidden.writerRevision += 1
    do { _ = try await cloud.upload(forbidden); throw AccountError.message("A deleted account accepted an upload.") }
    catch AccountError.http(403) { }
    try await cloud.erasePractices()
    guard try await cloud.changes(since: nil).operations.isEmpty else { throw AccountError.message("Cloud deletion did not finish.") }
    print("Native Firestore round trip, incremental sync, stale write, tombstone and deletion checks passed.")
}
