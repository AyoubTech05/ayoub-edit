// Replays the real device strokes through the real screen code (healPngBytes:
// decode, mask from stroke fractions, fill, encode) and diffs the saved PNG
// against the source, the same way the device evidence was measured.
// A changed pixel outside the dab means the fill landed away from the paint.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/quick_tools.dart';

// preview rect on the 540x1170 screen: x 21-519, y 203-576
const Rect kRect = Rect.fromLTWH(21, 203, 498, 373);

class Img {
  Img(this.px, this.w, this.h);
  final Uint8List px;
  final int w;
  final int h;
}

Future<Img> decodePng(Uint8List bytes) async {
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo f = await c.getNextFrame();
  final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final Img im = Img(Uint8List.fromList(bd!.buffer.asUint8List()), f.image.width, f.image.height);
  f.image.dispose();
  return im;
}

/// A real touch sequence: points sampled along the swipe, in photo fractions.
List<Offset> swipe(Offset a, Offset b, int n) {
  final List<Offset> out = <Offset>[];
  for (int i = 0; i < n; i++) {
    final double t = n == 1 ? 0 : i / (n - 1);
    final Offset p = Offset.lerp(a, b, t)!;
    out.add(Offset((p.dx - kRect.left) / kRect.width, (p.dy - kRect.top) / kRect.height));
  }
  return out;
}

Future<void> replay(String name, String photo, List<List<Offset>> screenStrokes, double brush) async {
  final Uint8List bytes = File(photo).readAsBytesSync();
  final Img src = await decodePng(bytes);
  final double aspect = src.w / src.h;
  final List<List<Offset>> strokes = <List<Offset>>[
    for (final List<Offset> s in screenStrokes) swipe(s[0], s[1], 8),
  ];
  final HealOut? out = await healPngBytes(
    bytes,
    box: const ui.Size(498, 373),
    aspect: aspect,
    brush: brush,
    hard: 0.55,
    strokes: strokes,
    maxSide: 1 << 30,
  );
  expect(out, isNotNull);
  final Img o = await decodePng(out!.png);
  expect(o.w, src.w, reason: 'saved at source width');
  expect(o.h, src.h, reason: 'saved at source height');

  final Rect pr = photoRectIn(const ui.Size(498, 373), aspect);
  final double rad = (brush * (src.w / pr.width)) / 2;

  // where the paint is, in source pixels
  int px0 = 1 << 30, py0 = 1 << 30, px1 = -1, py1 = -1;
  for (final List<Offset> st in strokes) {
    for (final Offset n in st) {
      final double cx = n.dx * src.w, cy = n.dy * src.h;
      px0 = math.min(px0, (cx - rad).floor());
      px1 = math.max(px1, (cx + rad).ceil());
      py0 = math.min(py0, (cy - rad).floor());
      py1 = math.max(py1, (cy + rad).ceil());
    }
  }
  final int feather = ((1 - 0.55) * rad * 1.2).round().clamp(0, rad.round());
  final int grow = rad.round() + feather + 4;

  int changed = 0, outside = 0;
  int cx0 = 1 << 30, cy0 = 1 << 30, cx1 = -1, cy1 = -1;
  final List<int> dr = <int>[], dg = <int>[], db = <int>[];
  for (int y = 0; y < src.h; y++) {
    for (int x = 0; x < src.w; x++) {
      final int i = (y * src.w + x) * 4;
      final int d = (o.px[i] - src.px[i]).abs() +
          (o.px[i + 1] - src.px[i + 1]).abs() +
          (o.px[i + 2] - src.px[i + 2]).abs();
      if (d <= 10) continue;
      changed++;
      cx0 = math.min(cx0, x);
      cx1 = math.max(cx1, x);
      cy0 = math.min(cy0, y);
      cy1 = math.max(cy1, y);
      final bool inside = x >= px0 - grow && x <= px1 + grow && y >= py0 - grow && y <= py1 + grow;
      if (!inside) {
        outside++;
        dr.add(x);
        dg.add(y);
        db.add(d);
      }
    }
  }
  final String where = outside == 0
      ? ''
      : ' firstOutside=${dr.first},${dg.first} (d ${db.first})';
  print('$name ${src.w}x${src.h} brush=$brush rad=${rad.toStringAsFixed(1)} '
      'painted=($px0-$px1,$py0-$py1) changed=$changed '
      'bbox=($cx0-$cx1,$cy0-$cy1) outsideDab=$outside$where '
      'frac=${(100 * changed / (src.w * src.h)).toStringAsFixed(2)}%');
  expect(outside, 0, reason: '$name: the fill changed pixels away from the paint');
  File('/tmp/bl/hf_${name}_out.png').writeAsBytesSync(out.png);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('12 MP single tap at screen (270,390)', () async {
    await replay('mp12_tap', '/tmp/snap/app/photos/ground.jpg', <List<Offset>>[
      <Offset>[const Offset(270, 390), const Offset(271, 391)],
    ], 29.8);
  });

  test('dark canoe, the two device swipes', () async {
    await replay('canoe_screen', '/tmp/bl/water_dark.jpg', <List<Offset>>[
      <Offset>[const Offset(355, 437), const Offset(388, 448)],
      <Offset>[const Offset(106, 470), const Offset(138, 478)],
    ], 33.3);
  });

  test('skin portrait, strokes on the eye and brow', () async {
    await replay('skin_screen', '/tmp/snap/app/photos/ppl_hair.jpg', <List<Offset>>[
      <Offset>[const Offset(250, 285), const Offset(268, 288)],
      <Offset>[const Offset(232, 253), const Offset(262, 250)],
    ], 29.8);
  });
}
