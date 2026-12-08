// Organizations with several branches. Each branch is a facility with its own
// manager account; the organization owner sees every branch and changes none.
// A citizen can hold one ticket for a service across the whole organization
// per day (the app's rules enforce this).

const orgJoin = (org, branch) => org.trim() + ' · ' + branch.trim();

// ---- data, live or sample ----------------------------------------------
function orgList() {
  if (live) {
    const facs = new Map((liveRecords.facilities || []).map(f => [f.key, f]));
    const users = new Map((liveRecords.users || []).map(u => [u.key, u]));
    return (liveRecords.organizations || []).map(o => ({
      key: o.key, name: o.name || '', isActive: o.isActive !== false, raw: o,
      owner: o.ownerUid ? (users.get(o.ownerUid)?.phone || o.ownerUid) : '',
      branches: (o.branchIds || []).map(id => {
        const f = facs.get(id);
        return { id, label: f?.branchName || f?.name || id, phone: f?.phone || '',
          active: f ? f.isActive === true : false, missing: !f };
      }),
    }));
  }
  cache.orgs ||= [{ key: 'demo-amal', name: t('Al Amal Hospital', 'مستشفى الأمل'), isActive: true,
    owner: '0599000001', branchIds: [4, 10], branchNames: { 4: t('Rimal', 'الرمال'), 10: t('Tal al-Hawa', 'تل الهوى') } }];
  return cache.orgs.map(o => ({
    key: o.key, name: o.name, isActive: o.isActive, owner: o.owner || '', raw: o,
    branches: o.branchIds.map(id => {
      const f = get('facilities', id);
      return { id, label: o.branchNames?.[id] || name(f), phone: /@/.test(f?.email || '') ? '' : (f?.email || ''),
        active: f ? f.state === 'Active' : false, missing: !f };
    }),
  }));
}
const orgFind = key => orgList().find(o => o.key === key);

// ---- page -------------------------------------------------------------
// Same look as the other record pages: a panel per organization, a table in
// the shared style, badges for status, actions in the last column.
(() => {
  const css = document.createElement('style');
  css.textContent = [
    '.orgcard .panelhead{align-items:center;margin-bottom:14px}',
    '.orgcard .panelhead h2{margin:0}',
    '.orgactions{display:inline-flex;gap:8px;flex-wrap:wrap}',
    '.orgowner{display:flex;align-items:center;gap:10px;flex-wrap:wrap;padding:12px 14px;margin-bottom:16px;border:1px solid #e3e9ed;border-radius:9px;background:#f7f9fa;font-size:13px}',
    '.orgowner .label{color:#617184}',
    '.orgowner .outline{margin-inline-start:auto}',
    '.orgtable{table-layout:fixed;min-width:660px}',
    '.orgcard .panelhead{flex-wrap:wrap}',
    '.orgcard .panelhead .muted{white-space:nowrap}',
    '.orgtable th:nth-child(1),.orgtable td:nth-child(1){width:110px}',
    '.orgtable th:nth-child(3),.orgtable td:nth-child(3){width:170px}',
    '.orgtable th:nth-child(4),.orgtable td:nth-child(4){width:100px}',
    '.orgtable th:nth-child(5),.orgtable td:nth-child(5){width:160px}',
    '.orgtable td{vertical-align:middle}',
    '.badge.off{background:#fdecea;color:#b42318}',
    '.orgempty{color:#758393;font-size:13px;margin:0}',
  ].join('');
  document.head.appendChild(css);
})();

function orgPage() {
  const list = orgList();
  const sub = t('Each branch has its own manager account. The organization owner sees every branch without changing it, and a citizen holds one ticket per service across the whole organization each day.',
    'لكل فرع حساب مسؤول خاص به، ومالك الجهة يرى كل الفروع دون أن يعدّل فيها، والمواطن يحجز تذكرة واحدة للخدمة في الجهة كلها يوميًا.');
  return head(L('organizations'), sub, btn(t('Create organization', 'إنشاء جهة'), 'orgCreate()')) +
    (list.length ? list.map(orgCard).join('') :
      '<div class="panel section"><p class="orgempty">' + t('No organizations yet.', 'لا توجد جهات بعد.') + '</p></div>');
}

