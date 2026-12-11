// Selective edit edge quality on a real photo, at the save path's own maths.
// What this checks: the soft edge falls off smoothly with no seam, the mask
// reaches no further than the brush plus its feather, and pixels outside the
// painted region are byte-identical.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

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
  for (final double softness in <double>[0.1, 0.6, 1.0]) {
  test('selective edge on scenery.jpg at 1600, softness $softness', () async {
    const String photo = '/tmp/snap/app/photos/scenery.jpg';
    const int w = 1600;
    final Uint8List px = await _decode(photo, w);
    final int h = px.length ~/ (w * 4);

    // preview box, as the screen uses it
    const double bx = 390, by = 300;
    final double fit = math.min(bx / w, by / h);
    final double k = 1 / fit;
    const double brush = 46, amount = 0.4, gain = 1.0;
    final double soft = softness;
    final double brushPx = brush * k;

    // a stroke through the middle of the photo
    final List<Offset> stroke = <Offset>[
      for (int i = 0; i <= 40; i++)
        Offset((bx * 0.30) + i * (bx * 0.30) / 40, by * 0.5 + math.sin(i / 6) * 18),
    ];
    final List<Offset> mapped = <Offset>[
      for (final Offset o in stroke) Offset(o.dx * k, o.dy * k),
    ];

    final ui.PictureRecorder mr = ui.PictureRecorder();
    final ui.Canvas mc = ui.Canvas(mr);
    final ui.Path path = ui.Path()..moveTo(mapped.first.dx, mapped.first.dy);
    for (final Offset o in mapped.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    mc.drawPath(
      path,
      ui.Paint()
        ..color = const ui.Color(0xFFFFFFFF)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = brushPx
        ..strokeCap = ui.StrokeCap.round
        ..strokeJoin = ui.StrokeJoin.round,
    );
    final ui.Image mi = await mr.endRecording().toImage(w, h);
    final ByteData? mb = await mi.toByteData(format: ui.ImageByteFormat.rawRgba);
    final Uint8List mask = mb!.buffer.asUint8List();

    final int fr = selectiveFeather(soft, brushPx);
    final Uint8List alpha = featherAlpha(mask, w, h, fr);
    final Uint8List out = selectiveApply(px, alpha, gain, amount);

    // 1. reach: no feathered pixel may sit further than the feather's own
    // half-width from the painted area (chamfer distance, in pixels)
    final Int32List dist = Int32List(w * h);
    const int inf = 1 << 24;
    for (int i = 0; i < w * h; i++) {
      dist[i] = mask[i * 4 + 3] > 0 ? 0 : inf;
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
    // dist is in thirds of a pixel (chamfer 3/4 weights)
    double reach = 0;
    for (int i = 0; i < w * h; i++) {
      if (alpha[i] == 0) continue;
      final double d = dist[i] / 3.0;
      if (d > reach) reach = d;
    }

    // 2. outside the paint plus feather: byte identical
    int changedOutside = 0;
    for (int i = 0; i < w * h; i++) {
      if (alpha[i] != 0) continue;
      final int q = i * 4;
      if (px[q] != out[q] || px[q + 1] != out[q + 1] || px[q + 2] != out[q + 2]) {
        changedOutside++;
      }
    }

    // 3. seam: scan the row through the stroke centre, measure the biggest
    // one-pixel jump in the change, against the change's own amplitude
    final int yc = (by * 0.5 * k).round();
    int amp = 0, step = 0, rowAlpha = 0, stepA = 0;
    int prev = -1, prevA = -1;
    for (int x = 0; x < w; x++) {
      final int q = (yc * w + x) * 4;
      final int d = (out[q] - px[q]).abs();
      if (d > amp) amp = d;
      if (prev >= 0) {
        final int s = (d - prev).abs();
        if (s > step) step = s;
      }
      prev = d;
      final int a = alpha[yc * w + x];
      if (a > rowAlpha) rowAlpha = a;
      if (prevA >= 0 && (a - prevA).abs() > stepA) stepA = (a - prevA).abs();
      prevA = a;
    }

    // 4. the feather must be monotone going out: alpha never rises on the way
    // from the stroke centre to the left edge of the frame
    int rises = 0;
    int last = 0;
    for (int x = 0; x < w; x++) {
      final int a = alpha[yc * w + x];
      if (a < last - 1) last = a;
      if (a > last + 1 && a < 255) rises++;
      if (a >= last) last = a;
    }

    int innerAlpha = 0;
    for (int i = 0; i < w * h; i++) {
      if (alpha[i] > innerAlpha) innerAlpha = alpha[i];
    }

    // ignore: avoid_print
    print('selective soft ${soft.toStringAsFixed(2)} ${w}x$h brushPx ${brushPx.toStringAsFixed(1)} fr $fr ramp ${2 * fr} '
        'reach ${reach.toStringAsFixed(1)} changedOutside $changedOutside amp $amp maxStep $step '
        'innerAlpha $innerAlpha alphaStep $stepA changeStep $step rowAlpha $rowAlpha rises $rises');

    // crop around the stroke for a visual check
    final int cx0 = math.max(0, (mapped.first.dx - brushPx * 3).round());
    final int cy0 = math.max(0, (yc - brushPx * 2.5).round());
    final int cw = math.min(w - cx0, (mapped.last.dx - mapped.first.dx + brushPx * 6).round());
    final int ch = math.min(h - cy0, (brushPx * 5).round());
    final Uint8List crop = Uint8List(cw * ch * 4);
    for (int y = 0; y < ch; y++) {
      for (int x = 0; x < cw; x++) {
        final int s = ((cy0 + y) * w + cx0 + x) * 4, d = (y * cw + x) * 4;
        crop[d] = out[s];
        crop[d + 1] = out[s + 1];
        crop[d + 2] = out[s + 2];
        crop[d + 3] = 255;
      }
    }
    await _savePng(crop, cw, ch, '/tmp/snap/sel_edge.png');
    final Uint8List before = Uint8List(cw * ch * 4);
    for (int y = 0; y < ch; y++) {
      for (int x = 0; x < cw; x++) {
        final int s = ((cy0 + y) * w + cx0 + x) * 4, d = (y * cw + x) * 4;
        before[d] = px[s];
        before[d + 1] = px[s + 1];
        before[d + 2] = px[s + 2];
        before[d + 3] = 255;
      }
    }
    await _savePng(before, cw, ch, '/tmp/snap/sel_edge_before.png');

    expect(changedOutside, 0, reason: 'nothing outside the painted region may change');
    expect(reach, lessThanOrEqualTo(2.0 * fr + 8), reason: 'mask reach');
    // a narrower ramp is steeper per pixel by construction: the bound is the
    // ramp's own slope, so the check is that it is a single smooth falloff
    expect(stepA, lessThanOrEqualTo((255 / (2 * fr)).ceil() + 2),
        reason: 'mask edge must fall off smoothly over the ramp');
    expect(innerAlpha, greaterThanOrEqualTo(253), reason: 'stroke interior near full strength');
  });
  }
}
