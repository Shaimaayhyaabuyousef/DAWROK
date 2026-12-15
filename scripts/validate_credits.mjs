// Facility credit: a booking that opens a queue's day (or its next 150
// tickets) takes one unit, in the same transaction as BookingService.reserve.
// Recharge requests are claimed once per transfer and approved with the new
// balance. Runs against the Firestore emulator with this rules file.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';

const env = await initializeTestEnvironment({ projectId: 'demo-dawrok', firestore: {
  rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
}});
const stamp = () => firebase.firestore.FieldValue.serverTimestamp();
const client = uid => env.authenticatedContext(uid).firestore();
const admin = env.authenticatedContext('platform-admin', { admin: true }).firestore();
const seed = (path, data) => env.withSecurityRulesDisabled(c => c.firestore().doc(path).set(data));
const read = async path => { let d; await env.withSecurityRulesDisabled(async c => { d = (await c.firestore().doc(path).get()).data(); }); return d; };

// A slot 40–70 minutes ahead on a quarter hour, inside the day in Gaza.
const wall = d => { const [h, m] = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Gaza', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(d).split(':').map(Number); return h * 60 + m; };
let ms = Math.ceil((Date.now() + 40 * 60000) / 1800000) * 1800000;
if (wall(new Date(ms)) > 1380) ms += 2 * 3600000;
const time = new Date(ms), ts = firebase.firestore.Timestamp.fromDate(time);
const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Gaza' }).format(time).replaceAll('-', '');
const slot = time.toISOString().slice(11, 16).replace(':', '');

async function citizen(uid) { await seed(`users/${uid}`, { role: 'citizen', displayName: uid }); }
async function facility(fid, owner) {
  await seed(`users/${owner}`, { role: 'facility', status: 'active', facilityId: fid });
  await seed(`facilities/${fid}`, { ownerUid: owner, name: 'Facility ' + fid, facilityNumber: fid, isActive: true, isOnline: true });
  await seed(`facilities/${fid}/services/general`, { name: 'General', isActive: true });
  for (const q of ['window_1', 'window_2', 'window_3']) {
    await seed(`facilities/${fid}/queues/${q}`, { windowNumber: Number(q.slice(-1)), service: 'General', serviceId: 'general', schemaVersion: 3,
      capacity: 1000, rewardCapacity: 0, windowCount: 1, waitingMinutes: 10, shift: 'morning', startsAtMinutes: 0, endsAtMinutes: 1440, isActive: true, archived: false });
  }
}

// Mirrors BookingService.reserve: reads first, then the guard, the charge
// when due, the day's counter, the ticket and the account event.
// charge: 'auto' (as the app), true (force a charge) or false (skip it).
async function book(uid, { fid = 'cf1', q = 'window_1', charge = 'auto', chargeNo, creditFid, offer = false } = {}) {
  const db = client(uid), ticket = db.collection('bookings').doc();
  const guard = db.doc(`users/${uid}/booking_days/${day}`);
  const cap = db.doc(`facilities/${fid}/queues/${q}/days/${day}`);
  const credit = db.doc(`credits/${creditFid ?? fid}`);
  await db.runTransaction(async tx => {
    const c = (await tx.get(cap)).data() ?? { reserved: 0 };
    const due = c.reserved % 150 === 0, take = charge === 'auto' ? due : charge;
    const have = take ? await tx.get(credit) : null, balance = have?.data()?.balance ?? 0;
    const g = (await tx.get(guard)).data() ?? {};
    tx.set(guard, { uid, queues: { ...g.queues, [`${fid}|General`]: ticket.id }, slots: { ...g.slots, [slot]: ticket.id }, updatedAt: stamp() });
    // With no credit document an attacker could only try to create one.
    const paid = { balance: balance - 1, chargeQueue: q, chargeDay: day, chargeNo: chargeNo ?? c.reserved + 1, updatedAt: stamp() };
    if (take) have.exists ? tx.update(credit, paid) : tx.set(credit, paid);
    tx.set(cap, { reserved: c.reserved + 1, lastSlotStart: ts, slots: { [slot]: (c.slots?.[slot] ?? 0) + 1 },
      rewardReserved: c.rewardReserved ?? 0, lastBookingId: ticket.id, updatedAt: stamp() }, { merge: true });
    tx.set(ticket, { citizenId: uid, citizenName: uid, facilityId: fid, facilityName: 'Facility ' + fid, queueId: q,
      windowNumber: 0, windowCount: 1, routingVersion: 2, arrivalMinutes: 15, endsAtMinutes: 1440, service: 'General', serviceId: 'general',
      queuePosition: c.reserved + 1, dayKey: day, slot, slotStart: ts, status: 'waiting', checkedIn: false, postponements: 0,
      createdAt: stamp(), reward: 'none', ...(offer ? { offersPriority: true } : {}) });
    // A citizen with a streak offers the place to a priority buyer, as in the app.
    if (offer) tx.set(db.doc(`facilities/${fid}/queues/${q}/priority_offers/${ticket.id}`), { slotStart: ts, position: c.reserved + 1 });
    tx.set(db.doc(`citizen_accounts/${uid}/events/book_${ticket.id}`), { type: 'booking', bookingId: ticket.id, delta: 0, read: false, createdAt: stamp() });
  });
  return ticket.id;
}
const balance = async fid => (await read(`credits/${fid}`))?.balance;

try {
  await facility('cf1', 'owner1');
  await facility('cf2', 'owner2');
  for (let i = 1; i <= 14; i++) await citizen('c' + i);

  // ---- booking takes credit --------------------------------------------
  // No credit yet: the first booking of a day cannot open it.
  await assertFails(book('c1'));
  await seed('credits/cf1', { balance: 0, lastTopup: 'seed', updatedAt: ts });
  await assertFails(book('c1'));
  await seed('credits/cf1', { balance: 2, lastTopup: 'seed', updatedAt: ts });
  // Opening the day without paying is refused, paying is accepted.
  await assertFails(book('c1', { charge: false }));
  await assertSucceeds(book('c1'));
  assert.equal(await balance('cf1'), 1);
  assert.equal((await read('credits/cf1')).chargeNo, 1);
  // The rest of the day is already paid.
  await assertSucceeds(book('c2'));
  assert.equal(await balance('cf1'), 1);
  // A booking cannot take more credit than it needs.
  await assertFails(book('c3', { charge: true }));
  await assertFails(book('c3', { charge: true, chargeNo: 1 }));
  await assertSucceeds(book('c3'));
  assert.equal(await balance('cf1'), 1);
  // Nobody takes or gives credit outside a booking.
  const charge = { balance: 0, chargeQueue: 'window_1', chargeDay: day, chargeNo: 1, updatedAt: stamp() };
  await assertFails(client('c4').doc('credits/cf1').update(charge));
  await assertFails(client('c4').doc('credits/cf1').update({ balance: 99, updatedAt: stamp() }));
  await assertFails(client('owner1').doc('credits/cf1').update({ balance: 99, updatedAt: stamp() }));
  await assertFails(client('owner1').doc('credits/cf1').set({ balance: 99, lastTopup: 'x', updatedAt: stamp() }));
  await assertSucceeds(client('c4').doc('credits/cf1').get());
  // Another facility's credit cannot pay for this one.
  await seed('credits/cf2', { balance: 5, lastTopup: 'seed', updatedAt: ts });
  await assertFails(book('c4', { q: 'window_3', creditFid: 'cf2' }));
  assert.equal(await balance('cf2'), 5);
  // Ticket 151 of a day takes one more unit.
  await seed(`facilities/cf1/queues/window_2/days/${day}`, { reserved: 150, rewardReserved: 0, lastBookingId: 'seed', slots: {} });
  await assertFails(book('c5', { q: 'window_2', charge: false }));
  await assertSucceeds(book('c5', { q: 'window_2' }));
  assert.equal(await balance('cf1'), 0);
  assert.equal((await read('credits/cf1')).chargeNo, 151);
  // With no credit left a new day does not open, but an open day goes on.
  await assertFails(book('c6', { q: 'window_3' }));
  await assertSucceeds(book('c7'));
  await assertSucceeds(book('c8', { q: 'window_2' }));
  assert.equal(await balance('cf1'), 0);
  console.log('PASS credit: day opening and every 150 tickets take one unit; no unit, no new day; no drain, no gift.');

  // ---- recharge requests -----------------------------------------------
  await assertFails(client('owner1').doc('billing/settings').set({ unitPrice: 1, currency: 'ILS', packages: [1], methods: {}, whatsapp: '', phone: '', updatedAt: stamp() }));
  await assertSucceeds(admin.doc('billing/settings').set({ unitPrice: 5, currency: 'ILS', packages: [30, 100],
    methods: { palpay: '0599 000 111', jawwalpay: '', bank: '' }, whatsapp: '0599000333', phone: '0599000333', updatedAt: stamp() }));
  await assertSucceeds(env.unauthenticatedContext().firestore().doc('billing/settings').get());
  const request = (fid, extra = {}) => ({ facilityId: fid, facilityName: 'Facility ' + fid, units: 30, amount: 150, currency: 'ILS',
    method: 'palpay', reference: 'PP1234', payer: '0599123456', status: 'pending', uid: fid === 'cf1' ? 'owner1' : 'owner2', createdAt: stamp(), ...extra });
  const owner1 = client('owner1'), owner2 = client('owner2');
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').set(request('cf1', { amount: 1 })));
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').set(request('cf1', { units: 50, amount: 250 })));
  await assertFails(owner1.doc('credit_requests/jawwalpay_PP1234').set(request('cf1', { method: 'jawwalpay' })));
  await assertFails(owner1.doc('credit_requests/palpay_OTHER1').set(request('cf1')));
  await assertFails(owner1.doc('credit_requests/palpay_pp1234').set(request('cf1', { reference: 'pp1234' })));
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').set(request('cf1', { status: 'approved' })));
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').set(request('cf2')));
  await assertFails(client('c1').doc('credit_requests/palpay_PP1234').set(request('cf1', { uid: 'c1' })));
  await assertSucceeds(owner1.doc('credit_requests/palpay_PP1234').set(request('cf1')));
  // The same transfer cannot be claimed again, by anyone.
  await assertFails(owner2.doc('credit_requests/palpay_PP1234').set(request('cf2')));
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').set(request('cf1')));
  await assertSucceeds(owner1.collection('credit_requests').where('facilityId', '==', 'cf1').get());
  await assertFails(owner2.doc('credit_requests/palpay_PP1234').get());
  await assertFails(owner2.collection('credit_requests').where('facilityId', '==', 'cf1').get());
  await assertFails(owner1.doc('credit_requests/palpay_PP1234').update({ status: 'approved', decidedAt: stamp() }));
  // Approval goes with the balance, in one write.
  await assertFails(admin.doc('credit_requests/palpay_PP1234').update({ status: 'approved', decidedAt: stamp() }));
  const approve = admin.batch();
  approve.update(admin.doc('credits/cf1'), { balance: 30, lastTopup: 'palpay_PP1234', updatedAt: stamp() });
  approve.update(admin.doc('credit_requests/palpay_PP1234'), { status: 'approved', decidedAt: stamp() });
  await assertSucceeds(approve.commit());
  assert.equal(await balance('cf1'), 30);
  await assertFails(admin.doc('credit_requests/palpay_PP1234').update({ status: 'rejected', reason: 'late', decidedAt: stamp() }));
  await assertSucceeds(owner2.doc('credit_requests/palpay_PP5678').set(request('cf2', { reference: 'PP5678', units: 100, amount: 500 })));
  await assertFails(admin.doc('credit_requests/palpay_PP5678').update({ status: 'rejected', reason: '', decidedAt: stamp() }));
  await assertSucceeds(admin.doc('credit_requests/palpay_PP5678').update({ status: 'rejected', reason: 'No transfer with this number.', decidedAt: stamp() }));
  // With credit again, a new day opens.
  await assertSucceeds(book('c6', { q: 'window_3' }));
  assert.equal(await balance('cf1'), 29);
  // The heaviest booking the app makes (a citizen with an account and a
  // streak, a service queue, the day's first ticket) stays within the
  // rules' limit on document reads.
  await seed('credits/cf2', { balance: 5, lastTopup: 'seed', updatedAt: ts });
  await citizen('c20');
  await seed('citizen_accounts/c20', { points: 40, streak: 2, suspendedAt: null, reviewRequired: false, lastBookingId: 'seed', lastAction: 'seed' });
  await assertSucceeds(book('c20', { fid: 'cf2', offer: true }));
  assert.equal(await balance('cf2'), 4);
  // ---- a queue the administrator stopped ---------------------------------
  const q2 = client('owner1').doc('facilities/cf1/queues/window_2');
  const q3 = client('owner1').doc('facilities/cf1/queues/window_3');
  await assertSucceeds(q2.update({ isActive: false }));
  await assertSucceeds(q2.update({ isActive: true }));
  await env.withSecurityRulesDisabled(c => c.firestore().doc('facilities/cf1/queues/window_3').update({ adminStop: true, isActive: false }));
  await assertFails(q3.update({ isActive: true }));
  await assertFails(q3.update({ adminStop: false }));
  await assertSucceeds(q3.update({ about: 'Paused for review.' }));
  await citizen('c21');
  await assertFails(book('c21', { q: 'window_3' }));
  await env.withSecurityRulesDisabled(c => c.firestore().doc('facilities/cf1/queues/window_3').update({ adminStop: false }));
  await assertSucceeds(q3.update({ isActive: true }));
  console.log('PASS admin stop: the facility cannot run a queue the administrator stopped until it is allowed.');
  console.log('PASS recharge: priced packages, one claim per transfer, private to the facility, approved with the balance.');
} finally {
  await env.cleanup();
}
