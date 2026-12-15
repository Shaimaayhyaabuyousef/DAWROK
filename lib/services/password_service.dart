import 'package:firebase_auth/firebase_auth.dart';

import 'sms_verification.dart';

const passwordMin = 8;

/// The first problem with a new password, or null.
String? newPasswordProblem(String next, String again, {String? current}) {
  if (current != null && current.isEmpty) return 'Enter your current password.';
  if (next.length < passwordMin) return 'Password must be at least 8 characters long.';
  if (next != again) return 'Passwords do not match.';
  if (current != null && next == current) return 'Choose a password different from the current one.';
  return null;
}

/// Changing a password: from the settings with the current one, or after a
/// forgotten password once the number is confirmed by a real SMS code.
class PasswordService {
  PasswordService._();

  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static bool get signedInWithPassword =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  /// Signed in: confirm the current password, then set the new one.
  static Future<void> change({required String current, required String next}) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) throw StateError('Please sign in.');
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: email, password: current));
    } on FirebaseAuthException catch (e) {
      throw StateError(switch (e.code) {
        'wrong-password' || 'invalid-credential' || 'invalid-login-credentials' => 'The current password is not correct.',
        _ => _problem(e),
      });
    }
    await _set(user, next);
  }

  /// Forgotten password, real SMS only: sign in with the confirmed number.
  /// A number that no account uses is refused, and nothing is left behind.
  static Future<void> signInWithCode(String phone) async {
    final credential = PhoneProof.take(phone);
    if (credential == null) throw StateError('Confirm your number first.');
    final UserCredential result;
    try {
      result = await _auth.signInWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      throw StateError(PhoneProof.problem(e));
    }
    final user = result.user;
    final hasPassword = user?.providerData.any((p) => p.providerId == 'password') ?? false;
    if (result.additionalUserInfo?.isNewUser == true || !hasPassword) {
      try {
        await user?.delete();
      } catch (_) {}
      await _auth.signOut();
      throw StateError('No account uses this mobile number. Contact DAWROK support.');
    }
  }

  /// After [signInWithCode]: the new password, then sign in again with it.
  static Future<void> resetTo(String next) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Confirm your number first.');
    await _set(user, next);
    await _auth.signOut();
  }

  static Future<void> _set(User user, String next) async {
    try {
      await user.updatePassword(next);
    } on FirebaseAuthException catch (e) {
      throw StateError(_problem(e));
    }
  }

  static String _problem(FirebaseAuthException e) => switch (e.code) {
        'weak-password' => 'Password must be at least 8 characters long.',
        'too-many-requests' => 'Too many attempts. Wait a little and try again.',
        'network-request-failed' => 'Cannot reach the server right now. Check the connection and try again.',
        'requires-recent-login' => 'Sign in again, then change the password.',
        _ => 'The password was not changed. Try again.',
      };
}
