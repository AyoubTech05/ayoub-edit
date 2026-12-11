// Colour swap on real photos. Writes the before and after as raw RGBA plus the
// crop box so the result can be judged at 100%.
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
  final double ax, ay, bx, by; // stroke, as fractions of the photo
  final double brush; // brush radius, fraction of the short side
  final double swR, swG, swB;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<_Case> cases = <_Case>[
    // the canoe jacket from the device report
    const _Case('canoe', '/tmp/bl/canoe_src.bin', 0.455, 0.660, 0.470, 0.720, 0.016, 40, 90, 220),
    // a black coat with folds
    const _Case('person', '/tmp/snap/app/photos/person.jpg', 0.48, 0.62, 0.62, 0.72, 0.05, 30, 120, 60),
    // green plantains on a cart
    const _Case('street', '/tmp/snap/app/photos/street.jpg', 0.34, 0.45, 0.54, 0.54, 0.05, 230, 190, 40),
    // green leaves against the sky: the region must not run into the sky
    const _Case('sky', '/tmp/snap/app/photos/sky.jpg', 0.66, 0.20, 0.76, 0.28, 0.045, 235, 120, 30),
  ];

  for (final _Case c in cases) {
    test('colour swap on ${c.name}', () async {
      int w, h;
      Uint8List px;
      if (c.path.endsWith('.bin')) {
        final Uint8List raw = File(c.path).readAsBytesSync();
        final ByteData bd = ByteData.sublistView(raw);
        w = bd.getInt32(0, Endian.little);
        h = bd.getInt32(4, Endian.little);
        px = Uint8List.fromList(raw.sublist(8, 8 + w * h * 4));
      } else {
        final Uint8List raw = File(c.path).readAsBytesSync();
        final ui.Codec codec = await ui.instantiateImageCodec(raw);
        final ui.FrameInfo frame = await codec.getNextFrame();
        w = frame.image.width;
        h = frame.image.height;
        final ByteData? bd =
            await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        px = Uint8List.fromList(bd!.buffer.asUint8List());
      }

      final int short = math.min(w, h);
      final int brush = math.max(6, (c.brush * short).round());
      final Uint8List stroke = Uint8List(w * h);
      final int steps = 240;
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

      final Stopwatch sw = Stopwatch()..start();
      final RecolourResult r =
          recolourSwap(px, w, h, stroke, brush, c.swR, c.swG, c.swB, 0.85);
      sw.stop();
      // ignore: avoid_print
      print('${c.name}: ${w}x$h brush=$brush region=${r.regionPx} '
          '${sw.elapsedMilliseconds} ms tol=${r.tol.toStringAsFixed(1)} '
          'ref=${r.refR.round()},${r.refG.round()},${r.refB.round()}');

      final int cw = math.min(w, 700), ch = math.min(h, 700);
      final int cx0 = (((c.ax + c.bx) / 2) * w - cw / 2).round().clamp(0, w - cw);
      final int cy0 = (((c.ay + c.by) / 2) * h - ch / 2).round().clamp(0, h - ch);
      File('/tmp/bl/rc_${c.name}_before.rgba').writeAsBytesSync(px);
      File('/tmp/bl/rc_${c.name}_after.rgba').writeAsBytesSync(r.px);
      final Uint8List vis = Uint8List(w * h * 4);
      for (int i = 0; i < w * h; i++) {
        final int a = (r.alpha[i] * 255).round().clamp(0, 255);
        vis[i * 4] = a;
        vis[i * 4 + 1] = a;
        vis[i * 4 + 2] = a;
        vis[i * 4 + 3] = 255;
      }
      File('/tmp/bl/rc_${c.name}_alpha.rgba').writeAsBytesSync(vis);
      final Uint8List rv = Uint8List(w * h * 4);
      for (int i = 0; i < w * h; i++) {
        final int a = r.region[i] == 0 ? 0 : 255;
        rv[i * 4] = a;
        rv[i * 4 + 1] = a;
        rv[i * 4 + 2] = a;
        rv[i * 4 + 3] = 255;
      }
      File('/tmp/bl/rc_${c.name}_region.rgba').writeAsBytesSync(rv);
      File('/tmp/bl/rc_${c.name}_box.txt').writeAsStringSync('$w $h $cx0 $cy0 $cw $ch\n');
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
