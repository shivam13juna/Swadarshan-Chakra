import test from "node:test";
import { readFile } from "node:fs/promises";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { doc, setDoc, updateDoc, getDoc, getDocs, collection, deleteDoc, serverTimestamp } from "firebase/firestore";

const environment = await initializeTestEnvironment({ projectId: "demo-chakra",
  firestore: { host: "127.0.0.1", port: 8080, rules: await readFile("firestore.rules", "utf8") } });
const alice = environment.authenticatedContext("alice", { auth_time: Math.floor(Date.now() / 1000) }).firestore();
const bob = environment.authenticatedContext("bob", { auth_time: Math.floor(Date.now() / 1000) }).firestore();
const guest = environment.unauthenticatedContext().firestore();
const root = db => doc(db, "users/alice");
const entry = db => doc(db, "users/alice/practices/c2Vzc2lvbg");
const data = (revision = 1, seconds = 600) => ({ id: "session", schemaVersion: 1,
  originInstallationId: "12345678-1234-1234-1234-123456789012", writerRevision: revision,
  operationId: `12345678-1234-1234-1234-${String(revision).padStart(12,"0")}`, deleted: false,
  record: { id: "session", start: "2026-12-10T06:30:00+05:30", seconds, cycles: 2, planned: 3, timing: "freestyle" }, updatedAt: serverTimestamp() });

await test("account and revision security against the Firestore emulator", async t => {
  await t.test("guests and other UIDs cannot provision or read an account", async () => {
    await assertFails(setDoc(root(guest), { state: "active" }));
    await assertFails(setDoc(root(bob), { state: "active" }));
    await assertSucceeds(setDoc(root(alice), { state: "active" }));
    await assertFails(getDoc(root(bob)));
    await assertFails(getDocs(collection(bob, "users/alice/practices")));
  });
  await t.test("a newer revision can reduce time and completed cycles", async () => {
    await assertSucceeds(setDoc(entry(alice), data()));
    const shorter = data(2, 100); shorter.record.cycles = 1;
    await assertSucceeds(setDoc(entry(alice), shorter));
    await assertFails(setDoc(entry(alice), data()));
    await assertFails(setDoc(entry(bob), data(3)));
    await assertFails(setDoc(entry(guest), data(3)));
  });
  await t.test("ownership, same revisions, schema and payload are enforced", async () => {
    await assertFails(setDoc(entry(alice), data(2)));
    const foreign = data(3); foreign.originInstallationId = "different-installation-123456";
    await assertFails(setDoc(entry(alice), foreign));
    const extra = data(3); extra.secret = "unexpected"; await assertFails(setDoc(entry(alice), extra));
    const bad = data(3); bad.record.cycles = 200; await assertFails(setDoc(entry(alice), bad));
    const manual = data(3); manual.record.manual = true; await assertFails(setDoc(entry(alice), manual));
    const timestamp = data(3); timestamp.updatedAt = "yesterday"; await assertFails(setDoc(entry(alice), timestamp));
  });
  await t.test("cycle rewind is a tombstone; only a newer revision restores it", async () => {
    const tombstone = data(3); tombstone.deleted = true; tombstone.record = null;
    await assertSucceeds(setDoc(entry(alice), tombstone));
    await assertFails(setDoc(entry(alice), data(2)));
    await assertSucceeds(setDoc(entry(alice), data(4, 40)));
    await assertFails(deleteDoc(entry(alice)));
  });
  await t.test("each cycle's step times are optional, five numbers a cycle, and never on a manual entry", async () => {
    const detailed = data(5); detailed.record.steps = [120, 100, 95, 111, 52];
    detailed.record.cycleSteps = [60, 50, 47, 55, 26, 60, 50, 48, 56, 26];
    await assertSucceeds(setDoc(entry(alice), detailed));
    const short = data(6); short.record.cycleSteps = [60, 50, 47, 55, 26]; await assertFails(setDoc(entry(alice), short));
    const nested = data(6); nested.record.cycleSteps = { first: [60, 50, 47, 55, 26] }; await assertFails(setDoc(entry(alice), nested));
    const manual = data(6); manual.record = { ...manual.record, cycles: 3, planned: 3, manual: true };
    await assertSucceeds(setDoc(entry(alice), manual));
    const manualDetailed = data(7); manualDetailed.record = { ...manual.record, cycleSteps: Array(15).fill(40) };
    await assertFails(setDoc(entry(alice), manualDetailed));
    const cleared = data(7); cleared.record.cycleSteps = null; await assertSucceeds(setDoc(entry(alice), cleared));
  });
  await t.test("deletion blocks stale clients permanently and permits resumable erasure", async () => {
    const stale = environment.authenticatedContext("alice", { auth_time: 1 }).firestore();
    await assertFails(updateDoc(root(stale), { state: "deleted" }));
    await assertSucceeds(updateDoc(root(alice), { state: "deleted" }));
    await assertFails(setDoc(entry(alice), data(5)));
    await assertFails(setDoc(doc(alice, "users/alice/practices/new"), data()));
    await assertSucceeds(deleteDoc(entry(alice)));
    await assertFails(updateDoc(root(alice), { state: "active" }));
    await assertFails(deleteDoc(root(alice)));
    await assertFails(setDoc(root(alice), { state: "active" }));
  });
});
await environment.cleanup();
