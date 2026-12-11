// Device-path harness for heal: the same mask the phone paints, mapped the same
// way, on the three photos the device showed a wrong fill on. A small blemish is
// planted on smooth skin first, so "usable" means the healed patch matches the
// untouched photo, not just the ring around it.
// Prints the fill's mean Lab against the 3-px ring, the changed width against
// what the brush radius should give, and writes crops for inspection.
// Run with `flutter test test/heal_device_test.dart`.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/exemplar.dart';

const double kHard = 0.55; // HealToolScreen default edge softness
const double kBoxW = 393, kBoxH = 391; // preview box on the phone, 46% of 851
const String kPortrait = '/tmp/snap/app/photos/ppl_hair.jpg';

class Img {
  Img(this.px, this.w, this.h);
  final Uint8List px;
  final int w;
  final int h;
}

Future<Img> loadJpg(String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo fi = await codec.getNextFrame();
  final ui.Image im = fi.image;
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Img(Uint8List.fromList(bd!.buffer.asUint8List()), im.width, im.height);
}

double fitOf(int w, int h) => math.min(kBoxW / w, kBoxH / h);

/// The phone sends the stroke in preview pixels; the mask is built in source
/// pixels through the displayed rect, exactly as HealToolScreen._fillPng does.
Uint8List maskFromStroke(int w, int h, List<ui.Offset> srcPts, double rad) {
  final Uint8List m = Uint8List(w * h * 4);
  for (final ui.Offset o in srcPts) {
    final int x0 = (o.dx - rad).floor(), x1 = (o.dx + rad).ceil();
    final int y0 = (o.dy - rad).floor(), y1 = (o.dy + rad).ceil();
    for (int y = math.max(0, y0); y <= math.min(h - 1, y1); y++) {
      for (int x = math.max(0, x0); x <= math.min(w - 1, x1); x++) {
        final double dx = x - o.dx, dy = y - o.dy;
        if (dx * dx + dy * dy <= rad * rad) m[(y * w + x) * 4 + 3] = 255;
      }
    }
  }
  return m;
}

/// Plants a blemish: a soft dark spot, the kind the tool is meant to take out.
void plantBlemish(Uint8List px, int w, int h, double cx, double cy, double rad, double strength) {
  for (int y = (cy - rad * 2).floor(); y <= (cy + rad * 2).ceil(); y++) {
    for (int x = (cx - rad * 2).floor(); x <= (cx + rad * 2).ceil(); x++) {
      if (x < 0 || y < 0 || x >= w || y >= h) continue;
      final double d = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / rad;
      if (d > 1.6) continue;
      final double a = d < 1 ? strength : strength * (1 - (d - 1) / 0.6);
      final int i = (y * w + x) * 4;
      for (int c = 0; c < 3; c++) {
        px[i + c] = (px[i + c] * (1 - a)).round().clamp(0, 255);
      }
    }
  }
}

