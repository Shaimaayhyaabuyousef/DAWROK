import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'phone_login.dart';

/// How verification codes reach the citizen's phone.
enum SmsMode {
  /// The app makes the code and shows it as a message inside the app,
  /// marked as a simulation. Nothing is sent and nothing costs money.
  simulated,

  /// Firebase Authentication sends a real SMS and the number is linked to
  /// the account at sign-up. Needs the Blaze plan (paid SMS), the Phone
  /// provider (already on) and the app's SHA keys in Firebase.
  firebase,
}

/// The one switch for going live with SMS.
class SmsConfig {
  SmsConfig._();
  static const SmsMode mode = SmsMode.simulated;

  static const codeLength = 6;
  static const lifetime = Duration(minutes: 5);
  static const resendAfter = Duration(seconds: 60);
  static const maxTries = 5;
}

/// A reason a code was not sent or not accepted, ready to show.
class SmsProblem implements Exception {
  const SmsProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A message as the phone would show it.
class SmsMessage {
  const SmsMessage(this.to, this.text, this.code, this.at);
  final String to;
  final String text;
  final String code;
  final DateTime at;
}

/// One verification of one mobile number.
abstract class SmsCheck {
  /// The number as the citizen typed it, normalised (059…).
  String get phone;

  /// When a new code may be asked for; null before the first.
  DateTime? get resendAt;

  /// Sends a code, or a new one.
  Future<void> send();

  /// Accepts the code or throws [SmsProblem].
  Future<void> verify(String code);

  static SmsCheck forPhone(String phone) => switch (SmsConfig.mode) {
        SmsMode.simulated => SimulatedSmsCheck(phone),
        SmsMode.firebase => FirebaseSmsCheck(phone),
      };

  /// +970 form for SMS.
  static String international(String phone) => '+970${localMobile(phone)!.substring(1)}';

  /// 059 123 4567, for reading.
  static String spaced(String phone) {
    final p = localMobile(phone) ?? phone;
    return p.length == 10 ? '${p.substring(0, 3)} ${p.substring(3, 6)} ${p.substring(6)}' : p;
  }
}

/// The code is made here and shown inside the app as a simulated message.
class SimulatedSmsCheck implements SmsCheck {
  SimulatedSmsCheck(String phone, {Random? random, DateTime Function()? clock})
      : phone = localMobile(phone) ?? phone,
        _random = random ?? Random.secure(),
        _now = clock ?? DateTime.now;

  @override
  final String phone;
  final Random _random;
  final DateTime Function() _now;

  /// The last message "received" by the phone.
  final inbox = ValueNotifier<SmsMessage?>(null);

  String? _code;
  DateTime? _expires;
  int _tries = 0;
  bool _done = false;

  @override
  DateTime? resendAt;

  bool get verified => _done;

  @override
  Future<void> send() async {
    final now = _now();
    if (resendAt != null && now.isBefore(resendAt!)) {
      throw const SmsProblem('Wait a moment before asking for a new code.');
    }
    final code = List.generate(SmsConfig.codeLength, (_) => _random.nextInt(10)).join();
    _code = code;
    _expires = now.add(SmsConfig.lifetime);
    _tries = 0;
    _done = false;
    resendAt = now.add(SmsConfig.resendAfter);
    inbox.value = SmsMessage(
      phone,
      'DAWROK: your verification code is $code. It expires in 5 minutes. Do not share it.',
      code,
      now,
    );
  }

  @override
  Future<void> verify(String code) async {
    final typed = code.trim();
    if (_code == null) throw const SmsProblem('Ask for a code first.');
    if (_done) return;
    if (_now().isAfter(_expires!)) {
      throw const SmsProblem('The code has expired. Ask for a new one.');
    }
    if (_tries >= SmsConfig.maxTries) {
      throw const SmsProblem('Too many wrong tries. Ask for a new code.');
    }
    if (!RegExp('^[0-9]{${SmsConfig.codeLength}}\$').hasMatch(typed)) {
      throw const SmsProblem('Enter the 6-digit code.');
    }
    _tries++;
    if (typed != _code) throw const SmsProblem('The code is not correct.');
    _done = true;
  }
}

/// A real SMS from Firebase Authentication. The code is checked when the
/// account is created: [PhoneProof] links the number to it (see
/// CitizenSignupService.complete), so a wrong code stops the sign-up there.
class FirebaseSmsCheck implements SmsCheck {
  FirebaseSmsCheck(String phone) : phone = localMobile(phone) ?? phone;

  @override
  final String phone;
  String? _verificationId;
  int? _resendToken;
  PhoneAuthCredential? _instant;

  @override
  DateTime? resendAt;

  @override
  Future<void> send() async {
    if (resendAt != null && DateTime.now().isBefore(resendAt!)) {
      throw const SmsProblem('Wait a moment before asking for a new code.');
    }
    final sent = Completer<void>();
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: SmsCheck.international(phone),
      forceResendingToken: _resendToken,
      timeout: SmsConfig.resendAfter,
      // Android may read the SMS by itself.
      verificationCompleted: (credential) {
        _instant = credential;
        if (!sent.isCompleted) sent.complete();
      },
      verificationFailed: (e) {
        if (!sent.isCompleted) {
          sent.completeError(SmsProblem(switch (e.code) {
            'invalid-phone-number' => 'This mobile number cannot receive SMS.',
            'too-many-requests' || 'quota-exceeded' => 'Too many codes were sent. Try again later.',
            'network-request-failed' => 'Cannot reach the server right now. Check the connection and try again.',
            _ => 'The code was not sent. Try again later.',
          }));
        }
      },
      codeSent: (id, token) {
        _verificationId = id;
        _resendToken = token;
        if (!sent.isCompleted) sent.complete();
      },
      codeAutoRetrievalTimeout: (id) => _verificationId ??= id,
    );
    await sent.future;
    resendAt = DateTime.now().add(SmsConfig.resendAfter);
  }

  @override
  Future<void> verify(String code) async {
    if (_instant != null) {
      PhoneProof.keep(phone, _instant!);
      return;
    }
    final id = _verificationId;
    if (id == null) throw const SmsProblem('Ask for a code first.');
    final typed = code.trim();
    if (!RegExp('^[0-9]{${SmsConfig.codeLength}}\$').hasMatch(typed)) {
      throw const SmsProblem('Enter the 6-digit code.');
    }
    PhoneProof.keep(phone, PhoneAuthProvider.credential(verificationId: id, smsCode: typed));
  }
}

/// The real SMS credential kept until the account exists, then linked to it.
/// Empty in simulated mode.
class PhoneProof {
  PhoneProof._();
  static String? _phone;
  static PhoneAuthCredential? _credential;

  static void keep(String phone, PhoneAuthCredential credential) {
    _phone = localMobile(phone);
    _credential = credential;
  }

  /// The credential for this number, once.
  static PhoneAuthCredential? take(String phone) {
    final c = _phone != null && _phone == localMobile(phone) ? _credential : null;
    _phone = null;
    _credential = null;
    return c;
  }

  /// Why linking the number failed, ready to show.
  static String problem(FirebaseAuthException e) => switch (e.code) {
        'invalid-verification-code' => 'The verification code is not correct. Go back and ask for a new one.',
        'session-expired' => 'The code has expired. Go back and ask for a new one.',
        'credential-already-in-use' || 'provider-already-linked' || 'account-exists-with-different-credential' =>
          'This mobile number is already linked to another account.',
        _ => 'The mobile number could not be confirmed. Try again.',
      };
}
