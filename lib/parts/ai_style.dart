part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* AI Art and AI Effect engine: every look is a plain on-device pass   */
/* over the photo's own pixels. Nothing is uploaded, no model is used. */
/* ------------------------------------------------------------------ */

// BEGIN-PURE

/// Float RGB picture, 0..1, interleaved.
class AiRaster {
  final int w, h;
  final Float32List p;
  AiRaster(this.w, this.h) : p = Float32List(w * h * 3);
  AiRaster.wrap(this.w, this.h, this.p);
  AiRaster copy() => AiRaster.wrap(w, h, Float32List.fromList(p));
  int get longEdge => w > h ? w : h;
}

AiRaster aiFromRgba(Uint8List rgba, int w, int h) {
  final AiRaster r = AiRaster(w, h);
  final int n = w * h;
  for (int i = 0, j = 0, k = 0; i < n; i++, j += 4, k += 3) {
    r.p[k] = rgba[j] / 255.0;
    r.p[k + 1] = rgba[j + 1] / 255.0;
    r.p[k + 2] = rgba[j + 2] / 255.0;
  }
  return r;
}

Uint8List aiToRgba(AiRaster r) {
  final int n = r.w * r.h;
  final Uint8List o = Uint8List(n * 4);
  for (int i = 0, j = 0, k = 0; i < n; i++, j += 4, k += 3) {
    o[j] = _aiB(r.p[k]);
    o[j + 1] = _aiB(r.p[k + 1]);
    o[j + 2] = _aiB(r.p[k + 2]);
    o[j + 3] = 255;
  }
  return o;
}

int _aiB(double v) {
  if (v <= 0) return 0;
  if (v >= 1) return 255;
  return (v * 255 + 0.5).toInt();
}

double _aiClamp(double v, [double a = 0, double b = 1]) => v < a ? a : (v > b ? b : v);

double _aiSmooth(double a, double b, double x) {
  final double t = _aiClamp((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

double _aiLuma(double r, double g, double b) => 0.2126 * r + 0.7152 * g + 0.0722 * b;

/// Blend: a at t=0, b at t=1.
AiRaster aiMix(AiRaster a, AiRaster b, double t) {
  final AiRaster o = AiRaster(a.w, a.h);
  final int n = a.p.length;
  for (int i = 0; i < n; i++) {
    o.p[i] = a.p[i] + (b.p[i] - a.p[i]) * t;
  }
  return o;
}

double aiMeanLuma(AiRaster s) {
  double sum = 0;
  final int n = s.w * s.h;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    sum += _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
  }
  return n == 0 ? 0.4 : sum / n;
}

/// Separable box blur, run three times (close to a gaussian).
AiRaster aiBlur(AiRaster s, double radius) {
  int r = radius.round();
  if (r < 1) return s.copy();
  AiRaster cur = s;
  for (int pass = 0; pass < 3; pass++) {
    cur = _aiBoxH(cur, r);
    cur = _aiBoxV(cur, r);
  }
  return cur;
}

AiRaster _aiBoxH(AiRaster s, int r) {
  final int w = s.w, h = s.h;
  final AiRaster o = AiRaster(w, h);
  final double inv = 1.0 / (2 * r + 1);
  for (int y = 0; y < h; y++) {
    final int row = y * w * 3;
    for (int c = 0; c < 3; c++) {
      double acc = 0;
      for (int x = -r; x <= r; x++) {
        final int xx = x < 0 ? 0 : (x >= w ? w - 1 : x);
        acc += s.p[row + xx * 3 + c];
      }
      for (int x = 0; x < w; x++) {
        o.p[row + x * 3 + c] = acc * inv;
        final int add = x + r + 1 >= w ? w - 1 : x + r + 1;
        final int sub = x - r < 0 ? 0 : x - r;
        acc += s.p[row + add * 3 + c] - s.p[row + sub * 3 + c];
      }
    }
  }
  return o;
}

AiRaster _aiBoxV(AiRaster s, int r) {
  final int w = s.w, h = s.h;
  final AiRaster o = AiRaster(w, h);
  final double inv = 1.0 / (2 * r + 1);
  for (int x = 0; x < w; x++) {
    for (int c = 0; c < 3; c++) {
      double acc = 0;
      for (int y = -r; y <= r; y++) {
        final int yy = y < 0 ? 0 : (y >= h ? h - 1 : y);
        acc += s.p[(yy * w + x) * 3 + c];
      }
      for (int y = 0; y < h; y++) {
        o.p[(y * w + x) * 3 + c] = acc * inv;
        final int add = y + r + 1 >= h ? h - 1 : y + r + 1;
        final int sub = y - r < 0 ? 0 : y - r;
        acc += s.p[(add * w + x) * 3 + c] - s.p[(sub * w + x) * 3 + c];
      }
    }
  }
  return o;
}

/// Kuwahara painterly smoothing using summed-area tables.
AiRaster aiKuwahara(AiRaster s, int rad) {
  if (rad < 1) return s.copy();
  final int w = s.w, h = s.h;
  final int sw = w + 1;
  final Float64List sr = Float64List(sw * (h + 1));
  final Float64List sg = Float64List(sw * (h + 1));
  final Float64List sb = Float64List(sw * (h + 1));
  final Float64List sl2 = Float64List(sw * (h + 1));
  for (int y = 0; y < h; y++) {
    double rr = 0, gg = 0, bb = 0, ll = 0;
    for (int x = 0; x < w; x++) {
      final int k = (y * w + x) * 3;
      final double r = s.p[k], g = s.p[k + 1], b = s.p[k + 2];
      final double l = _aiLuma(r, g, b);
      rr += r;
      gg += g;
      bb += b;
      ll += l * l;
      final int i = (y + 1) * sw + x + 1;
      final int up = y * sw + x + 1;
      sr[i] = sr[up] + rr;
      sg[i] = sg[up] + gg;
      sb[i] = sb[up] + bb;
      sl2[i] = sl2[up] + ll;
    }
  }
  final AiRaster o = AiRaster(w, h);
  double q(Float64List a, int x0, int y0, int x1, int y1) =>
      a[(y1 + 1) * sw + x1 + 1] - a[y0 * sw + x1 + 1] - a[(y1 + 1) * sw + x0] + a[y0 * sw + x0];
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      double best = 1e18, br = 0, bg = 0, bbv = 0;
      for (int qd = 0; qd < 4; qd++) {
        int x0 = (qd & 1) == 0 ? x - rad : x;
        int x1 = (qd & 1) == 0 ? x : x + rad;
        int y0 = (qd & 2) == 0 ? y - rad : y;
        int y1 = (qd & 2) == 0 ? y : y + rad;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 >= w) x1 = w - 1;
        if (y1 >= h) y1 = h - 1;
        final double n = ((x1 - x0 + 1) * (y1 - y0 + 1)).toDouble();
        final double mr = q(sr, x0, y0, x1, y1) / n;
        final double mg = q(sg, x0, y0, x1, y1) / n;
        final double mb = q(sb, x0, y0, x1, y1) / n;
        final double ml = _aiLuma(mr, mg, mb);
        final double v = q(sl2, x0, y0, x1, y1) / n - ml * ml;
        if (v < best) {
          best = v;
          br = mr;
          bg = mg;
          bbv = mb;
        }
      }
      final int k = (y * w + x) * 3;
      o.p[k] = br;
      o.p[k + 1] = bg;
      o.p[k + 2] = bbv;
    }
  }
  return o;
}

