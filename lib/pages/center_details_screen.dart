import '../services/service_info.dart';
import 'other_branches.dart';
import 'dart:async';
import '../services/booking_hours.dart';
import '../services/work_hours.dart';
import '../services/server_clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'action_dialogs.dart';

import '../services/queue_schedule.dart';
import '../services/booking_service.dart';
import '../services/queue_policy.dart';
import '../services/booking_waitlist.dart';
import '../services/facility_time.dart';
import 'citizen_booking_controls.dart';
import 'citizen_ui.dart';
import 'queue_ticket_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
import 'photo_picker_sheet.dart';
Color get _blue => ac(Color(0xFF008DD2));
Color get _ink => fg(Color(0xFF141C2F));
Color get _muted => fg(Color(0xFF687B96));

class CenterDetailsScreen extends StatefulWidget {
  final String name, address, rating, openingFrom, openingTo;
  final String? facilityId, status;
  final String reward;
  final bool isOpen, verified;
  final int registeredCount,
      minWaitingMinutes,
      maxWaitingMinutes,
      occupancyPercent;
  const CenterDetailsScreen({
    super.key,
    this.reward = 'none',
    required this.name,
    this.facilityId,
    required this.address,
    required this.rating,
    required this.openingFrom,
    required this.openingTo,
    this.status,
    this.isOpen = true,
    this.verified = false,
    this.registeredCount = 0,
    this.minWaitingMinutes = 0,
    this.maxWaitingMinutes = 0,
    this.occupancyPercent = 0,
  });

  @override
  State<CenterDetailsScreen> createState() => _CenterDetailsScreenState();
}

class _CenterDetailsScreenState extends State<CenterDetailsScreen> {
  final _busy = ValueNotifier(false);
  final _selection = ValueNotifier<String?>(null);

  /// Days after today the citizen is booking for (0 = today).
  final _day = ValueNotifier<int>(0);
  StreamSubscription<QueryDocumentSnapshot<Map<String, dynamic>>>? _recovery;
  String? _requestQueue;

  String get reward => widget.reward;

  @override
  void initState() {
    super.initState();
    _watchRecovery();
  }

  void _watchRecovery() {
    final fid = widget.facilityId;
    if (fid == null || fid.isEmpty) return;
    _recovery = BookingService.instance.recoveredTickets(fid, reward).listen((doc) async {
      final qid = doc.data()['queueId'] as String;
      if (!mounted || _busy.value || ModalRoute.of(context)?.isCurrent != true ||
          (_requestQueue != null && _requestQueue != qid)) {
        return;
      }
      _busy.value = true;
      try {
        if (await openCitizenTicket(context, doc.id, doc.data())) {
          await BookingService.instance.acknowledge(fid, qid, reward, doc.id);
        }
      } catch (error) {
        _showError(error);
      } finally {
        if (mounted) _busy.value = false;
      }
    }, onError: (Object error) {
      if (_requestQueue != null) _showError(error);
    });
  }

