import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/app_check_setup.dart';
import '../services/booking_agent.dart';
import '../services/booking_cancellation.dart';
import '../services/booking_service.dart';
import '../services/booking_waitlist.dart';
import '../services/dawrok_agent.dart';
import '../services/facility_time.dart';
import '../services/report_dictation.dart';
import 'queue_ticket_screen.dart';

Color get _blue => ac(const Color(0xFF2196F3));
Color get _ink => fg(const Color(0xFF14233A));
Color get _muted => fg(const Color(0xFF66788F));
Color get _line => bd(const Color(0xFFE2EAF3));
Color get _soft => bg(const Color(0xFFF2F6FA));
Color get _warn => fg(const Color(0xFFB54708));

/// Chat with the booking assistant. It proposes; the citizen's tap on a card
/// books or cancels.
class AgentChatScreen extends StatefulWidget {
  const AgentChatScreen({super.key, this.agent});

  /// Injected in tests; the app uses Gemini and the real tools.
  final BookingAgent? agent;

  @override
  State<AgentChatScreen> createState() => _AgentChatScreenState();
}

class _AgentChatScreenState extends State<AgentChatScreen> {
  late final BookingAgent _agent =
      widget.agent ?? BookingAgent(brain: GeminiBrain(), tools: DawrokAgentTools());
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final Map<String, BookingReceipt> _receipts = {};
  bool _acting = false;
  bool _listening = false;

  static const _suggestions = [
    'بدي دور خبز بكرا',
    'متى دوري؟',
    'ألغِ حجزي',
  ];

  @override
  void initState() {
    super.initState();
    _agent.addListener(_changed);
  }

