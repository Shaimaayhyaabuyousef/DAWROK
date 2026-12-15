import 'package:url_launcher/url_launcher.dart';

/// WhatsApp and phone links to DAWROK support, from the numbers the
/// administrator sets in billing settings.
class SupportContact {
  SupportContact._();

  /// International digits for a number written as 059…, +970…, 00970…
  /// Palestinian mobiles (05x, ten digits) take the 970 country code.
  static String digits(String number) {
    var d = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.length == 10 && d.startsWith('05')) d = '970${d.substring(1)}';
    return d;
  }

  static Uri? whatsapp(String number, {String text = ''}) {
    final d = digits(number);
    if (d.length < 8) return null;
    return Uri.https('wa.me', '/$d', text.isEmpty ? null : {'text': text});
  }

  static Uri? call(String number) {
    final d = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (d.replaceAll('+', '').length < 7) return null;
    return Uri(scheme: 'tel', path: d);
  }

  /// Opens the link in WhatsApp or the dialer; false when nothing opened.
  static Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
