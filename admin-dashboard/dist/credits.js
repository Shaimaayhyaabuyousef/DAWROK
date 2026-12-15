// Facility credit and payments. A facility pays by transfer (PalPay, Jawwal
// Pay or a bank), then sends the transaction number from the app. Here the
// administrator checks the transfer and approves it, which adds the units to
// the facility's balance in the same write, or rejects it with a reason the
// facility sees. One unit opens one queue for one day (up to 150 tickets);
// with no units left, new booking days do not open in the app.

const creditMethods = [['palpay', 'PalPay', 'PalPay'], ['jawwalpay', 'Jawwal Pay', 'جوال باي'], ['bank', 'Bank transfer', 'تحويل بنكي']];
const creditMethodName = m => { const x = creditMethods.find(c => c[0] === m); return x ? t(x[1], x[2]) : (m || '—'); };
const creditSymbol = c => ({ ILS: '₪', USD: '$', JOD: 'JD' })[c] || c || '';
const creditMoney = (n, c) => fmt(Number(n) || 0) + ' ' + creditSymbol(c);
const creditDate = v => { const d = new Date(v); return isNaN(d) ? '—' : d.toLocaleDateString(ar ? 'ar' : 'en-GB'); };

(() => {
  const css = document.createElement('style');
  css.textContent = [
    '.crtable{min-width:760px}',
    '.crtable td{vertical-align:middle}',
    '.crtable .num{font-weight:700}',
    '.crgrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:0 16px}',
    '.crnote{color:#617184;font-size:13px;margin:0 0 12px}',
    '.badge.wait{background:#fff3df;color:#a05a00}',
    '.badge.off{background:#fdecea;color:#b42318}',
    '.crlow{color:#b42318;font-weight:700}',
  ].join('');
  document.head.appendChild(css);
})();

// ---- data, live or sample ----------------------------------------------
function creditData() {
  if (live) {
    const facs = liveRecords.facilities || [];
    const bal = new Map((liveRecords.credits || []).map(c => [c.key, Number(c.balance) || 0]));
    return {
      settings: liveBilling,
      requests: (liveRecords.creditRequests || []).map(r => ({ ...r, id: r.key }))
        .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || ''))),
      balances: facs.map(f => ({ id: f.key, name: f.name || f.key, number: f.facilityNumber || f.key, balance: bal.get(f.key) ?? 0 }))
        .sort((a, b) => a.balance - b.balance),
    };
  }
  cache.credit ||= {
    settings: { unitPrice: 5, currency: 'ILS', packages: [30, 100, 300], methods: { palpay: '0599 000 111', jawwalpay: '0597 000 222', bank: 'PS92 PALS 0000 0000 0400 1234 5678' }, whatsapp: '0599000333', phone: '0599000333' },
    balances: { 1: 42, 2: 4, 3: 0 },
    requests: [
      { id: 'palpay_PP90812345', facilityId: 2, facilityName: name(get('facilities', 2)), units: 100, amount: 500, currency: 'ILS', method: 'palpay', reference: 'PP90812345', payer: 'Gaza Municipality', status: 'pending', createdAt: new Date().toISOString() },
      { id: 'bank_TRX55120', facilityId: 1, facilityName: name(get('facilities', 1)), units: 30, amount: 150, currency: 'ILS', method: 'bank', reference: 'TRX55120', payer: '0599123456', status: 'approved', createdAt: new Date(Date.now() - 864e5 * 3).toISOString(), decidedAt: new Date(Date.now() - 864e5 * 3).toISOString() },
    ],
  };
  const c = cache.credit;
  return {
    settings: c.settings,
    requests: c.requests,
    balances: data.facilities.slice(0, 40).map(f => ({ id: String(f.id), name: name(f), number: String(100000 + f.id), balance: c.balances[f.id] ?? 0 }))
      .sort((a, b) => a.balance - b.balance),
  };
}

