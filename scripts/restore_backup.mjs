// Restores a backup made by backup_firestore.mjs.
//
// Test a restore (do this once a month): start the emulator, restore into
// it, and open the app or the admin dashboard against the emulator.
//   npx firebase-tools emulators:start --only firestore --project demo-dawrok
//   set FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
//   node scripts/restore_backup.mjs D:\dawrok-backups\dawrok-20261218-0300.jsonl
//
// Restoring into the real project replaces live data, so it needs both the
// project's credentials and --to-project dawrok-f908e typed out in full.
import { createReadStream } from 'node:fs';
import { createInterface } from 'node:readline';
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore, Timestamp, GeoPoint } from 'firebase-admin/firestore';

const file = process.argv[2];
const target = process.argv.indexOf('--to-project') > 0 ? process.argv[process.argv.indexOf('--to-project') + 1] : null;
if (!file) throw new Error('Usage: node scripts/restore_backup.mjs <backup.jsonl> [--to-project dawrok-f908e]');
const emulator = process.env.FIRESTORE_EMULATOR_HOST;
if (!emulator && target !== 'dawrok-f908e') {
  throw new Error('Set FIRESTORE_EMULATOR_HOST to test a restore, or add --to-project dawrok-f908e to restore the real database.');
}
initializeApp(emulator ? { projectId: 'demo-dawrok' } : { credential: applicationDefault(), projectId: target });
const db = getFirestore();

function decode(v) {
  if (Array.isArray(v)) return v.map(decode);
  if (v && typeof v === 'object') {
    if (v.__t === 'ts') return new Timestamp(v.s, v.n);
    if (v.__t === 'bytes') return Buffer.from(v.b64, 'base64');
    if (v.__t === 'geo') return new GeoPoint(v.lat, v.lng);
    if (v.__t === 'ref') return db.doc(v.path);
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, decode(x)]));
  }
  return v;
}

const writer = db.bulkWriter();
let n = 0;
for await (const line of createInterface({ input: createReadStream(file) })) {
  if (!line.trim()) continue;
  const { path, data } = JSON.parse(line);
  writer.set(db.doc(path), decode(data));
  n++;
}
await writer.close();
console.log(`restored ${n} documents into ${emulator ? 'the emulator at ' + emulator : target}`);
