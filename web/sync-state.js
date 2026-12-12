import { PracticeHistory, recordFromJSON, recordJSON } from "./history.js";

export const documentKey = id => btoa(String.fromCharCode(...new TextEncoder().encode(id)))
  .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
export const blankProfile = uid => ({ version: 1, uid, documents: {}, pending: {}, conflicts: {}, migration: null });
export const profileHistory = p => new PracticeHistory(Object.values(p.documents)
  .filter(op => !op.deleted).map(op => recordFromJSON(op.record)).filter(Boolean));
const payload = r => r ? JSON.parse(recordJSON(r)) : null;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

export function changeProfile(profile, installation, change, newID = () => crypto.randomUUID()) {
  const before = profileHistory(profile);
  const after = new PracticeHistory(before.records);
  const result = change(after);
  const oldRecords = new Map(before.records.map(r => [r.id, r]));
  const newRecords = new Map(after.records.map(r => [r.id, r]));
  for (const id of new Set([...oldRecords.keys(), ...newRecords.keys()])) {
    const record = payload(newRecords.get(id));
    if (same(payload(oldRecords.get(id)), record)) continue;
    const key = documentKey(id), previous = profile.documents[key];
    if (previous && previous.originInstallationId !== installation) throw new Error("This practice belongs to another device. Its cloud copy was kept.");
    const op = { id, schemaVersion: 1, originInstallationId: installation,
      writerRevision: (previous?.writerRevision ?? 0) + 1, operationId: newID(), deleted: !record, record };
    profile.documents[key] = op;
    profile.pending[key] = op;
  }
  return result;
}

// Do not acknowledge a newer local revision while an older upload is still in flight.
export function acceptRemote(profile, remote, acknowledgement = null) {
  if (remote.schemaVersion !== 1 || typeof remote.id !== "string" || remote.id.length < 1 || remote.id.length > 100
      || !Number.isSafeInteger(remote.writerRevision) || remote.writerRevision < 1
      || !/^[A-Za-z0-9-]{16,80}$/.test(remote.originInstallationId) || !/^[A-Za-z0-9-]{16,80}$/.test(remote.operationId)
      || typeof remote.deleted !== "boolean" || (remote.deleted ? remote.record !== null
        : !recordFromJSON(remote.record) || remote.record.id !== remote.id)) throw new Error("The cloud history contains an unreadable practice.");
  const key = documentKey(remote.id);
  const pending = profile.pending[key];
  if (pending) {
    if (remote.originInstallationId !== pending.originInstallationId
        || (remote.writerRevision === pending.writerRevision && (remote.operationId !== pending.operationId
          || remote.deleted !== pending.deleted || !same(payload(recordFromJSON(remote.record)), payload(recordFromJSON(pending.record)))))) {
      profile.conflicts[key] = pending;
      delete profile.pending[key];
    } else if (remote.writerRevision < pending.writerRevision) return;
    else if (remote.operationId === pending.operationId || acknowledgement === pending.operationId
        || remote.writerRevision > pending.writerRevision) delete profile.pending[key];
  }
  const previous = profile.documents[key];
  if (!previous || remote.originInstallationId !== previous.originInstallationId
      || remote.writerRevision >= previous.writerRevision) profile.documents[key] = remote;
}

// A single IndexedDB transaction owns both history and the upload queue, even across tabs.
export class AccountStorage {
  constructor(db) { this.db = db; }
  static async open(name = "chakra-accounts") {
    const db = await new Promise((resolve, reject) => {
      const req = indexedDB.open(name, 1);
      req.onupgradeneeded = () => req.result.createObjectStore("profiles");
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
    return new AccountStorage(db);
  }
  async update(uid, change = () => {}) {
    return new Promise((resolve, reject) => {
      const tx = this.db.transaction("profiles", "readwrite");
      const store = tx.objectStore("profiles");
      const req = store.get(uid);
      let profile, result, failure;
      req.onsuccess = () => {
        try {
          profile = req.result ?? blankProfile(uid);
          if (profile.uid !== uid || profile.version !== 1) throw new Error("This account's saved history cannot be read.");
          result = change(profile);
          store.put(profile, uid);
        } catch (error) { failure = error; tx.abort(); }
      };
      tx.oncomplete = () => resolve({ profile, result });
      tx.onabort = tx.onerror = () => reject(failure ?? tx.error ?? new Error("History could not be saved."));
    });
  }
  async remove(uid) {
    await new Promise((resolve, reject) => {
      const tx = this.db.transaction("profiles", "readwrite");
      tx.objectStore("profiles").delete(uid);
      tx.oncomplete = resolve; tx.onabort = tx.onerror = () => reject(tx.error);
    });
  }
}
