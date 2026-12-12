import AppKit
import CryptoKit
import Network
import Security

struct AuthConfiguration: Decodable {
    struct Firebase: Decodable { let apiKey: String; let authDomain: String; let projectId: String; let appId: String }
    let enabled: Bool
    let firebase: Firebase?
    let desktopClientId: String?
    let desktopClientSecret: String?
    @MainActor static var bundled: AuthConfiguration? {
        guard let url = ArtworkLibrary.resourceBundle.url(forResource: "Auth", withExtension: "json"),
              let data = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Self.self, from: data),
              c.enabled, c.firebase != nil, c.desktopClientId?.hasSuffix(".apps.googleusercontent.com") == true else { return nil }
        return c
    }
}

struct FirebaseSession: Codable {
    var uid: String
    var email: String
    var idToken: String
    var refreshToken: String
    var expires: Date
}

enum AccountError: LocalizedError {
    case message(String), http(Int), deleted
    var errorDescription: String? {
        switch self {
        case .deleted: return "This account was deleted. Sign out or finish deleting its cloud data."
        case .message(let text): return text
        case .http(let status): return status == 401 || status == 403 ? "Sign in again to sync your practice (HTTP \(status))." : "The service is unavailable (HTTP \(status)). Your practice is saved on this Mac."
        }
    }
}

enum AccountHTTP {
    static let session = URLSession(configuration: .ephemeral)
    static func request(_ url: URL, method: String = "POST", json: Any? = nil,
                        form: [String: String]? = nil, token: String? = nil) async throws -> Any {
        var request = URLRequest(url: url); request.httpMethod = method; request.timeoutInterval = 30
        if let json { request.httpBody = try JSONSerialization.data(withJSONObject: json); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let form { request.httpBody = Data(encoded(form).utf8); request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            // Report only known error identifiers, never response bodies containing credentials.
            let value = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let raw = (value?["error"] as? String) ?? (value?["error"] as? [String: Any])?["message"] as? String ?? ""
            let identifier = raw.split(whereSeparator: { $0.isWhitespace || $0 == ":" }).first.map(String.init) ?? ""
            let known = ["invalid_client", "invalid_request", "redirect_uri_mismatch", "invalid_grant", "INVALID_IDP_RESPONSE", "OPERATION_NOT_ALLOWED", "INVALID_OAUTH_CLIENT_ID", "PROJECT_NUMBER_MISMATCH", "API_KEY_INVALID", "CREDENTIAL_MISMATCH", "INVALID_ID_TOKEN"]
            if known.contains(identifier) || identifier.range(of: "^[A-Z_]{3,80}$", options: .regularExpression) != nil {
                throw AccountError.message("Google sign-in could not finish (\(identifier)). Check the OAuth configuration or try signing in again.")
            }
            throw AccountError.http(code)
        }
        return data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data)
    }
    static func encoded(_ form: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return form.sorted { $0.key < $1.key }.map { "\($0.key.addingPercentEncoding(withAllowedCharacters: allowed)!)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }.joined(separator: "&")
    }
}

@MainActor
final class GoogleBrowserAuth {
    let config: AuthConfiguration
    private(set) var session: FirebaseSession?
    private var browser: OAuthLoopback?
    private var generation = 0
    private let service: String
    init(config: AuthConfiguration, keychainService: String = "com.swadarshan.chakra.firebase-session") {
        self.config = config; service = keychainService
    }

    func restore() throws {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: service,
            kSecAttrAccount: "current", kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne] as CFDictionary, &result)
        if status == errSecItemNotFound { return }
        guard status == errSecSuccess, let data = result as? Data else { throw AccountError.message("Allow Keychain access to restore your account.") }
        session = try JSONDecoder().decode(FirebaseSession.self, from: data)
    }
    func keep(_ next: FirebaseSession) throws {
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "current"] as [CFString: Any]
        let values = [kSecValueData: try JSONEncoder().encode(next)] as [CFString: Any]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query; item[kSecValueData] = values[kSecValueData]
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AccountError.message("The account could not be saved in Keychain. Your guest history is unchanged.") }
        session = next
    }
    func signIn() async throws {
        generation += 1; let epoch = generation
        let flow = OAuthLoopback(); browser = flow
        defer { browser = nil }
        let grant = try await flow.authorize(clientID: config.desktopClientId!)
        var form = ["client_id": config.desktopClientId!, "code": grant.code, "code_verifier": grant.verifier,
                    "redirect_uri": grant.redirect, "grant_type": "authorization_code"]
        if let secret = config.desktopClientSecret, !secret.isEmpty { form["client_secret"] = secret }
        guard let google = try await AccountHTTP.request(URL(string: "https://oauth2.googleapis.com/token")!, form: form) as? [String: Any],
              let token = google["id_token"] as? String, Self.nonce(in: token) == grant.nonce else {
            throw AccountError.message("Google sign-in could not be verified. Please try again.")
        }
        let payload: [String: Any] = ["postBody": AccountHTTP.encoded(["id_token": token, "providerId": "google.com"]),
                                      "requestUri": "http://localhost", "returnSecureToken": true, "returnIdpCredential": false]
        guard let value = try await AccountHTTP.request(authURL("accounts:signInWithIdp"), json: payload) as? [String: Any],
              let uid = value["localId"] as? String, let idToken = value["idToken"] as? String,
              let refresh = value["refreshToken"] as? String else { throw AccountError.message("Google sign-in did not finish.") }
        guard epoch == generation else { throw AccountError.message("Sign-in cancelled.") }
        try keep(FirebaseSession(uid: uid, email: value["email"] as? String ?? "Google account", idToken: idToken,
            refreshToken: refresh, expires: Date().addingTimeInterval(Double(value["expiresIn"] as? String ?? "3600") ?? 3600)))
    }
    func cancel() { generation += 1; browser?.cancel() }
    func signOut() throws {
        cancel()
        let status = SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "current"] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountError.message("Keychain could not remove this account. Try signing out again.") }
        session = nil
    }
    func token() async throws -> String {
        let epoch = generation
        guard let current = session else { throw AccountError.message("Sign in to sync your practice.") }
        if current.expires.timeIntervalSinceNow > 120 { return current.idToken }
        let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(config.firebase!.apiKey)")!
        guard let value = try await AccountHTTP.request(url, form: ["grant_type": "refresh_token", "refresh_token": current.refreshToken]) as? [String: Any],
              let token = value["id_token"] as? String, let refresh = value["refresh_token"] as? String,
              value["user_id"] as? String == current.uid, session?.uid == current.uid, epoch == generation else { throw AccountError.message("Sign in again to sync your practice.") }
        try keep(FirebaseSession(uid: current.uid, email: current.email, idToken: token, refreshToken: refresh,
            expires: Date().addingTimeInterval(Double(value["expires_in"] as? String ?? "3600") ?? 3600)))
        return token
    }
    func deleteUser() async throws { _ = try await AccountHTTP.request(authURL("accounts:delete"), json: ["idToken": try await token()]) }
    private func authURL(_ method: String) -> URL { URL(string: "https://identitytoolkit.googleapis.com/v1/\(method)?key=\(config.firebase!.apiKey)")! }
    static func nonce(in token: String) -> String? {
        let parts = token.split(separator: "."); guard parts.count == 3 else { return nil }
        var part = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        part += String(repeating: "=", count: (4 - part.count % 4) % 4)
        guard let bytes = Data(base64Encoded: part), let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return nil }
        return json["nonce"] as? String
    }
}

