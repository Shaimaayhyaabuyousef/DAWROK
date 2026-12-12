import 'dart:async';

import 'package:flutter/foundation.dart';

/// One tool call the model asked for.
class AgentCall {
  final String name;
  final Map<String, Object?> args;
  final String? id;
  const AgentCall(this.name, this.args, {this.id});
}

/// What the app sends back for one tool call.
class AgentToolResult {
  final String name;
  final Map<String, Object?> response;
  final String? id;
  const AgentToolResult(this.name, this.response, {this.id});
}

/// One answer of the model: tool calls to run, or text for the citizen.
class AgentModelReply {
  final List<AgentCall> calls;
  final String? text;
  const AgentModelReply({this.calls = const [], this.text});
}

/// The language model behind the assistant. Gemini in the app; a script in
/// tests. It only decides: the app runs every tool.
abstract class AgentBrain {
  /// Sends the citizen's message, or the results of the last tool calls.
  Future<AgentModelReply> send({String? text, List<AgentToolResult>? results});

  /// Forgets the conversation.
  void reset();
}

/// A booking the assistant proposes. Only the citizen's tap books it.
class BookingProposal {
  final String facilityId, queueId, facilityName, service;
  final int dayOffset;
  final String dayLabel, from, to;
  final bool moved;
  const BookingProposal({
    required this.facilityId,
    required this.queueId,
    required this.facilityName,
    required this.service,
    required this.dayOffset,
    required this.dayLabel,
    required this.from,
    required this.to,
    this.moved = false,
  });
}

/// A cancellation the assistant proposes. Only the citizen's tap cancels.
class CancelProposal {
  final String ticketId, facilityName, time;
  final bool late, paid;
  const CancelProposal({
    required this.ticketId,
    required this.facilityName,
    required this.time,
    this.late = false,
    this.paid = false,
  });
}

/// The app's side of the tools: real data, real rules.
abstract class AgentTools {
  Future<Map<String, Object?>> searchFacilities(String? query);
  Future<Map<String, Object?>> checkAvailability(
    String facilityId,
    String queueId,
    int dayOffset,
  );

  /// Same check as [checkAvailability], ready to show as a card.
  Future<(BookingProposal?, Map<String, Object?>)> proposeBooking(
    String facilityId,
    String queueId,
    int dayOffset,
  );
  Future<Map<String, Object?>> myTickets();
  Future<(CancelProposal?, Map<String, Object?>)> proposeCancel(String ticketId);
}

enum AgentEntryKind { user, agent, booking, cancel, done, error }

/// One row of the conversation as the screen shows it.
class AgentEntry {
  final AgentEntryKind kind;
  final String text;
  final BookingProposal? booking;
  final CancelProposal? cancel;

  /// For [AgentEntryKind.done]: the ticket that was booked, to open it.
  final String? ticketId;

  /// A card stops offering its buttons once used.
  bool used;

  /// For errors while testing (debug builds): what actually failed.
  final String? detail;

  AgentEntry(
    this.kind,
    this.text, {
    this.booking,
    this.cancel,
    this.detail,
    this.ticketId,
    this.used = false,
  });
}

/// The conversation with the booking assistant: sends the citizen's words to
/// the model, runs the tools it asks for, and keeps what the screen shows.
class BookingAgent extends ChangeNotifier {
  BookingAgent({required this.brain, required this.tools});

  final AgentBrain brain;
  final AgentTools tools;

  /// A single message may need a few tool rounds; more means something is off.
  static const maxRounds = 6;
  static const maxLength = 500;

  final List<AgentEntry> entries = [];
  bool busy = false;

  /// Told to the model with the next message (what the citizen did on a card).
  final List<String> _notes = [];

  void note(String text) => _notes.add(text);

  void add(AgentEntry entry) {
    entries.add(entry);
    notifyListeners();
  }

  void restart() {
    brain.reset();
    entries.clear();
    _notes.clear();
    busy = false;
    notifyListeners();
  }

