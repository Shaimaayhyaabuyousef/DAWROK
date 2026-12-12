import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:first_project/pages/id_card_camera_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('the photo is cropped to the card frame shown on the preview', () {
    // A portrait photo the same shape as the preview, with a red card
    // exactly where the frame is drawn.
    final photo = img.Image(width: 1080, height: 1920);
    img.fill(photo, color: img.ColorRgb8(255, 255, 255));
    final frame = cardFrame(const Size(1080, 1920));
    img.fillRect(photo,
        x1: frame.left.round(), y1: frame.top.round(),
        x2: frame.right.round(), y2: frame.bottom.round(),
        color: img.ColorRgb8(220, 30, 30));
    final out = img.decodeJpg(cropToCardFrame((
      bytes: Uint8List.fromList(img.encodeJpg(photo)),
      previewAspect: 1080 / 1920,
    )))!;
    final aspect = out.width / out.height;
    expect(aspect, greaterThan(1.4));
    expect(aspect, lessThan(1.75));
    final centre = out.getPixel(out.width ~/ 2, out.height ~/ 2);
    expect(centre.r, greaterThan(180));
    expect(centre.g, lessThan(80));
  });
}