// ---- page -------------------------------------------------------------
function creditPage() {
  const d = creditData(), s = d.settings;
  const pending = d.requests.filter(r => r.status === 'pending'), done = d.requests.filter(r => r.status !== 'pending');
  const sub = t('Facilities pay by transfer and send the transaction number from the app. Check the transfer in the wallet or bank statement, then approve it: the units are added to the facility at once. One unit opens one queue for one day, up to 150 tickets.',
    'تدفع المنشأة بالتحويل وترسل رقم العملية من التطبيق. تحقّقي من التحويل في كشف المحفظة أو البنك ثم اعتمديه، فتُضاف الوحدات إلى رصيد المنشأة فورًا. الوحدة الواحدة تفتح طابورًا ليوم واحد حتى 150 تذكرة.');
  const action = (label, fn, cls = 'outline') => '<button class="' + cls + '" onclick="' + fn + '">' + label + '</button>';
  const status = r => r.status === 'approved' ? '<span class="badge">' + t('Credit added', 'تم الشحن') + '</span>'
    : r.status === 'rejected' ? '<span class="badge off">' + t('Rejected', 'مرفوض') + '</span>'
    : '<span class="badge wait">' + t('Under review', 'قيد المراجعة') + '</span>';
  const reqRow = (r, act) => '<tr><td><b>' + esc(r.facilityName || r.facilityId) + '</b><br><small class="muted" dir="ltr">#' + esc(r.facilityId) + '</small></td>' +
    '<td class="num">' + fmt(r.units) + ' ' + t('units', 'وحدة') + '<br><small class="muted">' + esc(creditMoney(r.amount, r.currency)) + '</small></td>' +
    '<td>' + esc(creditMethodName(r.method)) + '<br><small dir="ltr">' + esc(r.reference) + '</small></td>' +
    '<td>' + esc(r.payer) + '</td><td>' + esc(creditDate(r.createdAt)) + '</td><td>' +
    (act ? '<span class="orgactions">' + action(t('Approve', 'اعتماد'), "creditApprove('" + esc(r.id) + "')", 'primary') + action(t('Reject', 'رفض'), "creditReject('" + esc(r.id) + "')") + '</span>'
      : status(r) + (r.reason ? '<br><small class="muted">' + esc(r.reason) + '</small>' : '')) + '</td></tr>';
  const table = (rows, act) => '<div class="tablebox"><table class="crtable"><thead><tr><th>' + t('Facility', 'المنشأة') + '</th><th>' + t('Package', 'الباقة') +
    '</th><th>' + t('Method · transaction', 'الطريقة · رقم العملية') + '</th><th>' + t('Paid from', 'المحوِّل') + '</th><th>' + t('Sent', 'التاريخ') +
    '</th><th>' + (act ? t('Actions', 'الإجراءات') : t('Status', 'الحالة')) + '</th></tr></thead><tbody>' + rows.map(r => reqRow(r, act)).join('') + '</tbody></table></div>';
  const empty = txt => '<p class="orgempty">' + txt + '</p>';
  const balRows = d.balances.map(b => '<tr><td><b>' + esc(b.name) + '</b></td><td dir="ltr">' + esc(b.number) + '</td><td class="num' + (b.balance < 1 ? ' crlow' : '') + '">' +
    fmt(b.balance) + (b.balance < 1 ? ' · ' + t('bookings paused', 'الحجوزات متوقفة') : '') + '</td><td>' + action(t('Add credit', 'إضافة رصيد'), "creditAdd('" + esc(b.id) + "')") + '</td></tr>').join('');
  const settings = s
    ? '<p class="crnote">' + t('Unit price', 'سعر الوحدة') + ': <b>' + esc(creditMoney(s.unitPrice, s.currency)) + '</b> · ' + t('Packages', 'الباقات') + ': <b>' + esc((s.packages || []).join(' · ')) + '</b></p>' +
      '<p class="crnote">' + creditMethods.filter(m => s.methods?.[m[0]]).map(m => esc(t(m[1], m[2])) + ': <b dir="ltr">' + esc(s.methods[m[0]]) + '</b>').join(' · ') + '</p>' +
      '<p class="crnote">' + t('Support', 'الدعم') + ': <span dir="ltr">' + esc(s.whatsapp || '—') + '</span></p>'
    : empty(t('Not set yet: facilities cannot recharge until you set prices and payment details.', 'لم تُضبط بعد: لا تستطيع المنشآت الشحن حتى تُحدَّد الأسعار وطرق الدفع.'));
  return head(L('credits'), sub) +
    '<div class="panel section"><div class="panelhead"><h2>' + t('Waiting for review', 'بانتظار المراجعة') + ' <span class="muted">(' + fmt(pending.length) + ')</span></h2></div>' +
    (pending.length ? table(pending, true) : empty(t('No requests are waiting.', 'لا توجد طلبات بانتظار المراجعة.'))) + '</div>' +
    '<div class="panel section"><div class="panelhead"><h2>' + t('Prices and payment details', 'الأسعار وطرق الدفع') + '</h2>' + action(t('Edit', 'تعديل'), 'creditSettings()') + '</div>' + settings + '</div>' +
    '<div class="panel section"><div class="panelhead"><h2>' + t('Facility balances', 'أرصدة المنشآت') + '</h2></div>' +
    '<div class="tablebox"><table class="crtable"><thead><tr><th>' + t('Facility', 'المنشأة') + '</th><th>' + t('Facility no.', 'رقم المنشأة') + '</th><th>' + t('Units left', 'الوحدات المتبقية') +
    '</th><th>' + t('Actions', 'الإجراءات') + '</th></tr></thead><tbody>' + balRows + '</tbody></table></div></div>' +
    '<div class="panel section"><div class="panelhead"><h2>' + t('Request history', 'سجل الطلبات') + ' <span class="muted">(' + fmt(done.length) + ')</span></h2></div>' +
    (done.length ? table(done, false) : empty(t('No decided requests yet.', 'لا توجد طلبات منتهية بعد.'))) + '</div>';
}

