import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/facility_time.dart';
import '../services/server_clock.dart';

Color get _ink => fg(const Color(0xFF14233A));
Color get _muted => fg(const Color(0xFF66788F));

/// "Just now", "5 min", "3 h", "Yesterday" or a date, like other apps.
String notificationAgo(DateTime at) {
  final now = ServerClock.estimate;
  final diff = now.difference(at);
  if (diff.inMinutes < 1) return tr('Just now');
  if (diff.inMinutes < 60) return tr('${diff.inMinutes} min');
  final today = _day(now), day = _day(at);
  if (day == today) return tr('${diff.inHours} h');
  if (today.difference(day).inDays == 1) return tr('Yesterday');
  return '${day.day}/${day.month}';
}

DateTime _day(DateTime t) {
  final w = FacilityTime.wall(t);
  return DateTime.utc(w.year, w.month, w.day);
}

/// Section of a notification list: Today, Yesterday or Earlier.
String notificationSection(DateTime? at) {
  if (at == null) return 'Earlier';
  final today = _day(ServerClock.estimate);
  final days = today.difference(_day(at)).inDays;
  return days <= 0 ? 'Today' : days == 1 ? 'Yesterday' : 'Earlier';
}

/// Inserts a section heading before each new section of [items].
List<Widget> sectionedNotifications<T>(
  List<T> items,
  DateTime? Function(T) at,
  Widget Function(T) tile,
) {
  final out = <Widget>[];
  String? last;
  for (final item in items) {
    final section = notificationSection(at(item));
    if (section != last) {
      out.add(NotificationSectionHeader(section, first: last == null));
      last = section;
    }
    out.add(tile(item));
  }
  return out;
}

class NotificationSectionHeader extends StatelessWidget {
  const NotificationSectionHeader(this.label, {super.key, this.first = false});
  final String label;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(20, first ? 6 : 18, 20, 6),
        child: Text(
          tr(label),
          style: TextStyle(
            color: _muted,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

/// One compact row of a notification list.
class NotificationTile extends StatelessWidget {
  const NotificationTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    required this.at,
    this.unread = false,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title, body;
  final DateTime? at;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: unread ? bg(const Color(0xFFF1F8FF)) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 11, 16, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _ink,
                              fontSize: 14.5,
                              fontWeight:
                                  unread ? FontWeight.w700 : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (at != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            notificationAgo(at!),
                            style: TextStyle(color: _muted, fontSize: 11.5),
                          ),
                        ],
                        if (unread) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: ac(const Color(0xFF2196F3)),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(body),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _muted,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty state shared by all notification lists.
class NotificationsEmpty extends StatelessWidget {
  const NotificationsEmpty({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 32),
        child: Column(
          children: [
            Icon(Icons.notifications_none_rounded, size: 44, color: _muted),
            const SizedBox(height: 10),
            Text(
              tr('No notifications yet.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: _muted, fontSize: 14),
            ),
          ],
        ),
      );
}

/// Bell with the number of unread notifications.
class NotificationBell extends StatelessWidget {
  const NotificationBell({
    super.key,
    required this.unread,
    required this.onPressed,
    this.color,
  });
  final int unread;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
        key: const ValueKey('notification-bell'),
        tooltip: tr('Notifications'),
        onPressed: onPressed,
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          backgroundColor: const Color(0xFFF04438),
          child: Icon(
            unread > 0
                ? Icons.notifications_rounded
                : Icons.notifications_none_rounded,
            color: color ?? _ink,
          ),
        ),
      );
}
