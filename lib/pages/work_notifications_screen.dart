import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/server_clock.dart';
import '../services/work_notifications.dart';
import 'notification_tile.dart';

IconData _icon(WorkNoticeKind k) => switch (k) {
  WorkNoticeKind.booked => Icons.confirmation_number_outlined,
  WorkNoticeKind.cancelled || WorkNoticeKind.adminCancelled => Icons.event_busy_outlined,
  WorkNoticeKind.lateCancelled => Icons.running_with_errors_rounded,
  WorkNoticeKind.postponed => Icons.update_rounded,
  WorkNoticeKind.absent => Icons.person_off_outlined,
  WorkNoticeKind.ended => Icons.nightlight_outlined,
  WorkNoticeKind.full => Icons.groups_rounded,
  WorkNoticeKind.topupApproved => Icons.account_balance_wallet_outlined,
  WorkNoticeKind.topupRejected => Icons.money_off_csred_outlined,
  WorkNoticeKind.creditLow => Icons.battery_alert_outlined,
  WorkNoticeKind.creditEmpty => Icons.block_outlined,
};

Color _color(WorkNoticeKind k) => switch (k) {
  WorkNoticeKind.booked => ac(const Color(0xFF2196F3)),
  WorkNoticeKind.cancelled || WorkNoticeKind.ended || WorkNoticeKind.adminCancelled => fg(const Color(0xFF64748B)),
  WorkNoticeKind.lateCancelled ||
  WorkNoticeKind.absent ||
  WorkNoticeKind.postponed => fg(const Color(0xFFE48A00)),
  WorkNoticeKind.full => fg(const Color(0xFF7A5AF8)),
  WorkNoticeKind.topupApproved => fg(const Color(0xFF009B72)),
  WorkNoticeKind.creditLow => fg(const Color(0xFFE48A00)),
  WorkNoticeKind.topupRejected || WorkNoticeKind.creditEmpty => fg(const Color(0xFFC62828)),
};

/// Notifications of a facility (all its services) or of a staff member
/// (their own service when [queueId] is given).
class WorkNotificationsScreen extends StatefulWidget {
  const WorkNotificationsScreen({
    super.key,
    required this.facilityId,
    this.queueId,
    this.owner = false,
  });
  final String facilityId;
  final String? queueId;
  final bool owner;

  @override
  State<WorkNotificationsScreen> createState() =>
      _WorkNotificationsScreenState();
}

class _WorkNotificationsScreenState extends State<WorkNotificationsScreen> {
  late final _stream = WorkNotifications.watch(widget.facilityId,
      queueId: widget.queueId, owner: widget.owner);

  /// Unread marks stay as they were when the screen opened.
  DateTime? _seenBefore;

  @override
  void initState() {
    super.initState();
    WorkNotifications.loadSeen().then((_) {
      if (!mounted) return;
      setState(() => _seenBefore = WorkNotifications.seen.value);
      WorkNotifications.markSeen(ServerClock.estimate);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        backgroundColor: bg(Colors.white),
        title: Text(
          tr('Notifications'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
      ),
      body: StreamBuilder<List<WorkNotice>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(tr('Unable to load notifications. Please try again.')),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data!;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: items.isEmpty
                  ? const NotificationsEmpty()
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: sectionedNotifications<WorkNotice>(
                        items,
                        (n) => n.at,
                        (n) => NotificationTile(
                          key: ValueKey(n.id),
                          icon: _icon(n.kind),
                          color: _color(n.kind),
                          title: n.title,
                          body: n.body,
                          at: n.at,
                          unread: _seenBefore != null &&
                              n.at.isAfter(_seenBefore!),
                        ),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Bell for the facility and staff home screens.
class WorkNotificationBell extends StatefulWidget {
  const WorkNotificationBell({
    super.key,
    required this.facilityId,
    this.queueId,
    this.color,
    this.owner = false,
  });
  final String facilityId;
  final String? queueId;
  final Color? color;
  final bool owner;

  @override
  State<WorkNotificationBell> createState() => _WorkNotificationBellState();
}

class _WorkNotificationBellState extends State<WorkNotificationBell> {
  late Stream<List<WorkNotice>> _stream = _watch();

  Stream<List<WorkNotice>> _watch() => WorkNotifications.watch(
      widget.facilityId,
      queueId: widget.queueId,
      owner: widget.owner);

  @override
  void initState() {
    super.initState();
    WorkNotifications.loadSeen();
  }

  @override
  void didUpdateWidget(WorkNotificationBell old) {
    super.didUpdateWidget(old);
    if (old.facilityId != widget.facilityId || old.queueId != widget.queueId) {
      _stream = _watch();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DateTime?>(
      valueListenable: WorkNotifications.seen,
      builder: (context, seen, _) => StreamBuilder<List<WorkNotice>>(
        stream: _stream,
        builder: (context, snap) {
          final unread = seen == null
              ? 0
              : (snap.data ?? const []).where((n) => n.at.isAfter(seen)).length;
          return NotificationBell(
            unread: unread,
            color: widget.color,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => WorkNotificationsScreen(
                  facilityId: widget.facilityId,
                  queueId: widget.queueId,
                  owner: widget.owner,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
