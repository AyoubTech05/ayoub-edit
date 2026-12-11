import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/edge_blend.dart';
import 'package:photoedit/tools.dart';

/// The enhancer's post-processing must not change the exposure of its own
/// output. This feeds a model-sized copy of a real photo through the same
/// edge blend and detail blend the enhancer runs, and measures the luma.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('edge blend and detail blend keep the exposure', () async {
    const String path = '/tmp/snap/app/photos/scenery.jpg';
    final Uint8List bytes = File(path).readAsBytesSync();
    final ui.Codec c = await ui.instantiateImageCodec(bytes, targetWidth: 320, targetHeight: 240);
    final ui.FrameInfo f = await c.getNextFrame();
    final int w = f.image.width, h = f.image.height;
    final ByteData? bd = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final Uint8List src = bd!.buffer.asUint8List();
    // a stand-in for the model output: the same picture at 4x, as the model would return
    const int scale = 4;
    final int ow = w * scale, oh = h * scale;
    final Uint8List out = Uint8List(ow * oh * 4);
    for (int y = 0; y < oh; y++) {
      for (int x = 0; x < ow; x++) {
        final int si = ((y ~/ scale) * w + (x ~/ scale)) * 4;
        final int di = (y * ow + x) * 4;
        out[di] = src[si];
        out[di + 1] = src[si + 1];
        out[di + 2] = src[si + 2];
        out[di + 3] = 255;
      }
    }
    double luma(Uint8List p, int n) {
      int s = 0;
      for (int i = 0, q = 0; i < n; i++, q += 4) {
        s += (p[q] * 77 + p[q + 1] * 150 + p[q + 2] * 29) >> 8;
      }
      return s / n;
    }

    final double before = luma(out, ow * oh);
    final Uint8List blended = edgeBlend(out, src, w, h, ow, oh);
    final double afterEdge = luma(blended, ow * oh);
    enhanceDetailBack(out, blended, ow, oh);
    final double afterDetail = luma(blended, ow * oh);
    print('POST luma model-shape ${before.toStringAsFixed(1)} -> after edgeBlend '
        '${afterEdge.toStringAsFixed(1)} -> after detailBack ${afterDetail.toStringAsFixed(1)}');
    expect((afterEdge - before).abs(), lessThan(3), reason: 'edgeBlend must not shift exposure');
    expect((afterDetail - afterEdge).abs(), lessThan(3), reason: 'detailBack must not shift exposure');
  });
}