function orgCard(o) {
  const k = esc(o.key);
  const action = (label, fn) => '<button class="outline" onclick="' + fn + '">' + label + '</button>';
  const badge = s => '<span class="badge' + (s === 'Active' ? '' : ' off') + '">' + esc(tr(s)) + '</span>';
  const count = o.branches.length === 1 ? t('1 branch', 'فرع واحد') : fmt(o.branches.length) + ' ' + t('branches', 'فروع');
  const rowsHtml = o.branches.map(b =>
    '<tr><td dir="ltr">#' + esc(b.id) + '</td><td><b>' + esc(b.label) + '</b></td><td dir="ltr">' + esc(b.phone || '—') + '</td><td>' +
    badge(b.missing ? 'Closed' : b.active ? 'Active' : 'Stopped') + '</td><td>' +
    (b.missing ? '' : action(b.active ? t('Stop branch', 'إيقاف الفرع') : t('Resume branch', 'إعادة تشغيل الفرع'),
      "orgToggleBranch('" + k + "','" + esc(b.id) + "'," + (b.active ? 'false' : 'true') + ')')) + '</td></tr>').join('');
  const owner = '<div class="orgowner"><span class="label">' + t('Owner account', 'حساب مالك الجهة') + '</span>' +
    (o.owner ? '<b dir="ltr">' + esc(o.owner) + '</b>' :
      '<span class="muted">' + t('None yet', 'لا يوجد بعد') + '</span>' + action(t('Create owner account', 'إنشاء حساب المالك'), "orgOwnerForm('" + k + "')")) + '</div>';
  return '<div class="panel section orgcard" data-org="' + k + '"><div class="panelhead"><h2>' + esc(o.name) +
    ' <span class="muted">(' + count + ')</span></h2><span class="orgactions">' +
    action(t('Rename', 'تعديل الاسم'), "orgRename('" + k + "')") +
    action(t('Add branch', 'إضافة فرع'), "orgAddBranch('" + k + "')") + '</span></div>' + owner +
    '<div class="tablebox"><table class="orgtable"><thead><tr><th>' + t('Facility no.', 'رقم المنشأة') + '</th><th>' + t('Branch', 'الفرع') +
    '</th><th>' + t('Manager phone', 'هاتف مسؤول الفرع') + '</th><th>' + t('Status', 'الحالة') + '</th><th>' + t('Actions', 'الإجراءات') +
    '</th></tr></thead><tbody>' + rowsHtml + '</tbody></table></div></div>';
}

// ---- forms ------------------------------------------------------------
const optional = html => html.replace(' required ', ' ');
const passwordField = (key, label) => field(key, label, '', 'password').replace('required', 'required autocomplete="new-password" minlength="12"');
const branchFields = () =>
  field('branch', t('Branch name', 'اسم الفرع')) +
  optional(field('phone', t('Branch manager login phone', 'هاتف دخول مسؤول الفرع'), '', 'tel')) +
  optional(passwordField('password', t('Manager initial password (12+ characters)', 'كلمة مرور المسؤول الأولية (١٢ حرفًا على الأقل)'))) +
  optional(field('address', t('Branch address', 'عنوان الفرع'))) +
  select('plan', t('Plan', 'الخطة'), ['Basic', 'Professional']) +
  field('amount', t('Subscription amount (USD)', 'قيمة الاشتراك بالدولار'), 0, 'number');
const ownerFields = () =>
  field('ownerPhone', t('Owner login phone', 'هاتف دخول مالك الجهة'), '', 'tel') +
  passwordField('ownerPassword', t('Owner initial password (12+ characters)', 'كلمة مرور المالك الأولية (١٢ حرفًا على الأقل)'));

function orgForm(title, body, apply) {
  modal(title, '<form id="orgForm">' + body + '<p id="orgError" role="alert"></p>' + foot() + '</form>');
  $('orgForm').onsubmit = async e => {
    e.preventDefault();
    const form = e.currentTarget, b = form.querySelector('.primary');
    b.disabled = true;
    let done = false;
    try {
      await apply(Object.fromEntries(new FormData(form)));
      done = true;
      if (live) await syncLive(); else save();
      $('dlg').close();
      render();
    } catch (err) {
      $('orgError').textContent = done ? t('Saved. Reload to refresh the dashboard.', 'تم الحفظ. أعيدي التحميل لتحديث اللوحة.') : err.message;
    } finally { b.disabled = done; }
  };
}