/// Edge strength 0..1 from the luma of an already softened picture.
Float32List aiEdges(AiRaster s, double lo, double hi) {
  final int w = s.w, h = s.h;
  final Float32List l = Float32List(w * h);
  for (int i = 0, k = 0; i < w * h; i++, k += 3) {
    l[i] = _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
  }
  final Float32List o = Float32List(w * h);
  for (int y = 1; y < h - 1; y++) {
    for (int x = 1; x < w - 1; x++) {
      final int i = y * w + x;
      final double gx = -l[i - w - 1] - 2 * l[i - 1] - l[i + w - 1] + l[i - w + 1] + 2 * l[i + 1] + l[i + w + 1];
      final double gy = -l[i - w - 1] - 2 * l[i - w] - l[i - w + 1] + l[i + w - 1] + 2 * l[i + w] + l[i + w + 1];
      final double m = math.sqrt(gx * gx + gy * gy);
      o[i] = _aiSmooth(lo, hi, m);
    }
  }
  return o;
}

/// Keeps outlines where they separate shapes and drops them in busy, finely detailed areas,
/// so small detail does not turn into dark blobs.
Float32List aiThinEdges(Float32List e, int w, int h, int longEdge) {
  final AiRaster d = AiRaster(w, h);
  for (int i = 0; i < w * h; i++) {
    d.p[i * 3] = e[i];
    d.p[i * 3 + 1] = e[i];
    d.p[i * 3 + 2] = e[i];
  }
  final AiRaster bl = aiBlur(d, longEdge * 0.010);
  final Float32List o = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    final double dens = bl.p[i * 3];
    o[i] = e[i] * (1.0 - 0.9 * _aiSmooth(0.16, 0.34, dens));
  }
  return o;
}

/// Soft posterise on luma: keeps the hue, flattens shading into a few bands.
void aiPosterize(AiRaster s, int levels, double soft) {
  final int n = s.w * s.h;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double r = s.p[k], g = s.p[k + 1], b = s.p[k + 2];
    final double l = _aiLuma(r, g, b);
    if (l < 0.004) continue;
    final double v = l * levels;
    final double fl = v.floorToDouble();
    final double fr = v - fl;
    final double q = (fl + _aiSmooth(0.5 - soft, 0.5 + soft, fr)) / levels;
    final double f = q / l;
    s.p[k] = _aiClamp(r * f);
    s.p[k + 1] = _aiClamp(g * f);
    s.p[k + 2] = _aiClamp(b * f);
  }
}

void aiSaturate(AiRaster s, double sat) {
  final int n = s.w * s.h;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double l = _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
    s.p[k] = _aiClamp(l + (s.p[k] - l) * sat);
    s.p[k + 1] = _aiClamp(l + (s.p[k + 1] - l) * sat);
    s.p[k + 2] = _aiClamp(l + (s.p[k + 2] - l) * sat);
  }
}

/// Dark outlines multiplied in, strength 0..1, optional tint of the line colour.
void aiLines(AiRaster s, Float32List e, double strength, {double lr = 0.1, double lg = 0.08, double lb = 0.1}) {
  final int n = s.w * s.h;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double a = e[i] * strength;
    if (a <= 0) continue;
    s.p[k] = s.p[k] + (lr - s.p[k]) * a;
    s.p[k + 1] = s.p[k + 1] + (lg - s.p[k + 1]) * a;
    s.p[k + 2] = s.p[k + 2] + (lb - s.p[k + 2]) * a;
  }
}

