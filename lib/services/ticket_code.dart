import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The short code printed on each ticket, which the citizen reads out or
/// shows when the QR cannot be scanned. It comes from the ticket's id, so the
/// ticket, its saved copy and the counter all work it out alike, offline too,
/// and only someone holding the ticket knows it. The turn number is public
/// (it is called aloud), so it never checks a ticket in on its own.
class TicketCode {
  /// Letters and digits that cannot be mistaken for one another when read
  /// aloud or typed: no 0/O, 1/I/L, 2/Z, 5/S, 8/B.
  static const alphabet = '346789ACDEFGHJKMNPRTUVWXY';
  static const length = 4;

  /// The code of the ticket whose id is [ticketId].
  static String of(String ticketId) {
    final bytes = sha256.convert(utf8.encode('dawrok-ticket|$ticketId')).bytes;
    var n = (bytes[0] << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3]) & 0x7fffffff;
    final out = StringBuffer();
    for (var i = 0; i < length; i++) {
      out.write(alphabet[n % alphabet.length]);
      n ~/= alphabet.length;
    }
    return out.toString();
  }

  /// What the employee typed, as a code: spaces and a leading # dropped,
  /// letters capitalised, Arabic-Indic digits read as digits.
  static String normalize(String raw) {
    const arabic = '٠١٢٣٤٥٦٧٨٩', persian = '۰۱۲۳۴۵۶۷۸۹';
    final b = StringBuffer();
    for (final ch in raw.trim().replaceFirst(RegExp(r'^#'), '').split('')) {
      final a = arabic.indexOf(ch), p = persian.indexOf(ch);
      if (a >= 0) {
        b.write(a);
      } else if (p >= 0) {
        b.write(p);
      } else if (ch.trim().isNotEmpty && ch != '-') {
        b.write(ch.toUpperCase());
      }
    }
    return b.toString();
  }

  /// Whether [text] has the shape of a ticket code.
  static bool looksLikeCode(String text) =>
      text.length == length && text.split('').every(alphabet.contains);

  /// The ticket id inside a ticket's QR text, if any.
  static String? idInQr(String qrPayload) =>
      RegExp(r'(?:^|\|)ticket=([^|]+)').firstMatch(qrPayload)?.group(1);
}
