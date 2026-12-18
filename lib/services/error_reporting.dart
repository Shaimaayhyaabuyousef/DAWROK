import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Sends crashes and unexpected errors to Firebase Crashlytics, so they show
/// in the Firebase console (with an email alert for new issues) before a user
/// reports them. Phones only: Crashlytics has no web or desktop version, and
/// debug runs are not sent.
class ErrorReporting {
  ErrorReporting._();

  static bool get _on =>
      !kIsWeb &&
      !kDebugMode &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> start() async {
    if (!_on) return;
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(true);
      FlutterError.onError = crashlytics.recordFlutterFatalError;
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
    } catch (e) {
      // The app works without reporting.
      debugPrint('DAWROK error reporting: $e');
    }
  }

  /// An error the app handled but that should not happen, such as every
  /// assistant model failing.
  static void record(Object error, StackTrace stack, {String? reason}) {
    if (!_on) return;
    FirebaseCrashlytics.instance.recordError(error, stack, reason: reason);
  }
}
