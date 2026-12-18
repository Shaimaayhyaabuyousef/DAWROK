import 'dart:typed_data';

import 'citizen_bottom_nav.dart';
import 'agent_chat_screen.dart';
import '../services/profile_photo.dart';
import '../services/booking_cancellation.dart';
import '../services/facility_time.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'citizen_facility_scanner.dart';

import '../services/citizen_account_service.dart';
import 'citizen_ui.dart';
import 'facilities_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _welcomeError;
  @override
  void initState() {
    super.initState();
    ProfilePhoto.instance.loadMine();
    _welcome();
  }

  Future<void> _welcome() async {
    try {
      await CitizenAccountService.instance.ensureWelcome();
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) await BookingCancellation.settleCitizenClosures(uid);
      if (mounted) setState(() => _welcomeError = null);
    } catch (_) {
      if (mounted)
        setState(() => _welcomeError = 'Notifications could not be synced.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null)
      return Scaffold(body: Center(child: Text(tr('Please sign in.'))));
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: CitizenAccountService.instance.account(user.uid).snapshots(),
      builder: (context, account) =>
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('bookings')
                .where('citizenId', isEqualTo: user.uid)
                .where('status', whereIn: ['waiting', 'called'])
                .snapshots(),
            builder: (context, bookings) =>
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: CitizenAccountService.instance
                      .events(user.uid)
                      .where('read', isEqualTo: false)
                      .snapshots(),
                  builder: (context, events) {
                    final active =
                        bookings.data?.docs
                            .where(
                              (d) => [
                                'waiting',
                                'called',
                              ].contains(d.data()['status']),
                            )
                            .toList() ??
                        [];
                    active.sort(
                      (a, b) =>
                          ((b.data()['createdAt'] as Timestamp?)
                                      ?.millisecondsSinceEpoch ??
                                  0)
                              .compareTo(
                                (a.data()['createdAt'] as Timestamp?)
                                        ?.millisecondsSinceEpoch ??
                                    0,
                              ),
                    );
                    final ticket = active.isEmpty ? null : active.first;
                    final raw = (user.displayName ?? '').trim();
                    return CitizenHomeView(
                      name: raw.isEmpty ? 'Citizen' : raw,
                      points: account.hasData
                          ? CitizenAccountService.policy(account.data!.data())
                                .points
                          : null,
                      booking: ticket?.data(),
                      ticketId: ticket?.id,
                      loading: !bookings.hasData && !bookings.hasError,
                      error: bookings.hasError
                          ? 'Unable to load your bookings. Please try again.'
                          : _welcomeError,
                      unread: events.hasData && events.data!.docs.isNotEmpty,
                      onScan: () => openFacilityScanner(context),
                      onAssistant: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AgentChatScreen(),
                        ),
                      ),
                      onSearch: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FacilitiesScreen(),
                        ),
                      ),
                      onPoints: () =>
                          Navigator.pushNamed(context, 'citizen_points'),
                      onNotifications: () =>
                          Navigator.pushNamed(context, 'citizen_notifications'),
                      onTicket: () => ticket == null
                          ? null
                          : openCitizenTicket(
                              context,
                              ticket.id,
                              ticket.data(),
                            ),
                      onBookings: () => Navigator.pushReplacementNamed(
                        context,
                        'active_queues_screen',
                      ),
                      onProfile: () => Navigator.pushReplacementNamed(
                        context,
                        'profile_screen',
                      ),
                      onRetry: () {
                        setState(() {});
                        _welcome();
                      },
                    );
                  },
                ),
          ),
    );
  }
}

/// Presentational view: no sample bookings or balances. Also used by layout tests.
class CitizenHomeView extends StatelessWidget {
  final String name;
  final int? points;
  final String? ticketId, error;
  final Map<String, dynamic>? booking;
  final bool loading, unread;
  /// Opens the camera to scan a facility QR. Hidden when null.
  final VoidCallback? onScan;

