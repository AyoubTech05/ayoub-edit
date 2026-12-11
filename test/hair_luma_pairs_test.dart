// Hair colour before/after pairs on the 683x1024 portrait, for looking at.
// Platinum and blonde, at the default strength and at maximum.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

Future<Uint8List> _decode(String path, int w) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: w);
  final ui.Image im = (await c.getNextFrame()).image;
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Uint8List.fromList(bd!.buffer.asUint8List());
}

Future<void> _savePng(Uint8List px, int w, int h, String path) async {
  final Completer<ui.Image> cc = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, cc.complete);
  final ui.Image im = await cc.future;
  final ByteData? png = await im.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(png!.buffer.asUint8List());
}

/// before | after, cropped around the stroke, magnified by [z]
Uint8List _pairZ(Uint8List before, Uint8List after, int w, int h, int cx, int cy,
    int half, int z) {
  final Uint8List base = _pair(before, after, w, h, cx, cy, half);
  final int bw = half * 4, bh = half * 2;
  final int ow = bw * z, oh = bh * z;
  final Uint8List out = Uint8List(ow * oh * 4);
  for (int y = 0; y < oh; y++) {
    for (int x = 0; x < ow; x++) {
      final int s = ((y ~/ z) * bw + (x ~/ z)) * 4;
      final int d = (y * ow + x) * 4;
      for (int c = 0; c < 4; c++) {
        out[d + c] = base[s + c];
      }
    }
  }
  return out;
}

/// before | after, cropped around the stroke
Uint8List _pair(Uint8List before, Uint8List after, int w, int h, int cx, int cy, int half) {
  final int x0 = (cx - half).clamp(0, w - 2 * half - 1);
  final int y0 = (cy - half).clamp(0, h - 2 * half - 1);
  final int ow = half * 2, oh = half * 2;
  final Uint8List out = Uint8List(ow * 2 * oh * 4);
  for (int y = 0; y < oh; y++) {
    for (int x = 0; x < ow; x++) {
      final int s = ((y0 + y) * w + (x0 + x)) * 4;
      final int dL = (y * ow * 2 + x) * 4;
      final int dR = (y * ow * 2 + ow + x) * 4;
      for (int c = 0; c < 4; c++) {
        out[dL + c] = before[s + c];
        out[dR + c] = after[s + c];
      }
    }
  }
  return out;
}

void main() {
  test('hair pairs', () async {
    const String photo = '/tmp/snap/app/photos/ppl_hair.jpg';
    const int w = 683;
    final Uint8List px0 = await _decode(photo, w);
    final int h = px0.length ~/ (w * 4);
    final Float32List hair = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int p = (y * w + x) * 4;
        final double l = luma(px0[p], px0[p + 1], px0[p + 2]);
        final bool face = x > 290 && x < 490 && y > 140 && y < 420;
        if (l < 120 && y < 680 && !face) hair[y * w + x] = 1;
      }
    }
    // a disc of radius 30 that is all hair
    int cx = w ~/ 2, cy = h ~/ 4;
    bool found = false;
    for (int y = 40; y < h - 40 && !found; y++) {
      for (int x = 40; x < w - 40; x++) {
        if (hair[y * w + x] < 0.5) continue;
        bool ok = true;
        for (int dy = -30; dy <= 30 && ok; dy += 4) {
          for (int dx = -30; dx <= 30; dx += 4) {
            if (dx * dx + dy * dy > 900) continue;
            if (hair[(y + dy) * w + x + dx] < 0.5) {
              ok = false;
              break;
            }
          }
        }
        if (ok) {
          cx = x;
          cy = y;
          found = true;
          break;
        }
      }
    }
    print('stroke at $cx,$cy (found $found)');
    final Uint8List stroke = Uint8List(w * h);
    for (int dy = -30; dy <= 30; dy++) {
      for (int dx = -30; dx <= 30; dx++) {
        if (dx * dx + dy * dy > 900) continue;
        final int x = cx + dx, y = cy + dy;
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        stroke[y * w + x] = 1;
      }
    }
    Directory('/tmp/snap/hair_pairs').createSync(recursive: true);
    for (final List<Object> c in <List<Object>>[
      <Object>['platinum', 0xFF8A8F98],
      <Object>['blonde', 0xFFD9B26A],
    ]) {
      final String name = c[0] as String;
      final int argb = c[1] as int;
      final double swR = ((argb >> 16) & 0xFF).toDouble();
      final double swG = ((argb >> 8) & 0xFF).toDouble();
      final double swB = (argb & 0xFF).toDouble();
      for (final double strength in <double>[0.60, 1.00]) {
        final RecolourResult r = recolourMasked(
            px0, w, h, stroke, 60, swR, swG, swB, strength,
            hair: hair, hw: w, hh: h, hairIsTarget: true,
            useSimilarity: false, moveLuma: true);
        final Uint8List pair = _pair(px0, r.px, w, h, cx, cy, 130);
        final String path = '/tmp/snap/hair_pairs/${name}_${(strength * 100).round()}.png';
        // the pair is two crops side by side: half*4 wide, half*2 high. Writing
        // it as a square told the encoder a width half the real one, which
        // shifted every row and painted stripes that were not in the pixels.
        await _savePng(pair, 130 * 4, 130 * 2, path);
        final Uint8List zoom = _pairZ(px0, r.px, w, h, cx, cy, 60, 2);
        await _savePng(zoom, 480, 240,
            '/tmp/snap/hair_pairs/zoom_${name}_${(strength * 100).round()}.png');
        // how far the hair actually moved
        double maxD = 0, sum = 0;
        int n = 0;
        for (int i = 0; i < w * h; i++) {
          if (stroke[i] == 0) continue;
          final int p = i * 4;
          final double d = math.max<int>((r.px[p] - px0[p]).abs(),
              math.max<int>((r.px[p + 1] - px0[p + 1]).abs(), (r.px[p + 2] - px0[p + 2]).abs()))
              .toDouble();
          if (d > maxD) maxD = d;
          sum += d;
          n++;
        }
        double br = 0, bg = 0, bb = 0, ar = 0, ag = 0, ab = 0;
        int m = 0;
        for (int i = 0; i < w * h; i++) {
          if (stroke[i] == 0) continue;
          final int p = i * 4;
          br += px0[p]; bg += px0[p + 1]; bb += px0[p + 2];
          ar += r.px[p]; ag += r.px[p + 1]; ab += r.px[p + 2];
          m++;
        }
        print('$name ${strength.toStringAsFixed(2)}: stroke mean '
            '${(br / m).round()}/${(bg / m).round()}/${(bb / m).round()} -> '
            '${(ar / m).round()}/${(ag / m).round()}/${(ab / m).round()}');
        print('$name strength ${strength.toStringAsFixed(2)}: '
            'mean change ${(sum / n).toStringAsFixed(1)}, max ${maxD.toStringAsFixed(0)} '
            '-> $path');
      }
    }
  });
}
