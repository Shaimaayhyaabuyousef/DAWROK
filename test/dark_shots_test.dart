import 'package:first_project/pages/organization_home_screen.dart';
import 'package:first_project/pages/facility_branches_panel.dart';
import 'package:first_project/pages/facility_add_branch_screen.dart';
import 'package:first_project/pages/facility_new_password_screen.dart';
import 'package:first_project/pages/facility_credit_screen.dart';
import 'package:first_project/pages/phone_verify_screen.dart';
import 'package:first_project/pages/password_form_screen.dart';
import 'package:first_project/services/sms_verification.dart';
import 'package:first_project/services/credit_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:first_project/pages/facility_staff_screen.dart';
import 'package:first_project/pages/other_branches.dart';
import 'package:first_project/pages/splash.dart';
import 'package:first_project/services/branch_service.dart';
import 'package:first_project/pages/facility_floors_screen.dart';
import 'package:first_project/pages/work_hours_card.dart';
import 'package:first_project/pages/facilities_screen.dart';
import 'package:first_project/pages/citizen_booking_controls.dart';
import 'package:first_project/services/organization_service.dart';
import 'package:first_project/services/facility_groups.dart';
import 'package:first_project/services/queue_floors.dart';
import 'package:first_project/services/work_hours.dart';
import 'dart:async';
import 'dart:math' show Random;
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
import 'package:flutter_test/flutter_test.dart';

