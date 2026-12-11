import { readFileSync } from 'node:fs';
import firebase from 'firebase/compat/app';
import 'firebase/compat/firestore';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';

// Intentionally loads and compiles this rules file, unlike emulator start alone.
// The project is a demo emulator project; no production data is accessible.
const testEnv = await initializeTestEnvironment({
  projectId: 'demo-dawrok',
  firestore: {
    rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
  },
});
try {
  const owner = testEnv.authenticatedContext('test-owner').firestore();
  const stranger = testEnv.authenticatedContext('test-stranger').firestore();
  const anonymous = testEnv.unauthenticatedContext().firestore();
  await assertSucceeds(owner.doc('users/test-owner').get());
  await assertFails(stranger.doc('users/test-owner').get());
  await assertFails(anonymous.doc('users/test-owner').get());

  // Regression for the facility's Add Queue button. Both writes happen in
  // the same transaction, exactly as in FacilityQueueStore.create().
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const admin = ctx.firestore();
    await admin.doc('users/facility-owner').set({
      uid: 'facility-owner', role: 'facility', status: 'active',
      facilityId: 'example-facility',
    });
    await admin.doc('facilities/example-facility').set({
      ownerUid: 'facility-owner', name: 'Example Facility', facilityNumber: '100001',
      isActive: true, isOnline: false, nextWindowNumber: 0,
    });
  });
  const facility = testEnv.authenticatedContext('facility-owner').firestore();
  const facilityRef = facility.doc('facilities/example-facility');
  const queueRef = facility.doc('facilities/example-facility/queues/window_1');
  await assertSucceeds(facility.runTransaction(async (transaction) => {
    const existing = await transaction.get(facilityRef);
    const number = (existing.data()?.nextWindowNumber ?? 0) + 1;
    transaction.set(facilityRef.collection('services').doc('general'),{name:'General Service',isActive:true,createdAt:firebase.firestore.FieldValue.serverTimestamp()});
    transaction.update(facilityRef, { nextWindowNumber: number });
    transaction.set(queueRef, {
      windowNumber: number,
      service: 'General Service', serviceId:'general', schemaVersion:3,
      counter: 'A',
      capacity: 50,
      waitingCount: 0,
      waitingMinutes: 10,
      shift: 'morning',
      startsAtMinutes: 480,
      endsAtMinutes: 810,
      isActive: false,
      archived: false,
      createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
  }));
  const saved = await assertSucceeds(queueRef.get());
  if (!saved.exists) throw new Error('Facility queue transaction did not persist');
  const listed = await assertSucceeds(facility
      .collection('facilities/example-facility/queues').get());
  if (listed.size !== 1) {
    throw new Error('Owner cannot see the queue created in Firestore');
  }
  await assertFails(stranger
      .collection('facilities/example-facility/queues').get());

  // A facility may describe a service and what to bring, in short text only.
  await assertSucceeds(queueRef.update({
    about: 'Opening a current or savings account.',
    bring: 'ID card and proof of address.',
  }));
  await assertFails(queueRef.update({about: 'x'.repeat(401)}));
  await assertFails(queueRef.update({bring: 'x'.repeat(301)}));
  await assertFails(queueRef.update({about: 5}));
  await assertFails(stranger.doc('facilities/example-facility/queues/window_1')
      .update({about: 'Changed by someone else.'}));

  // Employee invite -> claim -> owner approval -> mandatory profile.
  const hash = 'a'.repeat(64);
  const newStaff = facility.doc('facilities/example-facility/staff/101');
  const invite = facility.doc('staff_invites/' + hash);
  const ts = firebase.firestore.FieldValue.serverTimestamp();
  const expires = firebase.firestore.Timestamp.fromDate(
    new Date(Date.now() + 24 * 60 * 60 * 1000));
  await assertSucceeds(facility.runTransaction(async (tx) => {
    tx.set(newStaff, {
      name: 'Example Employee', employeeId: 'TEST-123',
      window: 'Window 1', role: 'windowOfficer', state: 'pending',
      description: '', joinStatus: 'invited', inviteHash: hash,
      linkCode: 'ABCD-EFGH-JKLM-NPQR-STUV', codeExpiresAt: expires,
      createdAt: ts,
    });
    tx.set(invite, {
      facilityId: 'example-facility', staffId: '101',
      status: 'issued', issuedAt: ts, expiresAt: expires,
    });
  }));
  const employee = testEnv.authenticatedContext('employee-test',
    {email: 'employee@example.com'}).firestore();
  const join = employee.doc('staff_join_requests/' + hash);
  const staffCard = await assertSucceeds(newStaff.get());
  if (staffCard.data()?.linkCode !== 'ABCD-EFGH-JKLM-NPQR-STUV') {
    throw new Error('Generated invite code did not persist on staff card');
  }
  await assertFails(employee.doc('facilities/example-facility/staff/101').get());
  await assertSucceeds(employee.doc('staff_invites/' + hash).get());
  const application = {
    facilityId: 'example-facility', staffId: '101',
    facilityNumber: '100001', employeeUid: 'employee-test', employeeEmail: 'employee@example.com',
    phone: '+970 59 111 2222',
    status: 'requested', createdAt: firebase.firestore.FieldValue.serverTimestamp(),
  };
  await assertFails(join.set({...application, facilityNumber: '100002'}));
  await assertFails(facilityRef.update({facilityNumber: '100002'}));
  await assertSucceeds(join.set(application));
  const membership = facility.doc('staff_memberships/employee-test');
  const employeeMember = employee.doc('staff_memberships/employee-test');
  await assertFails(employee.doc('facilities/example-facility/queues/window_1').get());
  await assertFails(employee.doc('staff_profiles/employee-test').set({
    uid: 'employee-test', fullName: 'Example Employee', phone: '0591234567',
    address: 'Test address', emergencyPhone: '0597654321',
    profileCompleted: true, createdAt: ts, updatedAt: ts,
  }));
  await assertSucceeds(facility.runTransaction(async (tx) => {
    const staff = await tx.get(newStaff);
    const claim = await tx.get(facility.doc('staff_join_requests/' + hash));
    const token = await tx.get(invite);
    if (!staff.exists || !claim.exists || !token.exists) {
      throw new Error('Missing staff join prerequisites');
    }
    tx.update(newStaff, {
      state: 'active', joinStatus: 'approved', linkedUid: 'employee-test',
      linkCode: firebase.firestore.FieldValue.delete(),
      codeExpiresAt: firebase.firestore.FieldValue.delete(),
    });
    tx.update(facility.doc('staff_join_requests/' + hash), {
      status: 'approved', reviewedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(invite, {
      status: 'redeemed', updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(membership, {
      facilityId: 'example-facility', staffId: '101',
      role: 'windowOfficer', window: 'Window 1',
      inviteHash: hash, state: 'active',
      approvedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
  }));
  const approvedStaffCard = await assertSucceeds(newStaff.get());
  if (approvedStaffCard.data()?.linkCode !== undefined) {
    throw new Error('Approved employee still contains an active link code.');
  }
  await assertSucceeds(employeeMember.get());
  const profile = employee.doc('staff_profiles/employee-test');
  await assertFails(employee.doc('facilities/example-facility/queues/window_1').get());
  await assertSucceeds(profile.set({
    uid: 'employee-test', fullName: 'Example Employee',
    phone: '0591234567', address: 'Test Address',
    emergencyPhone: '0597654321', profileCompleted: true,
    createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
  }));
  await assertSucceeds(employee.doc('facilities/example-facility/queues/window_1').get());
  await assertFails(stranger.doc('staff_memberships/employee-test').get());

  // Rejection never creates an active membership.
  const deniedHash = 'b'.repeat(64);
  const rejectedStaff = facility.doc('facilities/example-facility/staff/102');
  const deniedInvite = facility.doc('staff_invites/' + deniedHash);
  await assertSucceeds(facility.runTransaction(async (tx) => {
    tx.set(rejectedStaff, {
      name: 'Rejected Employee', employeeId: 'TEST-456', window: 'Window 2',
      role: 'windowOfficer', state: 'pending', description: '',
      joinStatus: 'invited', inviteHash: deniedHash,
      linkCode: 'WXYZ-2345-6789-ABCD-EFGH',
      codeExpiresAt: expires,
      createdAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(deniedInvite, {
      facilityId: 'example-facility', staffId: '102', status: 'issued',
      issuedAt: firebase.firestore.FieldValue.serverTimestamp(),
      expiresAt: expires,
    });
  }));
  const rejectedEmployee = testEnv.authenticatedContext('rejected-user',
    {email: 'rejected@example.com'}).firestore();
  await assertSucceeds(rejectedEmployee.doc('staff_join_requests/' + deniedHash).set({
    facilityId: 'example-facility', facilityNumber: '100001', staffId: '102',
    employeeUid: 'rejected-user', employeeEmail: 'rejected@example.com',
    phone: '+970 59 333 4444',
    status: 'requested', createdAt: firebase.firestore.FieldValue.serverTimestamp(),
  }));
  await assertSucceeds(facility.runTransaction(async (tx) => {
    await tx.get(rejectedStaff);
    await tx.get(facility.doc('staff_join_requests/' + deniedHash));
    await tx.get(deniedInvite);
    tx.update(rejectedStaff, {
      joinStatus: 'rejected', state: 'suspended',
      linkCode: firebase.firestore.FieldValue.delete(),
      codeExpiresAt: firebase.firestore.FieldValue.delete(),
    });
    tx.update(facility.doc('staff_join_requests/' + deniedHash), {
      status: 'rejected', reviewedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(deniedInvite, {
      status: 'revoked', updatedAt: firebase.firestore.FieldValue.serverTimestamp(),
    });
  }));
  const rejectedDoc = await assertSucceeds(rejectedEmployee
    .doc('staff_join_requests/' + deniedHash).get());
  if (rejectedDoc.data()?.status !== 'rejected') {
    throw new Error('Rejected employee was not notified in Firestore');
  }
  const rejectedMembership = await assertSucceeds(rejectedEmployee
    .doc('staff_memberships/rejected-user').get());
  if (rejectedMembership.exists) throw new Error('Rejected employee has membership!');
  console.log('Employee rejection and denied membership tests passed.');

  // One national ID per citizen account (signup batch).
  const signup = async (uid, nid) => {
    const db = testEnv.authenticatedContext(uid, { email: `${uid}@x.test` }).firestore();
    const b = db.batch();
    const ts = firebase.firestore.FieldValue.serverTimestamp();
    b.set(db.doc(`national_id_claims/${nid}`), { uid, createdAt: ts });
    b.set(db.doc(`users/${uid}`), { uid, role: 'citizen', displayName: 'Citizen', email: `${uid}@x.test`, phone: '0590000000', address: '', photoUrl: '', providers: ['password'], createdAt: ts });
    b.set(db.doc(`citizen_identity/${uid}`), { userId: uid, nationalId: nid, status: 'self_reported', createdAt: ts });
    b.set(db.doc(`demo_identity_checks/${uid}`), { userId: uid, mode: 'demo_only', status: 'demo_ready', submittedAt: ts });
    return b.commit();
  };
  await assertSucceeds(signup('citizen-a', '000000018'));
  await assertFails(signup('citizen-b', '000000018'));
  await assertSucceeds(testEnv.authenticatedContext('citizen-a').firestore().doc('national_id_claims/000000018').get());
  await assertFails(testEnv.authenticatedContext('citizen-b').firestore().doc('national_id_claims/000000018').get());
  await assertSucceeds(testEnv.authenticatedContext('citizen-b').firestore().doc('national_id_claims/000000026').get());
  {
    const db = testEnv.authenticatedContext('citizen-c', { email: 'c@x.test' }).firestore();
    const ts = firebase.firestore.FieldValue.serverTimestamp();
    const b = db.batch();
    b.set(db.doc(`users/citizen-c`), { uid: 'citizen-c', role: 'citizen', displayName: 'Citizen', email: 'c@x.test', phone: '0590000000', address: '', photoUrl: '', providers: ['password'], createdAt: ts });
    b.set(db.doc(`citizen_identity/citizen-c`), { userId: 'citizen-c', nationalId: '000000034', status: 'self_reported', createdAt: ts });
    await assertFails(b.commit());
  }
  console.log('National ID claim uniqueness tests passed.');

  console.log('Staff invitation, approval and required profile tests passed.');

  console.log('Facility owner queue transaction and listing permissions passed.');

  {
  // ---- Main branch adds and manages its branches -------------------------
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc('organizations/org-a').set({
      name: 'Bank', categoryId: 'banks', ownerUid: 'main-owner', isActive: true,
      branchIds: ['200001'], mainFacilityId: '200001', branchLimit: 3,
    });
    await db.doc('facilities/200001').set({
      ownerUid: 'main-owner', name: 'Bank · Main', facilityNumber: '200001', categoryId: 'banks',
      phone: '0599000001', address: '', isActive: true, isOnline: true, nextWindowNumber: 0,
      orgId: 'org-a', orgName: 'Bank', branchName: 'Main',
    });
    await db.doc('users/main-owner').set({ uid: 'main-owner', role: 'facility', status: 'active', facilityId: '200001' });
    // An older organization with a separate, view-only owner account.
    await db.doc('organizations/org-l').set({ name: 'Old', categoryId: 'banks', ownerUid: 'legacy-org', isActive: true, branchIds: ['example-facility'] });
    await db.doc('users/legacy-org').set({ uid: 'legacy-org', role: 'organization', status: 'active', orgId: 'org-l' });
  });
  const mainDb = testEnv.authenticatedContext('main-owner').firestore();
  const ts = firebase.firestore.FieldValue.serverTimestamp();
  const branchDoc = (fid, ownerUid, branch, phone, extra = {}) => ({
    facilityNumber: fid, ownerUid, name: 'Bank · ' + branch, categoryId: 'banks', phone, address: 'Street',
    isActive: true, isOnline: false, nextWindowNumber: 0, orgId: 'org-a', orgName: 'Bank', branchName: branch,
    createdAt: ts, ...extra,
  });
  const addBranch = (db, fid, data, ids) => {
    const b = db.batch();
    b.set(db.doc('facilities/' + fid), data);
    if (ids) b.update(db.doc('organizations/org-a'), { branchIds: ids });
    return b.commit();
  };
  // Not the main branch: an ordinary facility manager, a stranger, a branch.
  await assertFails(addBranch(facility, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002'), ['200001', '200002']));
  await assertFails(addBranch(stranger, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002'), ['200001', '200002']));
  // The facility alone, or the list alone, is refused.
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002')));
  await assertFails(mainDb.doc('organizations/org-a').update({ branchIds: ['200001', 'example-facility'] }));
  // The name must be the organization's, the phone a mobile, the owner someone else.
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002', { name: 'Other · Rimal' }), ['200001', '200002']));
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '12345'), ['200001', '200002']));
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'main-owner', 'Rimal', '0599000002'), ['200001', '200002']));
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002', { isActive: false }), ['200001', '200002']));
  await assertFails(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002', { extra: 1 }), ['200001', '200002']));
  // An existing facility number cannot be taken over.
  await assertFails(addBranch(mainDb, 'example-facility', branchDoc('example-facility', 'branch-uid-1', 'Rimal', '0599000002'), ['200001', 'example-facility']));
  await assertFails(addBranch(mainDb, '200001', branchDoc('200001', 'branch-uid-1', 'Rimal', '0599000002'), ['200001', '200001']));
  // Within the limit of three: two more branches, then no more.
  await assertSucceeds(addBranch(mainDb, '200002', branchDoc('200002', 'branch-uid-1', 'Rimal', '0599000002'), ['200001', '200002']));
  await assertSucceeds(addBranch(mainDb, '200003', branchDoc('200003', 'branch-uid-3', 'Nasr', '0599000003'), ['200001', '200002', '200003']));
  await assertFails(addBranch(mainDb, '200004', branchDoc('200004', 'branch-uid-4', 'Tal', '0599000004'), ['200001', '200002', '200003', '200004']));

  // The new account finds its branch and links itself, once.
  const branchUser = (uid, email) => testEnv.authenticatedContext(uid, { email }).firestore();
  const b1 = branchUser('branch-uid-1', 'p970599000002@login.dawrok.invalid');
  await assertSucceeds(b1.collection('facilities').where('ownerUid', '==', 'branch-uid-1').where('isActive', '==', true).get());
  const join = (db, uid, fid, extra = {}) => db.doc('users/' + uid).set({
    uid, role: 'facility', status: 'active', facilityId: fid, displayName: 'Bank · Rimal',
    email: 'p970599000002@login.dawrok.invalid', phone: '0599000002', mustChangePassword: true, createdAt: ts, ...extra,
  });
  await assertFails(join(b1, 'branch-uid-1', '200002', { mustChangePassword: false }));
  await assertFails(join(b1, 'branch-uid-1', '200003'));
  await assertFails(join(branchUser('branch-uid-1', 'p970599000009@login.dawrok.invalid'), 'branch-uid-1', '200002',
    { email: 'p970599000009@login.dawrok.invalid' }));
  await assertFails(join(branchUser('branch-uid-x', 'p970599000002@login.dawrok.invalid'), 'branch-uid-x', '200002'));
  await assertFails(join(b1, 'branch-uid-1', 'example-facility'));
  await assertSucceeds(join(b1, 'branch-uid-1', '200002'));
  await assertFails(join(b1, 'branch-uid-1', '200002'));
  await assertSucceeds(b1.doc('facilities/200002').get());
  // It replaces the password once; nothing else in its profile changes.
  await assertFails(b1.doc('users/branch-uid-1').update({ role: 'organization', mustChangePassword: false }));
  await assertSucceeds(b1.doc('users/branch-uid-1').update({ mustChangePassword: false }));
  await assertFails(b1.doc('users/branch-uid-1').update({ mustChangePassword: true }));
  // A branch manager neither sees the organization nor adds branches.
  await assertFails(b1.doc('organizations/org-a').get());
  await assertFails(addBranch(b1, '200005', branchDoc('200005', 'branch-uid-5', 'Gaza', '0599000005'), ['200001', '200002', '200003', '200005']));
  await assertFails(b1.doc('facilities/200003').update({ isActive: false, isOnline: false }));

  // The main branch sees every branch, its queues and open tickets.
  await assertSucceeds(mainDb.doc('organizations/org-a').get());
  await assertSucceeds(mainDb.doc('facilities/200002').get());
  await assertSucceeds(mainDb.collection('facilities/200002/queues').get());
  await assertSucceeds(mainDb.collection('bookings').where('facilityId', '==', '200002').where('status', 'in', ['waiting', 'called']).get());
  // It stops and resumes a branch, but not itself, and changes nothing else.
  // A stopped branch is offline too.
  await testEnv.withSecurityRulesDisabled((ctx) => ctx.firestore().doc('facilities/200002').update({ isOnline: true }));
  await assertFails(mainDb.doc('facilities/200002').update({ isActive: false }));
  await assertSucceeds(mainDb.doc('facilities/200002').update({ isActive: false, isOnline: false }));
  await assertSucceeds(mainDb.doc('facilities/200002').update({ isActive: true }));
  await assertFails(mainDb.doc('facilities/200002').update({ name: 'Bank · Renamed' }));
  await assertFails(mainDb.doc('facilities/200001').update({ isActive: false, isOnline: false }));
  await assertFails(stranger.doc('facilities/200002').update({ isActive: false, isOnline: false }));
  await assertFails(facility.doc('facilities/200002').update({ isActive: false, isOnline: false }));

  // An older organization's owner still sees its branches, and adds none.
  const legacy = testEnv.authenticatedContext('legacy-org').firestore();
  await assertSucceeds(legacy.doc('organizations/org-l').get());
  await assertSucceeds(legacy.doc('facilities/example-facility').get());
  await assertFails(legacy.doc('organizations/org-l').update({ branchIds: ['example-facility', '200009'] }));
  await assertFails(legacy.doc('organizations/org-a').get());
  console.log('Main branch, branch accounts and organization owner tests passed.');
  }

  console.log('Rules compiled; owner, stranger and anonymous access smoke tests passed.');
} finally {
  await testEnv.cleanup();
}