/// Colour grade. g = [shR,shG,shB, hiR,hiG,hiB, sat, contrast, fade, warm, vignette, glow, targetLuma]
/// Shadow and highlight values are the palette of the effect's thumbnail (colour pushed into
/// the darks and the lights). Skin tones take about half of the colour push so faces stay natural.
AiRaster aiGrade(AiRaster src, List<double> g, {bool exposure = true, double amount = 1.0}) {
  final int w = src.w, h = src.h;
  final AiRaster o = AiRaster(w, h);
  final double m = aiMeanLuma(src);
  double gain = 1.0;
  if (exposure) {
    gain = math.pow(g[12] / (m < 0.04 ? 0.04 : m), 0.6).toDouble();
    gain = _aiClamp(gain, 0.95, 1.05);
    // a look never darkens a photo that is already dark
    if (m < 0.3 && gain < 1.0) gain = 1.0;
  }
  final double sat = g[6], con = g[7], fade = math.min(g[8], 0.035), warm = g[9], vig = g[10];
  // target hue of the highlights and of the shadows, normalised to brightness 1
  List<double> hue(double a, double b2, double c2) {
    double x = math.max(0.15, 1 + 5 * a), y = math.max(0.15, 1 + 5 * b2), z = math.max(0.15, 1 + 5 * c2);
    final double lu = _aiLuma(x, y, z);
    return <double>[x / lu, y / lu, z / lu];
  }
  final List<double> th = hue(g[3], g[4], g[5]);
  final List<double> ts2 = hue(g[0], g[1], g[2]);
  List<double> dirOf(List<double> t) {
    final double a = t[0] - 1, b2 = t[1] - 1, c2 = t[2] - 1;
    final double n = math.sqrt(a * a + b2 * b2 + c2 * c2);
    return n < 1e-6 ? <double>[0, 0, 0] : <double>[a / n, b2 / n, c2 / n];
  }
  final List<double> dh = dirOf(th), dsd = dirOf(ts2);
  final double hdr = dh[0], hdg = dh[1], hdb = dh[2], sdr = dsd[0], sdg = dsd[1], sdb = dsd[2];
  final double mh = math.min(1.0, math.sqrt(g[3] * g[3] + g[4] * g[4] + g[5] * g[5]) * 7);
  final double ms = math.min(1.0, math.sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]) * 7);
  // Where the light colour push applies. Built once and blurred, so the push fades in over a few
  // pixels instead of switching on and off along edges (that made coloured fringes).
  Float32List pm = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    final double r0 = src.p[i * 3] * gain, g0 = src.p[i * 3 + 1] * gain, b0 = src.p[i * 3 + 2] * gain;
    final double l0 = _aiLuma(r0, g0, b0);
    double sk = 0;
    if (r0 > g0 && g0 > b0 && r0 > 0.2) {
      final double sa = (r0 - b0) / r0;
      final double hr = (g0 - b0) / (r0 - b0 + 1e-6);
      sk = _aiSmooth(0.10, 0.22, sa) * (1 - _aiSmooth(0.55, 0.75, sa)) * _aiSmooth(0.15, 0.35, hr) * (1 - _aiSmooth(0.75, 0.95, hr));
    }
    sk *= 1 - _aiSmooth(0.80, 0.92, _aiLuma(src.p[i * 3], src.p[i * 3 + 1], src.p[i * 3 + 2]));
    pm[i] = (_aiSmooth(0.35, 0.9, l0) * (1.0 - 0.55 * sk)).toDouble();
  }
  {
    final int rad = math.max(2, (math.max(w, h) * 0.008).round());
    final Float32List tmp = Float32List(w * h);
    for (int pass = 0; pass < 2; pass++) {
      for (int y = 0; y < h; y++) {
        double acc = 0;
        final int rowi = y * w;
        for (int x = -rad; x <= rad; x++) acc += pm[rowi + (x < 0 ? 0 : (x >= w ? w - 1 : x))];
        for (int x = 0; x < w; x++) {
          tmp[rowi + x] = (acc / (2 * rad + 1)).toDouble();
          final int xo = x - rad, xi = x + rad + 1;
          acc += pm[rowi + (xi >= w ? w - 1 : xi)] - pm[rowi + (xo < 0 ? 0 : xo)];
        }
      }
      for (int x = 0; x < w; x++) {
        double acc = 0;
        for (int y = -rad; y <= rad; y++) acc += tmp[(y < 0 ? 0 : (y >= h ? h - 1 : y)) * w + x];
        for (int y = 0; y < h; y++) {
          pm[y * w + x] = (acc / (2 * rad + 1)).toDouble();
          final int yo = y - rad, yi = y + rad + 1;
          acc += tmp[(yi >= h ? h - 1 : yi) * w + x] - tmp[(yo < 0 ? 0 : yo) * w + x];
        }
      }
    }
  }
  final double cx = (w - 1) / 2.0, cy = (h - 1) / 2.0;
  final double diag2 = cx * cx + cy * cy;
  for (int y = 0; y < h; y++) {
    final double dy = (y - cy);
    for (int x = 0; x < w; x++) {
      final int k = (y * w + x) * 3;
      double r = src.p[k], gg = src.p[k + 1], b = src.p[k + 2];
      // skin guard (orange hue, moderate saturation)
      double skin = 0;
      if (r > gg && gg > b && r > 0.2) {
        final double mx = r, mn = b;
        final double sa = (mx - mn) / mx;
        final double hr = (gg - b) / (r - b + 1e-6);
        skin = _aiSmooth(0.10, 0.22, sa) * (1 - _aiSmooth(0.55, 0.75, sa)) * _aiSmooth(0.15, 0.35, hr) * (1 - _aiSmooth(0.75, 0.95, hr));
      }
      skin *= 1 - _aiSmooth(0.80, 0.92, _aiLuma(r, gg, b));
      final double keep = 1.0 - 0.55 * skin;
      // exposure with a soft shoulder
      r *= gain;
      gg *= gain;
      b *= gain;
      // contrast around mid grey, same offset on all channels
      double l = _aiLuma(r, gg, b);
      final double dl = (l - 0.45) * (con - 1.0);
      r += dl;
      gg += dl;
      b += dl;
      // lifted blacks
      r = fade + (1 - fade) * r;
      gg = fade + (1 - fade) * gg;
      b = fade + (1 - fade) * b;
      l = _aiLuma(r, gg, b);
      // saturation
      final double se = 1 + (sat - 1) * (skin > 0 ? 1 - 0.5 * skin : 1);
      r = l + (r - l) * se;
      gg = l + (gg - l) * se;
      b = l + (b - l) * se;
      // turn the colour of the lights and the darks toward the thumbnail palette. The push turns
      // the colour direction and keeps the colour strength, so a photo never greys out on the way.
      final double ws = 1.0 - _aiSmooth(0.12, 0.62, l);
      final double wh = _aiSmooth(0.35, 0.9, l);
      // a very bright warm area is a highlight (sky, sun, wall), not skin
      final double keepH = keep;
      final double ah = math.min(1.0, 1.25 * pm[y * w + x] * mh);
      final double as = 0.45 * ws * keepH * ms;
      if (ah > 0.001 || as > 0.001) {
        double cr = r - l, cg = gg - l, cb = b - l;
        final double mag = math.sqrt(cr * cr + cg * cg + cb * cb);
        // blend the colour vectors themselves (not the directions): across a soft edge between two
        // opposite colours the result passes through grey, never through a green or magenta band
        final double m2 = math.max(mag, 0.15 * l * mh * (ah / (0.0001 + ah + as)) * _aiSmooth(0.02, 0.08, mag));
        final double m3 = math.max(mag, 0.10 * l * ms * (as / (0.0001 + ah + as)) * _aiSmooth(0.02, 0.08, mag));
        double nr = cr, ng = cg, nb = cb;
        if (ah > 0.001) {
          nr = nr * (1 - ah) + m2 * hdr * ah;
          ng = ng * (1 - ah) + m2 * hdg * ah;
          nb = nb * (1 - ah) + m2 * hdb * ah;
        }
        if (as > 0.001) {
          nr = nr * (1 - as) + m3 * sdr * as;
          ng = ng * (1 - as) + m3 * sdg * as;
          nb = nb * (1 - as) + m3 * sdb * as;
        }
        r = l + nr;
        gg = l + ng;
        b = l + nb;
      }
      // warmth
      final double wk = warm * keep;
      r *= 1 + wk * 0.55;
      b *= 1 - wk * 0.55;
      // vignette
      if (vig > 0) {
        final double dx = (x - cx);
        final double d2 = (dx * dx + dy * dy) / diag2;
        final double f = 1 - vig * d2 * d2 * 1.4 - vig * 0.25 * d2;
        r *= f;
        gg *= f;
        b *= f;
      }
      // highlight roll-off so bright photos do not clip
      // no per-pixel roll-off here: squashing the top flattens bright skies. The whole frame is
      // scaled once at the end if anything went over 1, which keeps every local difference.
      if (r < 0) r = 0;
      if (gg < 0) gg = 0;
      if (b < 0) b = 0;
      o.p[k] = _aiClamp(r);
      o.p[k + 1] = _aiClamp(gg);
      o.p[k + 2] = _aiClamp(b);
    }
  }
  // if the grade pushed anything past white, scale the whole frame down so nothing clips
  double peak = 0;
  for (int i = 0; i < o.p.length; i++) {
    final double v = o.p[i];
    if (v > peak) peak = v;
  }
  if (peak > 1.0) {
    // never darken the frame by more than 8% to rescue a few bright pixels; those clip softly
    final double f = math.max(0.92, 1.0 / peak);
    for (int i = 0; i < o.p.length; i++) {
      final double v = o.p[i] * f;
      o.p[i] = v > 1.0 ? 1.0 : v;
    }
  }
  if (g[11] > 0.01) _aiGlow(o, g[11]);
  if (amount < 1.0) return aiMix(src, o, amount);
  return o;
}

double _aiShoulder(double x) {
  if (x <= 0.78) return x < 0 ? 0 : x;
  final double e = math.exp(-(x - 0.78) / 0.22);
  return 0.78 + 0.22 * (1 - e);
}

