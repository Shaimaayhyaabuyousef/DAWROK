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
const OFF = 2 * 3600e3;
const dayKey = (d) => { const w = new Date(d.getTime() + OFF); return `${w.getUTCFullYear()}${pad(w.getUTCMonth() + 1)}${pad(w.getUTCDate())}`; };
const slotKey = (d) => `${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}`;
const mark = (ms, s) => new Date(Math.ceil(ms / (s * 60e3)) * s * 60e3);
const sid = 'b'.repeat(64);
const queue = (extra = {}) => ({ windowNumber: 1, windowCount: 1, service: 'S', serviceId: sid, schemaVersion: 3,
  counter: 'A', capacity: 96, rewardCapacity: 0, waitingCount: 0, waitingMinutes: 10, shift: 'morning',
  startsAtMinutes: 0, endsAtMinutes: 1440, isActive: true, archived: false, arrivalMinutes: 15, graceMinutes: 10,
  bookAheadDays: 1, openDays: [1, 2, 3, 4, 5, 6, 7], noticeMinutes: 30, ...extra });
try {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const a = ctx.firestore();
    const fac = async (id, owner, extra) => {
      await a.doc(`users/${owner}`).set({ uid: owner, role: 'facility', status: 'active', facilityId: id });
      await a.doc(`facilities/${id}`).set({ ownerUid: owner, name: 'F ' + id, facilityNumber: id, isActive: true, isOnline: true, nextWindowNumber: 1, ...extra });
      await a.doc(`facilities/${id}/services/${sid}`).set({ name: 'S', isActive: true });
      await a.doc(`facilities/${id}/queues/window_1`).set(queue());
    };
    await fac('200001', 'm1', { orgId: 'org1', orgName: 'Org', branchName: 'One', floors: ['Ground', 'First'] });
    await fac('200002', 'm2', { orgId: 'org1', orgName: 'Org', branchName: 'Two' });
    await fac('200003', 'm3', {});
    await fac('200004', 'm4', { orgId: 'org2', orgName: 'Other', isActive: false });
    await a.doc('organizations/org1').set({ name: 'Org', ownerUid: 'boss', isActive: true, branchIds: ['200001', '200002'] });
    await a.doc('organizations/org2').set({ name: 'Other', ownerUid: 'boss2', isActive: true, branchIds: ['200004'] });
    await a.doc('users/boss').set({ uid: 'boss', role: 'organization', status: 'active', orgId: 'org1' });
    await a.doc('users/oc1').set({ uid: 'oc1', role: 'citizen', displayName: 'oc1' });
    await a.doc('citizen_identity/oc1').set({ nationalId: '123456789' });
    await a.doc('users/oc2').set({ uid: 'oc2', role: 'citizen', displayName: 'oc2' });
    await a.doc('citizen_identity/oc2').set({ nationalId: '223456789' });
  });
  const book = (uid, fid, slot, id, guardKey) => async () => {
    const db = testEnv.authenticatedContext(uid).firestore();
    const day = dayKey(slot), key = slotKey(slot);
    const capRef = db.doc(`facilities/${fid}/queues/window_1/days/${day}`);
    const guardRef = db.doc(`users/${uid}/booking_days/${day}`);
    await db.runTransaction(async (tx) => {
      const cap = await tx.get(capRef);
      const guard = await tx.get(guardRef);
      const reserved = cap.data()?.reserved ?? 0;
      tx.set(guardRef, { uid, queues: { [guardKey]: id }, slots: { [key]: id }, updatedAt: TS() }, guard.exists ? { merge: true } : {});
      tx.set(capRef, { reserved: reserved + 1, lastSlotStart: Tm.fromDate(slot), slots: { [key]: (cap.data()?.slots?.[key] ?? 0) + 1 },
        rewardReserved: 0, lastBookingId: id, updatedAt: TS() }, { merge: true });
      tx.set(db.doc(`bookings/${id}`), { reward: 'none', citizenId: uid, citizenName: uid, facilityId: fid, facilityName: 'F ' + fid,
        queueId: 'window_1', windowNumber: 0, windowCount: 1, routingVersion: 2, arrivalMinutes: 15, endsAtMinutes: 1440,
        queuePosition: reserved + 1, service: 'S', serviceId: sid, dayKey: day, slot: key, slotStart: Tm.fromDate(slot),
        status: 'waiting', checkedIn: false, postponements: 0, createdAt: TS() });
      tx.set(db.doc(`citizen_accounts/${uid}/events/book_${id}`), { type: 'booking', bookingId: id, delta: 0, read: false, createdAt: TS() });
    });
  };
  const now = Date.now();
  const S = mark(now + 50 * 60e3, 15), S2 = new Date(S.getTime() + 15 * 60e3), S3 = new Date(S.getTime() + 30 * 60e3);
  const sameDay = dayKey(S) === dayKey(S3);
  await step('branch booking needs the organization key', false, book('oc1', '200001', S, 'o0', '200001|S'));
  await step('book service S at branch One', true, book('oc1', '200001', S, 'o1', 'org1|S'));
  if (sameDay) {
    await step('second ticket for S at branch Two is refused', false, book('oc1', '200002', S2, 'o2', 'org1|S'));
    await step('…even under a branch key', false, book('oc1', '200002', S2, 'o3', '200002|S'));
    await step('a lone facility still books with its own key', true, book('oc1', '200003', S3, 'o4', '200003|S'));
  } else console.log('SKIP same-day steps (near midnight)');

  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc('facilities/200002/queues/window_1').update({ bookingOpensMinutes: 1438, bookingClosesMinutes: 1440 });
  });
  await step('booking outside the queue booking hours is refused', false, book('oc1', '200002', S2, 'o9', 'org1|S'));
  await step('bad booking hours are refused', false, () => testEnv.authenticatedContext('m2').firestore()
    .doc('facilities/200002/queues/window_1').update({ bookingOpensMinutes: 600, bookingClosesMinutes: 500 }));
  await step('manager sets booking hours', true, () => testEnv.authenticatedContext('m2').firestore()
    .doc('facilities/200002/queues/window_1').update({ bookingOpensMinutes: 0, bookingClosesMinutes: 1440 }));
  await step('booking inside the queue booking hours works', true, book('oc2', '200002', S2, 'p1', 'org1|S'));
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc('facilities/200002/queues/window_1').update({ bookingOpensMinutes: FV.delete(), bookingClosesMinutes: FV.delete() });
  });
  await step('DEBUG same booking without booking hours', true, book('oc2', '200002', S3, 'p2', 'org1|S'));
  const boss = testEnv.authenticatedContext('boss').firestore();
  await step('owner reads the organization', true, () => boss.doc('organizations/org1').get());
  await step('owner cannot read another organization', false, () => boss.doc('organizations/org2').get());
  await step('owner reads a branch', true, () => boss.doc('facilities/200002').get());
  await step('owner reads branch queues', true, () => boss.collection('facilities/200001/queues').get());
  await step('owner reads branch open tickets', true, () => boss.collection('bookings')
    .where('facilityId', '==', '200001').where('status', 'in', ['waiting', 'called']).get());
  await step('owner cannot read a stopped branch of another org', false, () => boss.doc('facilities/200004').get());
  await step('owner cannot read tickets of a lone facility', false, () => boss.collection('bookings').where('facilityId', '==', '200003').get());
  await step('owner cannot change a branch', false, () => boss.doc('facilities/200001').update({ name: 'X' }));
  await step('owner cannot change a queue', false, () => boss.doc('facilities/200001/queues/window_1').update({ isActive: false }));
  await step('owner cannot change the organization', false, () => boss.doc('organizations/org1').update({ name: 'X' }));
  await step('citizen cannot read an organization', false, () => testEnv.authenticatedContext('oc1').firestore().doc('organizations/org1').get());

  const m1 = testEnv.authenticatedContext('m1').firestore();
  const m2 = testEnv.authenticatedContext('m2').firestore();
  await step('manager adds a floor', true, () => m1.doc('facilities/200001').update({ floors: ['Ground', 'First', 'Second'] }));
  await step('more than 20 floors is refused', false, () => m1.doc('facilities/200001').update({ floors: Array.from({ length: 21 }, (_, i) => 'F' + i) }));
  await step('queue on a listed floor', true, () => m1.doc('facilities/200001/queues/window_1').update({ floor: 'First' }));
  await step('queue on an unknown floor is refused', false, () => m1.doc('facilities/200001/queues/window_1').update({ floor: 'Roof' }));
  await step('queue toggles while its floor is kept', true, () => m1.doc('facilities/200001/queues/window_1').update({ isActive: true }));
  await step('manager of branch Two cannot edit branch One', false, () => m2.doc('facilities/200001/queues/window_1').update({ isActive: false }));
  await step('manager cannot move his branch to another org', false, () => m1.doc('facilities/200001').update({ orgId: 'org2' }));
  await step('working hours shorter than 30 minutes are refused', false, () => m1.doc('facilities/200001').update({ workStartMinutes: 480, workEndMinutes: 500 }));
  await step('only one end of the working hours is refused', false, () => m2.doc('facilities/200002').update({ workStartMinutes: 480 }));
  await step('manager sets working hours 08:00–14:00', true, () => m1.doc('facilities/200001').update({ workStartMinutes: 480, workEndMinutes: 840 }));
  await step('booking hours outside working hours are refused', false, () => m1.doc('facilities/200001/queues/window_1').update({ startsAtMinutes: 840, endsAtMinutes: 1140 }));
  await step('booking hours inside working hours', true, () => m1.doc('facilities/200001/queues/window_1').update({ startsAtMinutes: 480, endsAtMinutes: 810 }));
  await step('a new queue outside working hours is refused', false, () => m1.doc('facilities/200001/queues/window_2').set({ ...queue({ windowNumber: 2, startsAtMinutes: 900, endsAtMinutes: 1000 }), createdAt: TS() }));
} finally {
  await testEnv.cleanup();
}
console.log(failures ? `FAILURES: ${failures}` : 'ALL PASS');
process.exit(failures ? 1 : 0);
