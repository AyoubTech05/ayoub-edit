import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'tflite_opts.dart';

import 'seg_merge.dart';

/// On-device person segmentation. Person model A (MobileNetV2 family): 257x257 RGB in,
/// 257x257 x 21 class scores out, class 15 is "person".
class Segmenter {
  Segmenter._(this._itp, this._iso, this._sf);
  final Interpreter _itp;
  final IsolateInterpreter? _iso;
  /// Second, sharper person model B (256x256). Null when it could not load: model A alone is used then.
  final Interpreter? _sf;
  static const int side = 257;
  static const int classes = 21;
  static const int personClass = 15;
  bool _loggedUse = false;

  static Future<Segmenter?> load() async {
    try {
      final ByteData data = await rootBundle.load('assets/models/person_a.tflite');
      final Uint8List bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final Interpreter itp =
          TfLiteOpts.build(model: bytes, threads: 2, tag: 'person_a');
      IsolateInterpreter? iso;
      try {
        iso = await IsolateInterpreter.create(address: itp.address);
      } catch (e) {
        debugPrint('seg isolate: $e');
      }
      Interpreter? sf;
      try {
        final ByteData sd = await rootBundle.load('assets/models/person_b.tflite');
        sf = TfLiteOpts.build(
            model: sd.buffer.asUint8List(sd.offsetInBytes, sd.lengthInBytes),
            threads: 2,
            tag: 'person_b');
      } catch (e) {
        debugPrint('seg2 load: $e');
      }
      final Segmenter seg = Segmenter._(itp, iso, sf);
      final Interpreter? sf2 = seg._sf;
      if (sf2 != null) {
        // Proving it loads is not enough: a model can construct and still fail on
        // this runtime. Run one real tile through it and drop it if that fails.
        try {
          final Uint8List probe = Uint8List(256 * 256 * 4);
          for (int i = 0; i < 256 * 256; i++) {
            probe[i * 4] = i % 255;
            probe[i * 4 + 1] = (i * 3) % 255;
            probe[i * 4 + 2] = (i * 7) % 255;
            probe[i * 4 + 3] = 255;
          }
          final Float32List pm = seg._selfie(sf2, probe, 256, 256);
          debugPrint('seg2 load: ok, probe share ${_share(pm)}');
        } catch (e) {
          debugPrint('seg2 unusable: $e');
          return Segmenter._(itp, iso, null);
        }
      }
      return seg;
    } catch (e) {
      debugPrint('seg load: $e');
      return null;
    }
  }

