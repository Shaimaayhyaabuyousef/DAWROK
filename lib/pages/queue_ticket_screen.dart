import '../services/ticket_code.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/queue_floors.dart';
import '../services/booking_cancellation.dart';
import '../services/facility_time.dart';
import '../services/server_clock.dart';
import '../services/queue_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'save_ticket_button.dart';
import 'action_dialogs.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
import 'photo_picker_sheet.dart';
Color get _ticketPrimary => ac(Color(0xFF0EA5FF));
Color get _ticketDark => fg(Color(0xFF1E2235));

/// Time left until the arrival window, in words the ticket can show:
/// "~25 min", "~18 h 42 min" or "~2 d 3 h".
String timeUntilArrival(DateTime slot, DateTime now) {
  final m = slot.difference(now).inMinutes;
  if (m <= 0) return 'Now';
  if (m < 60) return '~$m min';
  if (m < 24 * 60) return m % 60 == 0 ? '~${m ~/ 60} h' : '~${m ~/ 60} h ${m % 60} min';
  final h = (m ~/ 60) % 24;
  return h == 0 ? '~${m ~/ 1440} d' : '~${m ~/ 1440} d $h h';
}

class QueueTicketScreen extends StatelessWidget {
  final bool liveTicket;
  final String ticketNumber;
  final int queueNumber;
  final int? windowNumber;
  final int? windowCount;
  final DateTime? scheduledAt;
  final String facilityName;
  final String idNumber;
  final DateTime createdAt;
  final String estimatedWaiting;
  final String qrPayload;

  /// Length of the arrival window; shown as a time range when known.
  final int? arrivalMinutes;

  const QueueTicketScreen({
    super.key,
    this.arrivalMinutes,
    this.liveTicket = true,
    required this.ticketNumber,
    required this.queueNumber,
    this.windowNumber,
    this.windowCount,
    this.scheduledAt,
    required this.facilityName,
    required this.idNumber,
    required this.createdAt,
    required this.estimatedWaiting,
    required this.qrPayload,
  });

