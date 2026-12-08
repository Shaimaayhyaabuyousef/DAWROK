import { readFileSync } from 'node:fs';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
const testEnv = await initializeTestEnvironment({ projectId: 'demo-dawrok',
  firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') } });
const FV = firebase.firestore.FieldValue, TS = () => FV.serverTimestamp();
const Tm = firebase.firestore.Timestamp;
let failures = 0;
const step = async (name, expectOk, fn) => {
  try { await fn(); console.log(expectOk ? 'PASS' : 'FAIL (was allowed)', name); if (!expectOk) failures++; }
  catch (e) { console.log(expectOk ? 'FAIL' : 'PASS (refused)', name, expectOk ? '::' + e.message : ''); if (expectOk) failures++; }
};
const pad = (n) => String(n).padStart(2, '0');
const OFF = 2 * 3600e3; // facility is UTC+2 in December
const dayKey = (d) => { const w = new Date(d.getTime() + OFF); return `${w.getUTCFullYear()}${pad(w.getUTCMonth() + 1)}${pad(w.getUTCDate())}`; };
const slotKey = (d) => `${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}`;
const mark = (ms, step) => new Date(Math.ceil(ms / (step * 60e3)) * step * 60e3);
const sid = 'a'.repeat(64);
try {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const a = ctx.firestore();
    await a.doc('users/owner').set({ uid: 'owner', role: 'facility', status: 'active', facilityId: 'fac' });
    for (const c of ['c1', 'c2', 'c3']) {
      await a.doc(`users/${c}`).set({ uid: c, role: 'citizen', displayName: c });
      await a.doc(`citizen_identity/${c}`).set({ nationalId: '123456789' });
    }
    await a.doc('facilities/fac').set({ ownerUid: 'owner', name: 'F', facilityNumber: '100001', isActive: true, isOnline: true, nextWindowNumber: 1 });
    await a.doc(`facilities/fac/services/${sid}`).set({ name: 'S', isActive: true });
    await a.doc('facilities/fac/queues/window_1').set({ windowNumber: 1, windowCount: 1, service: 'S', serviceId: sid, schemaVersion: 3,
      counter: 'A', capacity: 96, rewardCapacity: 0, waitingCount: 0, waitingMinutes: 10, shift: 'morning',
      startsAtMinutes: 0, endsAtMinutes: 1440, isActive: true, archived: false, arrivalMinutes: 15, graceMinutes: 10,
      bookAheadDays: 1, openDays: [1, 2, 3, 4, 5, 6, 7], noticeMinutes: 30 });
  });
  const book = (uid, slot, id) => async () => {
    const db = testEnv.authenticatedContext(uid).firestore();
    const day = dayKey(slot), key = slotKey(slot);
    const capRef = db.doc(`facilities/fac/queues/window_1/days/${day}`);
    const guardRef = db.doc(`users/${uid}/booking_days/${day}`);
    await db.runTransaction(async (tx) => {
      const cap = await tx.get(capRef);
      const reserved = cap.data()?.reserved ?? 0;
      const used = cap.data()?.slots?.[key] ?? 0;
      tx.set(guardRef, { uid, queues: { 'fac|S': id }, slots: { [key]: id }, updatedAt: TS() });
      tx.set(capRef, { reserved: reserved + 1, lastSlotStart: Tm.fromDate(slot), slots: { [key]: used + 1 },
        rewardReserved: 0, lastBookingId: id, updatedAt: TS() }, { merge: true });
      tx.set(db.doc(`bookings/${id}`), { reward: 'none', citizenId: uid, citizenName: uid, facilityId: 'fac', facilityName: 'F',
        queueId: 'window_1', windowNumber: 0, windowCount: 1, routingVersion: 2, arrivalMinutes: 15, endsAtMinutes: 1440,
        queuePosition: reserved + 1, service: 'S', serviceId: sid, dayKey: day, slot: key, slotStart: Tm.fromDate(slot),
        status: 'waiting', checkedIn: false, postponements: 0, createdAt: TS() });
      tx.set(db.doc(`citizen_accounts/${uid}/events/book_${id}`), { type: 'booking', bookingId: id, delta: 0, read: false, createdAt: TS() });
    });
  };
  const now = Date.now();
  const S = mark(now + 50 * 60e3, 15);
  const S2 = new Date(S.getTime() + 15 * 60e3);
  const soon = mark(now + 3 * 60e3, 15); // inside the 30-minute notice
  await step('book a chosen window', true, book('c1', S, 'b1'));
  await step('a full window is refused', false, book('c2', S, 'b2'));
  await step('book the next window', true, book('c2', S2, 'b2'));
  await step('a window inside the notice is refused', false, book('c3', soon, 'b3'));
  const c1 = testEnv.authenticatedContext('c1').firestore();
  await step('citizen says they arrived early', true, () => c1.doc('bookings/b1').update({ arrivedAt: TS() }));
  await step('arrival cannot be said twice', false, () => c1.doc('bookings/b1').update({ arrivedAt: TS() }));
  const c3 = testEnv.authenticatedContext('c3').firestore();
  await step('another citizen cannot mark it', false, () => c3.doc('bookings/b2').update({ arrivedAt: TS() }));
  const c2 = testEnv.authenticatedContext('c2').firestore();
  await step('cancel frees the window place', true, () => c2.runTransaction(async (tx) => {
    const day = dayKey(S2), key = slotKey(S2);
    const capRef = c2.doc(`facilities/fac/queues/window_1/days/${day}`);
    const cap = await tx.get(capRef);
    tx.update(c2.doc('bookings/b2'), { status: 'cancelled', cancelledBy: 'citizen', closedAt: TS() });
    tx.update(capRef, { cancelled: FV.increment(1), lastCancelled: 'b2', updatedAt: TS(),
      [`slots.${key}`]: FV.increment(-1) });
    const FP = firebase.firestore.FieldPath;
    tx.update(c2.doc(`users/c2/booking_days/${day}`), new FP('queues', 'fac|S'), FV.delete(), new FP('slots', key), FV.delete(),
      'lastCancelled', 'b2', 'updatedAt', TS());
    tx.set(c2.doc('citizen_accounts/c2/events/cancel_b2'), { bookingId: 'b2', type: 'cancelled', delta: 0, read: false, createdAt: TS() });
  }));
  await step('the freed window can be booked again', true, book('c3', S2, 'b3'));
} finally { await testEnv.cleanup(); }
console.log('FAILURES', failures);
process.exit(failures ? 1 : 0);
