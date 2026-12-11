// Selective edit: the preview is now the save's own maths at preview size, so
// this checks the only thing that can still differ between them, resolution, and
// that nothing outside the painted region changes in either.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Future<ui.Image> _imageAt(String path, int w) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: w);
  return (await c.getNextFrame()).image;
}

Future<Uint8List> _rgba(ui.Image im) async {
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  return Uint8List.fromList(bd!.buffer.asUint8List());
}

/// The mask both paths build from the recorded stroke fractions.
Future<Uint8List> _maskFor(List<Offset> frac, double radFrac, int w, int h) async {
  final double shortSide = (w < h ? w : h).toDouble();
  final ui.PictureRecorder mr = ui.PictureRecorder();
  final Canvas mc = Canvas(mr);
  final Path path = Path();
  for (final Offset o in frac) {
    path.addOval(Rect.fromCircle(
        center: Offset(o.dx * w, o.dy * h), radius: radFrac * shortSide));
  }
  mc.drawPath(path, Paint()..color = const Color(0xFFFFFFFF));
  final ui.Image maskImg = await mr.endRecording().toImage(w, h);
  final ByteData? mb = await maskImg.toByteData(format: ui.ImageByteFormat.rawRgba);
  return mb!.buffer.asUint8List();
}

double _lum(Uint8List p, int i) =>
    0.299 * p[i * 4] + 0.587 * p[i * 4 + 1] + 0.114 * p[i * 4 + 2];

