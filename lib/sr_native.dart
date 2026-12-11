import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'tflite_opts.dart';

/// x4 enhancer tiled inference. The photo is split into small tiles,
/// each tile is upscaled 4x by the model, and the tiles are stitched back.
class SuperRes {
  SuperRes._(this._itp, this._iso);
  final Interpreter _itp;
  final IsolateInterpreter _iso;
  final bool isWeb = false;

  /// Releases the interpreter, its isolate and its delegates. Without this a
  /// screen that is opened three times leaves three live interpreters behind.
  Future<void> close() async {
    try {
      await _iso.close();
    } catch (_) {}
    TfLiteOpts.release(_itp);
    _itp.close();
  }

  static Future<SuperRes?> load() async {
    try {
      final ByteData data = await rootBundle.load('assets/models/enhance_x4.tflite');
      final Directory dir = await getTemporaryDirectory();
      final File f = File('${dir.path}/enhance_x4.tflite');
      await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
      // Plain kernels, no delegate, on purpose: this model's activations total
      // 2.7 GiB against a 49 MiB peak, and a delegated whole-graph partition
      // keeps them all alive at once. Slower per tile, and it does not take the
      // process down.
      final Interpreter itp = TfLiteOpts.build(
          model: Uint8List(0), threads: 4, tag: 'enhancer', filePath: f.path,
          delegates: false);
      debugPrint('enhancer: model loaded, input ${itp.getInputTensor(0).shape}, '
          'output ${itp.getOutputTensor(0).shape}');
      if (itp.getInputTensor(0).type != TensorType.float32 ||
          itp.getOutputTensor(0).type != TensorType.float32) {
        debugPrint('enhancer: unsupported tensor types in ${itp.getInputTensor(0).type} out ${itp.getOutputTensor(0).type}');
        itp.close();
        return null;
      }
      final IsolateInterpreter iso = await IsolateInterpreter.create(address: itp.address);
      return SuperRes._(itp, iso);
    } catch (e) {
      debugPrint('enhancer: model load failed: $e');
      return null;
    }
  }

