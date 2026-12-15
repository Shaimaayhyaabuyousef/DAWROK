import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/credit_service.dart';
import '../services/facility_context.dart';
import '../services/support_contact.dart';
import 'action_dialogs.dart';
import 'facility_nav.dart';
import 'workspace_style.dart';

Color get _green => fg(const Color(0xFF009B72));
Color get _orange => fg(const Color(0xFFE48A00));
Color get _red => fg(const Color(0xFFC62828));

enum CreditLevel { ok, low, empty }

CreditLevel creditLevel(int balance, int activeQueues) => balance < 1
    ? CreditLevel.empty
    : balance <= Credit.lowAt(activeQueues)
        ? CreditLevel.low
        : CreditLevel.ok;

String _date(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  return '${l.day}/${l.month}/${l.year}';
}

/// The facility's credit on its home screen; opens the credit screen.
class FacilityCreditCard extends StatefulWidget {
  const FacilityCreditCard({super.key, required this.facilityId});
  final String facilityId;

  @override
  State<FacilityCreditCard> createState() => _FacilityCreditCardState();
}

class _FacilityCreditCardState extends State<FacilityCreditCard> {
  late final Stream<int> _balance = CreditService.instance.balance(widget.facilityId);
  late final Stream<int> _queues = CreditService.instance.activeQueues(widget.facilityId);

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
        stream: _balance,
        builder: (context, b) => StreamBuilder<int>(
          stream: _queues,
          builder: (context, q) => CreditSummary(
            balance: b.data,
            activeQueues: q.data ?? 0,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FacilityCreditScreen()),
            ),
          ),
        ),
      );
}

/// One line: balance, how long it lasts, and a warning when low or empty.
class CreditSummary extends StatelessWidget {
  const CreditSummary({super.key, required this.balance, required this.activeQueues, this.onTap});

  /// Null while loading.
  final int? balance;
  final int activeQueues;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final units = balance ?? 0;
    final level = creditLevel(units, activeQueues);
    final tone = switch (level) {
      CreditLevel.ok => facilityBlue,
      CreditLevel.low => _orange,
      CreditLevel.empty => _red,
    };
    final line = balance == null
        ? 'Loading…'
        : switch (level) {
            CreditLevel.empty => 'New bookings are paused. Recharge now.',
            CreditLevel.low => 'Running low. Recharge soon.',
            CreditLevel.ok => 'Enough for about ${Credit.daysLeft(units, activeQueues)} days',
          };
    return Material(
      color: bg(Colors.white),
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        key: const ValueKey('credit-card'),
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(
                color: level == CreditLevel.ok || balance == null ? facilityBorder : tone.withValues(alpha: .45)),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: tone.withValues(alpha: .12), shape: BoxShape.circle),
              child: Icon(
                level == CreditLevel.ok ? Icons.account_balance_wallet_outlined : Icons.warning_amber_rounded,
                color: tone,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  balance == null ? tr('Credit') : tr('Credit: $units units'),
                  style: TextStyle(color: facilityDark, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(tr(line), style: TextStyle(color: level == CreditLevel.ok ? facilityMuted : tone, fontSize: 12.5)),
              ]),
            ),
            Text(tr('Recharge'), style: TextStyle(color: facilityBlue, fontSize: 13, fontWeight: FontWeight.w600)),
            Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right,
                color: facilityBlue, size: 20),
          ]),
        ),
      ),
    );
  }
}

/// Balance, how credit is counted, recharge requests and support.
class FacilityCreditScreen extends StatefulWidget {
  const FacilityCreditScreen({super.key});

  @override
  State<FacilityCreditScreen> createState() => _FacilityCreditScreenState();
}

class _FacilityCreditScreenState extends State<FacilityCreditScreen> {
  String? _id, _name, _number, _error;

