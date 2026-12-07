import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';

import '../pages/queue_booking.dart';
import 'booking_agent.dart';
import 'booking_cancellation.dart';
import 'booking_service.dart';
import 'facility_time.dart';
import 'queue_policy.dart';
import 'queue_schedule.dart';
import 'server_clock.dart';

/// Stable Gemini model on the no-cost Gemini Developer API tier.
const agentModelName = 'gemini-3.8-flash';

const _weekdaysAr = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];

String _clock(DateTime t) {
  final w = FacilityTime.wall(t);
  return '${w.hour.toString().padLeft(2, '0')}:${w.minute.toString().padLeft(2, '0')}';
}

String _minutes(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// "اليوم", "غدًا" or the weekday and date, in the facility's time.
String agentDayLabel(DateTime now, int offset) {
  if (offset == 0) return 'اليوم';
  if (offset == 1) return 'غدًا';
  final d = FacilityTime.wall(QueueSchedule.dayFrom(now, offset));
  return '${_weekdaysAr[d.weekday - 1]} ${d.day}/${d.month}';
}

/// Rules the model follows. Today's date is written in so it can turn
/// "tomorrow" or "Saturday" into a day offset.
String agentInstruction(DateTime now) {
  final w = FacilityTime.wall(now);
  final days = [
    for (var i = 0; i <= 7; i++)
      '$i = ${_weekdaysAr[FacilityTime.wall(i == 0 ? now : QueueSchedule.dayFrom(now, i)).weekday - 1]}'
          ' ${FacilityTime.wall(i == 0 ? now : QueueSchedule.dayFrom(now, i)).day}/${FacilityTime.wall(i == 0 ? now : QueueSchedule.dayFrom(now, i)).month}',
  ].join('، ');
  return '''
You are "مساعد دَوْرُك", the booking assistant inside the DAWROK queue app.
Now in the facility's time zone: ${_weekdaysAr[w.weekday - 1]} ${w.day}/${w.month}/${w.year}, ${_minutes(w.hour * 60 + w.minute)}.
Day offsets: $days.

You help a signed-in citizen to: find a facility and a service, see when they can come, book a turn, see their tickets, and cancel a ticket.

Rules:
- Answer in the citizen's language; Arabic by default. Understand Palestinian and Levantine colloquial Arabic (بدي، بكرا، الصبح). Keep answers short: one to three sentences.
- Never invent facilities, services, times, numbers or rules. Use only what the tools return. If something is unclear, ask one short question.
- To book: call searchFacilities, pick the service, call checkAvailability, then call proposeBooking. You cannot book by yourself: the citizen must press the "تأكيد الحجز" button on the card. Never say a turn is booked unless a note says the citizen confirmed it.
- Each ticket has an arrival window. By default the citizen gets the earliest free window; the facility sets a least time between booking and arrival, so the earliest window is never right away. If the citizen asks for a time (for example "الساعة 10" or "بعد العصر"), pass it to proposeBooking as time in 24-hour HH:MM; if that window is full, the tool picks the next free one and says so. Offer only times from checkAvailability's windows.
- dayOffset is 0 for today, 1 for tomorrow, and so on, never more than the service's bookAheadDays. Only offer days in the service's openDays.
- If a service is full, closed or has no times left, say so plainly and suggest another day or facility from the tool results.
- To cancel: call myTickets, then proposeCancel for the ticket the citizen means. If the result says late, mention that cancelling now deducts 2 commitment points.
- Messages in [square brackets] at the start of a citizen message are notes from the app about what the citizen did on a card. Trust them.
- Only help with DAWROK bookings. Politely decline anything else.
- Never ask for or mention ID numbers, names or phone numbers.
''';
}

/// Gemini through Firebase AI Logic: the app sends the conversation and the
/// tool results; Gemini answers with tool calls or text.
class GeminiBrain implements AgentBrain {
  GenerativeModel? _model;
  ChatSession? _chat;

  static final _tools = [
    Tool.functionDeclarations([
      FunctionDeclaration(
        'searchFacilities',
        'Finds open facilities and their bookable services. Call it first when the citizen names a service (bread, gas, passport) or a facility. Returns facilityId and queueId values for the other tools.',
        parameters: {
          'query': Schema.string(
            description: 'The service or facility in the citizen\'s words, for example خبز. Leave empty to list all.',
          ),
        },
        optionalParameters: ['query'],
      ),
      FunctionDeclaration(
        'checkAvailability',
        'Checks whether a service can be booked on a day: the earliest arrival window and the other free windows with places left.',
        parameters: {
          'facilityId': Schema.string(description: 'facilityId from searchFacilities.'),
          'queueId': Schema.string(description: 'queueId of the service from searchFacilities.'),
          'dayOffset': Schema.integer(
            description: '0 = today, 1 = tomorrow, and so on.',
            minimum: 0,
            maximum: 7,
          ),
        },
      ),
      FunctionDeclaration(
        'proposeBooking',
        'Shows the citizen a booking card with a confirm button. It does not book: only the citizen\'s tap books. Call it after checkAvailability says available.',
        parameters: {
          'facilityId': Schema.string(description: 'facilityId from searchFacilities.'),
          'queueId': Schema.string(description: 'queueId of the service.'),
          'dayOffset': Schema.integer(
            description: '0 = today, 1 = tomorrow, and so on.',
            minimum: 0,
            maximum: 7,
          ),
          'time': Schema.string(
            description: 'Wanted arrival time, 24-hour HH:MM in the facility\'s time. Leave out for the earliest window.',
          ),
        },
        optionalParameters: ['time'],
      ),
      FunctionDeclaration(
        'myTickets',
        'Lists the citizen\'s current tickets: facility, status, arrival time, people ahead, delay.',
        parameters: {},
      ),
      FunctionDeclaration(
        'proposeCancel',
        'Shows the citizen a card to cancel one of their waiting tickets. It does not cancel: only the citizen\'s tap cancels.',
        parameters: {
          'ticketId': Schema.string(description: 'ticketId from myTickets.'),
        },
      ),
    ]),
  ];

  ChatSession _session() {
    final chat = _chat;
    if (chat != null) return chat;
    final model = _model = FirebaseAI.googleAI().generativeModel(
      model: agentModelName,
      systemInstruction: Content.system(agentInstruction(ServerClock.estimate)),
      tools: _tools,
      generationConfig: GenerationConfig(temperature: 0.2),
    );
    return _chat = model.startChat();
  }

  @override
  Future<AgentModelReply> send({
    String? text,
    List<AgentToolResult>? results,
  }) async {
    final chat = _session();
    final message = text != null
        ? Content.text(text)
        : Content.functionResponses([
            for (final r in results ?? const <AgentToolResult>[])
              FunctionResponse(r.name, r.response, id: r.id),
          ]);
    final response = await chat
        .sendMessage(message)
        .timeout(const Duration(seconds: 45));
    String? words;
    try {
      words = response.text;
    } catch (_) {
      words = null;
    }
    return AgentModelReply(
      calls: [
        for (final c in response.functionCalls) AgentCall(c.name, c.args, id: c.id),
      ],
      text: words,
    );
  }

  @override
  void reset() {
    _chat = null;
    _model = null;
  }
}

/// The tools over DAWROK's own data and services, with the citizen's own
/// permissions: Firestore rules check everything the assistant does.
class DawrokAgentTools implements AgentTools {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// What the last search found, so a card can show names and the model
  /// cannot point at a service it was not shown.
  final Map<String, ({String facility, String service, int arrival})> _known = {};

  @override
  Future<Map<String, Object?>> searchFacilities(String? query) async {
    final facilities = await _db
        .collection('facilities')
        .where('isActive', isEqualTo: true)
        .limit(40)
        .get();
    final want = query == null ? '' : normalizeArabic(query);
    final all = <Map<String, Object?>>[];
    final matching = <Map<String, Object?>>[];
    for (final f in facilities.docs) {
      final data = f.data();
      final name = (data['name'] as String? ?? '').trim();
      final open = data['isOnline'] == true;
      final queues = open
          ? (await f.reference
                  .collection('queues')
                  .where('isActive', isEqualTo: true)
                  .where('archived', isEqualTo: false)
                  .get())
              .docs
          : const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
      final services = <Map<String, Object?>>[];
      var hit = want.isEmpty || normalizeArabic(name).contains(want);
      for (final q in queues) {
        final m = q.data();
        final service = (m['service'] as String? ?? '').trim();
        final policy = QueuePolicy.of(m);
        _known['${f.id}/${q.id}'] = (facility: name, service: service, arrival: QueuePolicy.of(m).arrivalMinutes);
        if (want.isNotEmpty && normalizeArabic(service).contains(want)) hit = true;
        services.add({
          'queueId': q.id,
          'service': service,
          'hours': '${_minutes((m['startsAtMinutes'] as num?)?.toInt() ?? 0)}'
              '–${_minutes((m['endsAtMinutes'] as num?)?.toInt() ?? 0)}',
          'arrivalWindowMinutes': policy.arrivalMinutes,
          'bookAheadDays': policy.bookAheadDays,
          'openDays': [for (final d in policy.openDays) _weekdaysAr[d - 1]],
        });
      }
      final row = <String, Object?>{
        'facilityId': f.id,
        'name': name,
        if ((data['address'] as String?)?.trim().isNotEmpty == true)
          'address': (data['address'] as String).trim(),
        'openNow': open,
        'services': services,
      };
      all.add(row);
      if (hit) matching.add(row);
    }
    if (want.isNotEmpty && matching.isEmpty) {
      return {
        'matches': 0,
        'note': 'No facility or service matched "$query". These are all facilities.',
        'facilities': all.take(10).toList(),
      };
    }
    return {
      'matches': matching.length,
      'facilities': matching.take(10).toList(),
    };
  }

  Future<Map<String, Object?>> _check(String fid, String qid, int day, {String? time}) async {
    final now = ServerClock.estimate;
    try {
      final options = await BookingService.instance
          .windows(facilityId: fid, queueId: qid, dayOffset: day);
      if (options.isEmpty) {
        throw StateError(day == 0
            ? 'No available booking times today.'
            : 'No available booking times on this day.');
      }
      var pick = options.first.slot;
      var note = 'Earliest free window.';
      if (time != null) {
        final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(time.trim());
        if (m == null) return {'available': false, 'reason': 'Give time as HH:MM.'};
        final want = int.parse(m[1]!) * 60 + int.parse(m[2]!);
        int minuteOf(DateTime t) {
          final w = FacilityTime.wall(t);
          return w.hour * 60 + w.minute;
        }
        final later = options.where((o) => minuteOf(o.slot) + _arrivalOf(fid, qid) > want);
        if (later.isEmpty) {
          return {
            'available': false,
            'day': agentDayLabel(now, day),
            'reason': 'No free window at or after $time.',
            'freeWindows': [for (final o in options.take(24)) _clock(o.slot)],
          };
        }
        pick = later.first.slot;
        note = minuteOf(pick) <= want
            ? 'The window that contains the wanted time.'
            : 'The wanted time is full or not offered, so this is the next free window.';
      }
      final plan = await BookingService.instance
          .preview(facilityId: fid, queueId: qid, dayOffset: day, slot: pick);
      final end = plan.slot.add(Duration(minutes: plan.policy.arrivalMinutes));
      return {
        'available': true,
        'day': agentDayLabel(now, day),
        'arrivalFrom': _clock(plan.slot),
        'arrivalTo': _clock(end),
        'leastMinutesBeforeArrival': plan.policy.noticeMinutes,
        'freeWindows': [
          for (final o in options.take(24)) {'from': _clock(o.slot), 'placesLeft': o.left},
        ],
        'note': note,
        '_slot': plan.slot.toUtc().toIso8601String(),
      };
    } on StateError catch (e) {
      return {'available': false, 'day': agentDayLabel(now, day), 'reason': e.message};
    }
  }

  /// Arrival window length of a service seen in searchFacilities.
  int _arrivalOf(String fid, String qid) => _known['$fid/$qid']?.arrival ?? 15;

  @override
  Future<Map<String, Object?>> checkAvailability(
    String facilityId,
    String queueId,
    int dayOffset,
  ) async => (await _check(facilityId, queueId, dayOffset))..remove('_slot');

  @override
  Future<(BookingProposal?, Map<String, Object?>)> proposeBooking(
    String facilityId,
    String queueId,
    int dayOffset, {
    String? time,
  }) async {
    final known = _known['$facilityId/$queueId'];
    if (known == null) {
      return (null, {'error': 'Unknown service. Call searchFacilities first and use its ids.'});
    }
    final check = await _check(facilityId, queueId, dayOffset, time: time);
    if (check['available'] != true) return (null, check);
    final slot = DateTime.parse(check.remove('_slot') as String);
    final card = BookingProposal(
      slot: slot,
      facilityId: facilityId,
      queueId: queueId,
      facilityName: known.facility,
      service: known.service,
      dayOffset: dayOffset,
      dayLabel: check['day'] as String,
      from: check['arrivalFrom'] as String,
      to: check['arrivalTo'] as String,
    );
    return (
      card,
      {
        ...check,
        'shownToCitizen': true,
        'instruction': 'Tell the citizen to press "تأكيد الحجز" on the card. It is not booked yet.',
      },
    );
  }

  @override
  Future<Map<String, Object?>> myTickets() async {
    final store = QueueBookingStore.instance;
    final tickets = store.bookings;
    return {
      'count': tickets.length,
      'tickets': [
        for (final b in tickets.take(10))
          {
            'ticketId': b.ticketNumber,
            'facility': b.facilityName,
            'status': switch (b.status) {
              QueueBookingStatus.yourTurnSoon => 'called_now_go_to_window',
              QueueBookingStatus.scheduled => 'booked_waiting_for_arrival_time',
              QueueBookingStatus.inQueue => 'in_queue',
            },
            if (b.scheduledAt != null) 'arrival': _clock(b.scheduledAt!),
            if (b.scheduledAt != null)
              'day': QueueSchedule.dayKey(b.scheduledAt!) ==
                      QueueSchedule.dayKey(ServerClock.estimate)
                  ? 'اليوم'
                  : '${FacilityTime.wall(b.scheduledAt!).day}/${FacilityTime.wall(b.scheduledAt!).month}',
            'peopleAhead': b.peopleAhead,
            if (b.windowNumber != null && b.windowNumber! > 0) 'window': b.windowNumber,
            if (b.delayMinutes != null) 'expectedDelayMinutes': b.delayMinutes,
            if (b.postponedTo != null) 'postponedToNumber': b.postponedTo,
          },
      ],
    };
  }

  @override
  Future<(CancelProposal?, Map<String, Object?>)> proposeCancel(
    String ticketId,
  ) async {
    final snap = await _db.collection('bookings').doc(ticketId).get();
    final b = snap.data();
    if (b == null) return (null, {'error': 'No such ticket. Use myTickets first.'});
    if (b['status'] != 'waiting') {
      return (null, {'error': 'Only a waiting ticket can be cancelled.', 'status': b['status']});
    }
    final now = ServerClock.estimate;
    final late = BookingCancellation.isLate(b, now);
    final paid = b['reward'] == 'extra' || b['reward'] == 'priority';
    final slot = (b['slotStart'] as Timestamp?)?.toDate();
    final card = CancelProposal(
      ticketId: ticketId,
      facilityName: b['facilityName'] as String? ?? '',
      time: slot == null ? '' : _clock(slot),
      late: late,
      paid: paid,
    );
    return (
      card,
      {
        'shownToCitizen': true,
        'late': late,
        if (late) 'penalty': 'Cancelling now deducts 2 commitment points${paid ? ' and the 100 reward points are not returned' : ''}.',
        if (!late && paid) 'refund': '100 reward points are returned.',
        'instruction': 'Tell the citizen to press "إلغاء التذكرة" on the card to cancel.',
      },
    );
  }
}