/// Soft bloom: blur the bright parts and screen them back.
void _aiGlow(AiRaster o, double amt) {
  final AiRaster hi = AiRaster(o.w, o.h);
  final int n = o.w * o.h;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double l = _aiLuma(o.p[k], o.p[k + 1], o.p[k + 2]);
    final double f = _aiSmooth(0.55, 0.95, l);
    hi.p[k] = o.p[k] * f;
    hi.p[k + 1] = o.p[k + 1] * f;
    hi.p[k + 2] = o.p[k + 2] * f;
  }
  final AiRaster bl = aiBlur(hi, o.longEdge * 0.018);
  for (int i = 0; i < n * 3; i++) {
    final double a = _aiClamp(bl.p[i] * amt * 1.5);
    o.p[i] = 1 - (1 - o.p[i]) * (1 - a);
  }
}

// ---- deterministic hash for tile and dot jitter -------------------------

double _aiHash(int x, int y, int salt) {
  int h = x * 374761393 + y * 668265263 + salt * 1442695041;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0xFFFF) / 65535.0;
}

/// Broken-glass tiles with thin grout.
AiRaster aiMosaic(AiRaster src, double cellFrac, double grout) {
  final int w = src.w, h = src.h;
  final double c = math.max(4.0, src.longEdge * cellFrac);
  final int gw = (w / c).ceil() + 2, gh = (h / c).ceil() + 2;
  final AiRaster soft = aiBlur(src, c * 0.18);
  final Float32List sx = Float32List(gw * gh), sy = Float32List(gw * gh);
  final Float32List col = Float32List(gw * gh * 3);
  for (int j = 0; j < gh; j++) {
    for (int i = 0; i < gw; i++) {
      final double px = (i - 0.5 + 0.15 + 0.7 * _aiHash(i, j, 1)) * c;
      final double py = (j - 0.5 + 0.15 + 0.7 * _aiHash(i, j, 2)) * c;
      sx[j * gw + i] = px;
      sy[j * gw + i] = py;
      final int ix = px.round().clamp(0, w - 1), iy = py.round().clamp(0, h - 1);
      final double jit = 0.94 + 0.12 * _aiHash(i, j, 3);
      final int k = (iy * w + ix) * 3;
      for (int ch = 0; ch < 3; ch++) {
        col[(j * gw + i) * 3 + ch] = _aiClamp(soft.p[k + ch] * jit);
      }
    }
  }
  final AiRaster o = AiRaster(w, h);
  for (int y = 0; y < h; y++) {
    final int cj = (y / c + 0.5).floor();
    for (int x = 0; x < w; x++) {
      final int ci = (x / c + 0.5).floor();
      double d1 = 1e18, d2 = 1e18;
      int b1 = 0;
      for (int dj = -1; dj <= 1; dj++) {
        final int jj = cj + dj;
        if (jj < 0 || jj >= gh) continue;
        for (int di = -1; di <= 1; di++) {
          final int ii = ci + di;
          if (ii < 0 || ii >= gw) continue;
          final int id = jj * gw + ii;
          final double dx = x - sx[id], dy = y - sy[id];
          final double d = math.sqrt(dx * dx + dy * dy);
          if (d < d1) {
            d2 = d1;
            d1 = d;
            b1 = id;
          } else if (d < d2) {
            d2 = d;
          }
        }
      }
      final double gv = _aiSmooth(0.0, c * 0.10, d2 - d1);
      final double f = (1 - grout) + grout * gv;
      final int k = (y * w + x) * 3;
      for (int ch = 0; ch < 3; ch++) {
        o.p[k + ch] = col[b1 * 3 + ch] * f + (ch == 2 ? 0.30 : 0.34) * (1 - f);
      }
    }
  }
  return o;
}

/// Dots of pure colour on a light ground (pointillism).
AiRaster aiDots(AiRaster src, double cellFrac) {
  final int w = src.w, h = src.h;
  final double c = math.max(3.0, src.longEdge * cellFrac);
  final int gw = (w / c).ceil() + 2, gh = (h / c).ceil() + 2;
  final AiRaster soft = aiBlur(src, c * 0.25);
  final Float32List sx = Float32List(gw * gh), sy = Float32List(gw * gh);
  final Float32List col = Float32List(gw * gh * 3);
  for (int j = 0; j < gh; j++) {
    for (int i = 0; i < gw; i++) {
      final double px = (i - 0.5 + 0.2 + 0.6 * _aiHash(i, j, 7)) * c;
      final double py = (j - 0.5 + 0.2 + 0.6 * _aiHash(i, j, 8)) * c;
      sx[j * gw + i] = px;
      sy[j * gw + i] = py;
      final int ix = px.round().clamp(0, w - 1), iy = py.round().clamp(0, h - 1);
      final int k = (iy * w + ix) * 3;
      final double l = _aiLuma(soft.p[k], soft.p[k + 1], soft.p[k + 2]);
      final double j2 = 1.0 + (_aiHash(i, j, 9) - 0.5) * 0.12;
      for (int ch = 0; ch < 3; ch++) {
        col[(j * gw + i) * 3 + ch] = _aiClamp((l + (soft.p[k + ch] - l) * 1.35) * j2);
      }
    }
  }
  final AiRaster o = AiRaster(w, h);
  final double rad = c * 0.58;
  for (int y = 0; y < h; y++) {
    final int cj = (y / c + 0.5).floor();
    for (int x = 0; x < w; x++) {
      final int ci = (x / c + 0.5).floor();
      double d1 = 1e18;
      int b1 = 0;
      for (int dj = -1; dj <= 1; dj++) {
        final int jj = cj + dj;
        if (jj < 0 || jj >= gh) continue;
        for (int di = -1; di <= 1; di++) {
          final int ii = ci + di;
          if (ii < 0 || ii >= gw) continue;
          final int id = jj * gw + ii;
          final double dx = x - sx[id], dy = y - sy[id];
          final double d = dx * dx + dy * dy;
          if (d < d1) {
            d1 = d;
            b1 = id;
          }
        }
      }
      final double a = 1 - _aiSmooth(rad - 1.0, rad + 0.8, math.sqrt(d1));
      final int k = (y * w + x) * 3;
      for (int ch = 0; ch < 3; ch++) {
        final double ground = 0.55 * col[b1 * 3 + ch] + 0.45 * (ch == 2 ? 0.80 : 0.93);
        o.p[k + ch] = ground * 0.8 * (1 - a) + col[b1 * 3 + ch] * a + ground * 0.2 * (1 - a);
      }
    }
  }
  return o;
}

