// Hair colour on a real portrait: the stroke sits on the hair, so the change
// must land on the hair. This measures where the change actually goes, with a
// hand-built hair mask standing in for the on-device hair model (the web build
// has no model, so the mask is supplied here instead).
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

void main() {
  test('hair colour lands on the hair, on ppl_hair.jpg', () async {
    const String photo = '/tmp/snap/app/photos/ppl_hair.jpg';
    const int w = 683;
    final Uint8List px0 = await _decode(photo, w);
    final int h = px0.length ~/ (w * 4);

    // stand-in hair mask: dark pixels in the upper part of the frame, with the
    // face box excluded. The stroke centre is the middle of that mask, so it
    // always sits on hair.
    final Float32List hair = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int p = (y * w + x) * 4;
        final double l = luma(px0[p], px0[p + 1], px0[p + 2]);
        final bool face = x > 290 && x < 490 && y > 140 && y < 420;
        if (l < 120 && y < 680 && !face) hair[y * w + x] = 1;
      }
    }
    // a point solidly inside the hair: a disc of radius 22 that is all hair
    int sx = w ~/ 2, sy = h ~/ 4;
    bool found = false;
    for (int y = 30; y < h - 30 && !found; y++) {
      for (int x = 30; x < w - 30; x++) {
        if (hair[y * w + x] < 0.5) continue;
        bool ok = true;
        for (int dy = -22; dy <= 22 && ok; dy += 4) {
          for (int dx = -22; dx <= 22; dx += 4) {
            if (dx * dx + dy * dy > 22 * 22) continue;
            if (hair[(y + dy) * w + x + dx] < 0.5) {
              ok = false;
              break;
            }
          }
        }
        if (ok) {
          sx = x;
          sy = y;
          found = true;
          break;
        }
      }
    }
    final Uint8List stroke = Uint8List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int dx = x - sx, dy = y - sy;
        if (dx * dx + dy * dy <= 30 * 30) stroke[y * w + x] = 1;
      }
    }

    final Uint8List px = Uint8List.fromList(px0);
    final RecolourResult rr = recolourMasked(
      px, w, h, stroke, 60, 107, 62, 34, 0.6,
      hair: hair, hw: w, hh: h, hairIsTarget: true, useSimilarity: false,
    );
    px.setAll(0, rr.px);
    final int ci = (sy * w + sx) * 4;
    // ignore: avoid_print
    print('centre: src ${px0[ci]},${px0[ci + 1]},${px0[ci + 2]} out ${px[ci]},${px[ci + 1]},${px[ci + 2]} '
        'alpha ${rr.alpha[sy * w + sx].toStringAsFixed(3)} hair ${hair[sy * w + sx]}');

    // the region the tool grew from the stroke, intersected with the hair mask
    int inHair = 0, outHair = 0, inHairChanged = 0, outHairChanged = 0;
    double sumIn = 0, sumOut = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = y * w + x;
        final int dx = x - sx, dy = y - sy;
        if (dx * dx + dy * dy > 90 * 90) continue; // near the stroke
        final int p = i * 4;
        final int d = ((px[p] - px0[p]).abs() +
                (px[p + 1] - px0[p + 1]).abs() +
                (px[p + 2] - px0[p + 2]).abs()) ~/
            3;
        if (hair[i] > 0.5 && rr.alpha[i] > 0.05) {
          inHair++;
          sumIn += d;
          if (d > 2) inHairChanged++;
        } else if (hair[i] <= 0.5 && rr.alpha[i] > 0.05) {
          outHair++;
          sumOut += d;
          if (d > 2) outHairChanged++;
        }
      }
    }
    // ignore: avoid_print
    print('hair colour: region ${rr.regionPx} px, '
        'hair in region ${inHairChanged}/${inHair} changed, mean ${(sumIn / math.max(1, inHair)).toStringAsFixed(1)}; '
        'skin/background in region ${outHairChanged}/${outHair} changed, mean ${(sumOut / math.max(1, outHair)).toStringAsFixed(1)}');
    // colour swap must keep doing the opposite: hair untouched
    final Uint8List pxSwap = Uint8List.fromList(px0);
    final RecolourResult rs = recolourMasked(pxSwap, w, h, stroke, 60, 200, 60, 60, 0.6,
        hair: hair, hw: w, hh: h, useSimilarity: false);
    pxSwap.setAll(0, rs.px);
    int swapInHairChanged = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = y * w + x;
        final int dx = x - sx, dy = y - sy;
        if (dx * dx + dy * dy > 90 * 90 || hair[i] < 0.5) continue;
        final int p = i * 4;
        final int d = ((pxSwap[p] - px0[p]).abs() +
                (pxSwap[p + 1] - px0[p + 1]).abs() +
                (pxSwap[p + 2] - px0[p + 2]).abs()) ~/
            3;
        if (d > 6) swapInHairChanged++;
      }
    }
    // ignore: avoid_print
    print('colour swap on the same stroke: $swapInHairChanged/${inHair} hair pixels changed');
    expect(swapInHairChanged * 100, lessThan(inHair * 5), reason: 'colour swap must leave hair alone');
    expect(inHairChanged * 100, greaterThan(inHair * 65), reason: 'hair colour must change the hair');
    expect(sumOut / math.max(1, outHair), lessThan(2.0), reason: 'hair colour must not touch skin or background');

    await _savePng(px, w, h, '/tmp/snap/hair_after.png');
    await _savePng(px0, w, h, '/tmp/snap/hair_before.png');
  });
}
