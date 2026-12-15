import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'local_card_check.dart' show cardDigits;

/// Finds nine-digit ID numbers in text read by Google ML Kit (on the device).
///
/// ML Kit reads Latin script and digits, not Arabic, so it is used for the
/// ID number only; the Arabic wording of the card is checked by Tesseract.
/// Each printed line is read on its own: digits from separate lines (dates,
/// other fields) are never joined into a number.
Set<String> nineDigitNumbers(Iterable<String> lines) {
  final found = <String>{};
  for (final line in lines) {
    final text = cardDigits(line);
    for (final m in RegExp(r'[0-9]+(?:[ \t-]+[0-9]+)*').allMatches(text)) {
      final digits = m[0]!.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length == 9) found.add(digits);
    }
  }
  return found;
}

Iterable<String> recognizedLines(RecognizedText text) sync* {
  for (final block in text.blocks) {
    for (final line in block.lines) {
      yield line.text;
    }
  }
}

/// Reads the single nine-digit number on a photo file, or null when there is
/// none or more than one.
Future<String?> readCardNumberFromFile(String path) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final text = await recognizer
        .processImage(InputImage.fromFilePath(path))
        .timeout(const Duration(seconds: 12));
    final numbers = nineDigitNumbers(recognizedLines(text));
    return numbers.length == 1 ? numbers.single : null;
  } catch (_) {
    return null;
  } finally {
    await recognizer.close();
  }
}