  Future<void> ask(String words) async {
    final text = words.trim();
    if (text.isEmpty || busy) return;
    final clipped = text.length > maxLength ? text.substring(0, maxLength) : text;
    entries.add(AgentEntry(AgentEntryKind.user, clipped));
    busy = true;
    notifyListeners();
    final message = _notes.isEmpty
        ? clipped
        : '${_notes.map((n) => '[$n]').join('\n')}\n$clipped';
    _notes.clear();
    _cards.clear();
    try {
      var reply = await brain.send(text: message);
      var rounds = 0;
      while (reply.calls.isNotEmpty && rounds < maxRounds) {
        rounds++;
        final results = <AgentToolResult>[];
        for (final call in reply.calls) {
          results.add(AgentToolResult(call.name, await _run(call), id: call.id));
        }
        reply = await brain.send(results: results);
      }
      final answer = reply.text?.trim() ?? '';
      // The words lead and the cards they talk about follow.
      if (answer.isNotEmpty) entries.add(AgentEntry(AgentEntryKind.agent, answer));
      entries.addAll(_cards);
      if (answer.isEmpty && _cards.isEmpty) {
        entries.add(AgentEntry(AgentEntryKind.error,
            'Sorry, I could not finish this. Please try again in other words.'));
      }
    } catch (e) {
      debugPrint('Assistant failed: $e');
      entries.addAll(_cards);
      debugPrint('DAWROK assistant error: $e');
      entries.add(AgentEntry(AgentEntryKind.error, describeError(e),
          detail: kDebugMode ? '$e' : null));
    } finally {
      _cards.clear();
      busy = false;
      notifyListeners();
    }
  }

  /// Cards made by tools during the current message.
  final List<AgentEntry> _cards = [];

  Future<Map<String, Object?>> _run(AgentCall call) async {
    try {
      String str(String k) => (call.args[k] ?? '').toString().trim();
      int day() {
        final v = call.args['dayOffset'];
        final n = v is num ? v.toInt() : int.tryParse('$v') ?? 0;
        return n.clamp(0, 7);
      }

      switch (call.name) {
        case 'searchFacilities':
          final q = str('query');
          return await tools.searchFacilities(q.isEmpty ? null : q);
        case 'checkAvailability':
          return await tools.checkAvailability(
              str('facilityId'), str('queueId'), day());
        case 'proposeBooking':
          final (card, result) = await tools.proposeBooking(
              str('facilityId'), str('queueId'), day());
          if (card != null) {
            // One proposal at a time: a newer one replaces the last.
            _cards.removeWhere((e) => e.kind == AgentEntryKind.booking);
            _cards.add(AgentEntry(AgentEntryKind.booking, '', booking: card));
          }
          return result;
        case 'myTickets':
          return await tools.myTickets();
        case 'proposeCancel':
          final (card, result) = await tools.proposeCancel(str('ticketId'));
          if (card != null) {
            _cards.removeWhere((e) => e.cancel?.ticketId == card.ticketId);
            _cards.add(AgentEntry(AgentEntryKind.cancel, '', cancel: card));
          }
          return result;
        default:
          return {'error': 'Unknown tool ${call.name}.'};
      }
    } catch (e) {
      return {'error': e.toString().replaceFirst('Bad state: ', '')};
    }
  }

  /// A message the citizen can act on, without technical details.
  /// Shown when Firebase App Check has not accepted this device yet.
  static const appCheckMessage =
      'This device is not allowed to use the assistant yet. The project owner adds the device code below in Firebase App Check.';

  static String describeError(Object e) {
    final s = e.toString().toLowerCase();
    if (s.contains('quota') || s.contains('resource_exhausted') ||
        s.contains('429') || s.contains('rate') || s.contains('overloaded') ||
        s.contains('503')) {
      return 'The assistant is busy right now. Try again in a little while, or book from the facility page.';
    }
    if (s.contains('app check') || s.contains('appcheck') ||
        s.contains('app_check') || s.contains('attestation')) {
      return appCheckMessage;
    }
    if (s.contains('api has not been used') || s.contains('not enabled') ||
        s.contains('permission_denied') || s.contains('ai logic') ||
        s.contains('api key') || s.contains('app check') ||
        s.contains('unauthenticated') || s.contains('401') || s.contains('403')) {
      return 'The assistant is not switched on yet. You can still book from the facility page.';
    }
    if (s.contains('network') || s.contains('socket') || s.contains('timeout') ||
        s.contains('unavailable') || s.contains('failed host lookup')) {
      return 'No connection. Check the internet and try again.';
    }
    return 'Something went wrong. Please try again.';
  }
}

/// Matches Arabic words however they are spelled: no diacritics, one form
/// of alef, ta marbuta as ha, alef maqsura as ya.
String normalizeArabic(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[ً-ْـ]'), '')
    .replaceAll(RegExp('[آأإ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .trim();
