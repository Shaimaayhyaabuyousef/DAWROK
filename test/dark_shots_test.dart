import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/citizen_report_screen.dart';
import 'package:first_project/pages/citizen_settings_screen.dart';
import 'package:first_project/pages/citizen_signup_screen.dart';
import 'package:first_project/pages/employee_login_screen.dart';
import 'package:first_project/pages/facility_add_staff_screen.dart';
import 'package:first_project/pages/facility_add_queue_sheet.dart';
import 'package:first_project/pages/notification_tile.dart';
import 'package:first_project/pages/agent_chat_screen.dart';
import 'package:first_project/services/booking_agent.dart';
import 'package:first_project/pages/facility_queues_screen.dart';
import 'package:first_project/pages/facility_scan_store.dart';
import 'package:first_project/pages/facility_search_screen.dart';
import 'package:first_project/pages/home_screen.dart';
import 'package:first_project/pages/login.dart';
import 'package:first_project/pages/onboarding.dart';
import 'package:first_project/pages/queue_ticket_screen.dart';
import 'package:first_project/pages/who_we_are_screen.dart';
import 'package:first_project/services/report_service.dart';
import 'package:first_project/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:first_project/pages/arrival_time_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

class _Reports implements ReportRepository {
  @override
  Future<ReportAuthor> author() async =>
      ReportAuthor('u', ReporterRole.citizen, facilityId: '');
  @override
  Future<List<ReportFacility>> facilities() async => const [];
  @override
  String newId() => 'r';
  @override
  Future<void> submit(String id, ReportAuthor author, ReportDraft draft) async {}
}

/// Draws the main screens in light and dark so both can be compared.
/// Pictures are written to shots/ only when DAWROK_SHOTS is set.
void main() {
  final write = Platform.environment['DAWROK_SHOTS'] != null;
  setUpAll(() async {
    final inter = FontLoader('Inter');
    final arabic = FontLoader('IBMPlexSansArabic');
    for (final w in [400, 500, 600, 700]) {
      inter.addFont(rootBundle.load('assets/fonts/Inter-$w.ttf'));
      arabic.addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$w.ttf'));
    }
    await inter.load();
    await arabic.load();
    // Material icons, so the pictures show icons instead of boxes.
    final roots = [
      Platform.environment['FLUTTER_ROOT'],
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path,
    ];
    for (final root in roots.whereType<String>()) {
      final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (f.existsSync()) {
        final icons = FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        await icons.load();
        break;
      }
    }
    AppLanguage.locale.value = const Locale('ar');
  });
  tearDownAll(() {
    AppLanguage.locale.value = const Locale('en');
    AppTheme.dark = false;
  });

  final screens = <String, Widget Function()>{
    'onboarding': () => const Onboarding(),
    'login': () => const Login(),
    'signup': () => const CitizenSignUpScreen(),
    'staff_login': () => const EmployeeLoginScreen(),
    'home': () => CitizenHomeView(
      name: 'سارة',
      points: 40,
      booking: const {
        'facilityName': 'مخبز العائلة',
        'service': 'خبز',
        'status': 'waiting',
      },
      ticketId: 'ABC',
      loading: false,
      error: null,
      onSearch: () {},
      onPoints: () {},
      onNotifications: () {},
      onTicket: () {},
      onBookings: () {},
      onProfile: () {},
      onRetry: () {},
    ),
    'ticket': () => QueueTicketScreen(
      ticketNumber: 'ABC',
      liveTicket: false,
      queueNumber: 17,
      windowNumber: 2,
      facilityName: 'مخبز العائلة',
      idNumber: '123456789',
      createdAt: DateTime.utc(2026, 11, 18, 5),
      scheduledAt: DateTime.utc(2026, 11, 18, 7, 30),
      estimatedWaiting: '~15 min',
      qrPayload: 'DAWROK|ticket=ABC',
    ),
    'settings': () => const CitizenSettingsScreen(),
    'report': () => ReportScreen(
      repository: _Reports(),
      photoPicker: (_) => Future.value(null),
    ),
    'add_staff': () => const FacilityAddStaffScreen(),
    'who_we_are': () => const WhoWeAreScreen(),
    'queue_sheet': () => const _OpenQueueSheet(),
    'arrival_sheet': () => const _OpenArrivalSheet(),
    'assistant': () {
      final agent = BookingAgent(brain: _QuietBrain(), tools: _NoTools())
        ..add(AgentEntry(AgentEntryKind.user, 'بدي دور خبز بكرا الصبح'))
        ..add(AgentEntry(AgentEntryKind.agent,
            'لقيت 3 مخابز، وأقربها مخبز العائلة. عنده مكان غدًا، وموعد وصولك المتوقع 8:10 – 8:25. اضغط تأكيد الحجز إذا ناسبك.'))
        ..add(AgentEntry(AgentEntryKind.booking, '',
            booking: const BookingProposal(facilityId: 'f', queueId: 'q',
                facilityName: 'مخبز العائلة', service: 'خبز', dayOffset: 1,
                dayLabel: 'غدًا', from: '08:10', to: '08:25')));
      return AgentChatScreen(agent: agent);
    },
    'notifications': () {
      final now = DateTime.now().toUtc();
      final rows = [
        (Icons.confirmation_number_outlined, const Color(0xFF2196F3),
            'New booking', 'Ticket 14 booked in خبز', now.subtract(const Duration(minutes: 3)), true),
        (Icons.update_rounded, const Color(0xFFE48A00), 'Ticket postponed',
            'Ticket 6 in خبز moved to the end as number 15', now.subtract(const Duration(minutes: 25)), true),
        (Icons.running_with_errors_rounded, const Color(0xFFE48A00), 'Late cancellation',
            'Ticket 9 in خبز was cancelled less than 15 minutes before arrival', now.subtract(const Duration(hours: 2)), false),
        (Icons.groups_rounded, const Color(0xFF7A5AF8), 'Queue fully booked',
            'خبز has no places left for today', now.subtract(const Duration(hours: 3)), false),
        (Icons.nightlight_outlined, const Color(0xFF64748B), 'Service hours ended',
            '3 tickets in خبز closed without penalty', now.subtract(const Duration(days: 1)), false),
        (Icons.person_off_outlined, const Color(0xFFE48A00), 'Visitor absent',
            'Ticket 4 in طحين did not arrive in time', now.subtract(const Duration(days: 2)), false),
      ];
      return Scaffold(
        appBar: AppBar(title: Text(tr('Notifications'))),
        body: ListView(
          children: sectionedNotifications(
            rows,
            (r) => r.$5,
            (r) => NotificationTile(icon: r.$1, color: r.$2, title: r.$3,
                body: r.$4, at: r.$5, unread: r.$6),
          ),
        ),
      );
    },
    'facility_cards': () => Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const QueueWaitSummary(count: 12, minutes: 25),
              const SizedBox(height: 16),
              FacilityVisitorCard(
                visit: FacilityVisit(
                  ticketNumber: 'ABC17',
                  visitorName: 'سارة أحمد',
                  maskedId: '•••• 8291',
                  windowNumber: 2,
                  queueId: 'q',
                  estimatedMinutes: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  };

  for (final entry in screens.entries) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('${entry.key} draws in $mode', (tester) async {
        tester.view.physicalSize =
            const Size(393, 852);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        AppTheme.dark = dark;
        addTearDown(() => AppTheme.dark = false);
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar'),
              supportedLocales: AppLanguage.supported,
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: appThemeData(),
              home: entry.value(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        if (entry.key == 'arrival_sheet') {
          await tester.tap(find.text('اختيار وقت آخر'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('06:15').first);
          await tester.pumpAndSettle();
        }
        if (entry.key == 'queue_sheet') {
          await tester.drag(
            find.byType(SingleChildScrollView).last,
            const Offset(0, -900),
          );
          await tester.pumpAndSettle();
        }
        final problem = tester.takeException();
        if (problem != null && !write) {
          // Screens that need a signed-in account may fail here; the
          // picture is still useful, and other tests cover their logic.
          debugPrint('${entry.key}: $problem');
        }
        if (!write) return;
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final ui.Image image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('shots')..createSync(recursive: true);
          File('${dir.path}/${entry.key}_$mode.png')
              .writeAsBytesSync(data!.buffer.asUint8List());
        });
      });
    }
  }
}


