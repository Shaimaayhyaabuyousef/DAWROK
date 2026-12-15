// Sets a new password for a user who forgot theirs. The user confirms their
// number in the app with an SMS code, then contacts support from that same
// number; support checks the number shown here and sets the password.

function userPassword(k, id) {
  const r = get(k, id);
  if (!r) return;
  const raw = r.raw || {};
  const uid = raw.key || '';
  const phone = raw.phone || (live ? (liveRecords.users || []).find(u => u.key === uid)?.phone : r.email) || '—';
  const body = '<p><b>' + esc(display(k, r)) + '</b></p>' +
    '<p>' + t('Mobile number', 'رقم الجوال') + ': <b dir="ltr">' + esc(phone) + '</b></p>' +
    '<p class="crnote">' + t('Set it only after the request comes from this number.', 'عيّنيها فقط بعد أن يصل الطلب من هذا الرقم.') + '</p>' +
    field('password', t('New password (8 characters or more)', 'كلمة المرور الجديدة (8 خانات أو أكثر)'), '', 'password').replace('required', 'required minlength="8" autocomplete="new-password"') +
    '<p class="crnote">' + t('Send it to the user privately. They can change it later from Settings.', 'أرسليها للمستخدم بشكل خاص، ويستطيع تغييرها لاحقًا من الإعدادات.') + '</p>';
  creditForm(t('Set a new password', 'تعيين كلمة مرور جديدة'), body, async o => {
    const password = String(o.password || '');
    if (password.length < 8) throw Error(t('The password needs 8 characters or more.', 'كلمة المرور 8 خانات على الأقل.'));
    if (!live) { log(k, 'Password reset', display(k, r)); return; }
    if (!uid) throw Error(t('This record has no account.', 'هذا السجل ليس له حساب.'));
    await identity('update', { localId: uid, password });
    await commit([auditWrite('Password reset', k === 'staff' ? 'staff' : 'user', uid)]);
  }, t('Set the password', 'تعيين كلمة المرور'));
}
