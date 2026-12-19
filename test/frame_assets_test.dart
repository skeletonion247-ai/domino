import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:domino/services/frame_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every catalog frame is a transparent overlay, not a boxed image',
    () async {
      for (final frame in kFrames) {
        final data = await rootBundle.load(frame.asset);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final image = (await codec.getNextFrame()).image;
        final pixels = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        expect(pixels, isNotNull, reason: frame.name);
        final bytes = pixels!.buffer.asUint8List();

        int alphaAt(int x, int y) => bytes[(y * image.width + x) * 4 + 3];

        expect(
          alphaAt(0, 0),
          0,
          reason: '${frame.name}: top-left must be clear',
        );
        expect(
          alphaAt(image.width - 1, 0),
          0,
          reason: '${frame.name}: top-right must be clear',
        );
        expect(
          alphaAt(0, image.height - 1),
          0,
          reason: '${frame.name}: bottom-left must be clear',
        );
        expect(
          alphaAt(image.width - 1, image.height - 1),
          0,
          reason: '${frame.name}: bottom-right must be clear',
        );
        expect(
          alphaAt(image.width ~/ 2, image.height ~/ 2),
          0,
          reason: '${frame.name}: avatar opening must be clear',
        );

        var visiblePixels = 0;
        var minX = image.width;
        var minY = image.height;
        var maxX = -1;
        var maxY = -1;
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            if (alphaAt(x, y) <= 32) continue;
            visiblePixels++;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
        expect(
          visiblePixels,
          greaterThan(1000),
          reason: '${frame.name}: frame artwork should remain visible',
        );
        final visibleSpan = (maxX - minX + 1) > (maxY - minY + 1)
            ? maxX - minX + 1
            : maxY - minY + 1;
        expect(
          visibleSpan,
          greaterThanOrEqualTo(image.width * 0.93),
          reason:
              '${frame.name}: frame artwork should match the other frame sizes',
        );
        image.dispose();
        codec.dispose();
      }
    },
  );
}