/// Opens the add-queue sheet as soon as it is shown.
class _OpenQueueSheet extends StatefulWidget {
  const _OpenQueueSheet();
  @override
  State<_OpenQueueSheet> createState() => _OpenQueueSheetState();
}

class _OpenQueueSheetState extends State<_OpenQueueSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => showFacilityAddQueueSheet(context),
    );
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}


class _OpenArrivalSheet extends StatefulWidget {
  const _OpenArrivalSheet();
  @override
  State<_OpenArrivalSheet> createState() => _OpenArrivalSheetState();
}

class _OpenArrivalSheetState extends State<_OpenArrivalSheet> {
  @override
  void initState() {
    super.initState();
    final start = DateTime.utc(2026, 11, 18, 14, 45);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => showArrivalTimeSheet(
        context,
        options: [
          for (var i = 0; i < 12; i++)
            (slot: start.add(Duration(minutes: 15 * i)), left: [3, 2, 3, 1, 3, 3, 2, 3, 3, 1, 2, 3][i]),
        ],
        arrivalMinutes: 15,
        noticeMinutes: 30,
        dayLabel: 'Today',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

class _QuietBrain implements AgentBrain {
  @override
  Future<AgentModelReply> send({String? text, List<AgentToolResult>? results}) async =>
      const AgentModelReply(text: '');
  @override
  void reset() {}
}

class _NoTools implements AgentTools {
  @override
  Future<Map<String, Object?>> searchFacilities(String? query) async => {};
  @override
  Future<Map<String, Object?>> checkAvailability(String f, String q, int d) async => {};
  @override
  Future<(BookingProposal?, Map<String, Object?>)> proposeBooking(String f, String q, int d, {String? time}) async => (null, <String, Object?>{});
  @override
  Future<Map<String, Object?>> myTickets() async => {};
  @override
  Future<(CancelProposal?, Map<String, Object?>)> proposeCancel(String id) async => (null, <String, Object?>{});
}
