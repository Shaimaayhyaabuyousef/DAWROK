import 'package:first_project/services/card_number_reader.dart';
import 'package:first_project/services/local_card_check.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dawrok/id_reader');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('nine-digit numbers are read per line, never joined across lines', () {
    expect(nineDigitNumbers(['ID 123 456 789', 'Born 12/04/1999']), {'123456789'});
    expect(nineDigitNumbers(['12345', '6789']), isEmpty);
    expect(nineDigitNumbers(['١٢٣٤٥٦٧٨٩']), {'123456789'});
  });

  test('if the Arabic reader fails, the ML Kit number still decides', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'read_failed'));
    final image = Uint8List(4);
    expect(await readLocalCard(image, '123456789', mlNumber: '123456789'), CardCheck.match);
    expect(await readLocalCard(image, '123456789', mlNumber: '123456788'), CardCheck.different);
    expect(await readLocalCard(image, '123456789'), CardCheck.unreadable);
  });

  test('a slow Arabic reader does not keep the user waiting', () async {
    messenger.setMockMethodCallHandler(channel, (_) => Future.delayed(const Duration(seconds: 5), () => null));
    final result = await readLocalCard(Uint8List(4), '123456789',
        mlNumber: '123456789', limit: const Duration(milliseconds: 100));
    expect(result, CardCheck.match);
  });

  test('ML Kit settles a misread Tesseract number on a recognised card', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => {
      'aspect': 1.6,
      'lines': [
        {'text': 'السلطة الفلسطينية', 'y': 0.1},
        {'text': 'بطاقة هوية', 'y': 0.2},
        {'text': 'رقم الهوية 128456789', 'y': 0.35},
        {'text': 'الاسم الشخصي', 'y': 0.5},
        {'text': 'تاريخ الميلاد', 'y': 0.7},
      ],
    });
    expect(await readLocalCard(Uint8List(4), '123456789', mlNumber: '123456789'), CardCheck.match);
  });
}