// ---- writes -----------------------------------------------------------
// Adds units to a facility's balance together with the other writes. The
// balance is changed only if nobody changed it since it was read (a booking
// may take a unit at the same moment); then it is read again and retried.
async function creditCommit(facilityId, units, lastTopup, more) {
  for (let attempt = 0; ; attempt++) {
    const c = await fetchDoc('credits/' + facilityId);
    const balance = (c ? Number(c.balance) || 0 : 0) + units;
    if (!Number.isInteger(balance) || balance < 0) throw Error(t('The balance cannot go below zero.', 'لا يمكن أن يقل الرصيد عن صفر.'));
    try {
      await commit([writeDoc('credits/' + facilityId, { balance, lastTopup }, c ? { updateTime: c.version } : { exists: false }, !!c, 'updatedAt'), ...await more()]);
      return;
    } catch (e) {
      // Someone changed the balance (or created it) meanwhile: read it again.
      if (attempt >= 2 || !(e.status === 400 || e.status === 409 || /precondition|exists|base version/i.test(e.message))) throw e;
    }
  }
}

function creditForm(title, body, apply, submit) {
  const f = submit ? foot().replace(t('Save changes', 'حفظ التغييرات'), esc(submit)) : foot();
  modal(title, '<form id="crForm">' + body + '<p id="crError" role="alert"></p>' + f + '</form>');
  $('crForm').onsubmit = async e => {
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
      $('crError').textContent = done ? t('Saved. Reload to refresh the dashboard.', 'تم الحفظ. أعيدي التحميل لتحديث اللوحة.') : err.message;
    } finally { b.disabled = done; }
  };
}

function creditFind(id) { return creditData().requests.find(r => r.id === id); }