function needNewBranch(o) {
  if (!o.phone?.trim()) throw Error(t('Enter the branch manager phone.', 'أدخلي هاتف مسؤول الفرع.'));
  if ((o.password || '').length < 12) throw Error(t('The manager password needs 12 characters or more.', 'كلمة مرور المسؤول ١٢ حرفًا على الأقل.'));
}

function orgCreate() {
  const free = live
    ? (liveRecords.facilities || []).filter(f => !f.orgId).map(f => [f.key, f.name + ' · ' + f.key])
    : data.facilities.filter(f => !(cache.orgs || []).some(o => o.branchIds.includes(f.id))).slice(0, 60).map(f => [String(f.id), name(f)]);
  const cats = live ? categories.map(c => [c.key, categoryLabel(c)]) : data.categories.map(c => [c.key, name(c)]);
  const body = field('orgName', t('Organization name', 'اسم الجهة')) +
    select('category', t('Category', 'الفئة'), cats) +
    select('source', t('First branch', 'الفرع الأول'), [['new', t('A new branch account', 'حساب فرع جديد')], ...free.map(([v, n]) => [v, t('Existing facility: ', 'منشأة موجودة: ') + n])]) +
    '<p class="muted">' + t('For an existing facility only the branch name is used; its manager account stays the same.', 'عند اختيار منشأة موجودة يُستخدم اسم الفرع فقط، ويبقى حساب مسؤولها كما هو.') + '</p>' +
    branchFields();
  orgForm(t('Create organization', 'إنشاء جهة'), body, async o => {
    const orgName = o.orgName.trim(), branch = o.branch.trim();
    if (!orgName || !branch) throw Error(t('Enter the organization and branch names.', 'أدخلي اسم الجهة واسم الفرع.'));
    if (!live) {
      let id = Number(o.source);
      if (o.source === 'new') {
        needNewBranch(o);
        id = next('facilities');
        write('facilities', { id, name: orgJoin(orgName, branch), arabic: orgJoin(orgName, branch), email: o.phone, state: 'Active', plan: o.plan }, id);
      }
      (cache.orgs ||= []).unshift({ key: 'demo-' + Date.now(), name: orgName, isActive: true, owner: '', branchIds: [id], branchNames: { [id]: branch } });
      log('facilities', 'Organization created', orgName);
      return;
    }
    const oid = crypto.randomUUID();
    if (o.source === 'new') {
      needNewBranch(o);
      await provision({ ...o, name: orgJoin(orgName, branch), extra: { orgId: oid, orgName, branchName: branch },
        more: id => [writeDoc('organizations/' + oid, { name: orgName, categoryId: o.category, ownerUid: '', isActive: true, branchIds: [id] }, { exists: false }, false, 'createdAt')] });
      return;
    }
    const fac = await fetchDoc('facilities/' + o.source);
    if (!fac) throw Error(t('That facility no longer exists.', 'هذه المنشأة لم تعد موجودة.'));
    if (fac.orgId) throw Error(t('That facility already belongs to an organization.', 'هذه المنشأة تتبع جهة أخرى.'));
    await commit([
      writeDoc('organizations/' + oid, { name: orgName, categoryId: fac.categoryId || o.category, ownerUid: '', isActive: true, branchIds: [fac.key] }, { exists: false }, false, 'createdAt'),
      writeDoc('facilities/' + fac.key, { orgId: oid, orgName, branchName: branch, name: orgJoin(orgName, branch) }, { updateTime: fac.version }, true),
      auditWrite('Organization created', 'organization', oid),
    ]);
  });
}

