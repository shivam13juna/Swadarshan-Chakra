import Foundation
import MeditationCore

struct PracticeSyncTests {
    func revisionsAndAccountBoundaries() throws {
        let installation = "12345678-1234-1234-1234-123456789012"
        let record = PracticeRecord.manuallyAdded(id: "a/session/चक्र", start: PracticeTime("2026-12-10T06:30:00+05:30")!, seconds: 600, cycles: 2)!
        var profile = AccountHistory(uid: "alice")
        try profile.change(to: PracticeHistory([record]), installation: installation)
        let first = profile.pending.values.first!, key = first.key
        Check.isFalse(key.contains("/")); Check.equal(first.writerRevision, 1)
        try profile.accept(first); Check.equal(profile.pending.count, 0)
        try profile.change(to: PracticeHistory(), installation: installation)
        let tombstone = profile.pending[key]!
        Check.equal(tombstone.writerRevision, 2); Check.isTrue(tombstone.deleted)
        Check.isNil(tombstone.record)
        try profile.accept(first, acknowledgement: first.operationId)
        Check.equal(profile.pending[key]?.writerRevision, 2); Check.isTrue(profile.history.isEmpty)
        let shorter = PracticeRecord.manuallyAdded(id: record.id, start: record.start, seconds: 100, cycles: 1)!
        try profile.change(to: PracticeHistory([shorter]), installation: installation)
        Check.equal(profile.pending[key]?.writerRevision, 3)
        try profile.accept(tombstone)
        Check.equal(profile.history.records.first?.seconds, 100)
        let bytes = try JSONEncoder().encode(profile)
        let restored = try JSONDecoder().decode(AccountHistory.self, from: bytes)
        Check.equal(restored, profile)
        Check.equal(restored.history.records.first?.start.text, record.start.text)
        Check.isTrue(AccountHistory(uid: "bob").history.isEmpty)
        Check.throwsError(try profile.change(to: PracticeHistory(), installation: "another-installation"))
        let before = profile
        try profile.change(to: profile.history, installation: installation)
        Check.equal(before, profile)
        var conflicting = profile.pending[key]!
        conflicting.operationId = UUID().uuidString
        try profile.accept(conflicting)
        Check.equal(profile.conflicts.count, 1); Check.equal(profile.pending.count, 0)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tombstone)) as! [String: Any]
        Check.isTrue(json["record"] is NSNull)
        Check.isFalse(String(decoding: profile.history.document(), as: UTF8.self).contains("writerRevision"))
    }
}
