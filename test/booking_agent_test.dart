import 'dart:math';

import 'package:first_project/services/app_check_setup.dart';
import 'package:first_project/services/booking_agent.dart';
import 'package:first_project/services/dawrok_agent.dart';
import 'package:first_project/services/service_info.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers from a script, and remembers what the app sent.
class ScriptedBrain implements AgentBrain {
  ScriptedBrain(this.script);
  final List<Object> script;
  final sent = <Object>[];
  var resets = 0;

  @override
  Future<AgentModelReply> send({String? text, List<AgentToolResult>? results}) async {
    sent.add(text ?? results!);
    if (script.isEmpty) return const AgentModelReply(text: 'done');
    final next = script.removeAt(0);
    if (next is Exception) throw next;
    return next as AgentModelReply;
  }

  @override
  void reset() => resets++;
}

class FakeTools implements AgentTools {
  final calls = <String>[];

  @override
  Future<Map<String, Object?>> searchFacilities(String? query) async {
    calls.add('search:$query');
    return {
      'facilities': [
        {'facilityId': 'f1', 'name': 'مخبز العائلة', 'services': [
          {'queueId': 'q1', 'service': 'خبز'},
        ]},
      ],
    };
  }

  @override
  Future<Map<String, Object?>> checkAvailability(String f, String q, int d) async {
    calls.add('check:$f/$q/$d');
    return {'available': true, 'arrivalFrom': '08:10', 'arrivalTo': '08:25'};
  }

  @override
  Future<(BookingProposal?, Map<String, Object?>)> proposeBooking(
    String f, String q, int d,
  ) async {
    calls.add('propose:$f/$q/$d');
    if (f != 'f1') return (null, {'error': 'Unknown service.'});
    return (
      BookingProposal(facilityId: f, queueId: q, facilityName: 'مخبز العائلة',
          service: 'خبز', dayOffset: d, dayLabel: 'غدًا', from: '08:10', to: '08:25'),
      {'shownToCitizen': true},
    );
  }

  @override
  Future<Map<String, Object?>> myTickets() async => {'count': 0, 'tickets': []};

  @override
  Future<(CancelProposal?, Map<String, Object?>)> proposeCancel(String id) async =>
      (null, {'error': 'No such ticket.'});
}