function orgAddBranch(key) {
  const org = orgFind(key);
  if (!org) return;
  const askOwner = !org.owner && org.branches.length >= 1;
  const body = '<p>' + esc(org.name) + '</p>' + branchFields() +
    (askOwner ? '<p class="muted">' + t('With a second branch the organization needs an owner account to see all branches.', 'مع الفرع الثاني تحتاج الجهة حساب مالك يرى كل الفروع.') + '</p>' + ownerFields() : '');
  orgForm(t('Add branch', 'إضافة فرع'), body, async o => {
    const branch = o.branch.trim();
    if (!branch) throw Error(t('Enter the branch name.', 'أدخلي اسم الفرع.'));
    needNewBranch(o);
    if (askOwner) localPhone(o.ownerPhone);
    if (!live) {
      const id = next('facilities');
      write('facilities', { id, name: orgJoin(org.name, branch), arabic: orgJoin(org.name, branch), email: o.phone, state: 'Active', plan: o.plan }, id);
      org.raw.branchIds.push(id);
      (org.raw.branchNames ||= {})[id] = branch;
      if (askOwner) org.raw.owner = o.ownerPhone;
      log('facilities', 'Branch added', orgJoin(org.name, branch));
      return;
    }
    const doc0 = await fetchDoc('organizations/' + key);
    if (!doc0) throw Error(t('That organization no longer exists.', 'هذه الجهة لم تعد موجودة.'));
    await provision({ ...o, category: doc0.categoryId, name: orgJoin(doc0.name, branch),
      extra: { orgId: key, orgName: doc0.name, branchName: branch },
      more: id => [writeDoc('organizations/' + key, { branchIds: [...(doc0.branchIds || []), id] }, { updateTime: doc0.version }, true)] });
    if (askOwner) {
      try { await createOwner(key, o.ownerPhone, o.ownerPassword); }
      catch (e) { throw Error(t('The branch was added, but the owner account was not: ', 'أُضيف الفرع، لكن لم يُنشأ حساب المالك: ') + e.message); }
    }
  });
}

function orgOwnerForm(key) {
  const org = orgFind(key);
  if (!org) return;
  orgForm(t('Create owner account', 'إنشاء حساب المالك'), '<p>' + esc(org.name) + '</p>' + ownerFields(), async o => {
    localPhone(o.ownerPhone);
    if (!live) { org.raw.owner = o.ownerPhone; log('facilities', 'Owner account created', org.name); return; }
    await createOwner(key, o.ownerPhone, o.ownerPassword);
  });
}

// The owner signs in with a phone like branch managers do; the app opens the
// branches view for the 'organization' role.
async function createOwner(key, rawPhone, password) {
  const phone = localPhone(rawPhone), email = 'p970' + phone.slice(1) + '@login.dawrok.invalid';
  if ((password || '').length < 12) throw Error(t('The owner password needs 12 characters or more.', 'كلمة مرور المالك ١٢ حرفًا على الأقل.'));
  const org = await fetchDoc('organizations/' + key);
  if (!org) throw Error(t('That organization no longer exists.', 'هذه الجهة لم تعد موجودة.'));
  if (org.ownerUid) throw Error(t('This organization already has an owner account.', 'لهذه الجهة حساب مالك بالفعل.'));
  const uid = crypto.randomUUID();
  await identity('signUp', { localId: uid, email, password, displayName: org.name, returnSecureToken: false, disabled: true });
  try {
    await commit([
      writeDoc('users/' + uid, { uid, email, phone, role: 'organization', status: 'active', orgId: key, displayName: org.name }, { exists: false }, false, 'createdAt'),
      writeDoc('organizations/' + key, { ownerUid: uid }, { updateTime: org.version }, true),
      auditWrite('Organization owner created', 'organization', key),
    ]);
  } catch (e) {
    const check = await fetchDoc('users/' + uid);
    if (check?.orgId !== key) { if (!check) await identity('delete', { localId: uid }); throw e; }
  }
  try { await identity('update', { localId: uid, disableUser: false }); }
  catch { throw Error(t('Owner saved. Enable the account in Firebase Authentication to finish.', 'حُفظ المالك. فعّلي حسابه من Firebase Authentication للإكمال.')); }
}

