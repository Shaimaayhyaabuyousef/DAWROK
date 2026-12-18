// Deletes old working data that nobody reads any more. Run it after the
// daily backup. Without --apply it only counts what it would delete.
//
//   set GOOGLE_APPLICATION_CREDENTIALS=C:\keys\dawrok-admin.json
//   node scripts/cleanup_old_data.mjs            (counts only)
//   node scripts/cleanup_old_data.mjs --apply    (deletes)
//
// Kept for ever: bookings (the facility's records), admin audit logs, credit,
// recharge requests and subscriptions (money), reports.
// The free plan allows 20,000 deletes a day: --max (default 5000) caps a run.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

const apply = process.argv.includes('--apply');
const maxAt = process.argv.indexOf('--max');
const MAX = maxAt > 0 ? Number(process.argv[maxAt + 1]) : 5000;
initializeApp(process.env.FIRESTORE_EMULATOR_HOST ? { projectId: 'demo-dawrok' } : { credential: applicationDefault() });
const db = getFirestore();
const daysAgo = n => Timestamp.fromMillis(Date.now() - n * 86400000);

// What is old, and why it can go.
const rules = [
  ['queue_logs', 'createdAt', 30, 'window scan log; the screen shows the last 10'],
  ['events', 'createdAt', 90, 'citizen notifications older than 90 days, only once read', d => d.get('read') === true],
  ['booking_days', 'updatedAt', 60, "a citizen's one-ticket-a-day guard for past days"],
  ['days', 'updatedAt', 60, "a queue's ticket counter for past days"],
];
let total = 0;
for (const [group, field, age, why, keep = () => true] of rules) {
  let found = 0;
  const writer = apply ? db.bulkWriter() : null;
  let last = null;
  while (total < MAX) {
    let q = db.collectionGroup(group).where(field, '<', daysAgo(age)).orderBy(field).limit(300);
    if (last) q = q.startAfter(last);
    const page = await q.get();
    for (const d of page.docs) {
      if (!keep(d) || total >= MAX) continue;
      found++; total++;
      writer?.delete(d.ref);
    }
    if (page.size < 300) break;
    last = page.docs.at(-1);
  }
  await writer?.close();
  console.log(`${apply ? 'deleted' : 'would delete'} ${found} ${group} older than ${age} days (${why})`);
}
if (total >= MAX) console.log(`stopped at --max ${MAX}; run again tomorrow for the rest`);
if (!apply) console.log('nothing deleted: add --apply to delete');
