// The app's bounded reads: each query below is the one the app now runs, as
// the account that runs it. The rules must allow it, and it must return only
// the tickets the screen needs, not the facility's whole history.
// Runs against the Firestore emulator with this rules file.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';

const env = await initializeTestEnvironment({ projectId: 'demo-dawrok', firestore: {
  rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
}});
const client = uid => env.authenticatedContext(uid).firestore();
const seed = (path, data) => env.withSecurityRulesDisabled(c => c.firestore().doc(path).set(data));

const key = d => new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Gaza' }).format(d).replaceAll('-', '');
const daysAgo = n => key(new Date(Date.now() - n * 86400000));
const today = daysAgo(0), yesterday = daysAgo(1), old = daysAgo(30);
const ts = firebase.firestore.Timestamp.fromDate(new Date());

const fid = 'qf1';
await seed('users/owner', { role: 'facility', status: 'active', facilityId: fid });
await seed(`facilities/${fid}`, { ownerUid: 'owner', name: 'Q', facilityNumber: fid, isActive: true, isOnline: true });
await seed('users/officer', { role: 'employee' });
await seed('staff_memberships/officer', { facilityId: fid, state: 'active', role: 'windowOfficer' });
await seed('staff_profiles/officer', { profileCompleted: true });
for (const u of ['sara', 'omar']) await seed(`users/${u}`, { role: 'citizen' });

// 30 days of history, plus today's and tomorrow's tickets.
let n = 0;
async function ticket(citizen, q, day, status) {
  const id = 't' + (++n);
  await seed(`bookings/${id}`, { citizenId: citizen, facilityId: fid, queueId: q, dayKey: day, status,
    queuePosition: n, slotStart: ts, createdAt: ts });
  return id;
}
for (let d = 30; d >= 2; d--) for (const s of ['served', 'absent', 'cancelled']) await ticket('omar', 'window_1', daysAgo(d), s);
await ticket('sara', 'window_1', yesterday, 'served');
const open1 = await ticket('sara', 'window_1', today, 'waiting');
const called = await ticket('omar', 'window_1', today, 'called');
await ticket('omar', 'window_2', today, 'waiting');
await ticket('sara', 'window_1', daysAgo(-1), 'waiting');
const total = n;

const bookings = db => db.collection('bookings').where('facilityId', '==', fid);
const ids = snap => snap.docs.map(d => d.id).sort();
const ok = [];
async function check(name, run, expect) {
  const snap = await assertSucceeds(run());
  expect(snap);
  ok.push(name);
}

const owner = client('owner'), officer = client('officer'), sara = client('sara');
// Owner's queue store: open tickets only.
await check('owner: open tickets', () => bookings(owner).where('status', 'in', ['waiting', 'called']).get(),
  s => assert.equal(s.size, 4));
// Editing or archiving a queue: is any ticket still called / open?
await check('owner: called ticket in queue', () => bookings(owner).where('queueId', '==', 'window_1').where('status', '==', 'called').limit(1).get(),
  s => assert.deepEqual(ids(s), [called]));
await check('owner: finish day', () => bookings(owner).where('queueId', '==', 'window_1').where('status', 'in', ['waiting', 'called']).get(),
  s => assert.equal(s.size, 3));
// Window officer: call next, the day's tickets of one queue from yesterday on.
await check('officer: call next', () => bookings(officer).where('queueId', '==', 'window_1').where('dayKey', '>=', yesterday).get(),
  s => assert.equal(s.size, 4));
await check('officer: postpone (one day)', () => bookings(officer).where('queueId', '==', 'window_1').where('dayKey', '==', today).get(),
  s => assert.equal(s.size, 2));
await check('owner: search and notices from yesterday on', () => bookings(owner).where('dayKey', '>=', yesterday).get(),
  s => assert.equal(s.size, 5));
await check('owner: notices, four days', () => bookings(owner).where('dayKey', '>=', daysAgo(4)).get(),
  s => assert.equal(s.size, 5 + 3 * 3));
// Citizen: own open tickets.
await check('citizen: open tickets', () => sara.collection('bookings').where('citizenId', '==', 'sara').where('status', 'in', ['waiting', 'called']).get(),
  s => assert.equal(s.size, 2));
// Notifications, 20 at a time.
for (let i = 0; i < 25; i++) await seed(`citizen_accounts/sara/events/e${i}`, { type: 'booking', read: false, createdAt: firebase.firestore.Timestamp.fromMillis(Date.now() - i * 60000) });
await check('citizen: newest 20 notices', () => sara.collection('citizen_accounts/sara/events').orderBy('createdAt', 'desc').limit(20).get(),
  s => assert.equal(s.size, 20));

// Still refused: another facility's tickets, and a citizen reading someone else's.
await assertFails(client('omar').collection('bookings').where('citizenId', '==', 'sara').where('status', 'in', ['waiting', 'called']).get());
await assertFails(bookings(client('sara')).where('dayKey', '>=', yesterday).get());
assert.ok(old < yesterday);

console.log(`queries: ${ok.length} bounded reads allowed and correct; history of ${total} tickets not read by staff screens`);
console.log('PASS');
await env.cleanup();