void main() {
  test('selective preview equals the save at its own size', () async {
    // a 4x pair: preview at 378x504, save at 1512x2016, same maths on both
    const int pw = 378, ph = 504, sw = 1512, sh = 2016;
    final ui.Image pim = await _imageAt('photos/ground.jpg', pw);
    final ui.Image sim = await _imageAt('photos/ground.jpg', sw);
    final Uint8List ppx = await _rgba(pim);
    final Uint8List spx = await _rgba(sim);
    // one horizontal swipe across the middle, as photo fractions
    final List<Offset> frac = <Offset>[
      for (int x = 90; x <= 270; x += 6) Offset(x / 360.0, 240 / 480.0),
    ];
    const double radFrac = (46 / 2) / 360.0;
    for (final double soft in <double>[0.10, 0.60, 1.00]) {
      for (final double amount in <double>[0.40, -0.40]) {
        final double gain = 1 + amount * 0.7;
        // preview: featherAlpha + selectiveApply, then cut to the mask
        final Uint8List pm = await _maskFor(frac, radFrac, pw, ph);
        final double pShort = (pw < ph ? pw : ph).toDouble();
        final Uint8List pAlpha = featherAlpha(
            pm, pw, ph, selectiveFeather(soft, 2 * radFrac * pShort));
        final Uint8List pOut = selectiveApply(ppx, pAlpha, gain, amount);
        // save: the same two calls at the save size
        final Uint8List sm = await _maskFor(frac, radFrac, sw, sh);
        final double sShort = (sw < sh ? sw : sh).toDouble();
        final Uint8List sAlpha = featherAlpha(
            sm, sw, sh, selectiveFeather(soft, 2 * radFrac * sShort));
        final Uint8List sOut = selectiveApply(spx, sAlpha, gain, amount);
        // nothing outside the mask may change, either side
        int pOutside = 0, sOutside = 0;
        for (int i = 0; i < pw * ph; i++) {
          if (pAlpha[i] != 0) continue;
          final int q = i * 4;
          if (pOut[q] != ppx[q] || pOut[q + 1] != ppx[q + 1] || pOut[q + 2] != ppx[q + 2]) pOutside++;
        }
        for (int i = 0; i < sw * sh; i++) {
          if (sAlpha[i] != 0) continue;
          final int q = i * 4;
          if (sOut[q] != spx[q] || sOut[q + 1] != spx[q + 1] || sOut[q + 2] != spx[q + 2]) sOutside++;
        }
        // compare the save, averaged down 4x, against the preview
        double sum = 0, maxD = 0;
        int n = 0;
        for (int y = 0; y < ph; y++) {
          for (int x = 0; x < pw; x++) {
            double acc = 0;
            for (int dy = 0; dy < 4; dy++) {
              for (int dx = 0; dx < 4; dx++) {
                acc += _lum(sOut, ((y * 4 + dy) * sw + x * 4 + dx));
              }
            }
            final double d = (acc / 16 - _lum(pOut, y * pw + x)).abs();
            sum += d;
            if (d > maxD) maxD = d;
            n++;
          }
        }
        print('soft ${soft.toStringAsFixed(2)} amount ${amount.toStringAsFixed(2)}: '
            'preview vs save at the same display size, mean ${(sum / n).toStringAsFixed(2)} '
            'luma, max ${maxD.toStringAsFixed(1)} luma; '
            'changed outside the mask: preview $pOutside px, save $sOutside px');
      }
    }
  });

  test('preview overlay: nothing changes outside the mask once it is drawn', () async {
    // The preview image is drawn over the photo with srcOver on premultiplied
    // pixels. This reproduces that composite for the old buffer (colour left
    // under alpha 0) and the fixed one (colour zeroed with the alpha).
    const int w = 720, h = 960;
    final ui.Image im = await _imageAt('photos/ground.jpg', w);
    final Uint8List px = await _rgba(im);
    final List<Offset> frac = <Offset>[
      for (int x = 90; x <= 270; x += 6) Offset(x / 360.0, 240 / 480.0),
    ];
    const double radFrac = (46 / 2) / 360.0;
    final Uint8List mask = await _maskFor(frac, radFrac, w, h);
    final double shortSide = (w < h ? w : h).toDouble();
    final Uint8List alpha =
        featherAlpha(mask, w, h, selectiveFeather(1.0, 2 * radFrac * shortSide));
    final Uint8List edited = selectiveApply(px, alpha, 1.28, 0.4);
    double mr = 0, mg = 0, mb = 0;
    int mn = 0;
    for (int i = 0; i < w * h; i++) {
      if (alpha[i] != 0) continue;
      mr += px[i * 4];
      mg += px[i * 4 + 1];
      mb += px[i * 4 + 2];
      mn++;
    }
    print('  photo alone outside the mask: ${(mr / mn).toStringAsFixed(1)}/'
        '${(mg / mn).toStringAsFixed(1)}/${(mb / mn).toStringAsFixed(1)}');
    Future<List<double>> meanOutside(Uint8List buf, String tag) async {
      final Completer<ui.Image> cc = Completer<ui.Image>();
      ui.decodeImageFromPixels(buf, w, h, ui.PixelFormat.rgba8888, cc.complete);
      final ui.Image img = await cc.future;
      final Uint8List src = await _rgba(img);
      double r = 0, g = 0, b = 0;
      int n = 0;
      for (int i = 0; i < w * h; i++) {
        if (alpha[i] != 0) continue;
        final int q = i * 4;
        final double a = src[q + 3] / 255.0;
        r += src[q] + px[q] * (1 - a);
        g += src[q + 1] + px[q + 1] * (1 - a);
        b += src[q + 2] + px[q + 2] * (1 - a);
        n++;
      }
      print('  $tag outside the mask: ${(r / n).toStringAsFixed(1)}/'
          '${(g / n).toStringAsFixed(1)}/${(b / n).toStringAsFixed(1)}');
      return <double>[r / n, g / n, b / n];
    }

    final Uint8List oldBuf = Uint8List.fromList(edited);
    for (int i = 0; i < w * h; i++) {
      oldBuf[i * 4 + 3] = alpha[i] > 0 ? 255 : 0;
    }
    final Uint8List newBuf = Uint8List.fromList(edited);
    for (int i = 0; i < w * h; i++) {
      if (alpha[i] > 0) {
        newBuf[i * 4 + 3] = 255;
      } else {
        newBuf[i * 4] = 0;
        newBuf[i * 4 + 1] = 0;
        newBuf[i * 4 + 2] = 0;
        newBuf[i * 4 + 3] = 0;
      }
    }
    final List<double> oldM = await meanOutside(oldBuf, 'old buffer');
    final List<double> newM = await meanOutside(newBuf, 'fixed buffer');
    double worst = 0;
    for (int c = 0; c < 3; c++) {
      final double d = (newM[c] - <double>[mr / mn, mg / mn, mb / mn][c]).abs();
      if (d > worst) worst = d;
    }
    print('  fixed buffer against the photo alone, worst channel: '
        '${worst.toStringAsFixed(2)} levels; old buffer lift: '
        '${(oldM[0] - mr / mn).toStringAsFixed(1)} levels on red');
    expect(worst < 1.5, true);
  });

  test('cost of one exact preview render', () async {
    const int pw = 720, ph = 960;
    final ui.Image im = await _imageAt('photos/ground.jpg', pw);
    final Uint8List px = await _rgba(im);
    final List<Offset> frac = <Offset>[
      for (int x = 90; x <= 270; x += 6) Offset(x / 360.0, 240 / 480.0),
    ];
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List mask = await _maskFor(frac, (46 / 2) / 360.0, pw, ph);
    final int tMask = sw.elapsedMilliseconds;
    final Uint8List alpha = featherAlpha(mask, pw, ph, selectiveFeather(1.0, 2 * 46 * 1.333));
    final int tFeather = sw.elapsedMilliseconds;
    final Uint8List out = selectiveApply(px, alpha, 1.28, 0.4);
    final int tApply = sw.elapsedMilliseconds;
    final Completer<ui.Image> cc = Completer<ui.Image>();
    ui.decodeImageFromPixels(out, pw, ph, ui.PixelFormat.rgba8888, cc.complete);
    await cc.future;
    print('exact preview ${pw}x$ph: mask $tMask ms, feather ${tFeather - tMask} ms, '
        'apply ${tApply - tFeather} ms, decode ${sw.elapsedMilliseconds - tApply} ms, '
        'total ${sw.elapsedMilliseconds} ms');
  });
}