  @override
  void dispose() {
    _agent.removeListener(_changed);
    if (widget.agent == null) _agent.dispose();
    if (_listening) ReportDictation.instance.detach();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr(message))));
  }

  Future<void> _send([String? words]) async {
    final text = (words ?? _text.text).trim();
    if (text.isEmpty || _agent.busy) return;
    if (_listening) await _toggleVoice();
    _text.clear();
    await _agent.ask(text);
  }

  Future<void> _toggleVoice() async {
    final speech = ReportDictation.instance;
    if (_listening) {
      await speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    speech.onListening = (on) {
      if (mounted) setState(() => _listening = on);
    };
    speech.onError = (m) {
      if (mounted) setState(() => _listening = false);
    };
    try {
      await speech.start((words) {
        _text.text = words;
        _text.selection = TextSelection.collapsed(offset: words.length);
      });
    } on StateError catch (e) {
      _say(e.message);
    }
  }

  Future<void> _confirmBooking(AgentEntry entry) async {
    final p = entry.booking!;
    if (_acting || entry.used) return;
    setState(() => _acting = true);
    try {
      final receipt = await BookingService.instance.reserve(
        facilityId: p.facilityId,
        queueId: p.queueId,
        dayOffset: p.dayOffset,
      );
      unawaited(BookingWaitlist.leave(p.facilityId, p.queueId, receipt.dayKey));
      await BookingService.instance
          .acknowledge(p.facilityId, p.queueId, 'none', receipt.id);
      _receipts[receipt.id] = receipt;
      entry.used = true;
      final from = _clockOf(receipt.slotStart);
      _agent.note('The citizen confirmed: booked ${p.service} at '
          '${p.facilityName}, ${p.dayLabel}, arrival from $from, '
          'queue number ${receipt.queuePosition}.');
      _agent.add(AgentEntry(
        AgentEntryKind.done,
        '${p.facilityName} · ${p.service}\n${p.dayLabel} · $from',
        ticketId: receipt.id,
      ));
    } catch (e) {
      _say(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _confirmCancel(AgentEntry entry) async {
    final c = entry.cancel!;
    if (_acting || entry.used) return;
    setState(() => _acting = true);
    try {
      await BookingCancellation.cancel(c.ticketId);
      entry.used = true;
      _agent.note('The citizen cancelled the ticket at ${c.facilityName}.');
      _agent.add(AgentEntry(AgentEntryKind.agent,
          c.late ? 'تم إلغاء التذكرة، وخُصمت نقطتا التزام.' : 'تم إلغاء التذكرة.'));
    } catch (e) {
      _say(e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  void _dismiss(AgentEntry entry, String note) {
    entry.used = true;
    _agent.note(note);
    setState(() {});
  }

  String _clockOf(DateTime t) {
    final local = FacilityTime.wall(t);
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  void _openTicket(String id) {
    final r = _receipts[id];
    if (r == null) return;
    final now = DateTime.now();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => QueueTicketScreen(
          ticketNumber: r.id,
          queueNumber: r.queuePosition,
          windowNumber: r.windowNumber,
          windowCount: r.windowCount,
          scheduledAt: r.slotStart,
          facilityName: r.facilityName,
          arrivalMinutes: r.arrivalMinutes,
          idNumber: r.nationalId,
          createdAt: now,
          estimatedWaiting:
              '~${r.slotStart.difference(now).inMinutes.clamp(0, 10080)} min',
          qrPayload: 'DAWROK|ticket=${r.id}|facility=${r.facilityId}|queue=${r.queueId}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _agent.entries;
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        backgroundColor: bg(Colors.white),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('DAWROK assistant'),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
            Text(tr('Books for you after you confirm'),
                style: TextStyle(fontSize: 11.5, color: _muted)),
          ],
        ),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              key: const ValueKey('agent-restart'),
              tooltip: tr('New conversation'),
              onPressed: _agent.busy ? null : _agent.restart,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Divider(height: 1, color: _line),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                    children: [
                      _agentBubble(tr('Hello! Tell me what you need, for example: I want a bread turn tomorrow morning.')),
                      for (final e in entries) _entry(e),
                      if (_agent.busy) _thinking(),
                    ],
                  ),
                ),
                if (!_agent.busy) _chips(),
                _input(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(AgentEntry e) => switch (e.kind) {
    AgentEntryKind.user => _userBubble(e.text),
    AgentEntryKind.agent => _agentBubble(e.text),
    AgentEntryKind.error => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _agentBubble(tr(e.text), error: true),
        if (e.detail != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                e.detail!.length > 400 ? '${e.detail!.substring(0, 400)}…' : e.detail!,
                style: TextStyle(fontSize: 11, color: _muted, fontFamily: 'monospace'),
              ),
            ),
          ),
        if (e.text == BookingAgent.appCheckMessage && AppCheckSetup.deviceCode != null)
          _deviceCode(AppCheckSetup.deviceCode!),
      ]),
    AgentEntryKind.booking => _bookingCard(e),
    AgentEntryKind.cancel => _cancelCard(e),
    AgentEntryKind.done => _doneCard(e),
  };

  Widget _userBubble(String text) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 300),
          decoration: BoxDecoration(
            color: _blue.withValues(alpha: 0.14),
            borderRadius: const BorderRadiusDirectional.only(
              topStart: Radius.circular(16),
              topEnd: Radius.circular(16),
              bottomEnd: Radius.circular(16),
              bottomStart: Radius.circular(4),
            ).resolve(Directionality.of(context)),
          ),
          child: Text(text, style: TextStyle(fontSize: 14.5, color: _ink, height: 1.4)),
        ),
      );

  Widget _deviceCode(String code) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Device code'), style: TextStyle(fontSize: 12, color: _muted)),
                    const SizedBox(height: 2),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: SelectableText(code,
                          style: TextStyle(fontSize: 12.5, color: _ink, fontFamily: 'monospace')),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(tr('Copied'))));
                },
                child: Text(tr('Copy')),
              ),
            ],
          ),
        ),
      );

  Widget _agentBubble(String text, {bool error = false}) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(
            color: error ? bg(const Color(0xFFFFF4E5)) : _soft,
            borderRadius: const BorderRadiusDirectional.only(
              topStart: Radius.circular(16),
              topEnd: Radius.circular(16),
              bottomStart: Radius.circular(16),
              bottomEnd: Radius.circular(4),
            ).resolve(Directionality.of(context)),
          ),
          child: Text(text,
              style: TextStyle(fontSize: 14.5, color: error ? _warn : _ink, height: 1.45)),
        ),
      );

  Widget _thinking() => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(16)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: _blue),
              ),
              const SizedBox(width: 8),
              Text(tr('Looking it up…'), style: TextStyle(color: _muted, fontSize: 13)),
            ],
          ),
        ),
      );

  Widget _card({required List<Widget> children, bool accent = false}) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          constraints: const BoxConstraints(maxWidth: 340),
          decoration: BoxDecoration(
            color: bg(Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent ? _blue : _line, width: accent ? 1.5 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      );

  Widget _bookingCard(AgentEntry e) {
    final p = e.booking!;
    return _card(
      accent: !e.used,
      children: [
        Text('${p.facilityName} · ${p.service}',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 6),
        Row(children: [
          Icon(Icons.schedule_rounded, size: 17, color: _blue),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${p.dayLabel} · ${tr('Arrival')} ${p.from} – ${p.to}',
                style: TextStyle(fontSize: 14, color: _ink)),
          ),
        ]),
        if (p.moved) ...[
          const SizedBox(height: 6),
          Text(tr('You have another ticket at the first free time, so this one is later.'),
              style: TextStyle(fontSize: 12, color: _warn)),
        ],
        const SizedBox(height: 4),
        Text(tr('The time is expected; it can move a little if others book first.'),
            style: TextStyle(fontSize: 11.5, color: _muted)),
        const SizedBox(height: 12),
        if (e.used)
          Text(tr('Done'), style: TextStyle(color: _muted, fontSize: 12.5))
        else
          Row(children: [
            Expanded(
              child: FilledButton(
                key: const ValueKey('agent-confirm-booking'),
                style: FilledButton.styleFrom(backgroundColor: _blue),
                onPressed: _acting ? null : () => _confirmBooking(e),
                child: _acting
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(tr('Confirm booking')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _acting || _agent.busy
                    ? null
                    : () {
                        _dismiss(e, 'The citizen did not take this time.');
                        _send('بدي وقت أو يوم ثاني');
                      },
                child: Text(tr('Other times')),
              ),
            ),
          ]),
      ],
    );
  }

  Widget _cancelCard(AgentEntry e) {
    final c = e.cancel!;
    return _card(
      children: [
        Text(tr('Cancel this ticket?'),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 6),
        Text(c.time.isEmpty ? c.facilityName : '${c.facilityName} · ${c.time}',
            style: TextStyle(fontSize: 14, color: _ink)),
        if (c.late) ...[
          const SizedBox(height: 6),
          Text(
            tr(c.paid
                ? 'Your arrival time is less than 15 minutes away. Cancelling now deducts 2 commitment points and the 100 reward points are not returned.'
                : 'Your arrival time is less than 15 minutes away. Cancelling now deducts 2 commitment points.'),
            style: TextStyle(fontSize: 12, color: _warn),
          ),
        ],
        const SizedBox(height: 12),
        if (e.used)
          Text(tr('Done'), style: TextStyle(color: _muted, fontSize: 12.5))
        else
          Row(children: [
            Expanded(
              child: FilledButton(
                key: const ValueKey('agent-confirm-cancel'),
                style: FilledButton.styleFrom(backgroundColor: fg(const Color(0xFFD92D20))),
                onPressed: _acting ? null : () => _confirmCancel(e),
                child: Text(tr('Cancel ticket')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _acting
                    ? null
                    : () => _dismiss(e, 'The citizen kept the ticket.'),
                child: Text(tr('Keep it')),
              ),
            ),
          ]),
      ],
    );
  }

  Widget _doneCard(AgentEntry e) => _card(
        children: [
          Row(children: [
            Icon(Icons.check_circle_rounded, color: fg(const Color(0xFF08B990)), size: 20),
            const SizedBox(width: 8),
            Text(tr('Your turn is booked'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
          ]),
          const SizedBox(height: 6),
          Text(e.text, style: TextStyle(fontSize: 13.5, color: _ink, height: 1.4)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _openTicket(e.ticketId!),
            icon: const Icon(Icons.confirmation_number_outlined, size: 18),
            label: Text(tr('Show ticket')),
          ),
        ],
      );

  Widget _chips() => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          children: [
            for (final s in _suggestions)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ActionChip(
                  label: Text(s, style: TextStyle(fontSize: 13, color: _ink)),
                  backgroundColor: bg(Colors.white),
                  side: BorderSide(color: _line),
                  shape: const StadiumBorder(),
                  onPressed: () => _send(s),
                ),
              ),
          ],
        ),
      );

  Widget _input() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('agent-input'),
                controller: _text,
                minLines: 1,
                maxLines: 4,
                maxLength: BookingAgent.maxLength,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: tr(_listening ? 'Listening…' : 'Write your request'),
                  filled: true,
                  fillColor: _soft,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: tr('Voice'),
              onPressed: _agent.busy ? null : _toggleVoice,
              icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none_rounded,
                  color: _listening ? fg(const Color(0xFFD92D20)) : _blue),
            ),
            IconButton.filled(
              key: const ValueKey('agent-send'),
              tooltip: tr('Send'),
              style: IconButton.styleFrom(backgroundColor: _blue),
              onPressed: _agent.busy ? null : () => _send(),
              icon: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
            ),
          ],
        ),
      );
}