/// Square pixel blocks with a small palette.
/// Flat colours from a small palette worked out from the picture itself.
/// K-means over RGB on a subsample, then every pixel takes its nearest palette
/// colour. This is what turns shading into flat shapes; a posterise only bends
/// the brightness and leaves the blotches.
AiRaster aiFlatPalette(AiRaster s, int k) {
  final int n = s.w * s.h;
  if (k < 2) return s.copy();
  final int step = math.max(1, n ~/ 24000);
  final List<double> samples = <double>[];
  for (int i = 0; i < n; i += step) {
    samples.add(s.p[i * 3]);
    samples.add(s.p[i * 3 + 1]);
    samples.add(s.p[i * 3 + 2]);
  }
  final int ns = samples.length ~/ 3;
  if (ns < k * 4) return s.copy();
  // Deterministic seeding: order the samples by luma and take k evenly spaced ones.
  final List<int> order = List<int>.generate(ns, (int i) => i)
    ..sort((int a, int b) {
      final double la = _aiLuma(samples[a * 3], samples[a * 3 + 1], samples[a * 3 + 2]);
      final double lb = _aiLuma(samples[b * 3], samples[b * 3 + 1], samples[b * 3 + 2]);
      return la.compareTo(lb);
    });
  final Float32List c = Float32List(k * 3);
  for (int j = 0; j < k; j++) {
    final int idx = order[((j + 0.5) * ns / k).floor().clamp(0, ns - 1)];
    c[j * 3] = samples[idx * 3];
    c[j * 3 + 1] = samples[idx * 3 + 1];
    c[j * 3 + 2] = samples[idx * 3 + 2];
  }
  final Float32List sum = Float32List(k * 3);
  final Int32List cnt = Int32List(k);
  for (int it = 0; it < 8; it++) {
    for (int j = 0; j < k * 3; j++) {
      sum[j] = 0;
    }
    for (int j = 0; j < k; j++) {
      cnt[j] = 0;
    }
    for (int i = 0; i < ns; i++) {
      final double r = samples[i * 3], g = samples[i * 3 + 1], b = samples[i * 3 + 2];
      int best = 0;
      double bd = 1e9;
      for (int j = 0; j < k; j++) {
        final double dr = r - c[j * 3], dg = g - c[j * 3 + 1], db = b - c[j * 3 + 2];
        final double d = dr * dr + dg * dg + db * db;
        if (d < bd) {
          bd = d;
          best = j;
        }
      }
      sum[best * 3] += r;
      sum[best * 3 + 1] += g;
      sum[best * 3 + 2] += b;
      cnt[best]++;
    }
    for (int j = 0; j < k; j++) {
      if (cnt[j] == 0) continue;
      c[j * 3] = sum[j * 3] / cnt[j];
      c[j * 3 + 1] = sum[j * 3 + 1] / cnt[j];
      c[j * 3 + 2] = sum[j * 3 + 2] / cnt[j];
    }
  }
  final AiRaster o = AiRaster(s.w, s.h);
  for (int i = 0; i < n; i++) {
    final double r = s.p[i * 3], g = s.p[i * 3 + 1], b = s.p[i * 3 + 2];
    int best = 0;
    double bd = 1e9;
    for (int j = 0; j < k; j++) {
      final double dr = r - c[j * 3], dg = g - c[j * 3 + 1], db = b - c[j * 3 + 2];
      final double d = dr * dr + dg * dg + db * db;
      if (d < bd) {
        bd = d;
        best = j;
      }
    }
    o.p[i * 3] = c[best * 3];
    o.p[i * 3 + 1] = c[best * 3 + 1];
    o.p[i * 3 + 2] = c[best * 3 + 2];
  }
  return o;
}

/// Cartoon pass: edge-preserving smoothing, flat colours from a small palette,
/// then drawn outlines along the picture's own edges. Everything runs here on
/// the phone, nothing is uploaded and no model is used.
AiRaster aiCartoon(AiRaster src, {
  double kr = 0.006,
  int palette = 12,
  double line = 0.9,
  double sat = 1.12,
  List<double>? lineRgb,
  double lineLo = 0.10,
  double lineHi = 0.30,
}) {
  final double long = src.longEdge.toDouble();
  final AiRaster k = aiKuwahara(src, math.max(2, (long * kr).round()));
  aiSaturate(k, sat);
  final AiRaster flat = aiFlatPalette(k, palette);
  if (line > 0) {
    final AiRaster soft2 = aiBlur(src, long * 0.0016);
    final Float32List e = aiThinEdges(aiEdges(soft2, lineLo, lineHi), src.w, src.h, src.longEdge);
    final List<double> lc = lineRgb ?? <double>[0.10, 0.08, 0.10];
    aiLines(flat, e, line, lr: lc[0], lg: lc[1], lb: lc[2]);
  }
  return flat;
}

AiRaster aiPixel(AiRaster src, int blocksAcross, int levels) {
  final int w = src.w, h = src.h;
  final double bs = math.max(2.0, src.longEdge / blocksAcross);
  final AiRaster o = AiRaster(w, h);
  final int bw = (w / bs).ceil(), bh = (h / bs).ceil();
  final Float32List avg = Float32List(bw * bh * 3);
  for (int by = 0; by < bh; by++) {
    for (int bx = 0; bx < bw; bx++) {
      final int x0 = (bx * bs).floor(), x1 = math.min(w, ((bx + 1) * bs).floor());
      final int y0 = (by * bs).floor(), y1 = math.min(h, ((by + 1) * bs).floor());
      double r = 0, g = 0, b = 0;
      int n = 0;
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          final int k = (y * w + x) * 3;
          r += src.p[k];
          g += src.p[k + 1];
          b += src.p[k + 2];
          n++;
        }
      }
      if (n == 0) n = 1;
      final int a = (by * bw + bx) * 3;
      final double lv = levels - 1.0;
      // Steps are taken on brightness and on colour strength separately, so the hue of a block
      // is kept. Rounding each channel on its own pushed saturated water towards pink.
      final double mr = r / n, mg = g / n, mb = b / n;
      final double ly = _aiLuma(mr, mg, mb);
      final double cr = mr - ly, cg = mg - ly, cb = mb - ly;
      final double cm = math.sqrt(cr * cr + cg * cg + cb * cb);
      final double ql = (ly * lv).roundToDouble() / lv;
      final double qm = (cm * 8).roundToDouble() / 8;
      final double sc = cm < 1e-6 ? 0.0 : qm / cm;
      avg[a] = _aiClamp(ql + cr * sc);
      avg[a + 1] = _aiClamp(ql + cg * sc);
      avg[a + 2] = _aiClamp(ql + cb * sc);
    }
  }
  for (int y = 0; y < h; y++) {
    final int by = math.min(bh - 1, (y / bs).floor());
    for (int x = 0; x < w; x++) {
      final int bx = math.min(bw - 1, (x / bs).floor());
      final int a = (by * bw + bx) * 3, k = (y * w + x) * 3;
      o.p[k] = avg[a];
      o.p[k + 1] = avg[a + 1];
      o.p[k + 2] = avg[a + 2];
    }
  }
  return o;
}