  @override
  void initState() {
    super.initState();
    FacilityContext.instance.requireFacility().then((f) {
      if (!mounted) return;
      setState(() {
        _id = f.id;
        _name = f.data()?['name'] as String? ?? '';
        _number = f.data()?['facilityNumber'] as String? ?? f.id;
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    if (id == null) {
      return _Frame(
        child: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(padding: const EdgeInsets.all(24), child: Text(tr(_error!), textAlign: TextAlign.center)),
        ),
      );
    }
    return _CreditStreams(facilityId: id, facilityName: _name ?? '', facilityNumber: _number ?? id);
  }
}

class _CreditStreams extends StatefulWidget {
  const _CreditStreams({required this.facilityId, required this.facilityName, required this.facilityNumber});
  final String facilityId, facilityName, facilityNumber;

  @override
  State<_CreditStreams> createState() => _CreditStreamsState();
}

class _CreditStreamsState extends State<_CreditStreams> {
  final _s = CreditService.instance;
  late final _balance = _s.balance(widget.facilityId);
  late final _queues = _s.activeQueues(widget.facilityId);
  late final _settings = _s.settings();
  late final _requests = _s.requests(widget.facilityId);

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
        stream: _balance,
        builder: (context, b) => StreamBuilder<int>(
          stream: _queues,
          builder: (context, q) => StreamBuilder<BillingSettings?>(
            stream: _settings,
            builder: (context, s) => StreamBuilder<List<TopupRequest>>(
              stream: _requests,
              builder: (context, r) => CreditView(
                balance: b.data,
                activeQueues: q.data ?? 0,
                settings: s.data,
                settingsLoaded: s.connectionState != ConnectionState.waiting,
                requests: r.data ?? const [],
                onRecharge: s.data?.canRecharge == true
                    ? () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FacilityTopupScreen(
                              settings: s.data!,
                              facilityNumber: widget.facilityNumber,
                              send: (d) => _s.request(
                                facilityId: widget.facilityId,
                                facilityName: widget.facilityName,
                                draft: d,
                                settings: s.data!,
                              ),
                            ),
                          ),
                        )
                    : null,
              ),
            ),
          ),
        ),
      );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.title = 'Credit & Recharge'});
  final Widget child;
  final String title;

  @override
  Widget build(BuildContext context) => WorkspaceStyle(
        child: Scaffold(
          backgroundColor: bg(Colors.white),
          appBar: AppBar(
            backgroundColor: bg(Colors.white),
            foregroundColor: facilityDark,
            elevation: 0,
            title: Text(tr(title)),
          ),
          body: SafeArea(child: child),
        ),
      );
}

/// The credit screen without Firebase, for the app and for tests.
class CreditView extends StatelessWidget {
  const CreditView({
    super.key,
    required this.balance,
    required this.activeQueues,
    required this.settings,
    required this.requests,
    this.settingsLoaded = true,
    this.onRecharge,
  });

  final int? balance;
  final int activeQueues;
  final BillingSettings? settings;
  final bool settingsLoaded;
  final List<TopupRequest> requests;
  final VoidCallback? onRecharge;

