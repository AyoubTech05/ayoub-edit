// The phone runs the memory-capped colour swap. This checks that the capped
// path lands on the same picture as the full-resolution one, on real 12 MP
// photos, and how long each takes.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

class _Case {
  const _Case(this.name, this.path, this.ax, this.ay, this.bx, this.by, this.brush,
      this.swR, this.swG, this.swB);
  final String name;
  final String path;
  final double ax, ay, bx, by;
  final double brush;
  final double swR, swG, swB;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<_Case> cases = <_Case>[
    const _Case('sc_person', '/tmp/snap/app/photos/person.jpg', 0.48, 0.62, 0.62, 0.72, 0.05, 30, 120, 60),
    const _Case('sc_street', '/tmp/snap/app/photos/street.jpg', 0.34, 0.45, 0.54, 0.54, 0.05, 230, 190, 40),
  ];

  for (final _Case c in cases) {
    test('capped colour swap matches full on ${c.name}', () async {
      final Uint8List raw = File(c.path).readAsBytesSync();
      final ui.Codec codec = await ui.instantiateImageCodec(raw);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final int w = frame.image.width, h = frame.image.height;
      final ByteData? bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final Uint8List px0 = Uint8List.fromList(bd!.buffer.asUint8List());

      final int short = math.min(w, h);
      final int brush = math.max(6, (c.brush * short).round());
      final Uint8List stroke = Uint8List(w * h);
      const int steps = 240;
      for (int s = 0; s <= steps; s++) {
        final double t = s / steps;
        final int cx = ((c.ax + (c.bx - c.ax) * t) * w).round();
        final int cy = ((c.ay + (c.by - c.ay) * t) * h).round();
        for (int dy = -brush; dy <= brush; dy++) {
          for (int dx = -brush; dx <= brush; dx++) {
            if (dx * dx + dy * dy > brush * brush) continue;
            final int x = cx + dx, y = cy + dy;
            if (x < 0 || y < 0 || x >= w || y >= h) continue;
            stroke[y * w + x] = 1;
          }
        }
      }

      final Stopwatch s1 = Stopwatch()..start();
      final RecolourResult full =
          recolourSwap(px0, w, h, stroke, brush, c.swR, c.swG, c.swB, 0.85);
      s1.stop();

      final Uint8List px2 = Uint8List.fromList(px0);
      final Stopwatch s2 = Stopwatch()..start();
      final RecolourResult capped = recolourSwapScaled(
          px2, w, h, stroke, brush, c.swR, c.swG, c.swB, 0.85,
          maxPx: 3000000);
      s2.stop();

      int diffSum = 0, diffMax = 0, changed = 0;
      for (int i = 0; i < w * h; i++) {
        final int p = i * 4;
        for (int k = 0; k < 3; k++) {
          final int d = (full.px[p + k] - capped.px[p + k]).abs();
          diffSum += d;
          if (d > diffMax) diffMax = d;
          if (d > 6) changed++;
        }
      }
      final double meanDiff = diffSum / (w * h * 3.0);
      // ignore: avoid_print
      print('${c.name}: ${w}x$h full=${s1.elapsedMilliseconds}ms '
          'capped=${s2.elapsedMilliseconds}ms region ${full.regionPx} vs '
          '${capped.regionPx} meanDiff=${meanDiff.toStringAsFixed(2)} '
          'maxDiff=$diffMax changedPx=${changed ~/ 3}');

      File('/tmp/bl/${c.name}_full.rgba').writeAsBytesSync(full.px);
      File('/tmp/bl/${c.name}_capped.rgba').writeAsBytesSync(capped.px);
      File('/tmp/bl/${c.name}_orig.rgba').writeAsBytesSync(px0);
      final int cw = math.min(w, 700), ch = math.min(h, 700);
      final int cx0 = (((c.ax + c.bx) / 2) * w - cw / 2).round().clamp(0, w - cw);
      final int cy0 = (((c.ay + c.by) / 2) * h - ch / 2).round().clamp(0, h - ch);
      File('/tmp/bl/${c.name}_box.txt').writeAsStringSync('$w $h $cx0 $cy0 $cw $ch\n');

      expect(capped.regionPx, greaterThan(0));
      expect(meanDiff, lessThan(6.0));
    }, timeout: const Timeout(Duration(minutes: 8)));
  }
}
