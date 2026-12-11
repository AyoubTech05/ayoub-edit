import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('cutout at 12 MP: time and peak memory', () async {
    final Uint8List bytes = File('/tmp/snap/big12mp.jpg').readAsBytesSync();
    final P8Img im = await p8Decode(bytes, 1 << 30);
    print('MEM decoded ${im.w}x${im.h} rss ${ProcessInfo.currentRss ~/ 1048576} MB');
    final Float32List m = Float32List(257 * 257);
    for (int y = 0; y < 257; y++) {
      for (int x = 0; x < 257; x++) {
        final double dx = x - 128, dy = y - 128;
        m[y * 257 + x] = (dx * dx + dy * dy) < 90 * 90 ? 1.0 : 0.0;
      }
    }
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List out = p8CutJob(<dynamic>[im.rgba, im.w, im.h, m, 257, 257, 0.3, 0]);
    print('MEM cutout ${im.w}x${im.h} ${sw.elapsedMilliseconds} ms (JIT) peak rss ${ProcessInfo.maxRss ~/ 1048576} MB out ${out.length}');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
