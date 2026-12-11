import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/fast_enhance.dart';

Future<(Uint8List, int, int)> load(String path, [int maxSide = 0]) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  ui.Codec c = await ui.instantiateImageCodec(bytes);
  ui.FrameInfo f = await c.getNextFrame();
  int w = f.image.width, h = f.image.height;
  if (maxSide > 0 && (w > maxSide || h > maxSide)) {
    final double s = maxSide / (w > h ? w : h);
    final ui.Codec c2 = await ui.instantiateImageCodec(bytes,
        targetWidth: (w * s).round(), targetHeight: (h * s).round());
    f = await c2.getNextFrame();
    w = f.image.width;
    h = f.image.height;
  }
  final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return (bd!.buffer.asUint8List(), w, h);
}

double meanLuma(Uint8List rgba, int n) {
  int sum = 0;
  for (int i = 0, p = 0; i < n; i++, p += 4) {
    sum += (rgba[p] * 77 + rgba[p + 1] * 150 + rgba[p + 2] * 29) >> 8;
  }
  return sum / n;
}

double mad(Uint8List a, Uint8List b, int n) {
  int sum = 0;
  for (int i = 0, p = 0; i < n; i++, p += 4) {
    sum += (a[p] - b[p]).abs() + (a[p + 1] - b[p + 1]).abs() + (a[p + 2] - b[p + 2]).abs();
  }
  return sum / (n * 3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const String twelve = '/tmp/snap/big12mp.jpg';
  const String dim = '/tmp/snap/app/photos/ppl_two.jpg';
  const String bright = '/tmp/snap/app/photos/scenery.jpg';

  test('fast enhance cost at 12 MP', () async {
    final (Uint8List rgba, int w, int h) = await load(twelve);
    final Uint8List src = Uint8List.fromList(rgba);
    final int n = w * h;
    // first call pays the JIT warm-up, so it is not the number reported
    fastEnhanceRgba(Uint8List.fromList(src), w, h);
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List out = fastEnhanceRgba(Uint8List.fromList(src), w, h);
    sw.stop();
    final double before = meanLuma(src, n), after = meanLuma(out, n);
    print('FAST ${w}x$h total ${sw.elapsedMilliseconds} ms, luma ${before.toStringAsFixed(1)} -> '
        '${after.toStringAsFixed(1)}, mad ${mad(src, out, n).toStringAsFixed(2)}');
    expect(out.length, n * 4);
  });

  test('fast enhance on the dim and bright photos', () async {
    for (final String path in <String>[dim, bright]) {
      final (Uint8List rgba, int w, int h) = await load(path);
      final Uint8List src = Uint8List.fromList(rgba);
      final int n = w * h;
      final Stopwatch sw = Stopwatch()..start();
      final Uint8List out = fastEnhanceRgba(Uint8List.fromList(src), w, h);
      sw.stop();
      print('FAST $path ${w}x$h ${sw.elapsedMilliseconds} ms, luma '
          '${meanLuma(src, n).toStringAsFixed(1)} -> ${meanLuma(out, n).toStringAsFixed(1)}, '
          'mad ${mad(src, out, n).toStringAsFixed(2)}');
    }
  });
}
