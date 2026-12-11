import 'dart:math' as math;
import 'dart:typed_data';

/// Fast enhance for devices where the neural model cannot finish inside the
/// save cap. Full resolution, no model, no per-pixel pow: three channel LUTs,
/// box means of luma, and one pass over the pixels per stage. The look is the
/// classic one: auto levels, shadow lift, highlight rolloff, light denoise,
/// local contrast, unsharp mask, a little saturation.
///
/// Everything here is plain Dart on a byte buffer so it can run in an isolate.
/// The endpoints [levels] would use: the 0.5% clip at each end.
(int, int) clipRange(Int32List hist) {
  int total = 0;
  for (int v = 0; v < 256; v++) {
    total += hist[v];
  }
  final int clip = (total * 0.005).round();
  int lo = 0, hi = 255, acc = 0;
  for (int v = 0; v < 256; v++) {
    acc += hist[v];
    if (acc > clip) {
      lo = v;
      break;
    }
  }
  acc = 0;
  for (int v = 255; v >= 0; v--) {
    acc += hist[v];
    if (acc > clip) {
      hi = v;
      break;
    }
  }
  return (lo, hi);
}

/// The identity tone map, for the photos that need no levelling.
final Uint8List identityLut = Uint8List.fromList(List<int>.generate(256, (int i) => i));

/// Blends [lut] toward the identity until it moves the mean luma by no more
/// than [maxShift] points, so a levelling pass can help a flat photo without
/// changing the exposure of a normal one.
Uint8List capMeanShift(Uint8List lut, Int32List hr, Int32List hg, Int32List hb, [int maxShift = 6]) {
  double meanLuma(Uint8List l) {
    double ch(Int32List h) {
      double sum = 0;
      int n = 0;
      for (int v = 0; v < 256; v++) {
        sum += l[v] * h[v].toDouble();
        n += h[v];
      }
      return n == 0 ? 0 : sum / n;
    }

    return (77 * ch(hr) + 150 * ch(hg) + 29 * ch(hb)) / 256.0;
  }

  final double before = meanLuma(identityLut);
  final double after = meanLuma(lut);
  final double shift = after - before;
  if (shift.abs() <= maxShift) return lut;
  final double k = maxShift / shift.abs();
  final Uint8List out = Uint8List(256);
  for (int v = 0; v < 256; v++) {
    final double x = v + (lut[v] - v) * k;
    out[v] = x < 0 ? 0 : (x > 255 ? 255 : x.round());
  }
  return out;
}

