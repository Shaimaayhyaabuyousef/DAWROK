import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// A facility's credit, kept in `credits/{facilityId}`.
///
/// One unit opens one queue for one day, for up to [ticketsPerUnit] tickets;
/// each further [ticketsPerUnit] tickets that day take another unit. A queue
/// that is stopped, or gets no bookings, takes nothing. The booking that
/// opens the day pays the unit in the same transaction (the rules check it).
/// With no units left, new days cannot open; tickets already booked stay.
class Credit {
  Credit._();

  static const ticketsPerUnit = 150;

  /// Whether the next booking, after [reserved] earlier ones that day,
  /// must take a unit. Bookings of a day are numbered and never reused.
  static bool due(int reserved) => reserved % ticketsPerUnit == 0;

  /// Roughly how many days the balance lasts with [activeQueues] open.
  static int daysLeft(int balance, int activeQueues) =>
      activeQueues < 1 ? balance : balance ~/ activeQueues;

  /// Balance at or under this is low: about three days for the open queues.
  static int lowAt(int activeQueues) => (activeQueues < 1 ? 1 : activeQueues) * 3;

  static String symbol(String currency) => switch (currency) {
        'ILS' => '₪',
        'USD' => r'$',
        'JOD' => 'JD',
        _ => currency,
      };

  static String money(num amount, String currency) {
    final text = amount == amount.roundToDouble()
        ? amount.toInt().toString()
        : amount.toStringAsFixed(2);
    return '$text ${symbol(currency)}';
  }

  /// The code a facility writes in the transfer note.
  static String transferCode(String facilityNumber) => 'DWK-$facilityNumber';

  /// Transaction numbers as the rules keep them: letters and digits, upper
  /// case, dashes kept, spaces dropped. Arabic digits become Latin.
  static String reference(String raw) {
    const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
    final b = StringBuffer();
    for (final ch in raw.trim().split('')) {
      final a = arabic.indexOf(ch), p = persian.indexOf(ch);
      if (a >= 0) {
        b.write(a);
      } else if (p >= 0) {
        b.write(p);
      } else if (ch.trim().isNotEmpty) {
        b.write(ch.toUpperCase());
      }
    }
    return b.toString();
  }

  static bool validReference(String ref) =>
      RegExp(r'^[A-Z0-9-]{4,40}$').hasMatch(ref);
}

/// Ways to pay that the administrator can turn on.
enum PayMethod {
  palpay('PalPay'),
  jawwalpay('Jawwal Pay'),
  bank('Bank transfer');

  const PayMethod(this.label);
  final String label;

