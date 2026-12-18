// Load test: 1000 virtual citizens against the Firestore emulator, with the
// real rules. Each booking is the same transaction as BookingService.reserve
// (guard, credit charge when due, the queue's day counter, ticket, event).
//
//   1. Steady: 1000 book one queue, arriving evenly over two minutes, to
//      measure how many bookings a second one queue takes.
//   2. Browse: 1000 open the facility list and the first 20 cards' services.
//   3. Spread: 1000 book across 9 facilities at once, with the app's retry.
//   4. Rush: all 1000 book the same queue at the same moment (a bank opens
//      bookings at 8:00), without retry.
//   5. The same rush with the app's wait-and-retry after a conflict.
//
// The emulator runs on one machine and is slower than Firestore, so the
// absolute times are not production times. What it shows is where requests
// queue up and fail: the documents every booking must write.
import { readFileSync } from 'node:fs';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';

const USERS = Number(process.env.USERS || 1000);
const env = await initializeTestEnvironment({ projectId: 'demo-dawrok', firestore: {
  rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
}});
const stamp = () => firebase.firestore.FieldValue.serverTimestamp();
const seed = (path, data) => env.withSecurityRulesDisabled(c => c.firestore().doc(path).set(data));

const wall = d => { const [h, m] = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Gaza', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(d).split(':').map(Number); return h * 60 + m; };
let ms = Math.ceil((Date.now() + 40 * 60000) / 1800000) * 1800000;
if (wall(new Date(ms)) > 1380) ms += 2 * 3600000;
const time = new Date(ms), ts = firebase.firestore.Timestamp.fromDate(time);
const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Gaza' }).format(time).replaceAll('-', '');
const slotOf = t => t.toISOString().slice(11, 16).replace(':', '');
// B books half an hour later: a citizen holds one ticket per arrival time.
const later = new Date(ms + 1800000), steadyAt = new Date(ms + 900000), retryAt = new Date(ms + 2700000);

async function facility(fid) {
  await seed(`users/owner_${fid}`, { role: 'facility', status: 'active', facilityId: fid });
  await seed(`facilities/${fid}`, { ownerUid: `owner_${fid}`, name: 'Facility ' + fid, facilityNumber: fid, isActive: true, isOnline: true });
  await seed(`facilities/${fid}/services/general`, { name: 'General', isActive: true });
  await seed(`facilities/${fid}/queues/window_1`, { windowNumber: 1, service: 'General', serviceId: 'general', schemaVersion: 3,
    capacity: 100000, rewardCapacity: 0, windowCount: 1, waitingMinutes: 10, shift: 'morning', startsAtMinutes: 0, endsAtMinutes: 1440, isActive: true, archived: false });
  await seed(`credits/${fid}`, { balance: 1000, lastTopup: 'seed', updatedAt: ts });
}

// Mirrors BookingService.reserve.
// retries: the app's wait-and-retry after a conflict (BookingService.conflictWait).
// A refusal is retried, as the app does, only when it is a proven race: the
// queue's counter moved since this attempt read it.
let stopRetries = false;
async function book(db, uid, fid, at = time, retries = 0) {
  for (let n = 0; ; n++) {
    const seen = {};
    try {
      return await bookOnce(db, uid, fid, at, seen);
    } catch (e) {
      if (stopRetries || n >= retries || !['aborted', 'permission-denied'].includes(e.code)) throw e;
      if (e.code === 'permission-denied') {
        const now = (await db.doc(`facilities/${fid}/queues/window_1/days/${day}`).get({ source: 'server' })).data()?.reserved ?? 0;
        if (now === seen.reserved) throw e;
      }
      await new Promise(r => setTimeout(r, 200 + Math.random() * 1000 * Math.min(n + 1, 4)));
    }
  }
}
async function bookOnce(db, uid, fid, at, seen = {}) {
  const ts = firebase.firestore.Timestamp.fromDate(at), slot = slotOf(at);
  const q = 'window_1', ticket = db.collection('bookings').doc();
  const guard = db.doc(`users/${uid}/booking_days/${day}`);
  const cap = db.doc(`facilities/${fid}/queues/${q}/days/${day}`);
  const credit = db.doc(`credits/${fid}`);
  let tries = 0;
  await db.runTransaction(async tx => {
    tries++;
    const c = (await tx.get(cap)).data() ?? { reserved: 0 };
    seen.reserved = c.reserved;
    const due = c.reserved % 150 === 0;
    const have = due ? await tx.get(credit) : null;
    const g = (await tx.get(guard)).data() ?? {};
    tx.set(guard, { uid, queues: { ...g.queues, [`${fid}|General`]: ticket.id }, slots: { ...g.slots, [slot]: ticket.id }, updatedAt: stamp() });
    if (due) tx.update(credit, { balance: have.data().balance - 1, chargeQueue: q, chargeDay: day, chargeNo: c.reserved + 1, updatedAt: stamp() });
    tx.set(cap, { reserved: c.reserved + 1, lastSlotStart: ts, slots: { [slot]: (c.slots?.[slot] ?? 0) + 1 },
      rewardReserved: c.rewardReserved ?? 0, lastBookingId: ticket.id, updatedAt: stamp() }, { merge: true });
    tx.set(ticket, { citizenId: uid, citizenName: uid, facilityId: fid, facilityName: 'Facility ' + fid, queueId: q,
      windowNumber: 0, windowCount: 1, routingVersion: 2, arrivalMinutes: 15, endsAtMinutes: 1440, service: 'General', serviceId: 'general',
      queuePosition: c.reserved + 1, dayKey: day, slot, slotStart: ts, status: 'waiting', checkedIn: false, postponements: 0,
      createdAt: stamp(), reward: 'none' });
    tx.set(db.doc(`citizen_accounts/${uid}/events/book_${ticket.id}`), { type: 'booking', bookingId: ticket.id, delta: 0, read: false, createdAt: stamp() });
  });
  return tries;
}

const pct = (xs, p) => xs.length ? xs.slice().sort((a, b) => a - b)[Math.min(xs.length - 1, Math.floor(xs.length * p))] : 0;
async function phase(name, users, work, limitMs = 240000, delay = () => 0) {
  const t0 = Date.now(), lat = [], errors = {}, retries = [];
  let ok = 0;
  const deadline = new Promise(r => setTimeout(() => r('deadline'), limitMs));
  const runs = users.map(async (u, i) => {
    const wait = delay(i);
    if (wait) await new Promise(r => setTimeout(r, wait));
    const s = Date.now();
    try {
      const tries = await work(u, i);
      ok++; lat.push(Date.now() - s); if (tries) retries.push(tries);
    } catch (e) {
      const code = e.code || e.message.split('\n')[0].slice(0, 60);
      errors[code] = (errors[code] || 0) + 1;
    }
  });
  stopRetries = false;
  const end = await Promise.race([Promise.all(runs).then(() => 'done'), deadline]);
  // Stragglers stop retrying and are waited for, so the next scenario starts
  // on a quiet database.
  stopRetries = true;
  await Promise.race([Promise.all(runs), new Promise(r => setTimeout(r, 120000))]);
  const secs = (Date.now() - t0) / 1000;
  const unfinished = users.length - ok - Object.values(errors).reduce((a, b) => a + b, 0);
  console.log(`\n${name}`);
  console.log(`  finished ${ok}/${users.length} in ${secs.toFixed(1)} s (${(ok / secs).toFixed(1)}/s)${end === 'deadline' ? `, ${unfinished} still waiting at the ${limitMs / 1000} s limit` : ''}`);
  console.log(`  latency p50 ${pct(lat, .5)} ms, p95 ${pct(lat, .95)} ms, max ${pct(lat, 1)} ms`);
  if (retries.length) console.log(`  transaction attempts: avg ${(retries.reduce((a, b) => a + b, 0) / retries.length).toFixed(1)}, max ${Math.max(...retries)}`);
  if (Object.keys(errors).length) console.log(`  failed: ${JSON.stringify(errors)}`);
  return { ok, secs, errors, unfinished };
}

const facilities = Array.from({ length: 12 }, (_, i) => `lf${i}`);
for (const f of facilities) await facility(f);
const ids = Array.from({ length: USERS }, (_, i) => 'u' + i);
// Citizens and their sign-ins are made before the clock starts.
for (let i = 0; i < ids.length; i += 100) {
  await env.withSecurityRulesDisabled(async c => {
    const b = c.firestore().batch();
    for (const u of ids.slice(i, i + 100)) b.set(c.firestore().doc(`users/${u}`), { role: 'citizen', displayName: u });
    await b.commit();
  });
}
const db = Object.fromEntries(ids.map(u => [u, env.authenticatedContext(u).firestore()]));
console.log(`load test: ${USERS} virtual citizens, Firestore emulator with the real rules`);

const steady = await phase(`1. Steady: ${USERS} citizens book one queue over 120 s`, ids,
  u => book(db[u], u, 'lf10', steadyAt, 8), 300000, i => (i * 120000) / USERS);
const browse = await phase(`2. Browse: ${USERS} citizens open the facility list`, ids, async u => {
  const list = await db[u].collection('facilities').where('isActive', '==', true).get();
  await Promise.all(list.docs.slice(0, 20).map(f => f.ref.collection('queues').where('isActive', '==', true).where('archived', '==', false).get()));
  return 0;
});
const spread = await phase(`3. Spread: ${USERS} citizens over 9 facilities at once, with retry`, ids, (u, i) => book(db[u], u, facilities[1 + (i % 9)], later, 8), 180000);
const rush = await phase(`4. Rush: ${USERS} citizens book the same queue at once`, ids, u => book(db[u], u, 'lf0'));
const rushRetry = await phase(`5. The same rush with the app's wait-and-retry (8 tries)`, ids, u => book(db[u], u, 'lf11', retryAt, 8), 180000);
let counted;
await env.withSecurityRulesDisabled(async c => { counted = (await c.firestore().doc(`facilities/lf0/queues/window_1/days/${day}`).get()).data()?.reserved; });
console.log(`\nqueue lf0 day counter: ${counted} tickets (rush finished ${rush.ok}); no ticket numbers lost or doubled: ${counted === rush.ok}`);
console.log(`SUMMARY rush=${rush.ok}/${USERS} rushRetry=${rushRetry.ok}/${USERS} spread=${spread.ok}/${USERS} steady=${steady.ok}/${USERS} browse=${browse.ok}/${USERS}`);
await env.cleanup();
process.exit(0);