/// Black ink on white paper: lines plus hatching where the photo is dark.
AiRaster aiInk(AiRaster src, {double paper = 0.0, double hatchScale = 1.0}) {
  final int w = src.w, h = src.h;
  final double long = src.longEdge.toDouble();
  final AiRaster soft = aiBlur(src, long * 0.0012);
  final AiRaster tone = aiBlur(src, long * 0.004);
  final Float32List e = aiThinEdges(aiEdges(soft, 0.12, 0.34), w, h, src.longEdge);
  final AiRaster o = AiRaster(w, h);
  // spread the tones with the photo's own histogram, so a bright photo still gets shading and a dark one still gets paper
  final Float64List cdf = Float64List(256);
  for (int i = 0; i < w * h; i++) {
    final double l0 = _aiLuma(tone.p[i * 3], tone.p[i * 3 + 1], tone.p[i * 3 + 2]);
    cdf[(_aiClamp(l0) * 255).round()] += 1;
  }
  for (int i = 1; i < 256; i++) cdf[i] += cdf[i - 1];
  for (int i = 0; i < 256; i++) cdf[i] /= (w * h);
  final double period = math.max(3.0, long * 0.0085 * hatchScale);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x, k = i * 3;
      double l = _aiLuma(tone.p[k], tone.p[k + 1], tone.p[k + 2]);
      l = 0.45 * l + 0.55 * cdf[(_aiClamp(l) * 255).round()];
      l = _aiClamp((l - 0.12) * 1.25 + paper);
      l = 0.10 + 0.90 * l;
      l = math.pow(l, 0.75).toDouble();
      // two hatch directions: light hatching below mid grey, cross hatching in the darks,
      // solid black only where the photo is really black
      final double a1 = ((x + y) / period) % 1.0;
      final double a2 = ((x - y) / period) % 1.0;
      final double s1 = 1 - _aiSmooth(0.28, 0.46, (a1 - 0.5).abs());
      final double s2 = 1 - _aiSmooth(0.28, 0.46, (a2 - 0.5).abs());
      final double h1 = s1 * (1 - _aiSmooth(0.40, 0.64, l));
      final double h2 = s2 * (1 - _aiSmooth(0.20, 0.38, l));
      final double solid = 1 - _aiSmooth(0.10, 0.17, l);
      double ink = math.max(math.max(h1 * 0.9, h2 * 0.9), solid);
      ink = math.max(ink, e[i] * 0.85);
      final double v = _aiClamp(1.0 - ink * 0.96);
      o.p[k] = v;
      o.p[k + 1] = v;
      o.p[k + 2] = v;
    }
  }
  return o;
}

/// Gradient map: luma goes through the given stops (rgb triples, dark to light).
void aiGradientMap(AiRaster s, List<double> stops, double mixOrig) {
  final int n = stops.length ~/ 3;
  final int cnt = s.w * s.h;
  for (int i = 0, k = 0; i < cnt; i++, k += 3) {
    final double l = _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
    final double f = _aiClamp(l) * (n - 1);
    final int a = f.floor().clamp(0, n - 2);
    final double t = f - a;
    for (int c = 0; c < 3; c++) {
      final double v = stops[a * 3 + c] + (stops[(a + 1) * 3 + c] - stops[a * 3 + c]) * t;
      s.p[k + c] = s.p[k + c] * mixOrig + v * (1 - mixOrig);
    }
  }
}

/// Faint brush-flow texture: long soft ripples that bend slowly across the picture.
void aiFlow(AiRaster s, double amount, double freq) {
  final int w = s.w, h = s.h;
  final double long = s.longEdge.toDouble();
  final double f = freq / long * 6.2831853;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final double wob = math.sin(x / long * 5.0 + y / long * 3.0) * 4.0 + math.sin(y / long * 7.0 - x / long * 2.0) * 2.5;
      final double t = math.sin((x * 0.35 + y * 0.94) * f + wob);
      final double m = 1 + t * amount;
      final int k = (y * w + x) * 3;
      s.p[k] = _aiClamp(s.p[k] * m);
      s.p[k + 1] = _aiClamp(s.p[k + 1] * m);
      s.p[k + 2] = _aiClamp(s.p[k + 2] * m);
    }
  }
}

AiRaster _aiToon(AiRaster src, {double kr = 0.005, int levels = 6, double soft = 0.28, double line = 0.5, double sat = 1.06, List<double>? lineRgb}) {
  final double long = src.longEdge.toDouble();
  final AiRaster k = aiKuwahara(src, math.max(2, (long * kr).round()));
  aiPosterize(k, levels, soft);
  aiSaturate(k, sat);
  if (line > 0) {
    final AiRaster soft2 = aiBlur(src, long * 0.0018);
    final Float32List e = aiThinEdges(aiEdges(soft2, 0.12, 0.38), src.w, src.h, src.longEdge);
    final List<double> lc = lineRgb ?? <double>[0.12, 0.09, 0.11];
    aiLines(k, e, line, lr: lc[0], lg: lc[1], lb: lc[2]);
  }
  return k;
}

/// Brings a dark photo up to a workable level before an art pass, never darkens a bright one,
/// and keeps highlights from clipping. Returns a new picture.
AiRaster aiLift(AiRaster s) {
  final int n = s.w * s.h;
  final List<int> hist = List<int>.filled(256, 0);
  double sum = 0;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double l = _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
    sum += l;
    hist[(l * 255).round().clamp(0, 255)]++;
  }
  final double mean = n == 0 ? 0.4 : sum / n;
  int acc = 0, p99 = 255;
  for (int i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc >= n * 0.99) {
      p99 = i;
      break;
    }
  }
  final double top = math.max(0.45, p99 / 255.0);
  final double stretch = _aiClamp(0.92 / top, 1.0, 1.15);
  final double m2 = mean * stretch;
  double gamma = 1.0;
  if (m2 < 0.20 && m2 > 0.01) gamma = _aiClamp(math.log(0.20) / math.log(m2), 0.92, 1.0);
  final AiRaster o = AiRaster(s.w, s.h);
  for (int i = 0; i < n * 3; i++) {
    final double v = _aiClamp(s.p[i] * stretch);
    o.p[i] = math.pow(v, gamma).toDouble();
  }
  return o;
}

/// Family recipes. Each name is a plain description of what the pass does.
/// Keeps the hue of the original (hair stays its own colour, skin stays skin) while the pass
/// changes brightness, flatness and strength of colour.
AiRaster aiHueKeep(AiRaster out, AiRaster src, double amount) {
  final int n = out.w * out.h;
  final AiRaster o = AiRaster(out.w, out.h);
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double lo = _aiLuma(out.p[k], out.p[k + 1], out.p[k + 2]);
    final double li = _aiLuma(src.p[k], src.p[k + 1], src.p[k + 2]);
    final double ar = out.p[k] - lo, ag = out.p[k + 1] - lo, ab = out.p[k + 2] - lo;
    final double br = src.p[k] - li, bg = src.p[k + 1] - li, bb = src.p[k + 2] - li;
    final double mo = math.sqrt(ar * ar + ag * ag + ab * ab);
    final double mi = math.sqrt(br * br + bg * bg + bb * bb);
    if (mi < 1e-4) {
      o.p[k] = out.p[k];
      o.p[k + 1] = out.p[k + 1];
      o.p[k + 2] = out.p[k + 2];
      continue;
    }
    final double ratio = _aiClamp(mo / mi, 0.75, 1.3);
    o.p[k] = _aiClamp(lo + ar + (br * ratio - ar) * amount);
    o.p[k + 1] = _aiClamp(lo + ag + (bg * ratio - ag) * amount);
    o.p[k + 2] = _aiClamp(lo + ab + (bb * ratio - ab) * amount);
  }
  return o;
}