  /// rgba8888 input (w x h), returns rgba8888 upscaled 4x.
  Future<Uint8List> enhance(
    Uint8List rgba,
    int w,
    int h, {
    void Function(double done)? onProgress,
  }) async {
    const int scale = 4;
    final List<int> inShape = _itp.getInputTensor(0).shape;
    // A model with a fixed input shape runs at its own size; only a dynamic
    // model gets resized to the 192-px working tile. Forcing a resize on a
    // fixed-shape model makes allocateTensors throw on some phones.
    // The 64 floor also keeps step = tile - 2*overlap from reaching 0.
    final bool nchw = inShape.length == 4 && inShape[1] == 3 && inShape[3] != 3;
    final bool fixedShape = inShape.length == 4 && (nchw ? inShape[2] >= 64 : inShape[1] >= 64);
    final int tile = fixedShape ? (nchw ? inShape[2] : inShape[1]) : 192;
    debugPrint('enhancer: model input $inShape, tile $tile, ${nchw ? "NCHW" : "NHWC"}');
    const int overlap = 8;
    final int step = tile - 2 * overlap;
    final int outW = w * scale, outH = h * scale;
    final Uint8List out = Uint8List(outW * outH * 4);
    final int nx = (w + step - 1) ~/ step;
    final int ny = (h + step - 1) ~/ step;
    final Float32List inBuf = Float32List(tile * tile * 3);
    // shapes are fixed for the whole run: allocate once, not per tile
    if (!fixedShape) _itp.resizeInputTensor(0, <int>[1, tile, tile, 3]);
    _itp.allocateTensors();
    final List<int> outShape = _itp.getOutputTensor(0).shape;
    final int oh = nchw ? outShape[2] : outShape[1];
    final int ow = nchw ? outShape[3] : outShape[2];
    debugPrint('enhancer: output $outShape');
    final Float32List outBuf = Float32List(oh * ow * 3);
    // raw byte buffers: the plugin's nested-list path copies every number
    // through boxed lists (very slow, huge memory, and it fills a copy
    // instead of our buffer), so we hand it bytes and read the tensor back.
    final Uint8List inBytes = inBuf.buffer.asUint8List();
    final Uint8List outBytes = Uint8List(oh * ow * 3 * 4);
    int done = 0;

    for (int ty = 0; ty < ny; ty++) {
      for (int tx = 0; tx < nx; tx++) {
        // last tile hugs the image edge, so its overlap strip always lands on
        // pixels an earlier tile already wrote (no dark band at right/bottom)
        final int x0 = tx == nx - 1 ? (w > tile ? w - tile : 0) : tx * step;
        final int y0 = ty == ny - 1 ? (h > tile ? h - tile : 0) : ty * step;
        final int tw = (x0 + tile <= w) ? tile : w - x0;
        final int th = (y0 + tile <= h) ? tile : h - y0;
        for (int y = 0; y < tile; y++) {
          int sy = y0 + y;
          if (sy > y0 + th - 1) sy = y0 + th - 1;
          if (sy > h - 1) sy = h - 1;
          for (int x = 0; x < tile; x++) {
            int sx = x0 + x;
            if (sx > x0 + tw - 1) sx = x0 + tw - 1;
            if (sx > w - 1) sx = w - 1;
            final int si = (sy * w + sx) * 4;
            if (nchw) {
              final int pi = y * tile + x;
              inBuf[pi] = rgba[si] / 255.0;
              inBuf[tile * tile + pi] = rgba[si + 1] / 255.0;
              inBuf[2 * tile * tile + pi] = rgba[si + 2] / 255.0;
            } else {
              final int di = (y * tile + x) * 3;
              inBuf[di] = rgba[si] / 255.0;
              inBuf[di + 1] = rgba[si + 1] / 255.0;
              inBuf[di + 2] = rgba[si + 2] / 255.0;
            }
          }
        }
        try {
          final Stopwatch swTile = Stopwatch()..start();
          await _iso.run(inBytes, outBytes);
          debugPrint('speed enhance-tile-ms ${swTile.elapsedMilliseconds} tile ${done + 1}/${nx * ny}');
          final Uint8List raw = _itp.getOutputTensor(0).data;
          outBuf.buffer.asUint8List().setRange(0, outBytes.length, raw);
          // The model does not always keep the exposure: on a dusk photo it came
          // back about 25 luma darker, which is not an enhancement. Measure this
          // tile's own means and put the output back on the input's level.
          double tIn = 0, tOut = 0;
          for (int i = 0; i < inBuf.length; i++) {
            tIn += inBuf[i];
          }
          for (int i = 0; i < outBuf.length; i++) {
            tOut += outBuf[i];
          }
          tIn /= inBuf.length;
          tOut /= outBuf.length;
          if (tIn > 0.02 && tOut > 0.02) {
            final double g = (tIn / tOut).clamp(0.50, 2.00);
            if ((g - 1.0).abs() > 0.01) {
              if (done == 0) {
                debugPrint('enhance: model exposure gain ${g.toStringAsFixed(3)} '
                    '(tile mean in ${tIn.toStringAsFixed(3)} out ${tOut.toStringAsFixed(3)})');
              }
              for (int i = 0; i < outBuf.length; i++) {
                outBuf[i] = outBuf[i] * g;
              }
            }
          }
          if (done == 0) {
            // never save a black or garbage photo as "Enhanced"
            bool anyValue = false;
            for (int i = 0; i < outBuf.length; i += 7) {
              final double v = outBuf[i];
              if (v.isNaN || v.isInfinite) throw StateError('model output not finite');
              if (v != 0.0) anyValue = true;
            }
            if (!anyValue) throw StateError('model output is all zero');
            double mi = 0, mo = 0;
            for (int i = 0; i < inBuf.length; i++) {
              mi += inBuf[i];
            }
            for (int i = 0; i < outBuf.length; i++) {
              mo += outBuf[i];
            }
            mi /= inBuf.length;
            mo /= outBuf.length;
            debugPrint('enhancer: first tile mean in $mi out $mo');
            if ((mi - mo).abs() > 0.25) throw StateError('model output colour does not match input');
          }
        } catch (e) {
          throw StateError('inference failed at tile $tx,$ty of $nx x $ny: $e');
        }
        // Write this tile's region. The overlap strips crossfade with the
        // values the previous tiles already wrote (linear ramp across the
        // strip), so a tile boundary can never show as a hard edge. The
        // interior (weight 1) is a straight copy, as before.
        final int cx1 = tx == nx - 1 ? tw : tw - overlap;
        final int cy1 = ty == ny - 1 ? th : th - overlap;
        const int strip = overlap * scale;
        for (int oy = 0; oy < cy1 * scale; oy++) {
          final int gy = y0 * scale + oy;
          final double wy = (ty > 0 && oy < strip) ? oy / strip : 1.0;
          for (int ox = 0; ox < cx1 * scale; ox++) {
            final int gx = x0 * scale + ox;
            final double wx = (tx > 0 && ox < strip) ? ox / strip : 1.0;
            final double wgt = wx * wy;
            final int si = (oy * ow + ox) * 3;
            final int sp = oy * ow + ox;
            final int di = (gy * outW + gx) * 4;
            for (int c = 0; c < 3; c++) {
              final double cur = (nchw ? outBuf[c * oh * ow + sp] : outBuf[si + c]) * 255;
              if (wgt >= 1.0) {
                out[di + c] = cur.round().clamp(0, 255);
              } else {
                out[di + c] = (out[di + c] * (1 - wgt) + cur * wgt).round().clamp(0, 255);
              }
            }
            out[di + 3] = 255;
          }
        }
        done++;
        onProgress?.call(done / (nx * ny));
      }
    }
    return out;
  }
}
