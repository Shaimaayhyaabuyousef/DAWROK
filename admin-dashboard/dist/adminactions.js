// What the administrator may do within the rules of the platform:
// stop and resume facilities, accounts, staff and queues (records that have
// a history are stopped, never deleted), and cancel a booking with a reason
// the citizen sees, without any penalty. Every action is written to the
// audit log. Writes go through Firestore's REST commit, so each one repeats
// exactly what the app writes for the same change.

dict['Stopped by admin'] = 'أوقفته الإدارة';

// A field path segment as Firestore's REST API expects it.
const aSeg = s => /^[A-Za-z_][A-Za-z_0-9]*$/.test(s) ? s : '`' + String(s).replace(/\\/g, '\\\\').replace(/`/g, '\\`') + '`';
const aPath = (...parts) => parts.map(aSeg).join('.');
const aNow = f => ({ fieldPath: f, setToServerValue: 'REQUEST_TIME' });
const aInc = (f, n) => ({ fieldPath: f, increment: { integerValue: String(n) } });
// Changes only the named fields; fields named in mask but not in values are deleted.
const aPatch = (path, values, mask, transforms = [], condition) => ({
  update: { name: root + '/' + path, fields: fields(values) },
  updateMask: { fieldPaths: mask || Object.keys(values) },
  ...(transforms.length ? { updateTransforms: transforms } : {}),
  ...(condition ? { currentDocument: condition } : {}),
});

function adminAsk(title, body, apply, submit) {
  creditForm(title, body, apply, submit);
}

// ---- facilities ----------------------------------------------------------
function toggleFacility(k, id) {
  const r = get(k, id); if (!r) return;
  const on = r.state === 'Active';
  const body = '<p><b>' + esc(display(k, r)) + '</b></p><p class="crnote">' + (on
    ? t('The facility disappears from the app and cannot take bookings or serve. Its records, tickets and credit are kept.', 'تختفي المنشأة من التطبيق ولا تستقبل حجوزات ولا تخدم. تبقى سجلاتها وتذاكرها ورصيدها محفوظة.')
    : t('The facility can sign in and work again. It turns itself online from its app.', 'تستطيع المنشأة الدخول والعمل من جديد، وتعيد تشغيل استقبالها من تطبيقها.')) + '</p>';
  adminAsk(on ? t('Stop facility', 'إيقاف المنشأة') : t('Resume facility', 'تفعيل المنشأة'), body, async () => {
    if (!live) { write(k, { ...r, state: on ? 'Suspended' : 'Active' }, r.id); log(k, on ? 'Stopped' : 'Resumed', display(k, r)); return; }
    const f = await fetchDoc('facilities/' + r.raw.key);
    if (!f) throw Error(t('This facility no longer exists.', 'هذه المنشأة لم تعد موجودة.'));
    await commit([aPatch('facilities/' + f.key, on ? { isActive: false, isOnline: false } : { isActive: true }, null, [], { updateTime: f.version }),
      auditWrite(on ? 'Facility stopped' : 'Facility resumed', 'facility', f.key)]);
  }, on ? t('Stop facility', 'إيقاف المنشأة') : t('Resume facility', 'تفعيل المنشأة'));
}

// ---- accounts --------------------------------------------------------------
function toggleUser(k, id) {
  const r = get(k, id); if (!r) return;
  const on = r.state !== 'Suspended';
  const uid = r.raw?.key;
  const body = '<p><b>' + esc(display(k, r)) + '</b> · <span dir="ltr">' + esc(r.raw?.phone || r.email || '') + '</span></p><p class="crnote">' + (on
    ? t('The account cannot sign in until it is resumed. Its bookings and history are kept.', 'لا يستطيع الحساب تسجيل الدخول حتى يُعاد تفعيله، وتبقى حجوزاته وسجله محفوظة.')
    : t('The account can sign in again.', 'يستطيع الحساب تسجيل الدخول من جديد.')) + '</p>';
  adminAsk(on ? t('Stop account', 'إيقاف الحساب') : t('Resume account', 'تفعيل الحساب'), body, async () => {
    if (!live) { write(k, { ...r, state: on ? 'Suspended' : 'Active' }, r.id); log(k, on ? 'Stopped' : 'Resumed', display(k, r)); return; }
    if (!uid) throw Error(t('This record has no account.', 'هذا السجل ليس له حساب.'));
    const u = await fetchDoc('users/' + uid);
    if (!u) throw Error(t('This account no longer exists.', 'هذا الحساب لم يعد موجودًا.'));
    await identity('update', { localId: uid, disableUser: on });
    try {
      await commit([aPatch('users/' + uid, { status: on ? 'suspended' : 'active' }, null, [], { updateTime: u.version }),
        auditWrite(on ? 'Account stopped' : 'Account resumed', 'user', uid)]);
    } catch (e) {
      await identity('update', { localId: uid, disableUser: !on }).catch(() => {});
      throw e;
    }
  }, on ? t('Stop account', 'إيقاف الحساب') : t('Resume account', 'تفعيل الحساب'));
}

// Staff: the same switch the facility uses, on the membership and the card.
function toggleStaff(k, id) {
  const r = get(k, id); if (!r) return;
  const on = r.state === 'Active';
  const uid = r.raw?.key;
  const body = '<p><b>' + esc(display(k, r)) + '</b></p><p class="crnote">' + (on
    ? t('The employee cannot open a window or scan tickets until resumed.', 'لا يستطيع الموظف فتح الشباك أو مسح التذاكر حتى يُعاد تفعيله.')
    : t('The employee can work at their facility again.', 'يستطيع الموظف العمل في منشأته من جديد.')) + '</p>';
  adminAsk(on ? t('Stop employee', 'إيقاف الموظف') : t('Resume employee', 'تفعيل الموظف'), body, async () => {
    if (!live) { write('users', { ...r, state: on ? 'Suspended' : 'Active' }, r.id); log('staff', on ? 'Stopped' : 'Resumed', display(k, r)); return; }
    const m = await fetchDoc('staff_memberships/' + uid);
    if (!m || !m.facilityId) throw Error(t('This employee is not linked to a facility.', 'هذا الموظف غير مرتبط بمنشأة.'));
    const state = on ? 'suspended' : 'active';
    const writes = [aPatch('staff_memberships/' + uid, { state }, null, [], { updateTime: m.version })];
    if (m.staffId) {
      const card = await fetchDoc('facilities/' + m.facilityId + '/staff/' + m.staffId);
      if (card) writes.push(aPatch(relative(card), { state }, null, [], { updateTime: card.version }));
    }
    await commit([...writes, auditWrite(on ? 'Employee stopped' : 'Employee resumed', 'staff', uid)]);
  }, on ? t('Stop employee', 'إيقاف الموظف') : t('Resume employee', 'تفعيل الموظف'));
}

// ---- queues ----------------------------------------------------------------
// A queue the administrator stops stays stopped: the facility cannot run it
// again (the rules check adminStop) until the administrator allows it.
function toggleQueue(k, id) {
  const r = get(k, id); if (!r) return;
  const stopped = live ? r.raw?.adminStop === true : r.state === 'Stopped by admin';
  const body = '<p><b>' + esc(display(k, r)) + '</b> · ' + esc(name(get('facilities', r.facility))) + '</p><p class="crnote">' + (!stopped
    ? t('Citizens can no longer book in it, and the facility cannot run it again until you allow it. Tickets already booked are kept.', 'لا يستطيع المستفيدون الحجز فيه، ولا تستطيع المنشأة إعادة تشغيله حتى تسمحي بذلك. تبقى التذاكر المحجوزة كما هي.')
    : t('The facility may run this queue again from its app.', 'تستطيع المنشأة إعادة تشغيل الطابور من تطبيقها.')) + '</p>';
  adminAsk(!stopped ? t('Stop queue', 'إيقاف الطابور') : t('Allow queue', 'السماح بالطابور'), body, async () => {
    if (!live) { write(k, { ...r, state: stopped ? 'Paused' : 'Stopped by admin' }, r.id); log(k, stopped ? 'Allowed' : 'Stopped', display(k, r)); return; }
    const q = await fetchDoc(relative(r.raw));
    if (!q) throw Error(t('This queue no longer exists.', 'هذا الطابور لم يعد موجودًا.'));
    await commit([aPatch(relative(q), stopped ? { adminStop: false } : { adminStop: true, isActive: false }, null, [], { updateTime: q.version }),
      auditWrite(stopped ? 'Queue allowed' : 'Queue stopped', 'queue', relative(q))]);
  }, !stopped ? t('Stop queue', 'إيقاف الطابور') : t('Allow queue', 'السماح بالطابور'));
}

// ---- bookings --------------------------------------------------------------
// Cancels like the app does (day counter, the citizen's daily guard, the
// counter's lane, priority offer, paid points back), with no penalty, and
// tells the citizen why.
function cancelBookingAdmin(k, id) {
  const r = get(k, id); if (!r) return;
  const body = '<p><b>' + esc(r.raw?.citizenName || display(k, r)) + '</b> · ' + esc(r.raw?.service || '') + '</p>' +
    '<label>' + t('Reason the citizen will see', 'السبب الذي سيراه المستفيد') + '<textarea name="reason" maxlength="300" required placeholder="' +
    t('For example: the booking breaks the facility’s terms.', 'مثلًا: الحجز يخالف شروط المنشأة.') + '"></textarea></label>' +
    '<p class="crnote">' + t('No commitment points are taken. Points paid for a reward are returned.', 'لا تُخصم نقاط التزام، وتُعاد النقاط المدفوعة للمكافأة.') + '</p>';
  adminAsk(t('Cancel booking', 'إلغاء الحجز'), body, async o => {
    const reason = String(o.reason || '').trim();
    if (!reason) throw Error(t('Write the reason.', 'اكتبي السبب.'));
    if (!live) { write(k, { ...r, state: 'Cancelled' }, r.id); log(k, 'Cancelled', display(k, r)); return; }
    const bid = r.raw.key;
    const b = await fetchDoc('bookings/' + bid);
    if (!b) throw Error(t('This booking no longer exists.', 'هذا الحجز لم يعد موجودًا.'));
    if (!['waiting', 'called'].includes(b.status)) throw Error(t('This booking is already closed.', 'هذا الحجز مغلق بالفعل.'));
    const fid = b.facilityId, qid = b.queueId, uid = b.citizenId, day = b.dayKey;
    const queue = 'facilities/' + fid + '/queues/' + qid;
    const [fac, daily, guard] = await Promise.all([fetchDoc('facilities/' + fid), fetchDoc(queue + '/days/' + day), fetchDoc('users/' + uid + '/booking_days/' + day)]);
    const orgId = fac?.orgId || fid;
    const refund = ['extra', 'priority'].includes(b.reward);
    const writes = [aPatch('bookings/' + bid, { status: 'cancelled', cancelledBy: 'admin', cancelReason: reason }, null, [aNow('closedAt')], { updateTime: b.version })];
    if (daily) {
      const tr = [aInc('cancelled', 1), aNow('updatedAt')];
      if (b.reward === 'extra') tr.push(aInc('rewardReserved', -1));
      if (b.slot && Number(daily.slots?.[b.slot]) > 0) tr.push(aInc(aPath('slots', b.slot), -1));
      writes.push(aPatch(relative(daily), { lastCancelled: bid }, ['lastCancelled'], tr, { exists: true }));
    }
    if (guard) {
      writes.push(aPatch(relative(guard), { lastCancelled: bid }, ['lastCancelled',
        aPath('queues', fid + '_' + qid), aPath('queues', fid + '|' + b.service), aPath('queues', orgId + '|' + b.service),
        ...(b.slot ? [aPath('slots', b.slot)] : [])], [aNow('updatedAt')], { exists: true }));
    }
    if (b.status === 'called' && Number(b.routingVersion) === 2) {
      writes.push(writeDoc(queue + '/lanes/' + b.windowNumber, { ticketId: '' }, undefined, false, 'updatedAt'));
    }
    if (b.status === 'waiting' && b.offersPriority === true && !b.priorityBuyer) {
      writes.push({ delete: root + '/' + queue + '/priority_offers/' + bid });
    }
    const account = 'citizen_accounts/' + uid;
    if (refund) {
      writes.push(aPatch(account, { lastBookingId: bid, lastAction: 'refund' }, null, [aInc('points', 100), aNow('updatedAt')], { exists: true }));
      writes.push(writeDoc(account + '/point_transactions/refund_' + bid, { bookingId: bid, points: 100, reason: 'refund' }, { exists: false }, false, 'createdAt'));
    }
    writes.push(writeDoc(account + '/events/cancel_' + bid, { bookingId: bid, type: 'admin_cancelled', delta: refund ? 100 : 0, message: reason, read: false }, { exists: false }, false, 'createdAt'));
    writes.push(auditWrite('Booking cancelled', 'booking', bid));
    await commit(writes);
  }, t('Cancel booking', 'إلغاء الحجز'));
}