const Set<String> _kHueKeep = <String>{
  'hayao', 'hosoda', 'paprika', 'shinkai', 'feathers', 'lamuse', 'rains', 'anime', 'cartoon', 'illus', 'toy', 'paint', 'soft', 'vangogh'
};

/// Adds body to a drawn pass: richer colour and firmer contrast around the middle grey, so the
/// pass reads as drawn even on a bright, pastel photo.
AiRaster aiPunch(AiRaster s, double sat, double con) {
  final int n = s.w * s.h;
  final AiRaster o = AiRaster(s.w, s.h);
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double l = _aiLuma(s.p[k], s.p[k + 1], s.p[k + 2]);
    final double l2 = _aiClamp(0.5 + (l - 0.5) * con);
    for (int c = 0; c < 3; c++) {
      o.p[k + c] = _aiClamp(l2 + (s.p[k + c] - l) * sat);
    }
  }
  return o;
}

/// Bold drawn passes keep more of their contrast: a later, gentler roll-off.
const Set<String> _kBoldFamilies = <String>{'cartoon', 'anime', 'childlike'};
const Set<String> _kPunch = <String>{'anime', 'cartoon', 'illus', 'toy', 'paint', 'soft', 'glow', 'childlike'};

AiRaster aiStyle(String key, AiRaster orig) {
  AiRaster res = _aiStyleRaw(key, orig);
  if (_kHueKeep.contains(key)) res = aiHueKeep(res, orig, 0.7);
  if (_kPunch.contains(key)) res = aiShoulder(aiPunch(res, _kPunchSat, _kPunchCon), _kBoldFamilies.contains(key) ? 0.86 : 0.78, _kBoldFamilies.contains(key) ? 0.985 : 0.96);
  return res;
}

/// Rolls bright tones off smoothly so a sky keeps its gradient and never flattens to white.
/// Brightness above [knee] is compressed towards [top]; the colour ratio is kept.
AiRaster aiShoulder(AiRaster s, double knee, double top) {
  final int n = s.w * s.h;
  final AiRaster o = AiRaster(s.w, s.h);
  final double span = top - knee;
  for (int i = 0, k = 0; i < n; i++, k += 3) {
    final double mx = math.max(s.p[k], math.max(s.p[k + 1], s.p[k + 2]));
    double g = 1.0;
    if (mx > knee) {
      final double m2 = knee + span * (1 - math.exp(-(mx - knee) / span));
      g = m2 / mx;
    }
    o.p[k] = s.p[k] * g;
    o.p[k + 1] = s.p[k + 1] * g;
    o.p[k + 2] = s.p[k + 2] * g;
  }
  return o;
}
const double _kPunchSat = 1.35, _kPunchCon = 1.1;

