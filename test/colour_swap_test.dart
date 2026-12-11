// Colour swap replays from the device: the swatch must reach the maths as
// 0..255 (it arrived as 0..1 and neutralised the photo) and the grown region
// must stay near the paint instead of flooding the frame.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

Future<List<Object>> decode(Uint8List bytes) async {
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo f = await c.getNextFrame();
  final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final List<Object> out = <Object>[
    Uint8List.fromList(bd!.buffer.asUint8List()),
    f.image.width,
    f.image.height,
  ];
  f.image.dispose();
  return out;
}

/// Screen point to source pixel through the 498x373 preview rect at (21,203).
(int, int) toSrc(double sx, double sy, int w, int h) {
  final double fit = math.min(498 / w, 373 / h);
  final double offX = (498 - w * fit) / 2, offY = (373 - h * fit) / 2;
  return (((sx - 21 - offX) / fit).round(), ((sy - 203 - offY) / fit).round());
}

Future<void> runCase(
  String name,
  String photo,
  double swR,
  double swG,
  double swB,
  List<List<double>> screenRects,
) async {
  final List<Object> d = await decode(File(photo).readAsBytesSync());
  final Uint8List px = Uint8List.fromList(d[0] as Uint8List);
  final int w = d[1] as int, h = d[2] as int;
  final Uint8List stroke = Uint8List(w * h);
  int painted = 0;
  int bx0 = 1 << 30, by0 = 1 << 30, bx1 = -1, by1 = -1;
  for (final List<double> r in screenRects) {
    final (int x0, int y0) = toSrc(r[0], r[1], w, h);
    final (int x1, int y1) = toSrc(r[2], r[3], w, h);
    for (int y = math.max(0, y0); y < math.min(h, y1); y++) {
      for (int x = math.max(0, x0); x < math.min(w, x1); x++) {
        stroke[y * w + x] = 1;
        painted++;
        bx0 = math.min(bx0, x);
        bx1 = math.max(bx1, x);
        by0 = math.min(by0, y);
        by1 = math.max(by1, y);
      }
    }
  }
  final Uint8List orig = Uint8List.fromList(px);
  final RecolourResult r = recolourSwapScaled(px, w, h, stroke, 80, swR, swG, swB, 0.6);
  int changed = 0;
  for (int i = 0; i < w * h; i++) {
    final int d = (px[i * 4] - orig[i * 4]).abs() +
        (px[i * 4 + 1] - orig[i * 4 + 1]).abs() +
        (px[i * 4 + 2] - orig[i * 4 + 2]).abs();
    if (d > 10) changed++;
  }
  int n = 0;
  double sr = 0, sg = 0, sb = 0;
  for (int i = 0; i < w * h; i++) {
    if (stroke[i] == 0) continue;
    sr += px[i * 4];
    sg += px[i * 4 + 1];
    sb += px[i * 4 + 2];
    n++;
  }
  final double mr = sr / math.max(1, n), mg = sg / math.max(1, n), mb = sb / math.max(1, n);
  print('$name ${w}x$h painted=$painted changed=$changed '
      '(${(changed / math.max(1, painted)).toStringAsFixed(2)}x paint) region=${r.regionPx} '
      '(${(100 * r.regionPx / (w * h)).toStringAsFixed(1)}% of photo) '
      'paintBBox=($bx0-$bx1,$by0-$by1) band mean ${mr.toStringAsFixed(0)} '
      '${mg.toStringAsFixed(0)} ${mb.toStringAsFixed(0)}');
  expect(changed, lessThan((painted * 1.5).round() + 4000),
      reason: '$name changed far more than the paint');
  final double swCb = -0.168736 * swR - 0.331264 * swG + 0.5 * swB;
  final double swCr = 0.5 * swR - 0.418688 * swG - 0.081312 * swB;
  final double bcCb = -0.168736 * mr - 0.331264 * mg + 0.5 * mb;
  final double bcCr = 0.5 * mr - 0.418688 * mg - 0.081312 * mb;
  final double ang = (math.atan2(bcCr, bcCb) - math.atan2(swCr, swCb)).abs() * 180 / math.pi;
  final double dAng = ang > 180 ? 360 - ang : ang;
  print('$name hue distance from swatch ${dAng.toStringAsFixed(0)} degrees');
  expect(dAng, lessThan(20), reason: '$name hue is not the swatch hue');
  final bool wantsBlue = swB > swR;
  if (wantsBlue) {
    expect(mb, greaterThan(mr + 15), reason: '$name should go blue');
  } else {
    expect(mr, greaterThan(mb + 15), reason: '$name should go red');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('device case 1: blue swatch on the lake', () async {
    await runCase('cswap_lake', '/tmp/snap/app/photos/street.jpg', 60, 90, 230, <List<double>>[
      <double>[30, 470, 229, 549],
    ]);
  });

  test('device case 2: red swatch on the blue top', () async {
    await runCase('cswap_top', '/tmp/snap/app/photos/ppl_two.jpg', 230, 40, 50, <List<double>>[
      <double>[270, 340, 420, 470],
    ]);
  });
}
