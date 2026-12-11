// Where does the row banding in the hair patch come from: the recolour, or how
// the stroke is applied? Same region, plain rectangular mask, no hair mask.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/recolour.dart';

Future<Uint8List> _decode(String path) async {
  final Uint8List bytes = File(path).readAsBytesSync();
  final ui.Codec c = await ui.instantiateImageCodec(bytes);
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

String _grad(Uint8List px, int w, int h, int x0, int y0, int x1, int y1) {
  double sv = 0, sh = 0;
  int nv = 0, nh = 0;
  double l(int x, int y) {
    final int p = (y * w + x) * 4;
    return 0.299 * px[p] + 0.587 * px[p + 1] + 0.114 * px[p + 2];
  }

  for (int y = y0 + 1; y < y1; y++) {
    for (int x = x0; x < x1; x++) {
      sv += (l(x, y) - l(x, y - 1)).abs();
      nv++;
    }
  }
  for (int y = y0; y < y1; y++) {
    for (int x = x0 + 1; x < x1; x++) {
      sh += (l(x, y) - l(x - 1, y)).abs();
      nh++;
    }
  }
  return 'vertical ${(sv / nv).toStringAsFixed(2)}, horizontal ${(sh / nh).toStringAsFixed(2)}';
}

void main() {
  test('hair banding source', () async {
    const String photo = '/tmp/snap/app/photos/ppl_hair.jpg';
    final Uint8List px0 = await _decode(photo);
    final int w = 683;
    final int h = px0.length ~/ (w * 4);
    print('photo ${w}x$h');
    Directory('/tmp/snap/hair_band').createSync(recursive: true);

    // same region as the pairs: a 60 px square inside the disc at 376,62
    const int cx = 376, cy = 62, half = 60;
    final int rx0 = cx - half, ry0 = cy - half, rx1 = cx + half, ry1 = cy + half;
    print('before, rect inside: ${_grad(px0, w, h, rx0, ry0, rx1, ry1)}');
    print('before, rect above background: '
        '${_grad(px0, w, h, 40, 10, 200, 30)}');

    final Uint8List rect = Uint8List(w * h);
    for (int y = ry0; y < ry1; y++) {
      for (int x = rx0; x < rx1; x++) {
        rect[y * w + x] = 1;
      }
    }
    for (final List<Object> c in <List<Object>>[
      <Object>['platinum', 0xFF8A8F98],
      <Object>['blonde', 0xFFD9B26A],
    ]) {
      final int argb = c[1] as int;
      final RecolourResult r = recolourMasked(
          px0, w, h, rect, 60, ((argb >> 16) & 0xFF).toDouble(),
          ((argb >> 8) & 0xFF).toDouble(), (argb & 0xFF).toDouble(), 1.0,
          useSimilarity: false, moveLuma: true);
      print('${c[0]} rect mask, after inside: '
          '${_grad(r.px, w, h, rx0, ry0, rx1, ry1)}');
      // crop pair, 1:1, no zoom, so the harness itself adds nothing
      final Uint8List out = Uint8List(half * 2 * 2 * half * 2 * 4);
      final int ow = half * 4;
      for (int y = 0; y < half * 2; y++) {
        for (int x = 0; x < ow; x++) {
          final int s = ((ry0 + y) * w + (rx0 + x)) * 4;
          final int d = (y * ow + x) * 4;
          final int src = x < half * 2 ? s : s + (x - half * 2) * 4;
          final Uint8List buf = x < half * 2 ? px0 : r.px;
          for (int ch = 0; ch < 4; ch++) {
            out[d + ch] = buf[src + ch];
          }
        }
      }
      await _savePng(out, ow, half * 2, '/tmp/snap/hair_band/rect_${c[0]}.png');
    }
  });
}