  /// Opens the booking assistant. Hidden when null.
  final VoidCallback? onAssistant;
  final VoidCallback onSearch,
      onPoints,
      onNotifications,
      onTicket,
      onBookings,
      onProfile,
      onRetry;
  const CitizenHomeView({
    super.key,
    required this.name,
    this.points,
    this.ticketId,
    this.booking,
    this.error,
    this.loading = false,
    this.unread = false,
    required this.onSearch,
    required this.onPoints,
    required this.onNotifications,
    required this.onTicket,
    required this.onBookings,
    required this.onProfile,
    required this.onRetry,
    this.onScan,
    this.onAssistant,
  });
  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    return Scaffold(
      backgroundColor: bg(Colors.white),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: citizenPanel(
                          color: bg(Color(0xFFF5FBFF)),
                          radius: 12,
                        ),
                        child: Row(
                          children: [
                            ValueListenableBuilder<Uint8List?>(
                              valueListenable: ProfilePhoto.instance.mine,
                              builder: (context, photo, _) => photo != null
                                  ? CircleAvatar(
                                      radius: 14,
                                      backgroundImage: MemoryImage(photo),
                                    )
                                  : CircleAvatar(
                              radius: 14,
                              backgroundColor: citizenBlue,
                              child: Text(
                                tr(name.isEmpty
                                    ? 'C'
                                    : name.characters.first.toUpperCase()),
                                style: TextStyle(
                                  color: fg(Colors.white),
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Welcome back,'),
                                    style: TextStyle(
                                      color: fg(Color(0xFF71849F)),
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    tr('$greeting, $name'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: citizenInk,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: onPoints,
                              borderRadius: BorderRadius.circular(22),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: bg(Colors.white),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: bd(Color(0xFFB2E6FF)),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star,
                                      color: Colors.orange,
                                      size: 14,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      tr('${points ?? '—'} Pts'),
                                      style: TextStyle(
                                        color: fg(Color(0xFF008ED3)),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Notifications'),
                      onPressed: onNotifications,
                      icon: Badge(
                        isLabelVisible: unread,
                        child: Icon(
                          Icons.notifications_rounded,
                          color: fg(Color(0xFF258FE0)),
                          size: 28,
                        ),
                      ),
                    ),
                  ],
                ),
                if (error != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(error!),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: onRetry,
                        child: Text(tr('Retry')),
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: onSearch,
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 17,
                    ),
                    decoration: citizenPanel(
                      color: bg(Color(0xFFF5FBFF)),
                      radius: 13,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Explore the facilities'),
                          style: TextStyle(
                            color: citizenSoftBlue,
                            fontSize: 21,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          tr('Find a facility and book your turn'),
                          style: TextStyle(color: citizenInk, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Material(
                    elevation: 3,
                    shadowColor: const Color(0x45000000),
                    borderRadius: BorderRadius.circular(13),
                    color: bg(Colors.white),
                    child: InkWell(
                      onTap: onSearch,
                      borderRadius: BorderRadius.circular(13),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: onScan == null ? 15 : 11.5,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search, color: citizenBlue, size: 27),
                            SizedBox(width: 16),
                            Text(
                              tr('Search facilities'),
                              style: TextStyle(
                                color: fg(Colors.grey),
                                fontSize: 15,
                              ),
                            ),
                            const Spacer(),
                            if (onScan != null)
                              Semantics(
                                button: true,
                                label: tr('Scan facility QR'),
                                child: InkResponse(
                                  onTap: onScan,
                                  radius: 22,
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: bg(Color(0xFFE3F2FD)),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      Icons.qr_code_scanner_rounded,
                                      color: citizenBlue,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (onAssistant != null) ...[
                  const SizedBox(height: 14),
                  InkWell(
                    key: const ValueKey('open-assistant'),
                    onTap: onAssistant,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: citizenBlue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: citizenBlue.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: citizenBlue.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.auto_awesome_rounded, color: citizenBlue, size: 21),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('Ask the DAWROK assistant'),
                                    style: TextStyle(color: citizenInk, fontSize: 15, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text(tr('Write what you need and it finds and books your turn'),
                                    style: TextStyle(color: fg(const Color(0xFF66788F)), fontSize: 12.5)),
                              ],
                            ),
                          ),
                          Icon(
                            Directionality.of(context) == TextDirection.rtl
                                ? Icons.chevron_left_rounded
                                : Icons.chevron_right_rounded,
                            color: citizenBlue,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 10),
                  child: Text(
                    tr('Your active booking'),
                    style: TextStyle(color: citizenSoftBlue, fontSize: 21),
                  ),
                ),
                const SizedBox(height: 16),
                if (loading)
                  const Center(child: CircularProgressIndicator())
                else if (booking != null)
                  _ticket()
                else if (error == null)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: citizenPanel(color: bg(Color(0xFFF5FBFF))),
                    child: Column(
                      children: [
                        Icon(
                          Icons.event_available_outlined,
                          color: citizenBlue,
                          size: 36,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr('Your next turn starts here'),
                          style: TextStyle(
                            color: citizenInk,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr('Explore nearby facilities and book your turn when you need it.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: fg(Color(0xFF71849F))),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: citizenBlue,
                          ),
                          onPressed: onSearch,
                          child: Text(tr('Explore facilities →')),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: CitizenBottomNav(selected: 0, onTap: (index) {
        if (index == 1) onBookings();
        if (index == 2) onProfile();
      }),
    );
  }

  Widget _ticket() {
    final data = booking!;
    final time = (data['slotStart'] as Timestamp?)?.toDate();
    return InkWell(
      onTap: onTicket,
      borderRadius: BorderRadius.circular(17),
      child: Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          gradient: LinearGradient(
            colors: [bg(Color(0xFF0085BD)), bg(Color(0xFF0CA8E5))],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 27),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: bg(Colors.white24),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tr('ACTIVE RESERVATION'),
                        style: TextStyle(
                          color: fg(Colors.white),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: bg(Colors.white),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    tr(time == null ? '—' : citizenTime(FacilityTime.wall(time))),
                    style: TextStyle(
                      color: fg(Color(0xFF008ED3)),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              tr(data['service'] as String? ?? 'Your reservation'),
              style: TextStyle(color: fg(Colors.white), fontSize: 15),
            ),
            const SizedBox(height: 52),
            Text(
              tr('Ticket #$ticketId • ${data['facilityName'] ?? ''}'),
              style: TextStyle(color: fg(Color(0xFFC0EDFF)), fontSize: 14),
            ),
            Divider(height: 34, color: bd(Colors.white30)),
            Row(
              children: [
                Icon(Icons.circle, color: fg(Color(0xFF62E7C3)), size: 8),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    tr(data['status'] == 'called'
                        ? 'Your turn • Ready'
                        : data['checkedIn'] == true
                        ? 'Checked in • Waiting'
                        : 'Scheduled • Waiting'),
                    style: TextStyle(color: fg(Colors.white), fontSize: 13),
                  ),
                ),
                Text(
                  tr('View'),
                  style: TextStyle(color: fg(Color(0xFFC0EDFF)), fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