  void _showError(Object error) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(error.toString().replaceFirst('Bad state: ', '')))));
    }
  }

  @override
  void dispose() {
    _recovery?.cancel();
    _busy.dispose();
    _selection.dispose();
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.facilityId;
    if (id == null || id.isEmpty) {
      return _layout(context, message: tr('Choose a facility from the directory.'));
    }
    return _FacilityClockView(
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: _day,
        builder: (context, _, __) => _liveDetails(context, id),
      ),
    );
  }

  Widget _liveDetails(BuildContext context,String id) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('facilities')
          .doc(id)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _layout(
            context,
            message: tr('Unable to load facility details. Please try again.'),
          );
        }
        if (!snapshot.hasData) return _layout(context, loading: true);
        final facility = snapshot.data!.data();
        if (facility == null || facility['isActive'] != true) {
          return _layout(
            context,
            message: tr('This facility is no longer available.'),
          );
        }
        if (facility['isOnline'] != true) {
          return _layout(
            context,
            facility: facility,
            message: tr('Bookings are currently closed.'),
          );
        }
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: snapshot.data!.reference
              .collection('queues')
              .where('isActive', isEqualTo: true)
              .where('archived', isEqualTo: false)
              .snapshots(),
          builder: (context, queues) {
            if (queues.hasError) {
              return _layout(
                context,
                facility: facility,
                message: tr('Unable to load queue statistics. Please try again.'),
              );
            }
            if (!queues.hasData) {
              return _layout(context, facility: facility, loading: true);
            }
            final docs = queues.data!.docs;
            if (docs.isEmpty) {
              return _layout(
                context,
                facility: facility,
                total: 0,
                occupancy: 0,
                message: tr('No active queues are available.'),
              );
            }
            return _dailyTotals(context, facility, docs, 0, 0, const [], const []);
          },
        );
      },
    );
  }

  // Read only aggregate counters, never other citizens' booking documents.
  Widget _dailyTotals(
    BuildContext context,
    Map<String, dynamic> facility,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> queues,
    int index,
    int total,
    List<String> eligible,
    List<String> full,
  ) {
    final canBook = eligible.isNotEmpty;
    if (index == queues.length) {
      final capacity = queues.fold<int>(
        0,
        (totalCapacity, q) => totalCapacity + ((q.data()['capacity'] as num?)?.toInt() ?? 0),
      );
      return _layout(
        context,
        facility: facility,
        queues: queues,
        total: total,
        occupancy: capacity > 0
            ? (total * 100 / capacity).round().clamp(0, 100).toInt()
            : 0,
        canBook: canBook,
        eligible: eligible,
        full: full,
        message: canBook
            ? null
            : reward == 'priority' ? 'No eligible waiting ticket for priority today. No points were charged.'
            : _day.value == 0
            ? 'No available booking times or capacity today.'
            : 'No available booking times or capacity on this day.',
      );
    }
    final queue = queues[index];
    final row = queue.data();
    final policy = QueuePolicy.of(row);
    final offset = _day.value;
    final target = offset == 0
        ? null
        : QueueSchedule.dayFrom(ServerClock.estimate, offset);
    final ahead = offset <= policy.bookAheadDays;
    final works = policy.opensOn(QueueSchedule.weekday(target ?? ServerClock.estimate));
    final bookable = ahead && works;
    final slots = !bookable
        ? <DateTime>[]
        : QueueSchedule.availableSlots(
            (row['startsAtMinutes'] as num?)?.toInt() ?? 0,
            (row['endsAtMinutes'] as num?)?.toInt() ?? 0,
            // Only windows far enough ahead for the facility's notice.
            ServerClock.estimate.add(Duration(minutes: policy.noticeMinutes)),
            arrival: policy.arrivalMinutes,
            day: target,
          );
    final day = QueueSchedule.dayKey(
      target ?? (slots.isEmpty ? ServerClock.estimate : slots.first),
    );
    return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
      stream: queue.reference.collection('closures').doc(day).snapshots(),
      builder: (context, closure) {
        if (closure.hasError) return _layout(context,facility:facility,queues:queues,message:tr('Could not verify service availability.'));
        if (!closure.hasData) return _layout(context,facility:facility,queues:queues,loading:true);
        if (closure.data!.exists) _why[queue.id] = 'Stopped for today';
        if (closure.data!.exists) return _dailyTotals(context, facility, queues,index+1,total,eligible,full);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: queue.reference.collection('days').doc(day).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _layout(
            context,
            facility: facility,
            queues: queues,
            message: tr('Unable to load queue statistics. Please try again.'),
          );
        }
        if (!snapshot.hasData) {
          return _layout(
            context,
            facility: facility,
            queues: queues,
            loading: true,
          );
        }
        final reserved =
            ((snapshot.data!.data()?['reserved'] as num?)?.toInt() ?? 0) - ((snapshot.data!.data()?['cancelled'] as num?)?.toInt() ?? 0);
        final capacity = (row['capacity'] as num?)?.toInt() ?? 0;
        final extra = (snapshot.data!.data()?['rewardReserved'] as num?)?.toInt() ?? 0;
        final room = reward == 'extra' ? reserved-extra >= capacity && extra < (row['rewardCapacity'] ?? 0)
            : reserved-extra < capacity;
        Widget next(bool available, {bool isFull = false}) => _dailyTotals(context,facility,queues,index+1,total+reserved,
            available ? [...eligible,queue.id] : eligible,
            isFull ? [...full, queue.id] : full);
        _why.remove(queue.id);
        final shut = BookingHours.closedReason(row, ServerClock.estimate);
        if (shut != null) {
          _why[queue.id] = shut;
          return next(false);
        }
        if (slots.isEmpty) {
          _why[queue.id] = !ahead
              ? 'Not open for booking yet'
              : !works
              ? 'Not a working day'
              : offset == 0
              ? 'Today’s times are over'
              : 'No booking times';
          return next(false);
        }
        if (capacity < 1) {
          _why[queue.id] = 'No places set';
          return next(false);
        }
        if (!room) {
          _why[queue.id] = 'Full';
          return next(false, isFull: reward == 'none');
        }
        if (reward != 'priority') return next(true);
        var slot = QueueSchedule.nextBooking(start:row['startsAtMinutes'],end:row['endsAtMinutes'],
            capacity:capacity,reserved:reserved,now:ServerClock.estimate,
            arrival: policy.arrivalMinutes, day: target);
        if (slot == null) return next(false);
        final last = (snapshot.data!.data()?['lastSlotStart'] as Timestamp?)?.toDate();
        if(last != null && last.isAfter(slot)) slot = last;
        return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream:queue.reference.collection('priority_offers').where('slotStart',isEqualTo:Timestamp.fromDate(slot)).limit(1).snapshots(),
          builder:(context,offers) => next(offers.data?.docs.isNotEmpty ?? false));
      },
    );
      },
    );
  }

  /// Why each service cannot be booked on the chosen day, shown on its card.
  final _why = <String, String>{};

  Future<void> _confirmBooking(String queueId) async {
    final fid = widget.facilityId;
    if (_busy.value || fid == null) return;
    final offset = _day.value;
    // The app gives the arrival time: the earliest window with a place that
    // is at least the facility's notice away. The citizen only picks the day.
    String message = 'Do you want to book a turn at ${widget.name}?';
    try {
      final plan = await BookingService.instance.preview(
        facilityId: fid, queueId: queueId, dayOffset: offset,
      );
      final from = FacilityTime.wall(plan.slot);
      final to = FacilityTime.wall(
          plan.slot.add(Duration(minutes: plan.policy.arrivalMinutes)));
      String clock(DateTime t) => _clock(t.hour * 60 + t.minute);
      final day = offset <= 1 ? tr(_dayLabel(offset)) : _localDay(offset);
      final when = '$day ${clock(from)} – ${clock(to)}';
      message = plan.moved
          ? 'You already have a ticket at that time, so your arrival time will be $when.'
          : 'Your expected arrival time: $when.';
    } on StateError catch (e) {
      _showError(e);
      return;
    } catch (_) {
      // Without a preview the booking itself still decides the time.
    }
    if (!mounted) return;
    final sure = await confirmAction(
      context,
      title: 'Confirm booking?',
      message: message,
      confirmLabel: 'Confirm',
      icon: Icons.event_available_rounded,
    );
    if (!sure || !mounted) return;
    _busy.value = true;
    _requestQueue = queueId;
    try {
      final receipt = await BookingService.instance.reserve(
        facilityId: fid, queueId: queueId, reward: reward, dayOffset: offset,
      );
      unawaited(BookingWaitlist.leave(fid, queueId, receipt.dayKey));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await showSuccess(context, 'Booking confirmed successfully',
          detail: receipt.moved
              ? 'You already had a ticket at that time, so this one moved to your next free time.'
              : 'Your ticket is ready.');
      if (!mounted) return;
      final now = DateTime.now();
      final page = Navigator.push<void>(context, MaterialPageRoute(
        builder: (_) => QueueTicketScreen(
          ticketNumber: receipt.id, queueNumber: receipt.queuePosition,
          windowNumber: receipt.windowNumber, windowCount: receipt.windowCount,
          scheduledAt: receipt.slotStart, facilityName: receipt.facilityName,
          arrivalMinutes: receipt.arrivalMinutes,
          idNumber: receipt.nationalId, createdAt: now,
          estimatedWaiting: timeUntilArrival(receipt.slotStart, now),
          qrPayload: 'DAWROK|ticket=${receipt.id}|facility=$fid|queue=$queueId',
        ),
      ));
      await BookingService.instance.acknowledge(fid, queueId, reward, receipt.id);
      await page;
    } catch (error) {
      _showError(error);
      if (error is TimeoutException || error is FirebaseException ||
          error.toString().contains('Checking your booking')) {
        await _recovery?.cancel();
        if (mounted) _watchRecovery();
      }
    } finally {
      if (mounted) _busy.value = false;
    }
  }

  String _dayLabel(int offset) {
    if (offset == 0) return 'Today';
    if (offset == 1) return 'Tomorrow';
    final d = FacilityTime.wall(QueueSchedule.dayFrom(ServerClock.estimate, offset));
    return '${_weekdays[d.weekday - 1]} ${d.day}/${d.month}';
  }

  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday',
    'Friday', 'Saturday', 'Sunday'];

  /// Today and the next days on which at least one service takes bookings.
  Widget _dayPicker(List<QueryDocumentSnapshot<Map<String, dynamic>>> queues) {
    final policies = [for (final q in queues) QueuePolicy.of(q.data())];
    final ahead = policies.fold<int>(0, (m, p) => p.bookAheadDays > m ? p.bookAheadDays : m);
    if (ahead == 0) return const SizedBox.shrink();
    final now = ServerClock.estimate;
    final days = [
      for (var i = 0; i <= ahead; i++)
        if (policies.any((p) => i <= p.bookAheadDays &&
            p.opensOn(QueueSchedule.weekday(i == 0 ? now : QueueSchedule.dayFrom(now, i)))))
          i,
    ];
    if (days.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Choose the day'), style: TextStyle(color: _ink, fontSize: 17,
              fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final i in days)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: ValueKey('day-$i'),
                      label: Text(i <= 1 ? tr(_dayLabel(i)) : _localDay(i)),
                      selected: _day.value == i,
                      onSelected: _busy.value ? null : (_) {
                        _selection.value = null;
                        _day.value = i;
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _localDay(int offset) {
    final d = FacilityTime.wall(QueueSchedule.dayFrom(ServerClock.estimate, offset));
    return '${tr(_weekdays[d.weekday - 1])} ${d.day}/${d.month}';
  }

  /// Full services: the citizen can ask to hear when a place frees up.
  Widget _waitlist(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> queues,
    List<String> full,
  ) {
    final fid = widget.facilityId;
    if (fid == null || full.isEmpty) return const SizedBox.shrink();
    final dayKey = QueueSchedule.dayKey(_day.value == 0
        ? ServerClock.estimate
        : QueueSchedule.dayFrom(ServerClock.estimate, _day.value));
    return Column(
      children: [
        for (final q in queues.where((q) => full.contains(q.id)))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _WaitlistTile(
              facilityId: fid,
              queueId: q.id,
              dayKey: dayKey,
              service: q.data()['service'] as String? ?? q.id,
            ),
          ),
      ],
    );
  }

  String _clock(int minutes) {
    final hour = (minutes ~/ 60) % 24;
    return '${(hour % 12 == 0 ? 12 : hour % 12).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')} ${tr(hour < 12 ? 'AM' : 'PM')}';
  }

  Widget _layout(
    BuildContext context, {
    Map<String, dynamic>? facility,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> queues = const [],
    int? total,
    int? occupancy,
    List<String>? eligible,
    List<String> full = const [],
    bool canBook = false,
    bool loading = false,
    String? message,
  }) {
    final title = facility?['name'] as String? ?? widget.name;
    final rawLocation = facility?['address'] as String? ?? widget.address;
    final location = rawLocation.trim().isEmpty ? 'Address not added yet' : rawLocation;
    final open = facility?['isOnline'] == true;
    final starts =
        queues
            .map((q) => q.data()['startsAtMinutes'])
            .whereType<num>()
            .map((v) => v.toInt())
            .toList()
          ..sort();
    final ends =
        queues
            .map((q) => q.data()['endsAtMinutes'])
            .whereType<num>()
            .map((v) => v.toInt())
            .toList()
          ..sort();
    final waits =
        queues
            .map((q) => q.data()['waitingMinutes'])
            .whereType<num>()
            .map((v) => v.toInt())
            .toList()
          ..sort();
    // The facility's own working hours when set; older facilities fall back
    // to the span of their queues' booking hours.
    final work = WorkHours.of(facility);
    final from = work != null ? _clock(work.start) : starts.isEmpty ? '—' : _clock(starts.first);
    final to = work != null ? _clock(work.end) : ends.isEmpty ? '—' : _clock(ends.last);
    final waiting = waits.isEmpty
        ? '—'
        : waits.first == waits.last
        ? '${waits.first}'
        : '${waits.first}-${waits.last}';
    final load = occupancy == null
        ? '—'
        : occupancy < 40
        ? 'Low Load'
        : occupancy < 75
        ? 'Moderate Load'
        : 'High Load';
    return Scaffold(
      backgroundColor: bg(Colors.white),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 48,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Text(
                                tr('Center Details'),
                                style: TextStyle(
                                  color: fg(Color(0xFF64B9FA)),
                                  fontSize: 21,
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  alignment: AlignmentDirectional.centerStart,
                                  tooltip: tr('Back'),
                                  onPressed: () => Navigator.maybePop(context),
                                  icon: Icon(
                                    Icons.arrow_back_ios_new,
                                    color: fg(Colors.black),
                                    size: 26,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),
                        Container(
                          decoration: _panel(24),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              Container(
                                height: 6,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      bg(Color(0xFF35C4FA)),
                                      bg(Color(0xFF008CCB)),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  20,
                                  16,
                                  20,
                                  20,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            tr('NAME OF FACILITY'),
                                            style: TextStyle(
                                              color: _blue,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: .35,
                                            ),
                                          ),
                                        ),
                                        _badge(
                                          open ? 'Open' : 'Closed',
                                          checked: true,
                                          active: open,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        FacilityLogo(
                                          facilityId: widget.facilityId,
                                          size: 52,
                                          radius: 14,
                                          gap: 12,
                                          fallback: const SizedBox.shrink(),
                                        ),
                                        Expanded(
                                          child: Text(
                                            tr(title),
                                            style: TextStyle(
                                              color: _ink,
                                              fontSize: 21,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 18,
                                      ),
                                      child: Divider(
                                        height: 1,
                                        color: bd(Color(0xFFEDF2F7)),
                                      ),
                                    ),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: bg(Color(0xFFF0FAFF)),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.location_on_outlined,
                                            color: _blue,
                                            size: 20,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('Address'),
                                                style: TextStyle(
                                                  color: _muted,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                tr(location),
                                                style: TextStyle(
                                                  color: fg(Color(0xFF263247)),
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('Booking available'),
                                                style: TextStyle(
                                                  color: _muted,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: _time(
                                                      'From',
                                                      from,
                                                      _blue,
                                                    ),
                                                  ),
                                                  Container(
                                                    height: 24,
                                                    width: 1,
                                                    margin:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                        ),
                                                    color: const Color(
                                                      0xFFCDEBFB,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: _time(
                                                      'to',
                                                      to,
                                                      _ink,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: bg(Color(0xFFF7F9FB)),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: bd(Color(0xFFEEF3F8)),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.circle,
                                            size: 8,
                                            color: open
                                                ? fg(Color(0xFF0FBC87))
                                                : fg(Colors.grey),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  tr('WORKING HOURS'),
                                                  style: TextStyle(
                                                    color: fg(Color(0xFF92A3BB)),
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  tr('$from - $to'),
                                                  style: TextStyle(
                                                    color: fg(Color(0xFF3D4D64)),
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr('Queue statistics'),
                                style: TextStyle(
                                  color: _ink,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            _badge(
                              loading
                                  ? '…'
                                  : total == null
                                  ? '—'
                                  : 'LIVE',
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _stat(
                          'Total registered:',
                          total?.toString() ?? '—',
                          'PEOPLE',
                          Icons.groups_outlined,
                          false,
                        ),
                        const SizedBox(height: 12),
                        _stat(
                          'Approximate waiting\ntime:',
                          waiting,
                          'MINS',
                          Icons.schedule_outlined,
                          true,
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: _panel(16, shadow: false),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr('Center Occupancy'),
                                      style: TextStyle(
                                        color: fg(Color(0xFF52627B)),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    tr(occupancy == null
                                        ? '—'
                                        : '$occupancy% $load'),
                                    style: TextStyle(
                                      color: _blue,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: occupancy == null
                                      ? 0
                                      : occupancy / 100,
                                  minHeight: 8,
                                  color: fg(Color(0xFF00ACED)),
                                  backgroundColor: bg(Color(0xFFF0F4F8)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (loading)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        if (message != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              tr(message),
                              style: TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        const SizedBox(height: 38),
                        if (!loading) _dayPicker(queues),
                        ListenableBuilder(
                          listenable: Listenable.merge([_busy, _selection]),
                          builder: (_, _) => CitizenBookingControls(
                            services: [
                              if (!loading)
                              for (final q in queues)
                                (
                                  id: q.id,
                                  name: q.data()['service'] as String? ?? q.id,
                                  hours: BookingHours.of(q.data()) == null
                                      ? 'Booking hours: ${_clock((q.data()['startsAtMinutes'] as num?)?.toInt() ?? 0)} – ${_clock((q.data()['endsAtMinutes'] as num?)?.toInt() ?? 0)}'
                                      : 'Booking hours: ${_clock(BookingHours.of(q.data())!.opens)} – ${_clock(BookingHours.of(q.data())!.closes)}',
                                  waiting: (q.data()['waitingMinutes'] as num?) == null
                                      ? null
                                      : '~${(q.data()['waitingMinutes'] as num).toInt()} mins',
                                  available: canBook && open && (eligible?.contains(q.id) ?? false),
                                  note: _why[q.id],
                                  about: ServiceInfo.text(q.data()['about'], ServiceInfo.aboutMax),
                                  bring: ServiceInfo.text(q.data()['bring'], ServiceInfo.bringMax),
                                ),
                            ],
                            selected: _selection.value,
                            busy: _busy.value,
                            reward: reward,
                            onSelect: (id) => _selection.value = id,
                            onConfirm: _confirmBooking,
                          ),
                        ),
                        if (!loading && open) _waitlist(queues, full),
                        // Branches of the same organization, to choose a less crowded one.
                        if (!loading &&
                            (facility?['orgId'] as String? ?? '').isNotEmpty &&
                            (widget.facilityId ?? '').isNotEmpty)
                          OtherBranches(
                            orgId: facility!['orgId'] as String,
                            orgName: (facility['orgName'] as String? ?? '').trim(),
                            currentId: widget.facilityId!,
                            reward: widget.reward,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _panel(double radius, {bool shadow = true}) => BoxDecoration(
    color: bg(Colors.white),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: bd(Color(0xFFE5ECF4))),
    boxShadow: shadow
        ? [
            const BoxShadow(
              color: Color(0x0B182D4A),
              offset: Offset(0, 2),
              blurRadius: 3,
            ),
          ]
        : [],
  );

  Widget _time(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr(label),
        style: TextStyle(color: fg(Color(0xFF92A3BB)), fontSize: 10),
      ),
      const SizedBox(height: 5),
      Text(
        tr(value),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );

  Widget _badge(String text, {bool checked = false, bool active = true}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? bg(Color(0xFFECFDF5)) : bg(Color(0xFFFFF1F1)),
          border: Border.all(
            color: active ? bd(Color(0xFFB3F4D9)) : bd(Color(0xFFFFD3D3)),
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              checked ? Icons.check_circle : Icons.circle,
              size: checked ? 12 : 8,
              color: active ? fg(Color(0xFF0DBB87)) : Colors.redAccent,
            ),
            const SizedBox(width: 6),
            Text(
              tr(text),
              style: TextStyle(
                color: active ? fg(Color(0xFF008765)) : Colors.redAccent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _stat(
    String title,
    String value,
    String unit,
    IconData icon,
    bool amber,
  ) {
    final tint = amber ? ac(Color(0xFFDF8500)) : _blue;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panel(24),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: amber ? bg(Color(0xFFFFFBEC)) : bg(Color(0xFFECF8FF)),
              border: amber ? Border.all(color: bd(Color(0xFFFFEDB0))) : null,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Icon(icon, color: tint, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr(title),
              style: TextStyle(
                color: fg(Color(0xFF273247)),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 95,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              color: amber ? bg(Color(0xFFFFFDF6)) : bg(Color(0xFFF7FBFE)),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: amber
                    ? bd(Color(0xFFF7DE8A))
                    : bd(Color(0xFFAFE2FF)),
              ),
            ),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    tr(value),
                    style: TextStyle(
                      color: _ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr(unit),
                  style: TextStyle(
                    color: amber ? fg(Color(0xFFB75E00)) : _blue,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FacilityClockView extends StatefulWidget {
  const _FacilityClockView({required this.builder});
  final WidgetBuilder builder;
  @override
  State<_FacilityClockView> createState() => _FacilityClockViewState();
}

class _FacilityClockViewState extends State<_FacilityClockView> {
  Timer? timer;
  bool ready = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds:30), (_) => refresh());
  }
  Future<void> refresh() async {
    try {
      await ServerClock.now();
      if (mounted) setState(() { ready = true; error = null; });
    } catch (e) {
      if (mounted) setState(() { error = e; });
    }
  }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (ready) return widget.builder(context);
    return Scaffold(appBar:AppBar(),body:Center(child: error == null
        ? const CircularProgressIndicator()
        : TextButton(onPressed:refresh,child:Text(tr('Reconnect to check availability')))));
  }
}


/// "Tell me when a place frees up" for one full service day.
class _WaitlistTile extends StatefulWidget {
  const _WaitlistTile({
    required this.facilityId,
    required this.queueId,
    required this.dayKey,
    required this.service,
  });
  final String facilityId, queueId, dayKey, service;

  @override
  State<_WaitlistTile> createState() => _WaitlistTileState();
}

class _WaitlistTileState extends State<_WaitlistTile> {
  bool? _joined;
  int? _place;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_WaitlistTile old) {
    super.didUpdateWidget(old);
    if (old.dayKey != widget.dayKey || old.queueId != widget.queueId) _load();
  }

  Future<void> _load() async {
    final joined = await BookingWaitlist.isJoined(
        widget.facilityId, widget.queueId, widget.dayKey);
    int? place;
    if (joined) {
      try {
        place = await BookingWaitlist.rank(
            widget.facilityId, widget.queueId, widget.dayKey);
      } catch (_) {}
    }
    if (mounted) setState(() { _joined = joined; _place = place; });
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      if (_joined == true) {
        await BookingWaitlist.leave(widget.facilityId, widget.queueId, widget.dayKey);
      } else {
        await BookingWaitlist.join(
            widget.facilityId, widget.queueId, widget.dayKey, widget.service);
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
            tr('Could not update the waiting list. Try again.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final joined = _joined == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg(const Color(0xFFF7FAFD)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: bd(const Color(0xFFE5ECF4))),
      ),
      child: Row(
        children: [
          Icon(joined ? Icons.notifications_active_outlined
              : Icons.notifications_none_rounded, color: _blue),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('${widget.service} is full'), style: TextStyle(
                    color: _ink, fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  tr(joined
                      ? (_place == null
                          ? 'We will tell you if a place frees up.'
                          : 'You are number $_place on the waiting list.')
                      : 'Get an alert if someone cancels.'),
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _joined == null || _busy
              ? const SizedBox(width: 22, height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : TextButton(
                  key: ValueKey('waitlist-${widget.queueId}'),
                  onPressed: _toggle,
                  child: Text(tr(joined ? 'Leave list' : 'Alert me')),
                ),
        ],
      ),
    );
  }
}