function orgRename(key) {
  const org = orgFind(key);
  if (!org) return;
  orgForm(t('Rename organization', 'تعديل اسم الجهة'), field('orgName', t('Organization name', 'اسم الجهة'), org.name) +
    '<p class="muted">' + t('Every branch name shown to citizens changes with it.', 'يتغير معه اسم كل فرع كما يراه المواطن.') + '</p>', async o => {
    const orgName = o.orgName.trim();
    if (!orgName) throw Error(t('Enter the organization name.', 'أدخلي اسم الجهة.'));
    if (!live) {
      org.raw.name = orgName;
      for (const b of org.branches) { const f = get('facilities', b.id); if (f) write('facilities', { ...f, name: orgJoin(orgName, b.label), arabic: orgJoin(orgName, b.label) }, f.id); }
      log('facilities', 'Organization renamed', orgName);
      return;
    }
    const doc0 = await fetchDoc('organizations/' + key);
    const writes = [writeDoc('organizations/' + key, { name: orgName }, { updateTime: doc0.version }, true)];
    for (const fid of doc0.branchIds || []) {
      const f = await fetchDoc('facilities/' + fid);
      if (f) writes.push(writeDoc('facilities/' + fid, { orgName, name: orgJoin(orgName, f.branchName || f.name) }, { updateTime: f.version }, true));
    }
    const users = (liveRecords.users || []).filter(u => u.orgId === key);
    for (const u of users) writes.push(writeDoc('users/' + u.key, { displayName: orgName }, { updateTime: u.version }, true));
    writes.push(auditWrite('Organization renamed', 'organization', key));
    await commit(writes);
  });
}

// Stopping a branch: refused while citizens still hold tickets there, so no
// one is left with a ticket for a closed branch. The manager cancels today's
// service from the app first (that refunds and notifies citizens).
async function orgOpenTicket(fid) {
  for (const status of ['waiting', 'called']) {
    const q = { from: [{ collectionId: 'bookings' }], select: { fields: [{ fieldPath: '__name__' }] }, limit: 1,
      where: { compositeFilter: { op: 'AND', filters: [
        { fieldFilter: { field: { fieldPath: 'facilityId' }, op: 'EQUAL', value: { stringValue: fid } } },
        { fieldFilter: { field: { fieldPath: 'status' }, op: 'EQUAL', value: { stringValue: status } } }] } } };
    const out = await googleCall(fs + root + ':runQuery', { structuredQuery: q });
    if (out.some(x => x.document)) return true;
  }
  return false;
}

function orgToggleBranch(key, fid, on) {
  const org = orgFind(key), b = org?.branches.find(x => String(x.id) === String(fid));
  if (!b) return;
  const text = on
    ? t('Citizens will be able to find and book this branch again once its manager opens it.', 'سيتمكن المواطنون من إيجاد الفرع والحجز فيه مجددًا عندما يفتحه مسؤوله.')
    : t('The branch disappears from search and its manager cannot sign in until it is resumed. This is refused while citizens still hold tickets there.', 'يختفي الفرع من البحث ولا يستطيع مسؤوله الدخول حتى يُعاد تشغيله. ولا يتم الإيقاف ما دام لدى مواطنين تذاكر فيه.');
  orgForm(on ? t('Resume branch', 'إعادة تشغيل الفرع') : t('Stop branch', 'إيقاف الفرع'), '<p><b>' + esc(b.label) + '</b></p><p>' + text + '</p>', async () => {
    if (!live) {
      const f = get('facilities', b.id);
      if (f) write('facilities', { ...f, state: on ? 'Active' : 'Suspended' }, f.id);
      log('facilities', on ? 'Branch resumed' : 'Branch stopped', b.label);
      return;
    }
    const f = await fetchDoc('facilities/' + fid);
    if (!f) throw Error(t('That branch no longer exists.', 'هذا الفرع لم يعد موجودًا.'));
    if (!on && await orgOpenTicket(fid)) {
      throw Error(t('Citizens still hold tickets in this branch. Ask its manager to cancel today’s service first, then try again.', 'لدى مواطنين تذاكر في هذا الفرع. اطلبي من مسؤوله إلغاء خدمة اليوم أولًا ثم أعيدي المحاولة.'));
    }
    await commit([
      writeDoc('facilities/' + fid, on ? { isActive: true } : { isActive: false, isOnline: false }, { updateTime: f.version }, true),
      auditWrite(on ? 'Branch resumed' : 'Branch stopped', 'facility', fid),
    ]);
  });
}