List<double> labOf(int r, int g, int b) {
  double f(double c) {
    c /= 255.0;
    return c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final double rl = f(r.toDouble()), gl = f(g.toDouble()), bl = f(b.toDouble());
  final double x = (0.4124 * rl + 0.3576 * gl + 0.1805 * bl) / 0.95047;
  final double y = 0.2126 * rl + 0.7152 * gl + 0.0722 * bl;
  final double z = (0.0193 * rl + 0.1192 * gl + 0.9505 * bl) / 1.08883;
  double t(double v) => v > 0.008856 ? math.pow(v, 1 / 3).toDouble() : (7.787 * v + 16 / 116);
  return <double>[116 * t(y) - 16, 500 * (t(x) - t(y)), 200 * (t(y) - t(z))];
}

void report(String name, Img src, Img out, Uint8List mask, int rad, int feather, {Img? truth}) {
  final int w = src.w, h = src.h;
  final Uint8List hole = dilateBin(dilateMask(mask, w, h, 0), w, h, 1);
  int hx0 = w, hy0 = h, hx1 = -1, hy1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      if (x < hx0) hx0 = x;
      if (x > hx1) hx1 = x;
      if (y < hy0) hy0 = y;
      if (y > hy1) hy1 = y;
    }
  }
  int cx0 = w, cy0 = h, cx1 = -1, cy1 = -1, changed = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = (y * w + x) * 4;
      final int d = (out.px[i] - src.px[i]).abs() +
          (out.px[i + 1] - src.px[i + 1]).abs() +
          (out.px[i + 2] - src.px[i + 2]).abs();
      if (d <= 6) continue;
      changed++;
      cx0 = math.min(cx0, x);
      cx1 = math.max(cx1, x);
      cy0 = math.min(cy0, y);
      cy1 = math.max(cy1, y);
    }
  }
  double fr = 0, fg = 0, fb = 0, rr = 0, rg = 0, rb = 0;
  int fn = 0, rn = 0;
  final Uint8List ring3 = dilateBin(hole, w, h, 3);
  // error against the untouched photo, inside the mask
  double eSum = 0, eMax = 0;
  int eN = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      final int p = i * 4;
      if (mask[i * 4 + 3] != 0) {
        fr += out.px[p];
        fg += out.px[p + 1];
        fb += out.px[p + 2];
        fn++;
        if (truth != null) {
          final List<double> a = labOf(out.px[p], out.px[p + 1], out.px[p + 2]);
          final List<double> b = labOf(truth.px[p], truth.px[p + 1], truth.px[p + 2]);
          final double e = math.sqrt(math.pow(a[0] - b[0], 2) + math.pow(a[1] - b[1], 2) + math.pow(a[2] - b[2], 2));
          eSum += e;
          eMax = math.max(eMax, e);
          eN++;
        }
      } else if (ring3[i] != 0 && hole[i] == 0) {
        rr += src.px[p];
        rg += src.px[p + 1];
        rb += src.px[p + 2];
        rn++;
      }
    }
  }
  final List<double> fl = labOf((fr / fn).round(), (fg / fn).round(), (fb / fn).round());
  final List<double> rl = labOf((rr / rn).round(), (rg / rn).round(), (rb / rn).round());
  // ignore: avoid_print
  print('$name rad=$rad hole=${hx1 - hx0 + 1}x${hy1 - hy0 + 1} '
      'changed=${cx1 - cx0 + 1}x${cy1 - cy0 + 1} ($changed px, expect ~${2 * rad + 2}) '
      'dLab(vs ring)=${(fl[0] - rl[0]).toStringAsFixed(1)},'
      '${(fl[1] - rl[1]).toStringAsFixed(1)},${(fl[2] - rl[2]).toStringAsFixed(1)} '
      '${eN > 0 ? 'err(vs truth) mean=${(eSum / eN).toStringAsFixed(2)} max=${eMax.toStringAsFixed(1)}' : ''}');
  final String base = '/tmp/bl/dh_$name';
  File('${base}_out.rgba').writeAsBytesSync(out.px);
  File('${base}_in.rgba').writeAsBytesSync(src.px);
  if (truth != null) File('${base}_truth.rgba').writeAsBytesSync(truth.px);
  File('${base}_meta.txt').writeAsStringSync('$w $h ${cx0 - 45} ${cy0 - 45} ${cx1 + 45} ${cy1 + 45}\n');
}

/// Source point -> preview point, the way the screen would show it.
ui.Offset toPreview(int w, int h, double sx, double sy) {
  final double fit = fitOf(w, h);
  final double offX = (kBoxW - w * fit) / 2, offY = (kBoxH - h * fit) / 2;
  return ui.Offset(sx * fit + offX, sy * fit + offY);
}

Future<void> blemishCase(
    String photo, String name, double sx, double sy, double brushPt) async {
  final Img truth = await loadJpg(photo);
  final Img src = Img(Uint8List.fromList(truth.px), truth.w, truth.h);
  plantBlemish(src.px, src.w, src.h, sx, sy, 9, 0.5);
  final double fit = fitOf(src.w, src.h);
  final double rad = (brushPt / fit) / 2;
  final int feather = ((1 - kHard) * rad * 1.2).round().clamp(0, 40);
  final ui.Offset pv = toPreview(src.w, src.h, sx, sy);
  // a short stroke across the blemish, in preview pixels, then mapped back
  final List<ui.Offset> srcPts = <ui.Offset>[
    ui.Offset((pv.dx - 4 - (kBoxW - src.w * fit) / 2) / fit, (pv.dy - (kBoxH - src.h * fit) / 2) / fit),
    ui.Offset((pv.dx + 4 - (kBoxW - src.w * fit) / 2) / fit, (pv.dy - (kBoxH - src.h * fit) / 2) / fit),
  ];
  final Uint8List mask = maskFromStroke(src.w, src.h, srcPts, rad);
  final Uint8List? out = spotFill(src.px, src.w, src.h, mask, strokeRad: rad.round(), feather: feather);
  expect(out, isNotNull);
  report(name, src, Img(out!, src.w, src.h), mask, rad.round(), feather, truth: truth);
}

