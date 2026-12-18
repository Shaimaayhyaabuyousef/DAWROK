// Daily backup of the whole database to a folder on this computer.
// Works on the free Spark plan (Google's managed backups need Blaze).
//
//   set GOOGLE_APPLICATION_CREDENTIALS=C:\keys\dawrok-admin.json
//   node scripts/backup_firestore.mjs D:\dawrok-backups
//
// Writes <folder>/dawrok-YYYYMMDD-HHMM.jsonl: one line per document, every
// collection and subcollection, with timestamps, bytes (photos) and
// references kept exactly. Keeps the newest 14 backups and deletes older ones.
// The backup holds citizens' personal data: keep it on this computer or an
// encrypted drive. NEVER put it in the repository or a public place.
import { createWriteStream, mkdirSync, readdirSync, rmSync, statSync } from 'node:fs';
import path from 'node:path';
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore, Timestamp, GeoPoint, DocumentReference } from 'firebase-admin/firestore';

const folder = process.argv[2];
if (!folder) throw new Error('Usage: node scripts/backup_firestore.mjs <backup folder>');
const KEEP = Number(process.env.DAWROK_BACKUPS_KEPT || 14);
initializeApp(process.env.FIRESTORE_EMULATOR_HOST ? { projectId: 'demo-dawrok' } : { credential: applicationDefault() });
const db = getFirestore();

export function encode(v) {
  if (v instanceof Timestamp) return { __t: 'ts', s: v.seconds, n: v.nanoseconds };
  if (Buffer.isBuffer(v) || v instanceof Uint8Array) return { __t: 'bytes', b64: Buffer.from(v).toString('base64') };
  if (v instanceof GeoPoint) return { __t: 'geo', lat: v.latitude, lng: v.longitude };
  if (v instanceof DocumentReference) return { __t: 'ref', path: v.path };
  if (Array.isArray(v)) return v.map(encode);
  if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, encode(x)]));
  return v;
}

mkdirSync(folder, { recursive: true });
const stamp = new Date().toISOString().slice(0, 16).replace(/[-:]/g, '').replace('T', '-');
const file = path.join(folder, `dawrok-${stamp}.jsonl`);
const out = createWriteStream(file);
let docs = 0;
async function dump(collection) {
  // Pages of 300, so a large collection never sits in memory at once.
  let last = null;
  for (;;) {
    let q = collection.orderBy('__name__').limit(300);
    if (last) q = q.startAfter(last);
    const page = await q.get();
    for (const d of page.docs) {
      out.write(JSON.stringify({ path: d.ref.path, data: encode(d.data()) }) + '\n');
      docs++;
      for (const sub of await d.ref.listCollections()) await dump(sub);
    }
    if (page.size < 300) break;
    last = page.docs.at(-1);
  }
}
const t0 = Date.now();
for (const c of await db.listCollections()) await dump(c);
// Subcollections under documents that no longer exist are kept too.
await new Promise(r => out.end(r));
console.log(`backup: ${docs} documents in ${((Date.now() - t0) / 1000).toFixed(0)} s -> ${file} (${(statSync(file).size / 1e6).toFixed(1)} MB)`);

const old = readdirSync(folder).filter(f => /^dawrok-\d{8}-\d{4}\.jsonl$/.test(f)).sort().slice(0, -KEEP);
for (const f of old) rmSync(path.join(folder, f));
if (old.length) console.log(`removed ${old.length} older backups; kept the newest ${KEEP}`);