  /// rgba8888 (w x h) -> per-pixel person confidence (w*h), 0..1.
  Future<Float32List> mask(Uint8List rgba, int w, int h) async {
    if (!_loggedUse) {
      _loggedUse = true;
      debugPrint('seg2 first use: model B ${_sf != null ? "ready" : "missing"}');
    }
    Float32List broad = await _modelA(rgba, w, h);
    if (_shareNum(broad) < 0.005) {
      final Float32List rescue = await _modelACrops(rgba, w, h);
      if (rescue.isNotEmpty) {
        broad = rescue;
        debugPrint('segmenter rescue: whole frame found nobody, crops found '
            '${_share(rescue)}');
      } else {
        debugPrint('segmenter rescue: whole frame and centre crop found nobody');
      }
    }
    final Interpreter? sf = _sf;
    if (sf == null) {
      // Say which path ran: with model B missing this used to be silent, and a
      // missing model looked exactly like a clean run.
      debugPrint('segmenter shares: a=${_share(broad)} b=none (model B not loaded) '
          'merged=- final=${_share(broad)}');
      return broad;
    }
    try {
      // The sharp model is a portrait model: on a wide scene it marks bright sky as person.
      // So it is run on a square crop around the semantic core instead of the whole frame.
      int minX = w, minY = h, maxX = -1, maxY = -1, cnt = 0;
      for (int y = 0; y < h; y++) {
        final int row = y * w;
        for (int x = 0; x < w; x++) {
          if (broad[row + x] > 0.5) {
            cnt++;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      Float32List crisp;
      if (cnt < w * h * 0.002) {
        crisp = _selfie(sf, rgba, w, h);
      } else {
        final int cw = maxX - minX + 1, ch = maxY - minY + 1;
        int x0 = math.max(0, minX - (cw * 0.35).round());
        int y0 = math.max(0, minY - (ch * 0.35).round());
        int x1 = math.min(w - 1, maxX + (cw * 0.35).round());
        int y1 = math.min(h - 1, maxY + (ch * 0.35).round());
        final int sq = math.max(x1 - x0 + 1, y1 - y0 + 1);
        x0 = math.max(0, math.min(x0, (x0 + x1 + 1 - sq) ~/ 2));
        y0 = math.max(0, math.min(y0, (y0 + y1 + 1 - sq) ~/ 2));
        x1 = math.min(w, x0 + sq);
        y1 = math.min(h, y0 + sq);
        final int cwid = x1 - x0, chei = y1 - y0;
        final Uint8List sub = Uint8List(cwid * chei * 4);
        for (int y = 0; y < chei; y++) {
          final int s0 = ((y0 + y) * w + x0) * 4;
          sub.setRange(y * cwid * 4, (y + 1) * cwid * 4, rgba, s0);
        }
        final Float32List small = _selfie(sf, sub, cwid, chei);
        crisp = Float32List(w * h);
        for (int y = 0; y < chei; y++) {
          final int d0 = (y0 + y) * w + x0;
          crisp.setRange(d0, d0 + cwid, small, y * cwid);
        }
      }
      final Float32List merged = segMerge(crisp, broad, w, h);
      final Float32List out = segBlobPass(merged, broad, w, h);
      debugPrint('segmenter shares: a=${_share(broad)} b=${_share(crisp)} '
          'merged=${_share(merged)} final=${_share(out)}');
      return out;
    } catch (e) {
      debugPrint('seg2 run: $e');
      return broad;
    }
  }

  /// The whole-frame pass can miss people who are small, partly hidden or
  /// lost in a busy scene. When it finds nobody, the same model is run on a
  /// centre crop and four overlapping quadrants, and the strongest value per
  /// pixel wins. Only used as a rescue: if the centre crop sees nobody either,
  /// the frame is treated as having no subject.
  Future<Float32List> _modelACrops(Uint8List rgba, int w, int h) async {
    final int shortSide = math.min(w, h);
    final List<List<double>> boxes = <List<double>>[
      <double>[0.50, 0.50, 0.72],
      <double>[0.30, 0.30, 0.55],
      <double>[0.70, 0.30, 0.55],
      <double>[0.30, 0.70, 0.55],
      <double>[0.70, 0.70, 0.55],
    ];
    final Float32List best = Float32List(w * h);
    for (int bi = 0; bi < boxes.length; bi++) {
      final List<double> b = boxes[bi];
      int cs = (shortSide * b[2]).round();
      if (cs < 64) cs = 64;
      if (cs > shortSide) cs = shortSide;
      int x0 = (w * b[0] - cs / 2).round();
      int y0 = (h * b[1] - cs / 2).round();
      x0 = x0.clamp(0, math.max(0, w - cs));
      y0 = y0.clamp(0, math.max(0, h - cs));
      final int cw = math.min(cs, w - x0), ch = math.min(cs, h - y0);
      if (cw < 32 || ch < 32) continue;
      final Uint8List sub = Uint8List(cw * ch * 4);
      for (int y = 0; y < ch; y++) {
        final int s0 = ((y0 + y) * w + x0) * 4;
        sub.setRange(y * cw * 4, (y + 1) * cw * 4, rgba, s0);
      }
      final Float32List m = await _modelA(sub, cw, ch);
      // Nothing in the middle of the frame means there is no subject to rescue.
      if (bi == 0 && _shareNum(m) < 0.03) return Float32List(0);
      for (int y = 0; y < ch; y++) {
        final int d0 = (y0 + y) * w + x0;
        final int s0 = y * cw;
        for (int x = 0; x < cw; x++) {
          final double v = m[s0 + x];
          if (v > best[d0 + x]) best[d0 + x] = v;
        }
      }
    }
    return best;
  }

  static double _shareNum(Float32List m) {
    if (m.isEmpty) return 0;
    int on = 0, n = 0;
    for (int i = 0; i < m.length; i += 3) {
      n++;
      if (m[i] > 0.5) on++;
    }
    return n == 0 ? 0 : on / n;
  }

  /// Selfie model: 256x256 RGB in (0..1), 256x256x1 person confidence out.
  Float32List _selfie(Interpreter sf, Uint8List rgba, int w, int h) {
    const int s = 256;
    final Float32List inBuf = Float32List(s * s * 3);
    for (int y = 0; y < s; y++) {
      final double fy = ((y + 0.5) * h / s - 0.5).clamp(0.0, h - 1.0);
      final int y0 = fy.floor(), y1 = math.min(h - 1, y0 + 1);
      final double ty = fy - y0;
      for (int x = 0; x < s; x++) {
        final double fx = ((x + 0.5) * w / s - 0.5).clamp(0.0, w - 1.0);
        final int x0 = fx.floor(), x1 = math.min(w - 1, x0 + 1);
        final double tx = fx - x0;
        for (int c = 0; c < 3; c++) {
          final double a = rgba[(y0 * w + x0) * 4 + c] * (1 - tx) + rgba[(y0 * w + x1) * 4 + c] * tx;
          final double b = rgba[(y1 * w + x0) * 4 + c] * (1 - tx) + rgba[(y1 * w + x1) * 4 + c] * tx;
          inBuf[(y * s + x) * 3 + c] = (a * (1 - ty) + b * ty) / 255.0;
        }
      }
    }
    final Float32List outBuf = Float32List(s * s);
    sf.run(inBuf.buffer.asUint8List(), outBuf.buffer.asUint8List());
    final Uint8List raw = sf.getOutputTensor(0).data;
    outBuf.buffer.asUint8List().setRange(0, math.min(raw.length, s * s * 4), raw);
    final Float32List m = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      final double fy = ((y + 0.5) * s / h - 0.5).clamp(0.0, s - 1.0);
      final int y0 = fy.floor(), y1 = math.min(s - 1, y0 + 1);
      final double ty = fy - y0;
      for (int x = 0; x < w; x++) {
        final double fx = ((x + 0.5) * s / w - 0.5).clamp(0.0, s - 1.0);
        final int x0 = fx.floor(), x1 = math.min(s - 1, x0 + 1);
        final double tx = fx - x0;
        final double top = outBuf[y0 * s + x0] * (1 - tx) + outBuf[y0 * s + x1] * tx;
        final double bot = outBuf[y1 * s + x0] * (1 - tx) + outBuf[y1 * s + x1] * tx;
        m[y * w + x] = (top * (1 - ty) + bot * ty).clamp(0.0, 1.0);
      }
    }
    return m;
  }

  static String _share(Float32List m) {
    int on = 0, n = 0;
    for (int i = 0; i < m.length; i += 3) {
      n++;
      if (m[i] > 0.5) on++;
    }
    return n == 0 ? '0.000' : (on / n).toStringAsFixed(3);
  }

  Future<Float32List> _modelA(Uint8List rgba, int w, int h) async {
    final Float32List inBuf = Float32List(side * side * 3);
    for (int y = 0; y < side; y++) {
      int sy = (y * h) ~/ side;
      if (sy > h - 1) sy = h - 1;
      for (int x = 0; x < side; x++) {
        int sx = (x * w) ~/ side;
        if (sx > w - 1) sx = w - 1;
        final int si = (sy * w + sx) * 4;
        final int di = (y * side + x) * 3;
        inBuf[di] = rgba[si] / 127.5 - 1.0;
        inBuf[di + 1] = rgba[si + 1] / 127.5 - 1.0;
        inBuf[di + 2] = rgba[si + 2] / 127.5 - 1.0;
      }
    }
    final Float32List outBuf = Float32List(side * side * classes);
    final Uint8List inBytes = inBuf.buffer.asUint8List();
    final Uint8List outBytes = outBuf.buffer.asUint8List();
    debugPrint('segmenter: input ${_itp.getInputTensor(0).shape} ${_itp.getInputTensor(0).type}, '
        'output ${_itp.getOutputTensor(0).shape} ${_itp.getOutputTensor(0).type}');
    final IsolateInterpreter? iso = _iso;
    if (iso != null) {
      await iso.run(inBytes, outBytes);
    } else {
      _itp.run(inBytes, outBytes);
    }
    final Uint8List raw = _itp.getOutputTensor(0).data;
    outBytes.setRange(0, outBytes.length < raw.length ? outBytes.length : raw.length, raw);
    double mx0 = 0;
    for (int i = 0; i < outBuf.length; i += 997) {
      if (outBuf[i].abs() > mx0) mx0 = outBuf[i].abs();
    }
    debugPrint('segmenter: output peak $mx0');
    final Float32List mask = Float32List(w * h);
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
        mask[y * w + x] = math.exp(outBuf[o + personClass] - top) / sum;
      }
    }
    return mask;
  }
}