/// A Desktop OAuth client uses the system browser and an ephemeral IPv4 loopback port. The listener
/// accepts only the one random callback path/state; no tokens ever appear in the callback URL.
@MainActor
final class OAuthLoopback {
    struct Grant { let code: String; let verifier: String; let redirect: String; let nonce: String }
    private var listener: NWListener?
    private var completion: CheckedContinuation<Grant, Error>?
    private var timeout: Task<Void, Never>?
    private var state = "", verifier = "", nonce = "", redirect = ""
    func authorize(clientID: String, openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) async throws -> Grant {
        state = try Self.random(); verifier = try Self.random(); nonce = try Self.random()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters); listener = server
        return try await withCheckedThrowingContinuation { continuation in
            completion = continuation
            server.stateUpdateHandler = { [weak self] status in Task { @MainActor in
                guard let self else { return }
                if case .ready = status, let port = server.port {
                    self.redirect = "http://127.0.0.1:\(port.rawValue)/oauth/\(self.state)"
                    let challenge = Data(SHA256.hash(data: Data(self.verifier.utf8))).base64URL
                    let query = AccountHTTP.encoded(["client_id": clientID, "redirect_uri": self.redirect,
                        "response_type": "code", "scope": "openid email profile", "state": self.state,
                        "nonce": self.nonce, "code_challenge": challenge, "code_challenge_method": "S256", "prompt": "select_account"])
                    if !openURL(URL(string: "https://accounts.google.com/o/oauth2/v2/auth?" + query)!) {
                        self.finish(.failure(AccountError.message("The browser could not be opened.")))
                    }
                } else if case .failed = status { self.finish(.failure(AccountError.message("The local sign-in callback could not start."))) }
            } }
            server.newConnectionHandler = { [weak self] connection in Task { @MainActor in
                connection.start(queue: .main); self?.receive(connection, bytes: Data())
            } }
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000_000)
                if !Task.isCancelled { self?.finish(.failure(AccountError.message("Sign-in timed out. Please try again."))) }
            }
            server.start(queue: .main)
        }
    }
    private func receive(_ connection: NWConnection, bytes: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in Task { @MainActor in
            guard let self else { connection.cancel(); return }
            let bytes = bytes + (data ?? Data())
            guard bytes.count <= 16_384, error == nil else { connection.cancel(); return }
            let text = String(decoding: bytes, as: UTF8.self)
            guard text.contains("\r\n\r\n") else {
                if done { connection.cancel() } else { self.receive(connection, bytes: bytes) }; return
            }
            let first = text.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
            guard first.count == 3, first[0] == "GET", first[1].hasPrefix("/oauth/\(self.state)?"),
                  let components = URLComponents(string: "http://127.0.0.1" + first[1]),
                  components.queryItems?.filter({ $0.name == "state" }).count == 1,
                  components.queryItems?.first(where: { $0.name == "state" })?.value == self.state else { connection.cancel(); return }
            let code = components.queryItems?.filter { $0.name == "code" }
            let body = "You can close this tab and return to Swadarshan Chakra."
            let response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nContent-Security-Policy: default-src 'none'\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
            if code?.count == 1, let value = code?.first?.value, !value.isEmpty {
                self.finish(.success(Grant(code: value, verifier: self.verifier, redirect: self.redirect, nonce: self.nonce)))
            } else { self.finish(.failure(AccountError.message("Sign-in cancelled. Your history is unchanged."))) }
        } }
    }
    func cancel() { finish(.failure(AccountError.message("Sign-in cancelled."))) }
    private func finish(_ result: Result<Grant, Error>) {
        let continuation = completion; completion = nil; listener?.cancel(); listener = nil; timeout?.cancel(); timeout = nil
        continuation?.resume(with: result)
    }
    private static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw AccountError.message("Secure sign-in could not start.") }
        return Data(bytes).base64URL
    }
}

private extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}
