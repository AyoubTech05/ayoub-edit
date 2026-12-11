// Colour swap, measured the way the device uses it: the photo is decoded at its
// own size, the stroke is mapped from preview coordinates the way the screen
// maps it, the result is encoded to PNG and then decoded again, and every number
// is measured on that saved PNG.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

Future<Uint8List> _decodeBytes(Uint8List bytes, int? w) async {
  final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: w);
  final ui.Image im = (await c.getNextFrame()).image;
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Uint8List.fromList(bd!.buffer.asUint8List());
}

Future<Uint8List> _png(Uint8List px, int w, int h) async {
  final Completer<ui.Image> cc = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, cc.complete);
  final ui.Image im = await cc.future;
  final ByteData? png = await im.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void _case(String name, String photo, List<Offset> strokePreview, double boxW,
    double boxH, double swR, double swG, double swB) {
  test(name, () async {
    final Uint8List fileBytes = File(photo).readAsBytesSync();
    final Uint8List full = await _decodeBytes(fileBytes, null);
    // size from the decoded buffer
    final ui.Codec probe = await ui.instantiateImageCodec(fileBytes);
    final ui.Image pim = (await probe.getNextFrame()).image;
    final int w = pim.width, h = pim.height;
    pim.dispose();
    expect(full.length, w * h * 4);

    const double brush = 40;
    final double fit = math.min(boxW / w, boxH / h);
    final double k = 1 / fit;
    final double brushPx = brush * k;

    final Uint8List stroke = Uint8List(w * h);
    for (int i = 1; i < strokePreview.length; i++) {
      final Offset a = strokePreview[i - 1], b = strokePreview[i];
      final double ax = a.dx * k, ay = a.dy * k, bx = b.dx * k, by = b.dy * k;
      final int x0 = math.max(0, (math.min(ax, bx) - brushPx).floor());
      final int x1 = math.min(w - 1, (math.max(ax, bx) + brushPx).ceil());
      final int y0 = math.max(0, (math.min(ay, by) - brushPx).floor());
      final int y1 = math.min(h - 1, (math.max(ay, by) + brushPx).ceil());
      for (int y = y0; y <= y1; y++) {
        for (int x = x0; x <= x1; x++) {
          final double dx = bx - ax, dy = by - ay;
          final double len2 = dx * dx + dy * dy;
          double t = len2 == 0 ? 0 : ((x - ax) * dx + (y - ay) * dy) / len2;
          t = t.clamp(0.0, 1.0);
          final double px2 = ax + dx * t - x, py2 = ay + dy * t - y;
          if (px2 * px2 + py2 * py2 <= brushPx * brushPx) stroke[y * w + x] = 1;
        }
      }
    }

    final RecolourResult rr = recolourMasked(
        full, w, h, stroke, brushPx.round(), swR, swG, swB, 0.6,
        useSimilarity: false);
    final Uint8List saved = await _png(rr.px, w, h);
    // measure on the saved PNG, not on the function output
    final Uint8List back = await _decodeBytes(saved, null);
    File('/tmp/snap/masked_${name.split(' ').first}.png').writeAsBytesSync(saved);
    File('/tmp/snap/masked_${name.split(' ').first}_src.png')
        .writeAsBytesSync(await _png(full, w, h));

    final Uint8List dil = reachMask(stroke, w, h, math.max(3, (brushPx * 0.25).round()));
    final Int32List dist = Int32List(w * h);
    const int inf = 1 << 24;
    for (int i = 0; i < w * h; i++) {
      dist[i] = stroke[i] > 0 ? 0 : inf;
    }
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final int i = y * w + x;
        int d = dist[i];
        if (d == 0) continue;
        if (x > 0 && dist[i - 1] + 3 < d) d = dist[i - 1] + 3;
        if (y > 0 && dist[i - w] + 3 < d) d = dist[i - w] + 3;
        if (x > 0 && y > 0 && dist[i - w - 1] + 4 < d) d = dist[i - w - 1] + 4;
        if (x < w - 1 && y > 0 && dist[i - w + 1] + 4 < d) d = dist[i - w + 1] + 4;
        dist[i] = d;
      }
    }
    for (int y = h - 1; y >= 0; y--) {
      for (int x = w - 1; x >= 0; x--) {
        final int i = y * w + x;
        int d = dist[i];
        if (d == 0) continue;
        if (x < w - 1 && dist[i + 1] + 3 < d) d = dist[i + 1] + 3;
        if (y < h - 1 && dist[i + w] + 3 < d) d = dist[i + w] + 3;
        if (x < w - 1 && y < h - 1 && dist[i + w + 1] + 4 < d) d = dist[i + w + 1] + 4;
        if (x > 0 && y < h - 1 && dist[i + w - 1] + 4 < d) d = dist[i + w - 1] + 4;
        dist[i] = d;
      }
    }
    double maxDist = 0;
    int painted = 0;
    for (int i = 0; i < w * h; i++) {
      if (stroke[i] > 0) painted++;
    }
    int changedOutside = 0, changedInside = 0, inside = 0;
    double sumLumaIn = 0;
    int lumaN = 0;
    for (int i = 0; i < w * h; i++) {
      final int p = i * 4;
      final int d = (back[p] - full[p]).abs() +
          (back[p + 1] - full[p + 1]).abs() +
          (back[p + 2] - full[p + 2]).abs();
      if (dil[i] == 0) {
        // a 1-level difference can come from the PNG round trip; a real change
        // outside the clip would be far larger
        if (d > 2) changedOutside++;
        continue;
      }
      inside++;
      if (d > 0) {
        changedInside++;
        final double dd = dist[i] / 3.0;
        if (dd > maxDist) maxDist = dd;
      }
      final double l0 = luma(full[p], full[p + 1], full[p + 2]);
      final double l1 = luma(back[p], back[p + 1], back[p + 2]);
      sumLumaIn += (l1 - l0).abs() / math.max(1.0, l0);
      lumaN++;
    }
    // ignore: avoid_print
    final double shortSide = math.min(w, h).toDouble();
    print('$name ${w}x$h brushPx ${brushPx.round()}: painted '
        '${(100 * painted / (w * h)).toStringAsFixed(2)}% of frame, '
        'changedOutside $changedOutside, changedInside $changedInside/$inside, '
        'reach past paint ${maxDist.toStringAsFixed(0)} px = '
        '${(100 * maxDist / shortSide).toStringAsFixed(1)}% of short side, '
        'mean luma change ${(100 * sumLumaIn / math.max(1, lumaN)).toStringAsFixed(2)}%');
    expect(changedOutside, 0, reason: 'nothing outside the dilated stroke may change');
    expect(maxDist, lessThanOrEqualTo(brushPx * 0.21), reason: 'reach must be the soft edge');
    expect(sumLumaIn / math.max(1, lumaN), lessThan(0.03), reason: 'luminance must be preserved');
  });
}

void main() {
  _case('ppl_two + red', '/tmp/snap/app/photos/ppl_two.jpg', <Offset>[
    const Offset(300, 230),
    const Offset(360, 250),
    const Offset(420, 240),
  ], 390, 300, 200, 60, 60);

  _case('street + teal', '/tmp/snap/app/photos/street.jpg', <Offset>[
    const Offset(150, 190),
    const Offset(215, 205),
  ], 390, 300, 30, 160, 150);

  _case('lake + blue', '/tmp/snap/app/photos/water.jpg', <Offset>[
    const Offset(80, 200),
    const Offset(150, 215),
    const Offset(220, 205),
  ], 390, 300, 40, 90, 200);
}