void binCase(String bin, String name) {
  final Uint8List raw = File(bin).readAsBytesSync();
  final ByteData bd = ByteData.sublistView(raw);
  final int w = bd.getInt32(0, Endian.little);
  final int h = bd.getInt32(4, Endian.little);
  final int n = w * h;
  final Img src = Img(Uint8List.fromList(raw.sublist(8, 8 + n * 4)), w, h);
  final Uint8List mask = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 8));
  const int rad = 30;
  final int feather = ((1 - kHard) * rad * 1.2).round();
  final Uint8List? out = spotFill(src.px, w, h, mask, strokeRad: rad, feather: feather);
  expect(out, isNotNull);
  report(name, src, Img(out!, w, h), mask, rad, feather);
}

Future<int> twoStrokeCaseAsync(
    String photo, String name, List<List<ui.Offset>> previewStrokes, double brushPt) async {
  final Img src = await loadJpg(photo);
  final double fit = fitOf(src.w, src.h);
  final double rad = (brushPt / fit) / 2;
  final int feather = ((1 - kHard) * rad * 1.2).round().clamp(0, 40);
  final List<List<ui.Offset>> norm = previewStrokes
      .map((List<ui.Offset> st) => st
          .map((ui.Offset p) => ui.Offset(
              (p.dx - (kBoxW - src.w * fit) / 2) / (src.w * fit),
              (p.dy - (kBoxH - src.h * fit) / 2) / (src.h * fit)))
          .toList())
      .toList();
  final Uint8List mask = Uint8List(src.w * src.h * 4);
  for (final List<ui.Offset> st in norm) {
    for (final ui.Offset n in st) {
      final Uint8List one =
          maskFromStroke(src.w, src.h, <ui.Offset>[ui.Offset(n.dx * src.w, n.dy * src.h)], rad);
      for (int i = 0; i < mask.length; i++) {
        if (one[i] != 0) mask[i] = one[i];
      }
    }
  }
  final Uint8List? out = spotFill(src.px, src.w, src.h, mask, strokeRad: rad.round(), feather: feather);
  expect(out, isNotNull);
  final Img o = Img(out!, src.w, src.h);
  // the guarantee: nothing outside the mask grown by the feather width moves
  final Uint8List allow = dilateMask(mask, src.w, src.h, feather + 3);
  int outside = 0, paintedN = 0, changedIn = 0;
  for (int y = 0; y < src.h; y++) {
    for (int x = 0; x < src.w; x++) {
      final int i = (y * src.w + x) * 4;
      final bool painted = mask[i + 3] != 0;
      final int d = (o.px[i] - src.px[i]).abs() +
          (o.px[i + 1] - src.px[i + 1]).abs() +
          (o.px[i + 2] - src.px[i + 2]).abs();
      final bool changed = d > 6;
      if (painted) paintedN++;
      if (changed && allow[y * src.w + x] == 0) outside++;
      if (changed && painted) changedIn++;
    }
  }
  double fillS = 0, fillM = 0, ringS = 0, ringM = 0;
  final List<double> fillC = <double>[0, 0, 0], ringC = <double>[0, 0, 0];
  int fn = 0, rn = 0;
  final Uint8List bin = dilateMask(mask, src.w, src.h, 0);
  final Uint8List ring8 = dilateBin(bin, src.w, src.h, 8);
  final Uint8List hole = dilateBin(bin, src.w, src.h, 1);
  for (int i = 0; i < src.w * src.h; i++) {
    final int p = i * 4;
    final double l = 0.299 * o.px[p] + 0.587 * o.px[p + 1] + 0.114 * o.px[p + 2];
    if (mask[p + 3] != 0) {
      fillS += l * l;
      fillM += l;
      for (int c = 0; c < 3; c++) {
        fillC[c] += o.px[p + c];
      }
      fn++;
    } else if (ring8[i] != 0 && hole[i] == 0) {
      final double l0 = 0.299 * src.px[p] + 0.587 * src.px[p + 1] + 0.114 * src.px[p + 2];
      ringS += l0 * l0;
      ringM += l0;
      for (int c = 0; c < 3; c++) {
        ringC[c] += src.px[p + c];
      }
      rn++;
    }
  }
  final double fillStd = fn == 0 ? 0 : math.sqrt(math.max(0, fillS / fn - math.pow(fillM / fn, 2)));
  final double ringStd = rn == 0 ? 0 : math.sqrt(math.max(0, ringS / rn - math.pow(ringM / rn, 2)));
  // ignore: avoid_print
  double hpStd(Img im, bool Function(int) pick) {
    double sum = 0, sq = 0;
    int n = 0;
    for (int y = 2; y < im.h - 2; y++) {
      for (int x = 2; x < im.w - 2; x++) {
        final int i = y * im.w + x;
        if (!pick(i)) continue;
        final int p = i * 4;
        final double l = 0.299 * im.px[p] + 0.587 * im.px[p + 1] + 0.114 * im.px[p + 2];
        double sm = 0;
        int k = 0;
        for (int dy = -2; dy <= 2; dy++) {
          for (int dx = -2; dx <= 2; dx++) {
            final int q = ((y + dy) * im.w + (x + dx)) * 4;
            sm += 0.299 * im.px[q] + 0.587 * im.px[q + 1] + 0.114 * im.px[q + 2];
            k++;
          }
        }
        final double hp = l - sm / k;
        sum += hp;
        sq += hp * hp;
        n++;
      }
    }
    if (n == 0) return 0;
    final double m = sum / n;
    return math.sqrt(math.max(0, sq / n - m * m));
  }

  final double fillHp = hpStd(o, (int i) => mask[i * 4 + 3] != 0);
  final double ringHp = hpStd(src, (int i) => mask[i * 4 + 3] == 0 && ring8[i] != 0 && hole[i] == 0);
  final List<String> dc = <String>[];
  for (int c = 0; c < 3; c++) {
    dc.add((fillC[c] / (fn == 0 ? 1 : fn) - ringC[c] / (rn == 0 ? 1 : rn)).toStringAsFixed(1));
  }
  print('$name strokes=${previewStrokes.length} painted=$paintedN changedInPaint=$changedIn '
      'changedOutsidePaint=$outside changedFrac='
      '${(100 * changedIn / (src.w * src.h)).toStringAsFixed(2)}% '
      'fillStd=${fillStd.toStringAsFixed(1)} ringStd=${ringStd.toStringAsFixed(1)} '
      'stdRatio=${(fillStd / (ringStd == 0 ? 1 : ringStd)).toStringAsFixed(2)} '
      'toneDeltaRGB=$dc '
      'fillHp=${fillHp.toStringAsFixed(1)} ringHp=${ringHp.toStringAsFixed(1)} '
      'hpRatio=${(fillHp / (ringHp == 0 ? 1 : ringHp)).toStringAsFixed(2)}');
  File('/tmp/bl/dh_${name}_out.rgba').writeAsBytesSync(o.px);
  File('/tmp/bl/dh_${name}_in.rgba').writeAsBytesSync(src.px);
  File('/tmp/bl/dh_${name}_mask.bin').writeAsBytesSync(mask);
  File('/tmp/bl/dh_${name}_meta.txt')
      .writeAsStringSync('${src.w} ${src.h} 0 0 ${src.w} ${src.h}\n');
  return outside;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Smooth skin on the phone's own portrait, with a small blemish planted, so
  // the healed patch can be compared with the photo before the blemish existed.
  test('device path: small blemish on skin', () async {
    await blemishCase(kPortrait, 'blemish_cheek', 330, 318, 20);
    await blemishCase(kPortrait, 'blemish_forehead', 352, 212, 20);
    await blemishCase(kPortrait, 'blemish_chin', 348, 352, 26);
  });

  test('device path: canoe and city', () {
    binCase('/tmp/bl/case_canoe.bin', 'canoe');
    binCase('/tmp/bl/case_city.bin', 'city');
  });

  test('device path: two strokes on the canoe', () async {
    expect(await twoStrokeCaseAsync('/tmp/snap/app/photos/water.jpg', 'canoe_two', <List<ui.Offset>>[
      <ui.Offset>[const ui.Offset(150, 250), const ui.Offset(160, 255)],
      <ui.Offset>[const ui.Offset(205, 262), const ui.Offset(212, 258)],
    ], 26), 0);
  });

  test('device path: two strokes on the dark canoe', () async {
    expect(await twoStrokeCaseAsync('/tmp/bl/water_dark.jpg', 'canoe_dark', <List<ui.Offset>>[
      <ui.Offset>[const ui.Offset(150, 250), const ui.Offset(160, 255)],
      <ui.Offset>[const ui.Offset(205, 262), const ui.Offset(212, 258)],
    ], 26), 0);
  });

  test('device path: single dab on 12 MP', () async {
    expect(await twoStrokeCaseAsync('/tmp/snap/app/photos/ground.jpg', 'mp12_dab', <List<ui.Offset>>[
      <ui.Offset>[const ui.Offset(200, 200)],
    ], 26), 0);
  });

  test('device path: two strokes on the city', () async {
    expect(await twoStrokeCaseAsync('/tmp/snap/app/photos/scenery.jpg', 'city_two', <List<ui.Offset>>[
      <ui.Offset>[const ui.Offset(120, 300), const ui.Offset(150, 305), const ui.Offset(180, 310)],
      <ui.Offset>[const ui.Offset(250, 120), const ui.Offset(285, 118)],
    ], 30), 0);
  });
}