  @override
  Widget build(BuildContext context) {
    final units = balance ?? 0;
    final level = creditLevel(units, activeQueues);
    final tone = switch (level) {
      CreditLevel.ok => facilityBlue,
      CreditLevel.low => _orange,
      CreditLevel.empty => _red,
    };
    return _Frame(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            decoration: BoxDecoration(
              color: bg(const Color(0xFFF4FAFF)),
              border: Border.all(color: facilityBorder),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Current credit'), style: TextStyle(color: facilityMuted, fontSize: 13)),
              const SizedBox(height: 4),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(balance == null ? '—' : '$units',
                    key: const ValueKey('credit-balance'),
                    style: TextStyle(color: facilityDark, fontSize: 38, fontWeight: FontWeight.w800, height: 1)),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(tr('units'), style: TextStyle(color: facilityMuted, fontSize: 15)),
                ),
              ]),
              const SizedBox(height: 10),
              if (balance != null)
                Text(
                  tr(switch (level) {
                    CreditLevel.empty =>
                      'Credit has run out: new booking days do not open. Tickets already booked are served as usual.',
                    CreditLevel.low =>
                      'About ${Credit.daysLeft(units, activeQueues)} days left with $activeQueues open queues. Recharge before new bookings stop.',
                    CreditLevel.ok =>
                      'Enough for about ${Credit.daysLeft(units, activeQueues)} days with $activeQueues open queues',
                  }),
                  style: TextStyle(color: level == CreditLevel.ok ? fg(const Color(0xFF485971)) : tone, fontSize: 13, height: 1.45),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const ValueKey('recharge'),
                  onPressed: onRecharge,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: facilityBlue,
                    foregroundColor: fg(Colors.white),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.add_card_outlined),
                  label: Text(tr('Recharge credit'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                ),
              ),
              if (settingsLoaded && settings?.canRecharge != true) ...[
                const SizedBox(height: 8),
                Text(tr('Recharging is not available right now. Contact support.'),
                    style: TextStyle(color: _orange, fontSize: 12.5)),
              ],
            ]),
          ),
          const SizedBox(height: 18),
          _Title('How credit is counted'),
          _Rule(Icons.today_outlined, 'One unit for each queue that takes bookings on a day, up to 150 tickets.'),
          _Rule(Icons.add_circle_outline, 'Every further 150 tickets on the same day take one more unit.'),
          _Rule(Icons.pause_circle_outline, 'A stopped queue, or a day without bookings, takes nothing.'),
          _Rule(Icons.verified_user_outlined, 'With no credit, new booking days do not open. Booked tickets are always kept.'),
          const SizedBox(height: 18),
          _Title('Recharge requests'),
          if (requests.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(tr('No requests yet.'), style: TextStyle(color: facilityMuted, fontSize: 13)),
            )
          else
            for (final r in requests) TopupTile(request: r),
          const SizedBox(height: 18),
          if (settings != null) SupportButtons(settings: settings!),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(tr(text), style: TextStyle(color: facilityDark, fontSize: 15.5, fontWeight: FontWeight.w700)),
      );
}

class _Rule extends StatelessWidget {
  const _Rule(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: facilityBlue),
          const SizedBox(width: 9),
          Expanded(child: Text(tr(text), style: TextStyle(color: fg(const Color(0xFF485971)), fontSize: 13, height: 1.45))),
        ]),
      );
}

/// A recharge request and where it stands.
class TopupTile extends StatelessWidget {
  const TopupTile({super.key, required this.request});
  final TopupRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final (label, tone) = switch (r.status) {
      TopupStatus.pending => ('Under review', _orange),
      TopupStatus.approved => ('Credit added', _green),
      TopupStatus.rejected => ('Rejected', _red),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: BoxDecoration(
        color: bg(Colors.white),
        border: Border.all(color: facilityBorder),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${tr('${r.units} units')} · ${Credit.money(r.amount, r.currency)}',
                style: TextStyle(color: facilityDark, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: tone.withValues(alpha: .12), borderRadius: BorderRadius.circular(99)),
            child: Text(tr(label), style: TextStyle(color: tone, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('${tr(r.method?.label ?? 'Payment')} · ${r.reference}  ${_date(r.createdAt)}',
            style: TextStyle(color: facilityMuted, fontSize: 12)),
        if (r.status == TopupStatus.rejected && r.reason.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(tr('Reason: ${r.reason}'), style: TextStyle(color: _red, fontSize: 12.5)),
        ],
      ]),
    );
  }
}

/// WhatsApp and call buttons to DAWROK support.
class SupportButtons extends StatelessWidget {
  const SupportButtons({super.key, required this.settings, this.message = ''});
  final BillingSettings settings;
  final String message;

  Future<void> _open(BuildContext context, Uri? uri) async {
    if (uri != null && await SupportContact.open(uri)) return;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Could not open the app. Contact support on the number shown.'))));
  }

