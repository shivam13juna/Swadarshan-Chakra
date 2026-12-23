import Foundation

/// Version-one backups remain history-only. This envelope lives only in account storage and Firestore.
public struct SyncedRecord: Codable, Equatable, Sendable {
    public var id: String
    public var start: String
    public var seconds: Int
    public var cycles: Int
    public var planned: Int
    public var timing: String
    public var steps: [Int]?
    /// Five numbers a cycle (PracticeRecord.cycleSteps, flat).
    public var cycleSteps: [Int]?
    public var device: String?
    public var manual: Bool?

    public init(_ record: PracticeRecord) {
        id = record.id; start = record.start.text; seconds = record.seconds; cycles = record.cycles
        planned = record.planned; timing = record.timing.rawValue; steps = record.steps
        cycleSteps = record.cycleSteps.map { Array($0.joined()) }
        device = record.device; manual = record.manual ? true : nil
    }
    public var practice: PracticeRecord? {
        guard let start = PracticeTime(start), let timing = TimingMode(rawValue: timing) else { return nil }
        var rows: [[Int]]?
        if let cycleSteps {
            guard let read = PracticeRecord.rows(cycleSteps) else { return nil }
            rows = read
        }
        return PracticeRecord(id: id, start: start, seconds: seconds, cycles: cycles, planned: planned,
                              timing: timing, steps: steps, cycleSteps: rows, device: device, manual: manual ?? false)
    }
}

public struct PracticeOperation: Codable, Equatable, Sendable {
    public var id: String
    public var schemaVersion = 1
    public var originInstallationId: String
    public var writerRevision: Int
    public var operationId: String
    public var deleted: Bool
    public var record: SyncedRecord?

    public var key: String { Self.key(id) }
    public static func key(_ id: String) -> String {
        Data(id.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    public var valid: Bool {
        schemaVersion == 1 && (1...100).contains(id.count) && writerRevision > 0
            && writerRevision <= 9_007_199_254_740_991
            && (16...80).contains(originInstallationId.count) && (16...80).contains(operationId.count)
            && (deleted ? record == nil : record?.practice != nil && record?.id == id)
    }
    // Encode a tombstone's record as explicit null, as the shared Firestore contract requires.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(originInstallationId, forKey: .originInstallationId)
        try c.encode(writerRevision, forKey: .writerRevision); try c.encode(operationId, forKey: .operationId)
        try c.encode(deleted, forKey: .deleted); try c.encode(record, forKey: .record)
    }
}

public struct AccountHistory: Codable, Equatable, Sendable {
    public var version = 1
    public var uid: String
    public var documents: [String: PracticeOperation] = [:]
    public var pending: [String: PracticeOperation] = [:]
    public var conflicts: [String: PracticeOperation] = [:]
    public var migration: String?
    /// Timestamp of the latest server snapshot. Re-query inclusively so tied timestamps aren't lost.
    public var cursor: String?

    public init(uid: String) { self.uid = uid }
    public var history: PracticeHistory { PracticeHistory(documents.values.filter { !$0.deleted }.compactMap { $0.record?.practice }) }

    public mutating func change(to history: PracticeHistory, installation: String,
                                newID: () -> String = { UUID().uuidString }) throws {
        let before = Dictionary(self.history.records.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(history.records.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in Set(before.keys).union(after.keys) where before[id] != after[id] {
            let key = PracticeOperation.key(id), previous = documents[key]
            if let previous, previous.originInstallationId != installation { throw SyncError.foreignPractice }
            let operation = PracticeOperation(id: id, originInstallationId: installation,
                writerRevision: (previous?.writerRevision ?? 0) + 1, operationId: newID(),
                deleted: after[id] == nil, record: after[id].map(SyncedRecord.init))
            documents[key] = operation; pending[key] = operation
        }
    }

    public mutating func accept(_ remote: PracticeOperation, acknowledgement: String? = nil) throws {
        guard remote.valid else { throw SyncError.invalidRecord }
        let key = remote.key
        if let queued = pending[key] {
            if remote.originInstallationId != queued.originInstallationId
                || (remote.writerRevision == queued.writerRevision && (remote.operationId != queued.operationId || remote.record != queued.record || remote.deleted != queued.deleted)) {
                conflicts[key] = queued; pending.removeValue(forKey: key)
            } else if remote.writerRevision < queued.writerRevision { return }
            else if remote.operationId == queued.operationId || acknowledgement == queued.operationId
                || remote.writerRevision > queued.writerRevision { pending.removeValue(forKey: key) }
        }
        if let previous = documents[key], previous.originInstallationId == remote.originInstallationId,
           previous.writerRevision > remote.writerRevision { return }
        documents[key] = remote
    }

    /// Whether these are all here already, just as they are, with nothing waiting to be sent: a sync that
    /// found nothing new.
    public func hasAll(_ operations: [PracticeOperation], through timestamp: String?) -> Bool {
        pending.isEmpty && cursor == timestamp && operations.allSatisfy { documents[$0.key] == $0 }
    }

    public enum SyncError: LocalizedError {
        case foreignPractice, invalidRecord
        public var errorDescription: String? {
            switch self {
            case .foreignPractice: return "This practice belongs to another device. Its cloud copy was kept."
            case .invalidRecord: return "The cloud history contains an unreadable practice. Your local copy was kept."
            }
        }
    }
}