  static PayMethod? byName(String name) {
    for (final m in values) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// Prices and payment details, set by the administrator in `billing/settings`.
class BillingSettings {
  final num unitPrice;
  final String currency;
  final List<int> packages;

  /// Account to pay into for each method that is on (number, IBAN…).
  final Map<PayMethod, String> methods;
  final String whatsapp;
  final String phone;

  const BillingSettings({
    required this.unitPrice,
    required this.currency,
    required this.packages,
    required this.methods,
    this.whatsapp = '',
    this.phone = '',
  });

  /// Null when the settings are missing or not usable for a recharge.
  static BillingSettings? from(Map<String, dynamic>? d) {
    if (d == null) return null;
    final price = d['unitPrice'];
    final packs = <int>[
      for (final p in (d['packages'] as List?) ?? const [])
        if (p is int && p > 0) p,
    ]..sort();
    final raw = (d['methods'] as Map?) ?? const {};
    final methods = <PayMethod, String>{
      for (final m in PayMethod.values)
        if (raw[m.name] is String && (raw[m.name] as String).trim().isNotEmpty)
          m: (raw[m.name] as String).trim(),
    };
    return BillingSettings(
      unitPrice: price is num && price > 0 ? price : 0,
      currency: d['currency'] is String ? d['currency'] as String : 'ILS',
      packages: packs,
      methods: methods,
      whatsapp: (d['whatsapp'] as String?)?.trim() ?? '',
      phone: (d['phone'] as String?)?.trim() ?? '',
    );
  }

  bool get canRecharge => unitPrice > 0 && packages.isNotEmpty && methods.isNotEmpty;

  num price(int units) => units * unitPrice;
}

enum TopupStatus { pending, approved, rejected }

/// A facility's request for credit after paying by transfer.
class TopupRequest {
  final String id;
  final int units;
  final num amount;
  final String currency;
  final PayMethod? method;
  final String reference;
  final TopupStatus status;
  final String reason;
  final DateTime? createdAt;
  final DateTime? decidedAt;

  const TopupRequest({
    required this.id,
    required this.units,
    required this.amount,
    required this.currency,
    required this.method,
    required this.reference,
    required this.status,
    this.reason = '',
    this.createdAt,
    this.decidedAt,
  });

  static TopupRequest from(String id, Map<String, dynamic> d) {
    DateTime? time(Object? v) => v is Timestamp ? v.toDate() : null;
    return TopupRequest(
      id: id,
      units: (d['units'] as num?)?.toInt() ?? 0,
      amount: (d['amount'] as num?) ?? 0,
      currency: d['currency'] as String? ?? 'ILS',
      method: PayMethod.byName(d['method'] as String? ?? ''),
      reference: d['reference'] as String? ?? '',
      status: switch (d['status']) {
        'approved' => TopupStatus.approved,
        'rejected' => TopupStatus.rejected,
        _ => TopupStatus.pending,
      },
      reason: d['reason'] as String? ?? '',
      createdAt: time(d['createdAt']),
      decidedAt: time(d['decidedAt']),
    );
  }

  /// Newest first; requests still being written have no time yet and go first.
  static int newestFirst(TopupRequest a, TopupRequest b) {
    final x = a.createdAt, y = b.createdAt;
    if (x == null && y == null) return 0;
    if (x == null) return -1;
    if (y == null) return 1;
    return y.compareTo(x);
  }
}

/// What a facility fills in after paying.
class TopupDraft {
  final int units;
  final PayMethod method;
  final String reference;
  final String payer;

  const TopupDraft({
    required this.units,
    required this.method,
    required this.reference,
    required this.payer,
  });
}

/// The first problem with a draft, or null.
String? topupProblem(TopupDraft d, BillingSettings s) {
  if (!s.packages.contains(d.units)) return 'Choose a package.';
  if (!s.methods.containsKey(d.method)) return 'Choose how you paid.';
  if (!Credit.validReference(Credit.reference(d.reference))) {
    return 'Enter the transaction number as it appears in the payment app (4 to 40 letters or digits).';
  }
  final payer = d.payer.trim();
  if (payer.isEmpty) return 'Enter the name or number you paid from.';
  if (payer.length > 80) return 'The payer name is too long.';
  return null;
}

class CreditService {
  CreditService._();
  static final instance = CreditService._();

  FirebaseFirestore get db => FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> credit(String facilityId) =>
      db.collection('credits').doc(facilityId);

  /// Units left; 0 when the facility has none yet.
  Stream<int> balance(String facilityId) => credit(facilityId)
      .snapshots()
      .map((s) => (s.data()?['balance'] as num?)?.toInt() ?? 0);

  Stream<BillingSettings?> settings() => db
      .collection('billing')
      .doc('settings')
      .snapshots()
      .map((s) => BillingSettings.from(s.data()));

  Stream<List<TopupRequest>> requests(String facilityId) => db
      .collection('credit_requests')
      .where('facilityId', isEqualTo: facilityId)
      .snapshots()
      .map((q) => [for (final d in q.docs) TopupRequest.from(d.id, d.data())]
        ..sort(TopupRequest.newestFirst));

  /// Number of queues taking bookings now, for the days estimate.
  Stream<int> activeQueues(String facilityId) => db
      .collection('facilities')
      .doc(facilityId)
      .collection('queues')
      .snapshots()
      .map((q) => q.docs
          .where((d) => d.data()['isActive'] == true && d.data()['archived'] != true)
          .length);

  /// Sends the request. The id is the method and the transaction number, so
  /// the same transfer cannot be sent twice, by this facility or another.
  Future<String> request({
    required String facilityId,
    required String facilityName,
    required TopupDraft draft,
    required BillingSettings settings,
  }) async {
    final problem = topupProblem(draft, settings);
    if (problem != null) throw StateError(problem);
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Please sign in.');
    final ref = Credit.reference(draft.reference);
    final id = '${draft.method.name}_$ref';
    try {
      await db.collection('credit_requests').doc(id).set({
        'facilityId': facilityId,
        'facilityName': facilityName,
        'units': draft.units,
        'amount': settings.price(draft.units),
        'currency': settings.currency,
        'method': draft.method.name,
        'reference': ref,
        'payer': draft.payer.trim(),
        'status': 'pending',
        'uid': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw StateError(
            'The request was not sent. This transaction number may have been sent before, or the prices changed. Check it and try again.');
      }
      rethrow;
    }
    return id;
  }
}