AiRaster _aiStyleRaw(String key, AiRaster orig) {
  final AiRaster src = aiLift(orig);
  final double long = src.longEdge.toDouble();
  switch (key) {
    case 'hayao': // soft film colours, flat shapes, thin outlines, warm green haze
      return aiGrade(_aiToon(src, kr: 0.006, levels: 6, line: 0.35, sat: 1.05),
          <double>[0.02, 0.035, -0.03, 0.05, 0.05, -0.02, 1.05, 1.0, 0.03, 0.05, 0.0, 0.22, 0.58]);
    case 'hosoda': // bright pastel, airy, light outlines
      return aiGrade(_aiToon(src, kr: 0.005, levels: 9, line: 0.30, sat: 1.05, lineRgb: <double>[0.45, 0.30, 0.38]),
          <double>[0.0, 0.0, 0.02, 0.02, 0.0, 0.03, 0.98, 1.0, 0.0, 0.0, 0.0, 0.10, 0.56]);
    case 'paprika': // olive and gold, dark outlines
      return aiGrade(_aiToon(src, kr: 0.006, levels: 5, line: 0.55, sat: 1.1),
          <double>[0.03, 0.025, -0.05, 0.06, 0.04, -0.07, 1.15, 1.08, 0.0, 0.08, 0.1, 0.0, 0.46]);
    case 'shinkai': // clean bright sky colours, lavender highlights
      return aiGrade(_aiToon(src, kr: 0.004, levels: 10, line: 0.22, sat: 1.1),
          <double>[-0.01, 0.0, 0.05, 0.04, 0.0, 0.07, 1.05, 1.05, 0.0, -0.02, 0.0, 0.12, 0.55]);
    case 'jatte': // dots of colour
      final AiRaster d = aiDots(src, 0.016);
      return aiGrade(d, <double>[-0.01, 0.0, 0.03, 0.02, 0.0, -0.02, 1.1, 1.05, 0.0, 0.0, 0.1, 0.0, 0.52]);
    case 'manga':
      return aiInk(src);
    case 'manga2':
      return aiInk(src, paper: 0.08, hatchScale: 1.4);
    case 'mosaic':
      return aiMosaic(src, 0.026, 0.55);
    case 'mosaic2':
      return aiMosaic(src, 0.017, 0.5);
    case 'vangogh': {
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.011).round()));
      aiSaturate(k, 1.35);
      return aiGrade(k, <double>[-0.07, -0.01, 0.12, 0.09, 0.07, -0.08, 1.15, 1.18, 0.0, 0.0, 0.1, 0.0, 0.5]);
    }
    case 'wave': { // blue woodcut
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.008).round()));
      aiPosterize(k, 5, 0.3);
      aiGradientMap(k, <double>[0.07, 0.13, 0.27, 0.22, 0.36, 0.50, 0.58, 0.69, 0.74, 0.90, 0.88, 0.76, 0.98, 0.95, 0.86], 0.30);
      final Float32List e = aiThinEdges(aiEdges(aiBlur(src, long * 0.002), 0.12, 0.36), src.w, src.h, src.longEdge);
      aiLines(k, e, 0.55, lr: 0.05, lg: 0.09, lb: 0.2);
      return k;
    }
    case 'feathers': { // pastel strokes
      final AiRaster k = aiKuwahara(src, math.max(2, (long * 0.007).round()));
      aiSaturate(k, 1.08);
      return aiGrade(k, <double>[0.01, 0.0, 0.03, 0.02, 0.01, 0.03, 1.0, 0.98, 0.03, 0.0, 0.0, 0.12, 0.58]);
    }
    case 'lamuse': { // bold green and magenta paint
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.009).round()));
      aiSaturate(k, 1.25);
      return aiGrade(k, <double>[-0.04, 0.05, 0.05, 0.08, 0.06, -0.10, 1.2, 1.15, 0.0, 0.0, 0.08, 0.0, 0.5]);
    }
    case 'rains': { // warm oil with blue shadows
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.011).round()));
      aiSaturate(k, 1.25);
      return aiGrade(k, <double>[-0.03, -0.02, 0.07, 0.12, 0.05, -0.12, 1.2, 1.2, 0.0, 0.10, 0.18, 0.0, 0.46]);
    }
    case 'pencil': { // graphite pencil: grey tone, hatching that grows with darkness, firm outlines
      final AiRaster k = aiKuwahara(src, math.max(2, (long * 0.004).round()));
      aiSaturate(k, 0.22);
      final int n = k.w * k.h;
      final double period = math.max(4.0, long * 0.010);
      final double fr = 2 * math.pi / period;
      for (int i = 0, q = 0; i < n; i++, q += 3) {
        final int x = i % k.w, y = i ~/ k.w;
        final double l = _aiLuma(k.p[q], k.p[q + 1], k.p[q + 2]);
        // pull the tones towards graphite: darker mids, paper stays light only in the brightest areas
        final double t = math.pow(l, 1.05).toDouble();
        final double d = 1.0 - t;
        final double wob = 2.2 * math.sin(y * 0.045) + 1.6 * math.sin(x * 0.031 + y * 0.012);
        final double h1 = math.pow(0.5 + 0.5 * math.sin((x + y + wob) * fr * 0.7071), 2.5).toDouble();
        const double h2 = 0.0;
        final double hs = _aiClamp((d - 0.18) / 0.5);
        final double hatch = hs * h1;
        final double v = _aiClamp(0.08 + 0.90 * t - hatch * 0.42);
        final double g = v - l * 0;
        for (int c = 0; c < 3; c++) {
          k.p[q + c] = _aiClamp(g + (k.p[q + c] - l) * 0.9);
        }
      }
      final Float32List e = aiThinEdges(aiEdges(aiBlur(src, long * 0.0015), 0.10, 0.32), src.w, src.h, src.longEdge);
      aiLines(k, e, 0.85, lr: 0.20, lg: 0.20, lb: 0.23);
      return k;
    }
    case 'childlike': { // crayon: few flat colours, thick soft lines, bright paper
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.006).round()));
      aiSaturate(k, 1.45);
      aiPosterize(k, 4, 0.85);
      final int n = k.w * k.h;
      for (int i = 0; i < n * 3; i++) {
        k.p[i] = 0.08 + 0.92 * k.p[i];
      }
      final Float32List e = aiThinEdges(aiEdges(aiBlur(src, long * 0.0012), 0.08, 0.28), src.w, src.h, src.longEdge);
      aiLines(k, e, 0.8, lr: 0.14, lg: 0.10, lb: 0.12);
      return k;
    }
    case 'cartoon':
      return _aiToon(src, kr: 0.009, levels: 4, soft: 0.16, line: 0.9, sat: 1.12);
    case 'anime':
      return aiGrade(_aiToon(src, kr: 0.008, levels: 5, soft: 0.14, line: 0.8, sat: 1.1),
          <double>[0.0, 0.0, 0.02, 0.02, 0.0, 0.0, 1.0, 1.02, 0.02, 0.0, 0.0, 0.12, 0.6]);
    case 'pixel':
      return aiPixel(src, 96, 7);
    case 'sticker': {
      final AiRaster k = _aiToon(src, kr: 0.006, levels: 4, soft: 0.2, line: 0.95, sat: 1.25, lineRgb: <double>[0.07, 0.06, 0.08]);
      return k;
    }
    case 'paint': {
      final AiRaster k = aiKuwahara(src, math.max(3, (long * 0.014).round()));
      aiSaturate(k, 1.2);
      return k;
    }
    case 'toy':
      return aiGrade(_aiToon(src, kr: 0.008, levels: 4, soft: 0.16, line: 0.6, sat: 1.3),
          <double>[0.0, 0.0, 0.0, 0.02, 0.0, 0.0, 1.0, 1.05, 0.0, 0.0, 0.0, 0.2, 0.58]);
    case 'illus':
      return _aiToon(src, kr: 0.008, levels: 5, soft: 0.16, line: 0.6, sat: 1.15);
    case 'soft':
      return aiGrade(aiKuwahara(src, math.max(2, (long * 0.008).round())),
          <double>[0.01, 0.0, 0.02, 0.03, 0.01, 0.0, 1.05, 1.0, 0.04, 0.02, 0.0, 0.25, 0.58]);
    case 'glow':
      return aiGrade(src, <double>[0.0, 0.0, 0.03, 0.04, 0.02, 0.06, 1.1, 1.05, 0.02, 0.0, 0.1, 0.4, 0.5]);
  }
  return orig.copy();
}

// END-PURE

/// Plain-words description of what each AI Art look does. Names come from the supplied list.
String aiStyleBlurb(String name) {
  switch (name) {
    case 'Feathers':
      return tr('Soft pastel brush strokes');
    case 'Wave':
      return tr('Blue woodcut print');
    case 'LaMuse':
      return tr('Bold green and pink paint');
    case 'Mosaic':
      return tr('Broken-glass tiles');
    case 'Mosaic 2':
      return tr('Fine glass tiles');
    case 'van Gogh':
      return tr('Swirling oil paint');
    case 'Hayao':
      return tr('Soft film colours with thin outlines');
    case 'Hosoda':
      return tr('Bright pastel animation look');
    case 'Paprika':
      return tr('Olive and gold with dark outlines');
    case 'Shinkai':
      return tr('Clean, bright animation sky colours');
    case 'Grande Jatte':
      return tr('Dots of colour, like a dotted painting');
    case "Rain's Rustle":
      return tr('Warm oil paint with blue shadows');
    case 'BW Manga':
      return tr('Black ink drawing with hatching');
    case 'BW Manga 2':
      return tr('Light black ink drawing');
  }
  return tr('A painted look for your photo');
}

/// Which pass a named AI Art look uses.
String aiStyleKey(String name) {
  switch (name) {
    case 'Feathers':
      return 'feathers';
    case 'Wave':
      return 'wave';
    case 'LaMuse':
    case 'La Muse':
      return 'lamuse';
    case 'Mosaic':
      return 'mosaic';
    case 'Mosaic 2':
      return 'mosaic2';
    case 'van Gogh':
      return 'vangogh';
    case 'Hayao':
      return 'hayao';
    case 'Hosoda':
      return 'hosoda';
    case 'Paprika':
      return 'paprika';
    case 'Shinkai':
      return 'shinkai';
    case 'Grande Jatte':
      return 'jatte';
    case "Rain's Rustle":
      return 'rains';
    case 'BW Manga':
      return 'manga';
    case 'BW Manga 2':
      return 'manga2';
  }
  return 'paint';
}

/// Looks that came out too close to another look; one list, in models.dart, so
/// the dataset can drop them before they ever become tiles.
const Set<String> aiStyleDropped = aiStyleDroppedNames;

/// AI Art screen: the look runs on the user's own photo.
class AiStyleScreen extends StatelessWidget {
  final String name;
  const AiStyleScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final String key = aiStyleKey(name);
    if (aiStyleDropped.contains(name)) return const _GoneScreen();
    return LookScreen(
      title: name,
      subtitle: '${tr(aiStyleBlurb(name))}. ${tr('An approximation made on your phone')}',
      recipe: (AiRaster src) => aiStyle(key, src),
      maxLongEdge: 1800,
      defaultStrength: 1.0,
    );
  }
}
