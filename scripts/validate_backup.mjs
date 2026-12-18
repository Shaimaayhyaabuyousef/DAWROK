// Backup and restore, end to end on the emulator: seed documents of every
// kind, back up, empty the database, restore, and compare.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

assert.ok(process.env.FIRESTORE_EMULATOR_HOST, 'run inside the emulator');
initializeApp({ projectId: 'demo-dawrok' });
const db = getFirestore();
const at = Timestamp.fromMillis(1797500000123);
const photo = Buffer.from([0xff, 0xd8, 0xff, 0x00, 0x10, 0x4a]);
const seed = {
  'facilities/b1': { name: 'بنك فلسطين', isActive: true, createdAt: at, tags: ['a', 1, null], nested: { deep: { at } } },
  'facilities/b1/queues/window_1': { service: 'Customer Service', capacity: 40 },
  'facilities/b1/queues/window_1/days/20261218': { reserved: 151, slots: { '0930': 3 } },
  'citizen_accounts/u1/events/e1': { type: 'booking', read: false, createdAt: at },
  'profile_photos/u1': { bytes: photo },
  'bookings/t1': { facility: db.doc('facilities/b1'), status: 'waiting' },
};
for (const [p, d] of Object.entries(seed)) await db.doc(p).set(d);

const dir = mkdtempSync(path.join(tmpdir(), 'dawrok-backup-'));
const run = (...a) => execFileSync('node', a, { env: process.env, encoding: 'utf8' });
console.log(run('scripts/backup_firestore.mjs', dir).trim());
const [file] = readdirSync(dir);
await db.recursiveDelete(db.collection('facilities'));
for (const p of ['citizen_accounts/u1/events/e1', 'profile_photos/u1', 'bookings/t1']) await db.doc(p).delete();
assert.equal((await db.doc('facilities/b1/queues/window_1/days/20261218').get()).exists, false);
console.log(run('scripts/restore_backup.mjs', path.join(dir, file)).trim());

for (const [p, want] of Object.entries(seed)) {
  const got = (await db.doc(p).get()).data();
  assert.ok(got, p + ' restored');
  for (const [k, v] of Object.entries(want)) {
    if (v instanceof Timestamp) assert.ok(v.isEqual(got[k]), p + '.' + k);
    else if (Buffer.isBuffer(v)) assert.ok(v.equals(Buffer.from(got[k])), p + '.' + k);
    else if (v?.path) assert.equal(got[k].path, v.path, p + '.' + k);
    else if (k === 'nested') assert.ok(got.nested.deep.at.isEqual(at));
    else assert.deepEqual(got[k], v, p + '.' + k);
  }
}
// The cleanup only counts without --apply, and keeps bookings.
console.log(run('scripts/cleanup_old_data.mjs').trim());
assert.ok((await db.doc('bookings/t1').get()).exists);
console.log('backup: PASS');
