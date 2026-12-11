import 'dart:math' as math;
import 'dart:typed_data';

/* ------------------------------------------------------------------ */
/* Edge-band blend for the enhancer                                    */
/*                                                                     */
/* The upscaler draws a bright rim at strong edges: it overshoots the   */
/* transition by more than a plain resample of the same photo ever      */
/* would. Post-sharpening or clamping the whole picture cannot fix that */
/* without eating real detail, so the correction is confined to the rim */
/* band, and only to wide edges: thin structure (window frames, rails,  */
/* hair strands) keeps the upscaler's own pixels, because replacing     */
/* those is what reads as softness.                                     */
/*                                                                     */
/* Works in horizontal bands so a full-size photo never needs a second  */
/* copy of itself in memory.                                            */
/* ------------------------------------------------------------------ */

/// Bilinear sample of [src] (RGBA, [sw] x [sh]) at fractional position.
void _bilinear(
  Uint8List src,
  int sw,
  int sh,
  double fx,
  double fy,
  Float32List dst,
  int o,
) {
  final double cx = fx < 0 ? 0 : (fx > sw - 1 ? sw - 1.0 : fx);
  final double cy = fy < 0 ? 0 : (fy > sh - 1 ? sh - 1.0 : fy);
  final int x0 = cx.floor();
  final int y0 = cy.floor();
  final int x1 = x0 + 1 < sw ? x0 + 1 : x0;
  final int y1 = y0 + 1 < sh ? y0 + 1 : y0;
  final double tx = cx - x0;
  final double ty = cy - y0;
  final int i00 = (y0 * sw + x0) * 4;
  final int i10 = (y0 * sw + x1) * 4;
  final int i01 = (y1 * sw + x0) * 4;
  final int i11 = (y1 * sw + x1) * 4;
  for (int c = 0; c < 3; c++) {
    final double a = src[i00 + c] * (1 - tx) + src[i10 + c] * tx;
    final double b = src[i01 + c] * (1 - tx) + src[i11 + c] * tx;
    dst[o + c] = a * (1 - ty) + b * ty;
  }
}


/// Two-pass box blur of a single channel plane.
void _boxBlur(Float32List src, Float32List dst, int rows, int w, int r) {
  if (r <= 0) {
    dst.setRange(0, rows * w, src);
    return;
  }
  final Float32List tmp = Float32List(rows * w);
  final int div = r * 2 + 1;
  for (int y = 0; y < rows; y++) {
    int sum = 0;
    final int row = y * w;
    for (int x = -r; x <= r; x++) {
      sum += src[row + x.clamp(0, w - 1)].toInt();
    }
    for (int x = 0; x < w; x++) {
      tmp[row + x] = sum / div;
      sum -= src[row + (x - r).clamp(0, w - 1)].toInt();
      sum += src[row + (x + r + 1).clamp(0, w - 1)].toInt();
    }
  }
  for (int x = 0; x < w; x++) {
    int sum = 0;
    for (int y = -r; y <= r; y++) {
      sum += tmp[y.clamp(0, rows - 1) * w + x].toInt();
    }
    for (int y = 0; y < rows; y++) {
      dst[y * w + x] = sum / div;
      sum -= tmp[(y - r).clamp(0, rows - 1) * w + x].toInt();
      sum += tmp[(y + r + 1).clamp(0, rows - 1) * w + x].toInt();
    }
  }
}

/// Pulls upscaled pixels back toward a plain resample where a wide edge sits.
///
/// [out] is RGBA at [outW] x [outH]; [src] is the RGBA the upscaler was given.
/// Returns a new buffer; the input is not modified.
Uint8List edgeBlend(
  Uint8List out,
  Uint8List src,
  int srcW,
  int srcH,
  int outW,
  int outH, {
  int scale = 4,
  double edgeLo = 4.0,
  double edgeHi = 14.0,
  double maxWeight = 0.5,
}) {
  final Uint8List res = Uint8List.fromList(out);
  final int band = math.max(48, math.min(192, outH));
  final int pad = 6;
  final int prow = outW;
  final int prows = band + pad * 2;
  final Float32List ref = Float32List(prows * prow * 3);
  final Float32List lum = Float32List(prows * prow);
  final Float32List lumW = Float32List(prows * prow);
  final Float32List blur = Float32List(prows * prow * 3);

  for (int y0 = 0; y0 < outH; y0 += band) {
    final int rows = math.min(band, outH - y0);
    final int top = y0 - pad; // may be negative; clamped when sampled
    final int got = math.min(prows, outH - top);

    for (int r = 0; r < got; r++) {
      final int oy = top + r;
      final double fy = (oy + 0.5) / scale - 0.5;
      for (int x = 0; x < outW; x++) {
        final double fx = (x + 0.5) / scale - 0.5;
        final int o = (r * prow + x) * 3;
        _bilinear(src, srcW, srcH, fx, fy, ref, o);
        lum[r * prow + x] = 0.299 * ref[o] + 0.587 * ref[o + 1] + 0.114 * ref[o + 2];
      }
    }

    // a smoothed copy of the reference: its slope tells wide edges from thin.
    // Separable box blur, so the cost is two passes instead of 25 taps.
    _boxBlur(lum, lumW, got, prow, 4);
    for (int c = 0; c < 3; c++) {
      final Float32List ch = Float32List(got * prow);
      final Float32List cb = Float32List(got * prow);
      for (int i = 0; i < got * prow; i++) {
        ch[i] = ref[i * 3 + c];
      }
      _boxBlur(ch, cb, got, prow, 2);
      for (int i = 0; i < got * prow; i++) {
        blur[i * 3 + c] = cb[i];
      }
    }

    for (int y = 0; y < rows; y++) {
      final int r = y + pad;
      for (int x = 0; x < outW; x++) {
        final int xl = x > 0 ? x - 1 : x;
        final int xr = x + 1 < outW ? x + 1 : x;
        final int ru = r > 0 ? r - 1 : r;
        final int rd = r + 1 < got ? r + 1 : r;
        final double l = lum[r * prow + x];
        final double gx = (lum[r * prow + xr] - lum[r * prow + xl]).abs() * 0.5;
        final double gy = (lum[rd * prow + x] - lum[ru * prow + x]).abs() * 0.5;
        final double g = gx > gy ? gx : gy;
        // width: a wide edge keeps most of its slope after smoothing, a thin
        // line loses it
        final double wx = (lumW[r * prow + xr] - lumW[r * prow + xl]).abs() * 0.5;
        final double wy = (lumW[rd * prow + x] - lumW[ru * prow + x]).abs() * 0.5;
        final double gw = wx > wy ? wx : wy;
        if (g < edgeLo) continue;
        final double width = gw / (g + 0.001);
        double gate = (width - 0.30) / 0.35;
        gate = gate < 0 ? 0 : (gate > 1 ? 1 : gate);
        if (gate <= 0) continue;
        double w = (g - edgeLo) / (edgeHi - edgeLo);
        w = w < 0 ? 0 : (w > 1 ? 1 : w);
        w = w * w * (3 - 2 * w) * gate * maxWeight;
        if (w <= 0.004) continue;
        final int i = (y0 + y) * outW + x;
        final int p = i * 4;
        final int o = (r * prow + x) * 3;
        for (int c = 0; c < 3; c++) {
          final double plain = ref[o + c];
          final double sharp = plain + (plain - blur[o + c]) * 0.8;
          final double v = out[p + c] * (1 - w) + sharp * w;
          res[p + c] = v.round().clamp(0, 255);
        }
      }
    }
  }
  return res;
}