  String get _formattedDate {
    final date = FacilityTime.wall(scheduledAt ?? createdAt);
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  String get _formattedTime {
    final from = _clockOf(FacilityTime.wall(scheduledAt ?? createdAt));
    final minutes = arrivalMinutes;
    if (minutes == null || scheduledAt == null) return from;
    final to = _clockOf(FacilityTime.wall(
        scheduledAt!.add(Duration(minutes: minutes))));
    return '$from – $to';
  }

  /// When the ticket was booked, kept apart from the arrival time.
  String get _bookedAt {
    final w = FacilityTime.wall(createdAt);
    final day = '${w.day.toString().padLeft(2, '0')}/${w.month.toString().padLeft(2, '0')}';
    return '$day · ${tr(_clockOf(w))}';
  }

  static String _clockOf(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  /// The ticket's short code, worked out from its id in the QR.
  String? get _shortCode {
    final id = TicketCode.idInQr(qrPayload);
    return id == null || id.isEmpty ? null : TicketCode.of(id);
  }

  String? get _facilityId =>
      RegExp(r'facility=([^|]+)').firstMatch(qrPayload)?.group(1);

  String? get _queueId =>
      RegExp(r'queue=([^|]+)').firstMatch(qrPayload)?.group(1);

  /// The floor of the ticket's service, when its branch has floors.
  Widget _floorLine() {
    final fid = _facilityId, qid = _queueId;
    QueueFloors.instance.load(fid, qid);
    return ValueListenableBuilder<int>(
      valueListenable: QueueFloors.instance.changed,
      builder: (context, _, __) {
        final floor = QueueFloors.instance.cached(fid, qid);
        if (floor.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.layers_outlined, size: 15, color: fg(Color(0xFF66758B))),
              const SizedBox(width: 4),
              Text(
                floor,
                style: TextStyle(
                  color: fg(Color(0xFF66758B)),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String get _maskedId {
    if (idNumber.length <= 4) return idNumber;
    return '${List.filled(idNumber.length - 4, '•').join()}${idNumber.substring(idNumber.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = qrPayload.startsWith('DAWROK-DEMO|');
    if (isDemo || !liveTicket) return _content(context,isDemo,'waiting');
    return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
      stream: FirebaseFirestore.instance.collection('bookings').doc(ticketNumber).snapshots(),
      builder:(context,snapshot) {
        final row = snapshot.data?.data();
        if (row == null) return Scaffold(appBar:AppBar(),body:Center(child:
          snapshot.hasError ? Text(tr('Unable to verify ticket status.')) : const CircularProgressIndicator()));
        final status = row['status'] as String;
        if (!['waiting','called'].contains(status)) {
          return Scaffold(appBar:AppBar(title:Text(tr('Ticket'))),body:Center(
            child:Text(tr('Ticket #$queueNumber · $status'))));
        }
        return _content(context,false,status,paid:['extra','priority'].contains(row['reward']),
            arrived: row['arrivedAt'] != null);
      });
  }

  /// The citizen may say they are at the facility from two hours before
  /// their window until it starts; a free counter can then serve them early.
  bool get _canSayArrived {
    final slot = scheduledAt;
    if (slot == null) return false;
    final now = ServerClock.estimate;
    return now.isBefore(slot) && !now.isBefore(slot.subtract(QueuePolicy.earlyArrival));
  }

  Widget _arrival(BuildContext context, bool arrived) {
    final green = fg(const Color(0xFF13976D));
    if (arrived) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: bg(const Color(0xFFE8FBF3)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(Icons.how_to_reg_rounded, color: green, size: 21),
          const SizedBox(width: 10),
          Expanded(
            child: Text(tr('You are checked in. A free counter may call you before your time.'),
                style: TextStyle(color: green, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.where_to_vote_rounded),
          label: Text(tr('I am at the facility')),
          style: OutlinedButton.styleFrom(
            foregroundColor: _ticketPrimary,
            side: BorderSide(color: _ticketPrimary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: () async {
            final yes = await confirmAction(context,
                title: 'Are you at the facility now?',
                message: 'If a counter is free you may be called before your arrival time. If you are called and do not come, it counts as an absence.',
                confirmLabel: 'I am here',
                cancelLabel: 'Not yet',
                icon: Icons.where_to_vote_rounded);
            if (!yes || !context.mounted) return;
            try {
              await FirebaseFirestore.instance.collection('bookings').doc(ticketNumber)
                  .update({'arrivedAt': FieldValue.serverTimestamp()});
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr('Could not check you in. Try again.'))));
              }
            }
          },
        ),
      ),
    );
  }

  Widget _content(BuildContext context,bool isDemo,String status,{bool paid=false, bool arrived=false}) {
    final cardKey = GlobalKey();
    return Scaffold(
      backgroundColor: bg(Color(0xFFF7FAFD)),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 24),
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: bg(Color(0xFFE6F8F0)),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        color: fg(Color(0xFF12A875)),
                        size: 44,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr(isDemo ? 'Demo ticket created' : 'Your ticket is ready!'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _ticketDark,
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(isDemo
                          ? 'TEST ONLY — no real reservation was created.'
                          : 'Your queue reservation has been created.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: fg(Colors.grey.shade600),
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 24),
                    RepaintBoundary(
                      key: cardKey,
                      child: ColoredBox(color: bg(Colors.white), child: _buildTicketCard()),
                    ),
                    if (!isDemo)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SaveTicketButton(cardKey: cardKey, ticketNumber: ticketNumber),
                      ),
                    if (!isDemo && liveTicket && status == 'waiting' && (arrived || _canSayArrived))
                      _arrival(context, arrived),
                    if (!isDemo && liveTicket && status == 'waiting') TextButton(onPressed: () async {
                          final confirmed = await confirmAction(context,
                            title: 'Cancel this booking?',
                            message: scheduledAt != null &&
                                    BookingCancellation.isLate({'slotStart': Timestamp.fromDate(scheduledAt!)}, ServerClock.estimate)
                                ? (paid
                                    ? 'Your arrival time is less than 15 minutes away. Cancelling now deducts 2 commitment points and the 100 reward points are not returned.'
                                    : 'Your arrival time is less than 15 minutes away. Cancelling now deducts 2 commitment points.')
                                : paid ? 'Your place will be released and 100 points returned.' : 'Your place will be released. No points will be deducted.',
                            confirmLabel: 'Cancel booking',
                            cancelLabel: 'Keep ticket',
                            icon: Icons.event_busy_rounded,
                            destructive: true);
                          if(!confirmed || !context.mounted) return;
                          try {
                            await BookingCancellation.cancel(ticketNumber);
                            if(context.mounted) await showSuccess(context, 'Booking cancelled successfully');
                            if(context.mounted) Navigator.maybePop(context);
                          } catch(e) {
                            if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('$e'))));
                          }
                        },child:Text(tr('Cancel booking'))),

                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: bg(Color(0xFFEAF7FF)),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: bd(Color(0xFFB9E6FF))),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            color: _ticketPrimary,
                            size: 21,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr(isDemo
                                  ? 'DEMO MODE: this QR is NOT valid for real check-in. Do not present it at a facility.'
                                  : 'Keep this ticket and present the QR code at the facility when you arrive.'),
                              style: TextStyle(
                                color: fg(Color(0xFF34445A)),
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 18),
              child: SizedBox(
                height: 54,
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pushNamedAndRemoveUntil(
                      context,
                      'home_screen',
                      (route) => false,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _ticketPrimary,
                    foregroundColor: fg(Colors.white),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: Text(
                    tr('Back to Home'),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 5, 16, 5),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          ),
          Expanded(
            child: Text(
              tr('Queue Ticket'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _ticketPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: tr('Copy ticket number'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: ticketNumber));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('Ticket number copied'))),
              );
            },
            icon: Icon(
              Icons.copy_rounded,
              size: 19,
              color: _ticketPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTicketCard() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg(Colors.white),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: bd(Color(0xFFE2EAF2))),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 20, 18),
            child: Column(
              children: [
                Row(
                  children: [
                    FacilityLogo(
                      facilityId: _facilityId,
                      size: 30,
                      radius: 8,
                      fallback: Icon(
                        Icons.apartment_rounded,
                        color: _ticketPrimary,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        tr(facilityName),
                        style: TextStyle(
                          color: _ticketDark,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: bg(Color(0xFFE8FBF3)),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        tr('CONFIRMED'),
                        style: TextStyle(
                          color: fg(Color(0xFF13976D)),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  tr('YOUR QUEUE NUMBER'),
                  style: TextStyle(
                    color: fg(Color(0xFF8290A3)),
                    fontSize: 11,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(queueNumber > 0
                      ? queueNumber.toString().padLeft(2, '0')
                      : '—'),
                  style: TextStyle(
                    color: _ticketPrimary,
                    fontSize: 58,
                    height: 1.1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  tr('Ticket $ticketNumber${windowNumber == null ? '' : (windowNumber == 0 ? (windowCount == 0 ? ' · Direct service' : ' · Window assigned when called') : ' · Window $windowNumber')}'),
                  style: TextStyle(
                    color: fg(Color(0xFF66758B)),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                _floorLine(),
              ],
            ),
          ),
          _buildDashedDivider(),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 20),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _detailItem(
                        'DATE',
                        _formattedDate,
                        Icons.calendar_today_outlined,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _detailItem(
                        'ARRIVAL TIME',
                        _formattedTime,
                        Icons.access_time_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 17),
                Row(
                  children: [
                    Expanded(
                      child: _detailItem(
                        'BOOKED AT',
                        _bookedAt,
                        Icons.edit_calendar_outlined,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _detailItem(
                        'TIME LEFT',
                        estimatedWaiting,
                        Icons.hourglass_bottom_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 17),
                Row(
                  children: [
                    Expanded(
                      child: _detailItem(
                        'ID NUMBER',
                        _maskedId,
                        Icons.badge_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    // QR codes stay dark-on-white so every scanner reads them.
                    color: Colors.white,
                    border: Border.all(color: bd(Color(0xFFE6EDF4))),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: QrImageView(
                    data: qrPayload,
                    version: QrVersions.auto,
                    size: 176,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
                if (_shortCode != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const ValueKey('ticket-code'),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(
                      color: bg(Color(0xFFF1F8FF)),
                      border: Border.all(color: bd(Color(0xFFCFE6FB))),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(children: [
                      Text(tr('Ticket code'), style: TextStyle(color: fg(Color(0xFF66758B)), fontSize: 11, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(_shortCode!, style: TextStyle(
                          color: _ticketPrimary, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 6)),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('If the QR cannot be scanned, show this code at the window. Keep it to yourself.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg(Color(0xFF66758B)), fontSize: 11),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  tr('SCAN YOUR TICKET AT THE CENTER'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg(Color(0xFF66758B)),
                    fontSize: 10,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailItem(String label, String value, IconData icon) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: _ticketPrimary, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(label),
                style: TextStyle(
                  color: fg(Color(0xFF94A0B1)),
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _ticketDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDashedDivider() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dashCount = (constraints.maxWidth / 10).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            dashCount,
            (_) => Container(
              width: 5,
              height: 1.5,
              color: bg(Color(0xFFDCE5EF)),
            ),
          ),
        );
      },
    );
  }
}
