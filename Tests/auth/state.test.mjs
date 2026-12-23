import test from "node:test";
import assert from "node:assert/strict";
import "fake-indexeddb/auto";
import { AccountStorage, blankProfile, changeProfile, acceptRemote, profileHistory, documentKey } from "../../web/sync-state.js";
import { manuallyAddedRecord, makeRecord } from "../../web/history.js";

const installation = "12345678-1234-1234-1234-123456789012";
const record = (seconds = 600) => manuallyAddedRecord("a/session/चक्र", "2026-12-10T06:30:00+05:30", seconds, 2);
test("sync reductions, tombstones and restoration replace longer records under the same ID", () => {
  const p = blankProfile("a"), r = record(), key = documentKey(r.id);
  changeProfile(p, installation, h => h.upsert(r));
  const old = structuredClone(p.pending[key]);
  acceptRemote(p, old); assert.equal(Object.keys(p.pending).length, 0);
  changeProfile(p, installation, h => h.upsert(record(200)));
  assert.equal(p.pending[key].writerRevision, 2);
  changeProfile(p, installation, h => h.remove(r.id));
  assert.equal(p.pending[key].deleted, true); assert.equal(p.pending[key].record, null);
  acceptRemote(p, old); assert.equal(profileHistory(p).records.length, 0);
  changeProfile(p, installation, h => h.upsert(record(100)));
  assert.equal(p.pending[key].writerRevision, 4);
  assert.equal(profileHistory(p).records[0].seconds, 100);
  assert.equal(profileHistory(p).records[0].start, "2026-12-10T06:30:00+05:30");
  assert(!key.includes("/"));
});
test("an old acknowledgement never removes a newer queued correction", () => {
  const p = blankProfile("a"), r = record(), key = documentKey(r.id);
  changeProfile(p, installation, h => h.upsert(r)); const old = structuredClone(p.pending[key]);
  changeProfile(p, installation, h => h.upsert(record(100)));
  acceptRemote(p, old, old.operationId);
  assert.equal(p.pending[key].writerRevision, 2);
  acceptRemote(p, structuredClone(p.pending[key]));
  assert.equal(Object.keys(p.pending).length, 0);
});
test("same-revision conflicts preserve the local payload for review", () => {
  const p = blankProfile("a"), r = record(), key = documentKey(r.id);
  changeProfile(p, installation, h => h.upsert(r));
  const remote = structuredClone(p.pending[key]); remote.record.seconds = 100;
  acceptRemote(p, remote);
  assert.equal(p.conflicts[key].record.seconds, 600);
  assert.equal(profileHistory(p).records[0].seconds, 100);
});
test("profile transactions isolate accounts, serialize tabs and roll back failures", async () => {
  const storage = await AccountStorage.open("test-" + crypto.randomUUID());
  const first = await storage.update("a", p => changeProfile(p, installation, h => h.upsert(record())));
  const other = await storage.update("b");
  assert.equal(other.profile.uid, "b"); assert.equal(profileHistory(other.profile).records.length, 0);
  await assert.rejects(storage.update("a", p => { p.documents = {}; throw new Error("quota simulation"); }));
  assert.deepEqual((await storage.update("a")).profile, first.profile);
  await Promise.all([storage.update("a", p => { p.migration = "kept"; }), storage.update("a", p => changeProfile(p, installation, h => h.upsert(record(100))))]);
  const final = (await storage.update("a")).profile;
  assert.equal(final.migration, "kept"); assert.equal(profileHistory(final).records[0].seconds, 100);
  assert.equal(Object.keys(final.pending).length, 1);
  storage.db.close();
});
test("foreign installation cannot mutate a remote practice; duplicate checkpoints coalesce", () => {
  const p = blankProfile("a"); changeProfile(p, installation, h => h.upsert(record()));
  const before = structuredClone(p);
  changeProfile(p, installation, h => h.upsert(record())); assert.deepEqual(p, before);
  assert.throws(() => changeProfile(p, "different-installation-id", h => h.upsert(record(20))));
});
test("each cycle's step times sync flat and read back as rows", () => {
  const p = blankProfile("a");
  const detailed = makeRecord({ id: "detailed", start: "2026-12-10T06:30:00+05:30", seconds: 491, cycles: 2, planned: 3,
    timing: "freestyle", steps: [119, 102, 97, 112, 61], cycleSteps: [[61, 52, 48, 57, 30], [58, 50, 49, 55, 31]], device: "web" });
  changeProfile(p, installation, h => h.upsert(detailed));
  const op = p.pending[documentKey("detailed")];
  assert.deepEqual(op.record.cycleSteps, [61, 52, 48, 57, 30, 58, 50, 49, 55, 31]);
  assert(op.record.cycleSteps.every(value => !Array.isArray(value)), "Firestore keeps no lists within lists");
  acceptRemote(p, structuredClone(op));
  assert.deepEqual(profileHistory(p).records[0].cycleSteps, [[61, 52, 48, 57, 30], [58, 50, 49, 55, 31]]);
  assert.equal(Object.keys(p.pending).length, 0);
});