  @override
  Widget build(BuildContext context) {
    final wa = SupportContact.whatsapp(settings.whatsapp, text: message);
    final call = SupportContact.call(settings.phone);
    if (wa == null && call == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg(const Color(0xFFF7FBFF)),
        border: Border.all(color: facilityBorder),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Need help?'), style: TextStyle(color: facilityDark, fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(tr('DAWROK support answers questions about credit and payments.'),
            style: TextStyle(color: facilityMuted, fontSize: 12.5)),
        const SizedBox(height: 10),
        Row(children: [
          if (wa != null)
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('support-whatsapp'),
                onPressed: () => _open(context, wa),
                icon: Icon(Icons.chat_outlined, color: _green, size: 19),
                label: Text(tr('WhatsApp'), style: TextStyle(color: _green)),
              ),
            ),
          if (wa != null && call != null) const SizedBox(width: 10),
          if (call != null)
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('support-call'),
                onPressed: () => _open(context, call),
                icon: Icon(Icons.call_outlined, color: facilityBlue, size: 19),
                label: Text(tr('Call'), style: TextStyle(color: facilityBlue)),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// Choose a package, pay by transfer, then send the transaction number.
class FacilityTopupScreen extends StatefulWidget {
  const FacilityTopupScreen({
    super.key,
    required this.settings,
    required this.facilityNumber,
    required this.send,
  });

  final BillingSettings settings;
  final String facilityNumber;
  final Future<Object?> Function(TopupDraft draft) send;

  @override
  State<FacilityTopupScreen> createState() => _FacilityTopupScreenState();
}

class _FacilityTopupScreenState extends State<FacilityTopupScreen> {
  final _reference = TextEditingController();
  final _payer = TextEditingController();
  late int _units = widget.settings.packages.first;
  late PayMethod _method = widget.settings.methods.keys.first;
  bool _working = false;
  String? _error;

  BillingSettings get _s => widget.settings;

  @override
  void dispose() {
    _reference.dispose();
    _payer.dispose();
    super.dispose();
  }

  TopupDraft get _draft => TopupDraft(
        units: _units,
        method: _method,
        reference: _reference.text,
        payer: _payer.text,
      );

  Future<void> _submit() async {
    if (_working) return;
    final problem = topupProblem(_draft, _s);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _error = null);
    if (!await confirmAction(
      context,
      title: 'Send recharge request?',
      message: '${tr('$_units units')} · ${Credit.money(_s.price(_units), _s.currency)}',
      confirmLabel: 'Send',
      icon: Icons.send_outlined,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _working = true);
    try {
      await widget.send(_draft);
      if (!mounted) return;
      setState(() => _working = false);
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: bg(Colors.white),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(tr('Request sent'), style: TextStyle(color: facilityDark, fontWeight: FontWeight.bold)),
          content: Text(
            tr('We check the transfer, then add the credit. You will see it in your notifications.'),
            style: TextStyle(color: fg(const Color(0xFF485971)), height: 1.5),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done')))],
        ),
      );
      if (mounted) Navigator.of(context).maybePop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is StateError ? e.message : 'The request was not sent. Check the connection and try again.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final code = Credit.transferCode(widget.facilityNumber);
    return _Frame(
      title: 'Recharge credit',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          _Step(1, 'Choose a package'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final p in _s.packages)
              _Package(
                key: ValueKey('package-$p'),
                units: p,
                price: Credit.money(_s.price(p), _s.currency),
                selected: p == _units,
                onTap: _working ? null : () => setState(() => _units = p),
              ),
          ]),
          const SizedBox(height: 20),
          _Step(2, 'Pay by transfer'),
          for (final m in _s.methods.entries)
            _Method(
              key: ValueKey('method-${m.key.name}'),
              method: m.key,
              account: m.value,
              selected: m.key == _method,
              onTap: _working ? null : () => setState(() => _method = m.key),
              onCopy: () => _copy(m.value),
            ),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              color: bg(const Color(0xFFFFF8EC)),
              border: Border.all(color: _orange.withValues(alpha: .35)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Write this code in the transfer note'),
                      style: TextStyle(color: fg(const Color(0xFF7A4B00)), fontSize: 12.5)),
                  const SizedBox(height: 2),
                  Text(code,
                      key: const ValueKey('transfer-code'),
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: facilityDark, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: .5)),
                ]),
              ),
              IconButton(
                tooltip: tr('Copy'),
                icon: Icon(Icons.copy_outlined, size: 19, color: facilityBlue),
                onPressed: () => _copy(code),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          _Step(3, 'After paying'),
          _field(_reference, 'topup-reference', 'Transaction number', Icons.receipt_long_outlined, ltr: true),
          const SizedBox(height: 10),
          _field(_payer, 'topup-payer', 'Paid from (name or number)', Icons.person_outline),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(tr(_error!), key: const ValueKey('topup-error'), style: TextStyle(color: _red, fontSize: 12.5)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              key: const ValueKey('send-topup'),
              onPressed: _working ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: facilityBlue,
                foregroundColor: fg(Colors.white),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: _working
                  ? SizedBox.square(
                      dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg(Colors.white)))
                  : const Icon(Icons.send_outlined),
              label: Text(tr(_working ? 'Sending…' : 'Send recharge request'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 10),
          Text(tr('Credit is added after we check the transfer.'),
              textAlign: TextAlign.center, style: TextStyle(color: facilityMuted, fontSize: 12)),
          const SizedBox(height: 16),
          SupportButtons(settings: _s, message: code),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String key, String label, IconData icon, {bool ltr = false}) =>
      TextField(
        key: ValueKey(key),
        controller: c,
        enabled: !_working,
        maxLength: ltr ? 40 : 80,
        textDirection: ltr ? TextDirection.ltr : null,
        style: TextStyle(fontSize: 14, color: facilityDark),
        decoration: InputDecoration(
          labelText: tr(label),
          counterText: '',
          isDense: true,
          prefixIcon: Icon(icon, color: facilityMuted, size: 20),
          filled: true,
          fillColor: bg(Colors.white),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBlue)),
        ),
      );
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.text);
  final int n;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: facilityBlue, shape: BoxShape.circle),
            child: Text('$n', style: TextStyle(color: fg(Colors.white), fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 9),
          Text(tr(text), style: TextStyle(color: facilityDark, fontSize: 15.5, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Package extends StatelessWidget {
  const _Package({super.key, required this.units, required this.price, required this.selected, this.onTap});
  final int units;
  final String price;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          width: 104,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? facilityBlue.withValues(alpha: .1) : bg(Colors.white),
            border: Border.all(color: selected ? facilityBlue : facilityBorder, width: selected ? 1.6 : 1),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(children: [
            Text('$units', style: TextStyle(color: facilityDark, fontSize: 21, fontWeight: FontWeight.w800)),
            Text(tr('units'), style: TextStyle(color: facilityMuted, fontSize: 12)),
            const SizedBox(height: 4),
            Text(price, style: TextStyle(color: facilityBlue, fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}

class _Method extends StatelessWidget {
  const _Method({
    super.key,
    required this.method,
    required this.account,
    required this.selected,
    this.onTap,
    required this.onCopy,
  });
  final PayMethod method;
  final String account;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            decoration: BoxDecoration(
              color: selected ? facilityBlue.withValues(alpha: .07) : bg(Colors.white),
              border: Border.all(color: selected ? facilityBlue : facilityBorder, width: selected ? 1.5 : 1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(children: [
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: selected ? facilityBlue : facilityMuted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(method.label), style: TextStyle(color: facilityDark, fontSize: 14, fontWeight: FontWeight.w700)),
                  Text(account,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: fg(const Color(0xFF485971)), fontSize: 13)),
                ]),
              ),
              IconButton(
                tooltip: tr('Copy'),
                icon: Icon(Icons.copy_outlined, size: 18, color: facilityBlue),
                onPressed: onCopy,
              ),
            ]),
          ),
        ),
      );
}