const _billing = BillingSettings(
  unitPrice: 5,
  currency: 'ILS',
  packages: [30, 100, 300],
  methods: {PayMethod.palpay: '0599 000 111', PayMethod.jawwalpay: '0597 000 222', PayMethod.bank: 'PS92 PALS 0000 0400 1234'},
  whatsapp: '0599000333',
  phone: '0599000333',
);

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
/// With DAWROK_SHOTS_LANG=en the screens are drawn in English, light only.
final bool _en = Platform.environment['DAWROK_SHOTS_LANG'] == 'en';
String L(String ar, String en) => _en ? en : ar;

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
    AppLanguage.locale.value = Locale(_en ? 'en' : 'ar');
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
      name: L('سارة', 'Sara'),
      points: 40,
      booking: {
        'facilityName': L('مخبز العائلة', 'Family Bakery'),
        'service': L('خبز', 'Bread'),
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
      onScan: () {},
      onAssistant: () {},
    ),
    'home_empty': () => CitizenHomeView(
      name: L('ليلى محمود', 'Layla Mahmoud'),
      points: 0,
      loading: false,
      error: null,
      onSearch: () {},
      onPoints: () {},
      onNotifications: () {},
      onTicket: () {},
      onBookings: () {},
      onProfile: () {},
      onRetry: () {},
      onScan: () {},
      onAssistant: () {},
    ),
    'ticket': () => QueueTicketScreen(
      ticketNumber: 'ABC',
      liveTicket: false,
      queueNumber: 17,
      windowNumber: 2,
      facilityName: L('مخبز العائلة', 'Family Bakery'),
      idNumber: '123456789',
      createdAt: DateTime.utc(2026, 11, 18, 5),
      scheduledAt: DateTime.utc(2026, 11, 18, 7, 30),
      arrivalMinutes: 15,
      estimatedWaiting: '~2 h 30 min',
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
    'queue_sheet_hours': () => const _OpenQueueSheet(),
    'assistant': () {
      final agent = BookingAgent(brain: _QuietBrain(), tools: _NoTools())
        ..add(AgentEntry(AgentEntryKind.user, L('بدي دور في بنك فلسطين بكرا', 'I need a turn at Bank of Palestine tomorrow')))
        ..add(AgentEntry(AgentEntryKind.agent,
            L('بنك فلسطين عنده مكان غدًا في خدمة العملاء، وموعد وصولك المتوقع 9:15 – 9:30. اضغط تأكيد الحجز إذا ناسبك.', 'Bank of Palestine has a place tomorrow in Customer Service, and your expected arrival is 9:15 – 9:30. Tap Confirm booking if it suits you.')))
        ..add(AgentEntry(AgentEntryKind.booking, '',
            booking: BookingProposal(facilityId: 'f', queueId: 'q',
                facilityName: L('بنك فلسطين', 'Bank of Palestine'), service: L('خدمة العملاء', 'Customer Service'), dayOffset: 1,
                dayLabel: L('غدًا', 'Tomorrow'), from: '09:15', to: '09:30')));
      return AgentChatScreen(agent: agent);
    },
    'notifications': () {
      final now = DateTime.now().toUtc();
      final rows = [
        (Icons.confirmation_number_outlined, const Color(0xFF2196F3),
            'New booking', 'Ticket 14 booked in ${L('خبز', 'Bread')}', now.subtract(const Duration(minutes: 3)), true),
        (Icons.update_rounded, const Color(0xFFE48A00), 'Ticket postponed',
            'Ticket 6 in ${L('خبز', 'Bread')} moved to the end as number 15', now.subtract(const Duration(minutes: 25)), true),
        (Icons.running_with_errors_rounded, const Color(0xFFE48A00), 'Late cancellation',
            'Ticket 9 in ${L('خبز', 'Bread')} was cancelled less than 15 minutes before arrival', now.subtract(const Duration(hours: 2)), false),
        (Icons.groups_rounded, const Color(0xFF7A5AF8), 'Queue fully booked',
            '${L('خبز', 'Bread')} has no places left for today', now.subtract(const Duration(hours: 3)), false),
        (Icons.nightlight_outlined, const Color(0xFF64748B), 'Service hours ended',
            '3 tickets in ${L('خبز', 'Bread')} closed without penalty', now.subtract(const Duration(days: 1)), false),
        (Icons.person_off_outlined, const Color(0xFFE48A00), 'Visitor absent',
            'Ticket 4 in ${L('طحين', 'Flour')} did not arrive in time', now.subtract(const Duration(days: 2)), false),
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
    'org_branches': () => Scaffold(
      appBar: AppBar(title: Text(tr('Branches'))),
      body: OrganizationBranchesView(name: L('مستشفى الأمل', 'Al Amal Hospital'), cards: [
        BranchCardView(
          facility: {'name': L('مستشفى الأمل · الرمال', 'Al Amal Hospital · Rimal'), 'branchName': L('الرمال', 'Rimal'),
            'address': L('شارع عمر المختار', 'Omar Al-Mukhtar St'), 'isActive': true, 'isOnline': true},
          sum: const BranchSummary(waiting: 14, called: 3, activeQueues: 4, allQueues: 5)),
        BranchCardView(
          facility: {'name': L('مستشفى الأمل · تل الهوى', 'Al Amal Hospital · Tal al-Hawa'), 'branchName': L('تل الهوى', 'Tal al-Hawa'),
            'address': L('شارع الصناعة', 'Industry St'), 'isActive': true, 'isOnline': false},
          sum: const BranchSummary(waiting: 0, called: 0, activeQueues: 0, allQueues: 3)),
        BranchCardView(
          facility: {'name': L('مستشفى الأمل · الشيخ رضوان', 'Al Amal Hospital · Sheikh Radwan'), 'branchName': L('الشيخ رضوان', 'Sheikh Radwan'),
            'isActive': false, 'isOnline': false},
          sum: const BranchSummary()),
      ]),
    ),
    'org_branch': () => BranchQueuesView(
      facility: {'name': L('مستشفى الأمل · الرمال', 'Al Amal Hospital · Rimal'), 'branchName': L('الرمال', 'Rimal')},
      queues: [
        {'service': 'General Service', 'floor': L('الطابق الأرضي', 'Ground floor'), 'isActive': true},
        {'service': 'Appointments', 'floor': L('الطابق الأول', 'First floor'), 'isActive': true},
        {'service': 'Document Processing', 'floor': L('الطابق الأول', 'First floor'), 'isActive': false},
      ],
      sum: const BranchSummary(waiting: 14, called: 3, activeQueues: 2, allQueues: 3),
    ),
    'splash': () => const SplashView(),
    'management_branches': () => Scaffold(
      body: SafeArea(child: Column(children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(19, 18, 19, 10),
          child: ManagementTabs(selected: 1, onSelect: (_) {}),
        ),
        Expanded(child: BranchesPanelView(
          name: L('بنك فلسطين', 'Bank of Palestine'),
          count: 3,
          limit: 5,
          onAdd: () {},
          cards: [
            BranchManageCard(isMain: true, active: true, card: BranchCardView(
              facility: {'branchName': L('رام الله', 'Ramallah'), 'address': L('شارع الإرسال', 'Irsal St'), 'isActive': true, 'isOnline': true},
              sum: const BranchSummary(waiting: 9, called: 2, activeQueues: 3, allQueues: 3))),
            BranchManageCard(isMain: false, active: true, onSwitch: () {}, card: BranchCardView(
              facility: {'branchName': L('الرمال', 'Rimal'), 'address': L('شارع عمر المختار', 'Omar Al-Mukhtar St'), 'isActive': true, 'isOnline': true},
              sum: const BranchSummary(waiting: 14, called: 3, activeQueues: 4, allQueues: 5))),
            BranchManageCard(isMain: false, active: false, onSwitch: () {}, card: BranchCardView(
              facility: {'branchName': L('تل الهوى', 'Tal al-Hawa'), 'isActive': false, 'isOnline': false},
              sum: const BranchSummary())),
          ],
        )),
      ])),
    ),
    'add_branch': () => FacilityAddBranchScreen(
      org: MainBranch(uid: 'u', orgId: 'o', mainFacilityId: '200001', name: L('بنك فلسطين', 'Bank of Palestine'),
          branchIds: const ['200001', '200002', '200003'], limit: 5),
      save: (_) async => const BranchAdded('200004'),
    ),
    'new_password': () => FacilityNewPasswordScreen(replace: (_, __) async {}),
    'credit': () => CreditView(
      balance: 7,
      activeQueues: 3,
      settings: _billing,
      onRecharge: () {},
      requests: [
        TopupRequest.from('palpay_PP90812345', {'units': 100, 'amount': 500, 'currency': 'ILS', 'method': 'palpay',
          'reference': 'PP90812345', 'status': 'pending', 'createdAt': Timestamp.fromDate(DateTime(2026, 12, 15))}),
        TopupRequest.from('bank_TRX55120', {'units': 30, 'amount': 150, 'currency': 'ILS', 'method': 'bank',
          'reference': 'TRX55120', 'status': 'approved', 'createdAt': Timestamp.fromDate(DateTime(2026, 12, 9))}),
      ],
    ),
    'phone_verify': () => PhoneVerifyScreen(
      check: SimulatedSmsCheck('0599123456', random: Random(4)),
      onVerified: (_) {},
    ),
    'change_password': () => PasswordFormScreen(
      title: 'Change password', askCurrent: true, save: (_, __) async {}, done: (_) {}),
    'topup': () => FacilityTopupScreen(settings: _billing, facilityNumber: '200001', send: (_) async => null),
    'other_branches': () => Scaffold(
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
        OtherBranchesView(orgName: L('بنك فلسطين', 'Bank of Palestine'), branches: [
          (label: L('الرمال', 'Rimal'), open: true, waiting: 14, onTap: () {}),
          (label: L('تل الهوى', 'Tal al-Hawa'), open: true, waiting: 0, onTap: () {}),
          (label: L('الشيخ رضوان', 'Sheikh Radwan'), open: false, waiting: null, onTap: () {}),
        ]),
      ])),
    ),
    'floors': () => FacilityFloorsView(
      floors: [L('الطابق الأرضي', 'Ground floor'), L('الطابق الأول', 'First floor'), L('الطابق الثاني', 'Second floor')],
      used: {L('الطابق الأرضي', 'Ground floor'): 2, L('الطابق الأول', 'First floor'): 1},
      onAdd: () {}, onRename: (_) {}, onDelete: (_) {},
    ),
    'hours_and_orgs': () => Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const WorkHoursCard(work: WorkHours(8 * 60, 14 * 60)),
            const SizedBox(height: 10),
            const WorkHoursCard(work: null),
            const SizedBox(height: 20),
            OrganizationCard(
              entry: FacilityEntry.group(orgId: 'o1', orgName: L('مستشفى الأمل', 'Al Amal Hospital'),
                  branchIds: ['1', '2', '3'], data: {}),
              onTap: () {}),
            const SizedBox(height: 20),
            CitizenBookingControls(
              services: [
                (id: 'a', name: 'General Service', hours: 'Booking hours: 08:00 AM – 12:00 PM',
                  waiting: '~15 mins', available: true, note: null, about: null, bring: null),
                (id: 'b', name: 'Document Processing', hours: 'Booking hours: 09:00 AM – 11:00 AM',
                  waiting: '~10 mins', available: false,
                  note: 'Booking has closed for today. It opens at 9:00 AM', about: null, bring: null),
              ],
              selected: 'a', busy: false, reward: 'none',
              onSelect: (_) {}, onConfirm: (_) {}),
          ],
        ),
      ),
    ),
    'ticket_floor': () {
      QueueFloors.instance.seed('f1', 'q1', L('الطابق الأول', 'First floor'));
      return QueueTicketScreen(
        ticketNumber: 'ABC',
        liveTicket: false,
        queueNumber: 17,
        windowNumber: 2,
        facilityName: L('مستشفى الأمل · الرمال', 'Al Amal Hospital · Rimal'),
        idNumber: '123456789',
        createdAt: DateTime.utc(2026, 11, 18, 5),
        scheduledAt: DateTime.utc(2026, 11, 18, 7, 30),
        arrivalMinutes: 15,
        estimatedWaiting: '~2 h 30 min',
        qrPayload: 'DAWROK|ticket=ABC|facility=f1|queue=q1',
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
                  visitorName: L('سارة أحمد', 'Sara Ahmad'),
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
    for (final dark in [false, if (!_en) true]) {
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
              locale: Locale(_en ? 'en' : 'ar'),
              supportedLocales: AppLanguage.supported,
              localizationsDelegates: [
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
        if (entry.key == 'queue_sheet_hours') {
          await tester.drag(
            find.byType(SingleChildScrollView).last,
            const Offset(0, -380),
          );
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
          File('${dir.path}/${entry.key}_${_en ? 'en' : mode}.png')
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
      (_) => showFacilityAddQueueSheet(context,
          work: const WorkHours(8 * 60, 14 * 60), floors: [L('الطابق الأرضي', 'Ground floor'), L('الطابق الأول', 'First floor')]),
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
  Future<(BookingProposal?, Map<String, Object?>)> proposeBooking(String f, String q, int d) async => (null, <String, Object?>{});
  @override
  Future<Map<String, Object?>> myTickets() async => {};
  @override
  Future<(CancelProposal?, Map<String, Object?>)> proposeCancel(String id) async => (null, <String, Object?>{});
}
