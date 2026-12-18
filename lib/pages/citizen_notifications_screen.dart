import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/citizen_account_service.dart';
import 'citizen_ui.dart';
import 'notification_tile.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
class CitizenNotificationsScreen extends StatefulWidget {
  const CitizenNotificationsScreen({super.key});

  @override
  State<CitizenNotificationsScreen> createState() => _NotificationsState();

  static Future<void> _open(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> event,
  ) async {
    final d = event.data();
    final type = d['type'];
    try {
      if (d['read'] != true) await event.reference.update({'read': true});
      if (!context.mounted) return;
      if (type == 'booking') {
        final ticket = await FirebaseFirestore.instance
            .collection('bookings')
            .doc(d['bookingId'] as String)
            .get();
        if (context.mounted && ticket.exists) {
          await openCitizenTicket(context, ticket.id, ticket.data()!);
        }
      } else if (type == 'welcome') {
        Navigator.pushNamed(context, 'facilities_screen');
      } else {
        Navigator.pushNamed(context, 'citizen_points');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Unable to open this update. Please try again.')),
        ));
      }
    }
  }

  static Future<void> _readAll(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    final batch = FirebaseFirestore.instance.batch();
    var any = false;
    for (final e in docs) {
      if (e.data()['read'] != true) {
        batch.update(e.reference, {'read': true});
        any = true;
      }
    }
    if (any) await batch.commit();
  }

  Widget _tile(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> event,
  ) => _NotificationsState._tileOf(context, event);
}

class _NotificationsState extends State<CitizenNotificationsScreen> {
  // The newest 20 updates; "Show more" reads 20 more.
  static const _page = 20;
  int _limit = _page;
  final _uid = FirebaseAuth.instance.currentUser?.uid;
  late Stream<QuerySnapshot<Map<String, dynamic>>>? _stream = _query();

  Stream<QuerySnapshot<Map<String, dynamic>>>? _query() => _uid == null
      ? null
      : CitizenAccountService.instance
          .events(_uid)
          .orderBy('createdAt', descending: true)
          .limit(_limit)
          .snapshots();

  void _more() => setState(() {
        _limit += _page;
        _stream = _query();
      });

  @override
  Widget build(BuildContext context) {
    final uid = _uid;
    final stream = _stream;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        final unread = docs.where((e) => e.data()['read'] != true).length;
        return Scaffold(
          backgroundColor: bg(Colors.white),
          appBar: AppBar(
            backgroundColor: bg(Colors.white),
            title: Text(tr('Notifications'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            actions: [
              if (unread > 0)
                TextButton(
                  onPressed: () => CitizenNotificationsScreen._readAll(docs),
                  child: Text(tr('Mark all as read')),
                ),
            ],
          ),
          body: uid == null
              ? Center(child: Text(tr('Please sign in.')))
              : snapshot.hasError
              ? Center(
                  child: Text(tr('Unable to load notifications. Please try again.')),
                )
              : !snapshot.hasData
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: docs.isEmpty
                        ? const NotificationsEmpty()
                        : ListView(
                            padding: const EdgeInsets.only(bottom: 24),
                            children: [
                              ...sectionedNotifications(
                                docs,
                                (e) => (e.data()['createdAt'] as Timestamp?)?.toDate(),
                                (event) => widget._tile(context, event),
                              ),
                              if (docs.length >= _limit)
                                Center(
                                  child: TextButton(
                                    onPressed: _more,
                                    child: Text(tr('Show more')),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
        );
      },
    );
  }

  static Widget _tileOf(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> event,
  ) {
    final d = event.data();
    final type = d['type'];
    final positive = type == 'served';
    final absent = type == 'absent' || type == 'late_cancelled';
    final color = positive
        ? ac(const Color(0xFF08B990))
        : absent
        ? Colors.orange
        : citizenBlue;
    final title = switch (type) {
      'welcome' => 'Welcome to DAWROK!',
      'service_cancelled' => 'The facility cancelled service today',
      'admin_cancelled' => 'DAWROK cancelled your booking',
      'cancelled' => 'Booking cancelled',
      'expired' => 'Service hours ended before your turn',
      'late_cancelled' => '2 commitment points deducted',
      'booking' => 'Your booking is confirmed',
      'served' => '+5 commitment points added',
      'absent' => '5 commitment points deducted',
      _ => 'Account update',
    };
    final body = switch (type) {
      'welcome' => 'Your account was created successfully. Explore facilities and book your first turn.',
      'admin_cancelled' => '${tr('Reason: ${d['message'] ?? ''}')} ${tr(d['delta'] == 100 ? 'No points were deducted, and 100 points were returned.' : 'No points were deducted.')}',
      'service_cancelled' || 'cancelled' => d['delta'] == 100 ? 'Your ticket was cancelled and 100 points were returned.' : 'Your ticket was cancelled without an absence penalty.',
      'booking' =>
        d['delta'] == -100
            ? 'Your reward booking was confirmed. 100 points were redeemed.'
            : 'Your ticket is ready. View your booking details.',
      'expired' => d['delta'] == 100
          ? 'Your ticket was closed without penalty and 100 points were returned.'
          : 'Your ticket was closed without penalty. You can book again.',
      'late_cancelled' => 'You cancelled less than 15 minutes before your arrival time.',
      'served' => 'Thank you for attending your turn. Your points balance has been updated.',
      'absent' => 'Your turn was marked as missed. Check your points balance and booking eligibility.',
      _ =>
        d['message'] as String? ??
            'Your account status has been updated.',
    };
    return NotificationTile(
      key: ValueKey(event.id),
      icon: switch (type) {
        'served' => Icons.verified_outlined,
        'absent' || 'late_cancelled' => Icons.schedule_rounded,
        'booking' => Icons.confirmation_number_outlined,
        'welcome' => Icons.waving_hand_outlined,
        'cancelled' || 'service_cancelled' || 'admin_cancelled' || 'expired' => Icons.event_busy_outlined,
        _ => Icons.notifications_none_rounded,
      },
      color: color,
      title: title,
      body: body,
      at: (d['createdAt'] as Timestamp?)?.toDate(),
      unread: d['read'] != true,
      onTap: () => CitizenNotificationsScreen._open(context, event),
    );
  }
}