Uint8List fastEnhanceRgba(Uint8List rgba, int w, int h) {
  final int n = w * h;
  if (n <= 0 || rgba.length < n * 4) return rgba;

  // ---- 1. histograms (channels and luma), one pass
  final Int32List hr = Int32List(256), hg = Int32List(256), hb = Int32List(256);
  final Int32List hl = Int32List(256);
  final Uint8List luma = Uint8List(n);
  for (int i = 0, p = 0; i < n; i++, p += 4) {
    final int r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
    hr[r]++;
    hg[g]++;
    hb[b]++;
    final int l = (r * 77 + g * 150 + b * 29) >> 8;
    luma[i] = l;
    hl[l]++;
  }

  // ---- 2. auto levels: clip 0.5 percent at each end, 256 entry LUT
  Uint8List levels(Int32List hist) {
    int total = 0;
    for (int v = 0; v < 256; v++) {
      total += hist[v];
    }
    final int clip = (total * 0.005).round();
    int lo = 0, hi = 255, acc = 0;
    for (int v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc > clip) {
        lo = v;
        break;
      }
    }
    acc = 0;
    for (int v = 255; v >= 0; v--) {
      acc += hist[v];
      if (acc > clip) {
        hi = v;
        break;
      }
    }
    final Uint8List lut = Uint8List(256);
    if (hi <= lo) {
      for (int v = 0; v < 256; v++) {
        lut[v] = v;
      }
      return lut;
    }
    double span = (hi - lo).toDouble();
    // A near-flat channel would otherwise be stretched hard and wash out skies.
    // Cap the gain at 1.25x and slide the endpoints toward full range instead.
    final double gain = 255.0 / span;
    if (gain > 1.25) {
      span = 255.0 / 1.25;
      final double mid = (lo + hi) / 2.0;
      final double half = span / 2.0;
      lo = (mid - half).round();
      hi = (mid + half).round();
    }
    for (int v = 0; v < 256; v++) {
      final double x = (v - lo) / span * 255.0;
      lut[v] = x < 0 ? 0 : (x > 255 ? 255 : x.round());
    }
    return lut;
  }

  // One level correction for all three channels, taken from the union of the
  // channel histograms. Per-channel levels shift white balance: on a landscape
  // the blue channel clips first and the sky turns pale. A shared correction
  // keeps colours where they were and still lifts the whole photo.
  final Int32List hall = Int32List(256);
  for (int v = 0; v < 256; v++) {
    hall[v] = hr[v] + hg[v] + hb[v];
  }
  // The frame's own mean, needed by both the levelling gate and the curve.
  double meanL = 0;
  for (int v = 0; v < 256; v++) {
    meanL += v * hl[v].toDouble();
  }
  meanL /= n;
  if (meanL < 1) meanL = 1;
  if (meanL > 254) meanL = 254;
  // A photo that already uses the full range needs no stretch. Stretching one
  // anyway is what made the pass change direction from photo to photo: a frame
  // whose histogram reached 255 moved by 1.9 luma points, one that stopped at
  // 212 moved by 26. Only a narrow histogram is levelled.
  // The endpoints that matter are the ones levelling would use: the 0.5%
  // clip, not the single stray black or white pixel every photo has.
  final (int, int) range = clipRange(hall);
  final int histLo = range.$1, histHi = range.$2;
  // A narrow histogram is the case levelling is for. A photo that is already
  // bright overall is not: stretching its range pulls a snow scene down, which
  // is the same mistake as darkening a portrait, only upwards.
  //
  // The 208 comes from a measurement, not a preference. The showcase measures
  // 202 levels wide (9..211) and the device moved it +6.3 on one pass; the
  // result of that pass measures 214 wide, and the device moved it another
  // +6.8 on a second pass. 208 sits between the two, so the first pass levels
  // and the second one does not: pressing Enhance twice no longer keeps
  // brightening the same photo.
  final bool level = (histHi - histLo) < 208 && meanL < 190.0;
  final Uint8List lv = level ? levels(hall) : identityLut;

  // ---- 3. shadow lift and highlight rolloff on the tone axis, folded into
  // each channel LUT so the pixels are touched once, not three times
  final Uint8List tone = Uint8List(256);
  // Aim the mid-tone at 0.48 of full scale: a dim photo is lifted, a bright one
  // is pulled back a little. The clamp keeps the correction modest, so the
  // result is a better photo rather than a different scene.
  // The curve lifts a dim frame and does nothing else. It used to clamp at
  // 1.08, which darkened every photo brighter than mid-grey by about four luma
  // points, whatever the photo was: on a bright portrait that reads as the app
  // having made it worse, and nobody asked for it.
  double gamma = 1.0;
  if (meanL < 112.0) {
    gamma = math.log(0.44) / math.log(meanL / 255.0);
    if (gamma < 0.88) gamma = 0.88;
    if (gamma > 1.0) gamma = 1.0;
  }
  for (int v = 0; v < 256; v++) {
    double x = 255.0 * math.pow(v / 255.0, gamma);
    if (x > 242) x = 242 + (x - 242) * 0.85;
    tone[v] = x < 0 ? 0 : (x > 255 ? 255 : x.round());
  }
  // Levels and the curve are one map, so the six-point limit is applied to
  // what the photo actually gets, not to half of it. Six luma points is the
  // most a "cleaner, sharper" pass may change exposure by.
  Uint8List chain = Uint8List(256);
  for (int v = 0; v < 256; v++) {
    chain[v] = tone[lv[v]];
  }
  if (level) chain = capMeanShift(chain, hr, hg, hb);
  final Uint8List lutR = chain, lutG = chain, lutB = chain;

  // ---- 4. apply the LUTs, and keep luma for the stages that follow
  for (int i = 0, p = 0; i < n; i++, p += 4) {
    final int r = lutR[rgba[p]], g = lutG[rgba[p + 1]], b = lutB[rgba[p + 2]];
    rgba[p] = r;
    rgba[p + 1] = g;
    rgba[p + 2] = b;
    luma[i] = (r * 77 + g * 150 + b * 29) >> 8;
  }

  final Uint8List tmp = Uint8List(n);

  // ---- 5. light denoise before any sharpening: separable 3x3 box on luma,
  // half mixed back so detail survives
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      final int a = luma[row + (x > 0 ? x - 1 : 0)];
      final int b = luma[row + x];
      final int c = luma[row + (x < w - 1 ? x + 1 : w - 1)];
      tmp[row + x] = (a + b + c) ~/ 3;
    }
  }
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    final int up = (y > 0 ? y - 1 : 0) * w;
    final int dn = (y < h - 1 ? y + 1 : h - 1) * w;
    for (int x = 0; x < w; x++) {
      final int box = (tmp[up + x] + tmp[row + x] + tmp[dn + x]) ~/ 3;
      luma[row + x] = (box + luma[row + x]) >> 1;
    }
  }

  // ---- 6. local contrast from a box mean of luma at radius long/50, built
  // from a horizontal moving sum and a vertical rolling sum (no integral image
  // buffer, so no second full-size allocation)
  final int longSide = w > h ? w : h;
  int radius = longSide ~/ 50;
  if (radius < 4) radius = 4;
  if (radius > 120) radius = 120;

  // horizontal box mean of luma into tmp
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    int sum = 0;
    for (int x = -radius; x <= radius; x++) {
      sum += luma[row + (x < 0 ? 0 : (x > w - 1 ? w - 1 : x))];
    }
    final int span = 2 * radius + 1;
    for (int x = 0; x < w; x++) {
      tmp[row + x] = sum ~/ span;
      final int add = x + radius + 1;
      final int drop = x - radius;
      sum += luma[row + (add > w - 1 ? w - 1 : add)];
      sum -= luma[row + (drop < 0 ? 0 : drop)];
    }
  }
  // vertical rolling sum of that mean, applied as local contrast
  final Int32List rowSum = Int32List(w);
  for (int y = -radius; y <= radius; y++) {
    final int row = (y < 0 ? 0 : (y > h - 1 ? h - 1 : y)) * w;
    for (int x = 0; x < w; x++) {
      rowSum[x] += tmp[row + x];
    }
  }
  final int span = 2 * radius + 1;
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      final int base = rowSum[x] ~/ span;
      final int v = luma[row + x];
      // local contrast, limited by the room the pixel has before it would clip:
      // without this the bright side of every edge clips and the photo darkens
      int d = ((v - base) * 35) ~/ 100;
      final int room = v < 128 ? v : 255 - v;
      final int cap = room * 2;
      if (d > cap) d = cap;
      if (d < -cap) d = -cap;
      final int nc = v + d;
      if (d != 0) {
        final int p = (row + x) * 4;
        int r = rgba[p] + d, g = rgba[p + 1] + d, b = rgba[p + 2] + d;
        rgba[p] = r < 0 ? 0 : (r > 255 ? 255 : r);
        rgba[p + 1] = g < 0 ? 0 : (g > 255 ? 255 : g);
        rgba[p + 2] = b < 0 ? 0 : (b > 255 ? 255 : b);
        luma[row + x] = nc;
      }
    }
    // roll the vertical window one row: add the row entering, drop the one
    // leaving. Kept out of the pixel loop above so it is one pass over a row.
    // always add the entering row and drop the leaving one, clamped at the
    // edges, so the window holds exactly span rows at every y
    final int ar = (y + radius + 1).clamp(0, h - 1) * w;
    final int dr = (y - radius).clamp(0, h - 1) * w;
    for (int x = 0; x < w; x++) {
      rowSum[x] += tmp[ar + x] - tmp[dr + x];
    }
  }

  // ---- 7. unsharp mask on luma, radius 1, with a threshold so flat areas
  // keep quiet, and +8 percent saturation in the same final pass
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    for (int x = 0; x < w; x++) {
      final int a = luma[row + (x > 0 ? x - 1 : 0)];
      final int b = luma[row + x];
      final int c = luma[row + (x < w - 1 ? x + 1 : w - 1)];
      tmp[row + x] = (a + b + c) ~/ 3;
    }
  }
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    final int up = (y > 0 ? y - 1 : 0) * w;
    final int dn = (y < h - 1 ? y + 1 : h - 1) * w;
    for (int x = 0; x < w; x++) {
      final int v = luma[row + x];
      final int blur = (tmp[up + x] + tmp[row + x] + tmp[dn + x]) ~/ 3;
      final int diff = v - blur;
      final int sharp = (diff > 3 || diff < -3) ? v + (diff * 45) ~/ 100 : v;
      final int p = (row + x) * 4;
      final int l = sharp;
      int r = rgba[p] + (sharp - v);
      int g = rgba[p + 1] + (sharp - v);
      int b = rgba[p + 2] + (sharp - v);
      // saturation: push each channel away from its own luma by 8 percent
      r = l + ((r - l) * 108) ~/ 100;
      g = l + ((g - l) * 108) ~/ 100;
      b = l + ((b - l) * 108) ~/ 100;
      rgba[p] = r < 0 ? 0 : (r > 255 ? 255 : r);
      rgba[p + 1] = g < 0 ? 0 : (g > 255 ? 255 : g);
      rgba[p + 2] = b < 0 ? 0 : (b > 255 ? 255 : b);
    }
  }
  return rgba;
}