function creditApprove(id) {
  const r = creditFind(id);
  if (!r) return;
  const body = '<p>' + esc(r.facilityName) + '</p><p><b>' + fmt(r.units) + ' ' + t('units', 'وحدة') + '</b> · ' + esc(creditMoney(r.amount, r.currency)) + '</p>' +
    '<p>' + esc(creditMethodName(r.method)) + ' · <span dir="ltr">' + esc(r.reference) + '</span> · ' + esc(r.payer) + '</p>' +
    '<p class="crnote">' + t('Approve only after you find this transaction, with this amount, in the wallet or bank statement.', 'اعتمدي فقط بعد أن تجدي هذه العملية بهذا المبلغ في كشف المحفظة أو البنك.') + '</p>';
  creditForm(t('Approve recharge', 'اعتماد الشحن'), body, async () => {
    if (!live) {
      r.status = 'approved'; r.decidedAt = new Date().toISOString();
      cache.credit.balances[r.facilityId] = (cache.credit.balances[r.facilityId] || 0) + Number(r.units);
      log('subscriptions', 'Credit approved', r.facilityName);
      return;
    }
    const fresh = await fetchDoc('credit_requests/' + id);
    if (!fresh) throw Error(t('This request no longer exists.', 'هذا الطلب لم يعد موجودًا.'));
    if (fresh.status !== 'pending') throw Error(t('This request was already decided.', 'تم البت في هذا الطلب من قبل.'));
    const units = Number(fresh.units);
    if (!Number.isInteger(units) || units < 1) throw Error(t('The request has no valid number of units.', 'عدد الوحدات في الطلب غير صالح.'));
    await creditCommit(fresh.facilityId, units, id, async () => {
      const req = await fetchDoc('credit_requests/' + id);
      if (!req || req.status !== 'pending') throw Error(t('This request was already decided.', 'تم البت في هذا الطلب من قبل.'));
      return [writeDoc('credit_requests/' + id, { status: 'approved' }, { updateTime: req.version }, true, 'decidedAt'), auditWrite('Credit approved', 'facility', fresh.facilityId)];
    });
  }, t('Approve and add credit', 'اعتماد وإضافة الرصيد'));
}

function creditReject(id) {
  const r = creditFind(id);
  if (!r) return;
  const body = '<p>' + esc(r.facilityName) + ' · ' + fmt(r.units) + ' ' + t('units', 'وحدة') + '</p>' +
    '<label>' + t('Reason the facility will see', 'السبب الذي ستراه المنشأة') + '<textarea name="reason" maxlength="300" required placeholder="' +
    t('For example: no transfer with this number was found.', 'مثلًا: لم نجد تحويلًا بهذا الرقم.') + '"></textarea></label>';
  creditForm(t('Reject request', 'رفض الطلب'), body, async o => {
    const reason = (o.reason || '').trim();
    if (!reason) throw Error(t('Write the reason.', 'اكتبي السبب.'));
    if (!live) { r.status = 'rejected'; r.reason = reason; r.decidedAt = new Date().toISOString(); log('subscriptions', 'Credit rejected', r.facilityName); return; }
    const fresh = await fetchDoc('credit_requests/' + id);
    if (!fresh || fresh.status !== 'pending') throw Error(t('This request was already decided.', 'تم البت في هذا الطلب من قبل.'));
    await commit([writeDoc('credit_requests/' + id, { status: 'rejected', reason }, { updateTime: fresh.version }, true, 'decidedAt'), auditWrite('Credit rejected', 'facility', fresh.facilityId)]);
  }, t('Reject request', 'رفض الطلب'));
}