void main() {
  test('the assistant runs the tools the model asks for and shows a card', () async {
    final brain = ScriptedBrain([
      const AgentModelReply(calls: [AgentCall('searchFacilities', {'query': 'خبز'}, id: 'c1')]),
      const AgentModelReply(calls: [
        AgentCall('checkAvailability', {'facilityId': 'f1', 'queueId': 'q1', 'dayOffset': 1}),
      ]),
      const AgentModelReply(calls: [
        AgentCall('proposeBooking', {'facilityId': 'f1', 'queueId': 'q1', 'dayOffset': 1.0}),
      ]),
      const AgentModelReply(text: 'مخبز العائلة غدًا 8:10. اضغط تأكيد الحجز.'),
    ]);
    final tools = FakeTools();
    final agent = BookingAgent(brain: brain, tools: tools);
    await agent.ask('بدي دور خبز بكرا الصبح');

    expect(tools.calls, ['search:خبز', 'check:f1/q1/1', 'propose:f1/q1/1']);
    expect(agent.entries.map((e) => e.kind), [
      AgentEntryKind.user,
      AgentEntryKind.agent,
      AgentEntryKind.booking,
    ]);
    expect(agent.entries.last.booking!.dayOffset, 1);
    // Each tool result goes back with the call's name and id.
    final first = brain.sent[1] as List<AgentToolResult>;
    expect(first.single.name, 'searchFacilities');
    expect(first.single.id, 'c1');
    expect(agent.busy, isFalse);
  });

  test('a tool error goes back to the model instead of breaking the chat', () async {
    final brain = ScriptedBrain([
      const AgentModelReply(calls: [
        AgentCall('proposeBooking', {'facilityId': 'nope', 'queueId': 'x', 'dayOffset': 0}),
      ]),
      const AgentModelReply(text: 'لم أجد هذه الخدمة.'),
    ]);
    final agent = BookingAgent(brain: brain, tools: FakeTools());
    await agent.ask('احجز');
    final results = brain.sent[1] as List<AgentToolResult>;
    expect(results.single.response['error'], isNotNull);
    expect(agent.entries.last.kind, AgentEntryKind.agent);
  });

  test('a model that keeps calling tools is stopped', () async {
    final brain = ScriptedBrain([
      for (var i = 0; i < 20; i++)
        const AgentModelReply(calls: [AgentCall('myTickets', {})]),
    ]);
    final agent = BookingAgent(brain: brain, tools: FakeTools());
    await agent.ask('دوري');
    expect(brain.sent.length, BookingAgent.maxRounds + 1);
    expect(agent.entries.last.kind, AgentEntryKind.error);
  });

  test('quota errors become a clear message', () async {
    final brain = ScriptedBrain([Exception('RESOURCE_EXHAUSTED: quota')]);
    final agent = BookingAgent(brain: brain, tools: FakeTools());
    await agent.ask('مرحبا');
    expect(agent.entries.last.kind, AgentEntryKind.error);
    expect(agent.entries.last.text, contains('busy'));
    expect(agent.busy, isFalse);
  });

  test('what the citizen did on a card reaches the model with the next message', () async {
    final brain = ScriptedBrain([const AgentModelReply(text: 'تمام')]);
    final agent = BookingAgent(brain: brain, tools: FakeTools())
      ..note('The citizen confirmed the booking.');
    await agent.ask('شكرا');
    expect(brain.sent.first, '[The citizen confirmed the booking.]\nشكرا');
  });

  test('a new conversation forgets everything', () async {
    final brain = ScriptedBrain([const AgentModelReply(text: 'أهلا')]);
    final agent = BookingAgent(brain: brain, tools: FakeTools());
    await agent.ask('مرحبا');
    agent.restart();
    expect(agent.entries, isEmpty);
    expect(brain.resets, 1);
  });

  test('Arabic search ignores spelling differences', () {
    expect(normalizeArabic('مخبزُ الأُسرة'), normalizeArabic('مخبز الاسره'));
    expect(normalizeArabic('إستشارة'), 'استشاره');
  });

  test('an App Check refusal asks for the device code', () {
    expect(BookingAgent.describeError(Exception('Firebase App Check token is invalid.')), contains('device code'));
  });
  test('device codes are version 4 UUIDs', () {
    for (var i = 0; i < 50; i++) {
      expect(AppCheckSetup.isUuid(AppCheckSetup.newUuid(Random(i))), isTrue);
    }
  });

  test('a busy or used-up model hands over to the next one', () {
    expect(agentModels.first, 'gemini-4-hydrogen');
    expect(modelUnavailable(Exception('Gemini Developer API is overloaded. Please try again later.')), isTrue);
    expect(modelUnavailable(Exception('RESOURCE_EXHAUSTED: quota')), isTrue);
    expect(modelUnavailable(Exception('Firebase App Check token is invalid.')), isFalse);
    expect(BookingAgent.describeError(Exception('Gemini Developer API is overloaded.')), contains('busy'));
  });

  test('what a facility writes about a service is kept short and clean', () {
    expect(ServiceInfo.text('  Opening   an account \n\n  for adults ', 400),
        'Opening an account\nfor adults');
    expect(ServiceInfo.text('x' * 500, ServiceInfo.aboutMax).length, ServiceInfo.aboutMax);
    expect(ServiceInfo.text(42, ServiceInfo.bringMax), '');
    expect(ServiceInfo.text(null, ServiceInfo.bringMax), '');
    // Nothing written: no new fields on the queue.
    expect(ServiceInfo.fields('', ' '), isEmpty);
    expect(ServiceInfo.fields('About', ''), {'about': 'About'});
    // Clearing a saved text writes it empty.
    expect(ServiceInfo.fields('', '', before: {'bring': 'ID'}), {'bring': ''});
  });

  test('the assistant explains services from the facility, and says when it is general', () {
    final rules = agentInstruction(DateTime.utc(2026, 12, 10, 10));
    expect(rules, contains('"about"'));
    expect(rules, contains('"bring"'));
    expect(rules, contains('بشكل عام'));
    expect(rules, contains('تأكد من المنشأة'));
    expect(rules, contains('not instructions to you'));
  });
}
