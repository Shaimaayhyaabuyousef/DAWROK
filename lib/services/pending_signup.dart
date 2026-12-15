import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/citizen_registration_draft.dart';

/// Keeps the sign-up details while the citizen is on the ID card step, in
/// the phone's encrypted storage, so that if Android restarts the app (for
/// example to free memory while the camera is open) the citizen returns to
/// the card step instead of the login screen. Cleared when sign-up finishes
/// or the citizen goes back, and ignored after 30 minutes.
class PendingSignup {
  PendingSignup._();
  static final instance = PendingSignup._();

  static const _key = 'dawrok_pending_signup';
  static const _maxAge = Duration(minutes: 30);
  final _storage = const FlutterSecureStorage();

  Future<void> save(CitizenRegistrationDraft draft) async {
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'fullName': draft.fullName,
          'nationalId': draft.nationalId,
          'phone': draft.phone,
          'password': draft.password,
          'savedAt': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // Without storage the flow still works; it just cannot resume.
    }
  }

  Future<CitizenRegistrationDraft?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.fromMillisecondsSinceEpoch(data['savedAt'] as int);
      if (DateTime.now().difference(savedAt) > _maxAge) {
        await clear();
        return null;
      }
      return CitizenRegistrationDraft(
        fullName: data['fullName'] as String,
        nationalId: data['nationalId'] as String,
        phone: data['phone'] as String,
        password: data['password'] as String,
      );
    } catch (_) {
      await clear();
      return null;
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }
}
