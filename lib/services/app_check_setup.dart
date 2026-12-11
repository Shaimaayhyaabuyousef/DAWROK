import 'dart:math';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Firebase now requires App Check for the booking assistant's model calls.
///
/// The app is not published on Google Play yet, so Play Integrity cannot
/// vouch for it. Until then each install proves itself with a debug code that
/// the project owner adds once under App Check > Apps > Manage debug tokens.
/// A shared code can be given at build time with
/// `--dart-define=APPCHECK_DEBUG_TOKEN=<uuid>`.
class AppCheckSetup {
  static const _key = 'app_check_device_code';
  static const _fixed = String.fromEnvironment('APPCHECK_DEBUG_TOKEN');

  /// This device's code, once [activate] has run.
  static String? deviceCode;

  static Future<void> activate() async {
    if (kIsWeb) return;
    try {
      final code = _fixed.isNotEmpty ? _fixed : await _localCode();
      deviceCode = code;
      await FirebaseAppCheck.instance.activate(
        providerAndroid: AndroidDebugProvider(debugToken: code),
        providerApple: AppleDebugProvider(debugToken: code),
      );
    } catch (e) {
      debugPrint('DAWROK App Check: $e');
    }
  }

  /// The same proof for a second Firebase app on this device, such as the
  /// one that creates a branch manager's login.
  static Future<void> activateFor(FirebaseApp app) async {
    if (kIsWeb || deviceCode == null) return;
    try {
      await FirebaseAppCheck.instanceFor(app: app).activate(
        providerAndroid: AndroidDebugProvider(debugToken: deviceCode!),
        providerApple: AppleDebugProvider(debugToken: deviceCode!),
      );
    } catch (e) {
      debugPrint('DAWROK App Check (second app): $e');
    }
  }

  static Future<String> _localCode() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved != null && isUuid(saved)) return saved;
    final code = newUuid(Random.secure());
    await prefs.setString(_key, code);
    return code;
  }

  /// A random version 4 UUID, the format the Firebase console accepts.
  static String newUuid(Random r) {
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  static bool isUuid(String s) => RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
      .hasMatch(s);
}
