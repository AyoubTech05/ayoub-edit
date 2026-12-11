import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'tflite_opts.dart';

/// Hair segmentation. 256x256 RGB in (0..1), six class scores out, class 1 is
/// hair. Used to keep Hair Colour on the hair itself instead of on everything
/// the brush touched.
class HairSeg {
  HairSeg._(this._itp, this._iso);
  final Interpreter _itp;
  final IsolateInterpreter? _iso;
  static const int side = 256;
  static const int classes = 6;
  static const int hairClass = 1;

  static Future<HairSeg?> load() async {
    try {
      final ByteData data = await rootBundle.load('assets/models/hair_multiclass.tflite');
      final Interpreter itp = TfLiteOpts.build(
          model: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          threads: 2,
          tag: 'hair');
      IsolateInterpreter? iso;
      try {
        iso = await IsolateInterpreter.create(address: itp.address);
      } catch (e) {
        debugPrint('hair isolate: $e');
      }
      final HairSeg h = HairSeg._(itp, iso);
      // Constructing the interpreter is not proof it can run here; run a tile.
      final Float32List probe = await h.mask(Uint8List(side * side * 4), side, side);
      double s = 0;
      for (final double v in probe) {
        s += v;
      }
      debugPrint('hair model: ok, probe mean ${(s / probe.length).toStringAsFixed(3)}');
      return h;
    } catch (e) {
      debugPrint('hair model unusable: $e');
      return null;
    }
  }

  /// rgba8888 (w x h) -> per-pixel hair confidence (w*h), 0..1.
  Future<Float32List> mask(Uint8List rgba, int w, int h) async {
    final Float32List inBuf = Float32List(side * side * 3);
    for (int y = 0; y < side; y++) {
      int sy = (y * h) ~/ side;
      if (sy > h - 1) sy = h - 1;
      for (int x = 0; x < side; x++) {
        int sx = (x * w) ~/ side;
        if (sx > w - 1) sx = w - 1;
        final int si = (sy * w + sx) * 4;
        final int di = (y * side + x) * 3;
        inBuf[di] = rgba[si] / 255.0;
        inBuf[di + 1] = rgba[si + 1] / 255.0;
        inBuf[di + 2] = rgba[si + 2] / 255.0;
      }
    }
    final Float32List outBuf = Float32List(side * side * classes);
    final Uint8List inBytes = inBuf.buffer.asUint8List();
    final Uint8List outBytes = outBuf.buffer.asUint8List();
    final IsolateInterpreter? iso = _iso;
    if (iso != null) {
      await iso.run(inBytes, outBytes);
    } else {
      _itp.run(inBytes, outBytes);
    }
    final Uint8List raw = _itp.getOutputTensor(0).data;
    outBytes.setRange(0, outBytes.length < raw.length ? outBytes.length : raw.length, raw);
    final Float32List m = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      int my = (y * side) ~/ h;
      if (my > side - 1) my = side - 1;
      for (int x = 0; x < w; x++) {
        int mx = (x * side) ~/ w;
        if (mx > side - 1) mx = side - 1;
        final int o = (my * side + mx) * classes;
        double top = outBuf[o];
        for (int c = 1; c < classes; c++) {
          if (outBuf[o + c] > top) top = outBuf[o + c];
        }
        double sum = 0;
        for (int c = 0; c < classes; c++) {
          sum += math.exp(outBuf[o + c] - top);
        }
        m[y * w + x] = math.exp(outBuf[o + hairClass] - top) / sum;
      }
    }
    return m;
  }
}
