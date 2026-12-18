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
  // listDocuments also returns documents that exist only as the parent of a
  // subcollection; they are read 300 at a time.
  const refs = await collection.listDocuments();
  for (let i = 0; i < refs.length; i += 300) {
    const chunk = refs.slice(i, i + 300);
    const snaps = await db.getAll(...chunk);
    for (const d of snaps) {
      if (d.exists) {
        out.write(JSON.stringify({ path: d.ref.path, data: encode(d.data()) }) + '\n');
        docs++;
      }
      for (const sub of await d.ref.listCollections()) await dump(sub);
    }
  }
}
// Every document read counts against the free plan's 50,000 reads a day,
// which the app needs too. Count first (a count costs 1 read per 1000).
const top = await db.listCollections();
let estimate = 0;
for (const c of top) estimate += (await c.count().get()).data().count;
const LIMIT = Number(process.env.DAWROK_BACKUP_READ_LIMIT || 30000);
if (!process.env.FIRESTORE_EMULATOR_HOST && estimate > LIMIT && !process.argv.includes('--force')) {
  out.destroy(); rmSync(file, { force: true });
  throw new Error(`About ${estimate}+ documents: a backup would use most of the day's 50,000 free reads and stop the app. ` +
    'Move to Google\'s managed daily backups (Blaze plan), or run with --force at night.');
}
const t0 = Date.now();
for (const c of top) await dump(c);
await new Promise(r => out.end(r));
console.log(`backup: ${docs} documents in ${((Date.now() - t0) / 1000).toFixed(0)} s -> ${file} (${(statSync(file).size / 1e6).toFixed(1)} MB)`);

const old = readdirSync(folder).filter(f => /^dawrok-\d{8}-\d{4}\.jsonl$/.test(f)).sort().slice(0, -KEEP);
for (const f of old) rmSync(path.join(folder, f));
if (old.length) console.log(`removed ${old.length} older backups; kept the newest ${KEEP}`);