function creditAdd(facilityId) {
  const b = creditData().balances.find(x => x.id === facilityId);
  if (!b) return;
  const body = '<p>' + esc(b.name) + ' · ' + t('Units left', 'الوحدات المتبقية') + ': <b>' + fmt(b.balance) + '</b></p>' +
    field('units', t('Units to add', 'عدد الوحدات المضافة'), 30, 'number').replace('step="0.01"', 'step="1"') +
    '<p class="crnote">' + t('For a gift, a trial or a correction. Paid transfers go through the facility’s request.', 'للهدية أو التجربة أو التصحيح. التحويلات المدفوعة تمر عبر طلب المنشأة.') + '</p>';
  creditForm(t('Add credit', 'إضافة رصيد'), body, async o => {
    const units = Number(o.units);
    if (!Number.isInteger(units) || units < 1 || units > 100000) throw Error(t('Enter a whole number of units from 1 to 100000.', 'أدخلي عددًا صحيحًا من الوحدات من 1 إلى 100000.'));
    if (!live) { cache.credit.balances[facilityId] = b.balance + units; log('subscriptions', 'Credit added', b.name); return; }
    await creditCommit(facilityId, units, 'manual_' + crypto.randomUUID(), async () => [auditWrite('Credit added manually', 'facility', facilityId)]);
  }, t('Add credit', 'إضافة رصيد'));
}

function creditSettings() {
  const s = creditData().settings || { unitPrice: '', currency: 'ILS', packages: [30, 100, 300], methods: {}, whatsapp: '', phone: '' };
  const opt = html => html.replace(' required ', ' ');
  const ltr = html => html.replace('<input ', '<input dir="ltr" ');
  const body = '<div class="crgrid">' +
    field('unitPrice', t('Price of one unit', 'سعر الوحدة الواحدة'), s.unitPrice, 'number') +
    select('currency', t('Currency', 'العملة'), [['ILS', t('Shekel (₪)', 'شيكل (₪)')], ['USD', t('Dollar ($)', 'دولار ($)')], ['JOD', t('Dinar (JD)', 'دينار (JD)')]], s.currency) +
    '</div>' + ltr(field('packages', t('Packages: units, separated by commas', 'الباقات: عدد الوحدات مفصولة بفواصل'), (s.packages || []).join(', '))) +
    '<p class="crnote">' + t('Leave a method empty to hide it from facilities.', 'اتركي طريقة الدفع فارغة لإخفائها عن المنشآت.') + '</p>' +
    creditMethods.map(m => ltr(opt(field('m_' + m[0], t(m[1] + ' account', 'حساب ' + m[2]), s.methods?.[m[0]] || '')))).join('') +
    '<div class="crgrid">' + ltr(opt(field('whatsapp', t('Support WhatsApp', 'واتساب الدعم'), s.whatsapp || '', 'tel'))) +
    ltr(opt(field('phone', t('Support phone', 'هاتف الدعم'), s.phone || '', 'tel'))) + '</div>';
  creditForm(t('Prices and payment details', 'الأسعار وطرق الدفع'), body, async o => {
    const unitPrice = Number(o.unitPrice);
    if (!(unitPrice > 0)) throw Error(t('Enter a unit price above zero.', 'أدخلي سعر وحدة أكبر من صفر.'));
    const packages = [...new Set(String(o.packages).split(/[,،\s]+/).filter(Boolean).map(Number))].sort((a, b) => a - b);
    if (!packages.length || packages.some(p => !Number.isInteger(p) || p < 1 || p > 100000)) throw Error(t('Packages must be whole numbers of units, such as 30, 100, 300.', 'الباقات أعداد صحيحة من الوحدات، مثل 30، 100، 300.'));
    const methods = Object.fromEntries(creditMethods.map(m => [m[0], String(o['m_' + m[0]] || '').trim()]));
    if (!Object.values(methods).some(Boolean)) throw Error(t('Add at least one way to pay.', 'أضيفي طريقة دفع واحدة على الأقل.'));
    const values = { unitPrice, currency: o.currency, packages, methods, whatsapp: String(o.whatsapp || '').trim(), phone: String(o.phone || '').trim() };
    if (!live) { cache.credit.settings = values; log('subscriptions', 'Prices updated', ''); return; }
    await commit([writeDoc('billing/settings', values, undefined, false, 'updatedAt')]);
  });
}
