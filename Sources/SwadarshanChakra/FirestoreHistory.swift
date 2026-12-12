import Foundation
import CoreFoundation
import MeditationCore

/// REST keeps the command-line Mac build independent of the Apple Firebase/Google SDKs. Every
/// conditional commit still passes through the same Firestore rules as the website.
@MainActor
final class FirestoreHistory {
    let auth: GoogleBrowserAuth
    let uid: String
    private let endpoint: String
    private var base: String { endpoint + "/v1/" + root }
    private var root: String { "projects/\(auth.config.firebase!.projectId)/databases/(default)/documents" }
    private var accountPath: String { "users/\(uid)" }
    init(auth: GoogleBrowserAuth, uid: String, endpoint: String = "https://firestore.googleapis.com") {
        self.auth = auth; self.uid = uid; self.endpoint = endpoint
    }

    private func request(_ suffix: String, method: String = "POST", json: Any? = nil) async throws -> Any {
        guard auth.session?.uid == uid else { throw AccountError.message("The account changed. Pending practices remain with their original account.") }
        let token = try await auth.token()
        guard auth.session?.uid == uid else { throw AccountError.message("The account changed.") }
        return try await AccountHTTP.request(URL(string: base + suffix)!, method: method, json: json, token: token)
    }
    private func get(_ path: String) async throws -> [String: Any]? {
        do { return try await request("/" + path, method: "GET") as? [String: Any] }
        catch AccountError.http(404) { return nil }
    }
    func provision() async throws {
        if let current = try await get(accountPath) {
            guard Self.decode(current["fields"])["state"] as? String == "active" else { throw AccountError.deleted }
        } else {
            do { try await commit(path: accountPath, fields: ["state": "active"], updateTime: nil, timestamp: false) }
            catch AccountError.http(409) { try await provision() }
        }
    }
    func upload(_ operation: PracticeOperation) async throws -> PracticeOperation {
        let path = accountPath + "/practices/" + operation.key
        for _ in 0..<5 {
            let current = try await get(path)
            if let current {
                let remote = try Self.operation(current)
                if remote.originInstallationId != operation.originInstallationId || remote.writerRevision >= operation.writerRevision { return remote }
            }
            let data = try JSONEncoder().encode(operation)
            let fields = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            do {
                try await commit(path: path, fields: fields, updateTime: current?["updateTime"] as? String)
                return operation
            } catch AccountError.http(let status) where status == 409 || status == 412 { continue }
        }
        throw AccountError.message("The cloud history changed during sync. This Mac will retry.")
    }
    func changes(since timestamp: String?) async throws -> (operations: [PracticeOperation], timestamp: String?) {
        var query: [String: Any] = ["from": [["collectionId": "practices"]],
            "orderBy": [["field": ["fieldPath": "updatedAt"], "direction": "ASCENDING"],
                        ["field": ["fieldPath": "__name__"], "direction": "ASCENDING"]], "limit": 250]
        if let timestamp { query["where"] = ["fieldFilter": ["field": ["fieldPath": "updatedAt"], "op": "GREATER_THAN_OR_EQUAL", "value": ["timestampValue": timestamp]]] }
        var operations: [PracticeOperation] = [], lastTime = timestamp
        while true {
            guard let result = try await request("/\(accountPath):runQuery", json: ["structuredQuery": query]) as? [[String: Any]] else { throw AccountError.message("The cloud history could not be read.") }
            let documents = result.compactMap { $0["document"] as? [String: Any] }
            for document in documents {
                operations.append(try Self.operation(document))
                if let fields = document["fields"] as? [String: Any], let stamp = fields["updatedAt"] as? [String: String] { lastTime = stamp["timestampValue"] }
            }
            guard documents.count == 250, let last = documents.last,
                  let name = last["name"] as? String, let lastTime else { break }
            query["startAt"] = ["before": false, "values": [["timestampValue": lastTime], ["referenceValue": name]]]
        }
        return (operations, lastTime)
    }
    func markDeleted() async throws {
        guard let current = try await get(accountPath) else { throw AccountError.message("The account profile is missing.") }
        if Self.decode(current["fields"])["state"] as? String == "deleted" { return }
        try await commit(path: accountPath, fields: ["state": "deleted"], updateTime: current["updateTime"] as? String, timestamp: false)
    }
    func erasePractices() async throws {
        while true {
            guard let result = try await request("/\(accountPath)/practices?pageSize=200", method: "GET") as? [String: Any] else { throw AccountError.message("Cloud deletion did not finish. Please retry.") }
            let documents = result["documents"] as? [[String: Any]] ?? []
            if documents.isEmpty { return }
            let writes = documents.compactMap { ($0["name"] as? String).map { ["delete": $0] } }
            _ = try await request(":commit", json: ["writes": writes])
        }
    }
    private func commit(path: String, fields: [String: Any], updateTime: String?, timestamp: Bool = true) async throws {
        var write: [String: Any] = ["update": ["name": root + "/" + path, "fields": fields.mapValues(Self.value)],
            "currentDocument": updateTime.map { ["updateTime": $0] } ?? ["exists": false]]
        if timestamp { write["updateTransforms"] = [["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"]] }
        _ = try await request(":commit", json: ["writes": [write]])
    }
    private static func operation(_ document: [String: Any]) throws -> PracticeOperation {
        var fields = decode(document["fields"]); fields.removeValue(forKey: "updatedAt")
        let op = try JSONDecoder().decode(PracticeOperation.self, from: JSONSerialization.data(withJSONObject: fields))
        guard op.valid else { throw AccountHistory.SyncError.invalidRecord }
        return op
    }
    static func value(_ object: Any) -> [String: Any] {
        if object is NSNull { return ["nullValue": NSNull()] }
        if let n = object as? NSNumber {
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? ["booleanValue": n.boolValue] : ["integerValue": n.stringValue]
        }
        if let s = object as? String { return ["stringValue": s] }
        if let a = object as? [Any] { return ["arrayValue": ["values": a.map(value)]] }
        if let d = object as? [String: Any] { return ["mapValue": ["fields": d.mapValues(value)]] }
        return ["nullValue": NSNull()]
    }
    static func decode(_ fields: Any?) -> [String: Any] {
        (fields as? [String: [String: Any]] ?? [:]).mapValues { v -> Any in
            if let value = v["stringValue"] { return value }
            if let value = v["integerValue"] as? String, let n = Int(value) { return n }
            if let value = v["booleanValue"] { return value }
            if let value = v["timestampValue"] { return value }
            if let value = v["mapValue"] as? [String: Any] { return decode(value["fields"]) }
            if let value = v["arrayValue"] as? [String: Any], let values = value["values"] as? [[String: Any]] {
                return values.map { decode(["item": $0])["item"] ?? NSNull() }
            }
            return NSNull()
        }
    }
}
