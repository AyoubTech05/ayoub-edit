import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('filter tick cost at preview size and at a drag size', () async {
    final Uint8List bytes = File('/tmp/snap/big12mp.jpg').readAsBytesSync();
    final ui.Codec c = await ui.instantiateImageCodec(bytes);
    final ui.Image full = (await c.getNextFrame()).image;
    // ignore: avoid_print
    print('SOURCE ${full.width}x${full.height}');
    final ui.Image pv = await scaleToLongSide(full, kFilterPreviewSide);
    final Uint8List pvPx = await rawRgba(pv);
    // a synthetic 512x512 table: the cost of the lookup does not depend on its contents
    final Uint8List table = Uint8List(512 * 512 * 4);
    for (int i = 0; i < table.length; i += 4) {
      table[i] = 255 - (i ~/ 4 % 256);
      table[i + 1] = (i ~/ 4) % 256;
      table[i + 2] = (i ~/ 7) % 256;
      table[i + 3] = 255;
    }

    Future<void> bench(String tag, Uint8List px, int w, int h) async {
      // warm up
      final FilterGrade g0 = photoGrade(px, table);
      await applyFilterPixels(px, table, 1.0, grade: g0);
      int tg = 0, ta = 0, ti = 0;
      const int n = 3;
      for (int k = 0; k < n; k++) {
        final Stopwatch s1 = Stopwatch()..start();
        final FilterGrade g = photoGrade(px, table);
        tg += s1.elapsedMilliseconds;
        final Stopwatch s2 = Stopwatch()..start();
        final Uint8List o = await applyFilterPixels(px, table, 1.0, grade: g);
        ta += s2.elapsedMilliseconds;
        final Stopwatch s3 = Stopwatch()..start();
        final ui.Image im = await imageFromPixels(o, w, h);
        ti += s3.elapsedMilliseconds;
        im.dispose();
      }
      // ignore: avoid_print
      print('TICK $tag ${w}x$h px=${w * h} grade=${tg ~/ n}ms apply=${ta ~/ n}ms image=${ti ~/ n}ms total=${(tg + ta + ti) ~/ n}ms');
    }

    await bench('preview', pvPx, pv.width, pv.height);
    for (final int side in <int>[720, 480, 360, 240]) {
      final ui.Image s = await scaleToLongSide(pv, side);
      final Uint8List spx = await rawRgba(s);
      await bench('drag$side', spx, s.width, s.height);
    }
    // ignore: avoid_print
    print('DECODE preview ${pv.width}x${pv.height} done; max side ${math.max(pv.width, pv.height)}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
