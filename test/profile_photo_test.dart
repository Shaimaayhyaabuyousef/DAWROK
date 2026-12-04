import 'dart:math';
import 'dart:typed_data';

import 'package:first_project/services/profile_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('profile photo becomes a small square JPEG', () {
    final random = Random(7);
    final source = img.Image(width: 1600, height: 900);
    for (final p in source) {
      p
        ..r = random.nextInt(256)
        ..g = random.nextInt(256)
        ..b = random.nextInt(256);
    }
    final out = compressProfilePhoto(
      Uint8List.fromList(img.encodePng(source)),
    );
    expect(out.length, lessThanOrEqualTo(maxProfilePhotoBytes));
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, decoded.height);
    expect(decoded.width, lessThanOrEqualTo(360));
    expect(decoded.exif.isEmpty, isTrue);
  });

  test('small photos keep their size and stay square', () {
    final source = img.Image(width: 200, height: 120)
      ..clear(img.ColorRgb8(30, 140, 230));
    final decoded = img.decodeJpg(
      compressProfilePhoto(Uint8List.fromList(img.encodeJpg(source))),
    )!;
    expect(decoded.width, 120);
    expect(decoded.height, 120);
  });

  test('non-images are refused', () {
    expect(
      () => compressProfilePhoto(Uint8List.fromList([1, 2, 3])),
      throwsStateError,
    );
  });
}
