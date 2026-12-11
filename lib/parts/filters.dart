part of '../screens.dart';

/* ------------------------------------------------------------------ */
/* Filter engine: real pixel edits from the supplied filter tables.     */
/* The same function runs for the preview, the thumbnails and the       */
/* full-resolution save, so what you see is what gets written.          */
/* ------------------------------------------------------------------ */

final Map<String, Uint8List> _filterTables = <String, Uint8List>{};

/// Loads one filter table (a 512 x 512 picture) and returns its pixels,
/// or null when it cannot be loaded.
Future<Uint8List?> loadFilterTable(String url) async {
  final Uint8List? cached = _filterTables[url];
  if (cached != null) return cached;
  ui.Image? img;
  try {
    img = await decodeImage(await fetchBytes(url));
    if (img.width != 512 || img.height != 512) return null;
    final Uint8List px = await rawRgba(img);
    _filterTables[url] = px;
    return px;
  } catch (_) {
    return null;
  } finally {
    // The decoded table is freed on every path, including the wrong-size
    // return and a throw from the pixel read.
    img?.dispose();
  }
}

/// Trilinear lookup of one colour in the filter table (64 steps per channel).
/// Writes the result into [res] as 0..255 doubles.
void _lookup(Uint8List t, int r, int g, int b, List<double> res) {
  final double fr = r * 63 / 255, fg = g * 63 / 255, fb = b * 63 / 255;
  final int r0 = fr.floor(), g0 = fg.floor(), b0 = fb.floor();
  final int r1 = r0 < 63 ? r0 + 1 : 63, g1 = g0 < 63 ? g0 + 1 : 63, b1 = b0 < 63 ? b0 + 1 : 63;
  final double wr = fr - r0, wg = fg - g0, wb = fb - b0;
  double cr = 0, cg = 0, cb = 0;
  for (int k = 0; k < 8; k++) {
    final int ri = (k & 1) == 0 ? r0 : r1;
    final int gi = (k & 2) == 0 ? g0 : g1;
    final int bi = (k & 4) == 0 ? b0 : b1;
    final double w = ((k & 1) == 0 ? 1 - wr : wr) *
        ((k & 2) == 0 ? 1 - wg : wg) *
        ((k & 4) == 0 ? 1 - wb : wb);
    if (w == 0) continue;
    final int o = ((((bi >> 3) << 6) + gi) * 512 + ((bi & 7) << 6) + ri) << 2;
    cr += t[o] * w;
    cg += t[o + 1] * w;
    cb += t[o + 2] * w;
  }
  res[0] = cr;
  res[1] = cg;
  res[2] = cb;
}

/// Extra grade that keeps a filter from making a photo worse.
/// Dark photo: a black point (removes the matte haze), a gamma that lifts the
/// filtered picture to about 1.6 times the original average brightness (never
/// above 0.35), and per-channel gains that pull the filter's colour cast half
/// way back toward the photo's own colour balance, so it does not turn olive
/// or orange.
/// Bright photo: a gamma that keeps the filtered picture at least 95 percent
/// as bright as the original, so a good bright photo keeps its light.
/// Measured on a sample of the pixels, so the preview, thumbnails and the
/// full-resolution save all get the same values.
class FilterGrade {
  final double blackPoint;
  final double gamma;
  final List<double> gains;
  /// Dark photos only: no pixel may end up darker than this share of its own
  /// original brightness, so a subject is never crushed to black.
  final double shadowFloor;
  /// Share of the photo's own colour strength that hair and skin keep, 0 for
  /// filters that are black and white on purpose.
  final double minChroma;
  const FilterGrade(this.blackPoint, this.gamma,
      [this.gains = const <double>[1, 1, 1], this.shadowFloor = 0, this.minChroma = 0]);
  static const FilterGrade none = FilterGrade(0, 1);
}

FilterGrade photoGrade(Uint8List srcPx, Uint8List table) {
  double a = 0;
  final List<double> so = <double>[0, 0, 0];
  int n = 0;
  final List<double> res = <double>[0, 0, 0];
  final List<double> ly = <double>[];
  final List<double> fr = <double>[], fg = <double>[], fb = <double>[];
  for (int i = 0; i + 3 < srcPx.length; i += 4 * 7) {
    final int r = srcPx[i], g = srcPx[i + 1], bl = srcPx[i + 2];
    a += 0.2126 * r + 0.7152 * g + 0.0722 * bl;
    so[0] += r;
    so[1] += g;
    so[2] += bl;
    _lookup(table, r, g, bl, res);
    fr.add(res[0] / 255);
    fg.add(res[1] / 255);
    fb.add(res[2] / 255);
    ly.add((0.2126 * res[0] + 0.7152 * res[1] + 0.0722 * res[2]) / 255);
    n++;
  }
  if (n == 0) return FilterGrade.none;
  final double src = a / n / 255;
  if (src < 0.005) return FilterGrade.none;
  final bool dark = src < 0.42;
  double bp = 0;
  if (dark) {
    final List<double> sorted = List<double>.of(ly)..sort();
    bp = sorted[(sorted.length * 0.01).floor()].clamp(0.0, 0.3);
  }
  double v(double x) => ((x - bp) / (1 - bp)).clamp(0.0, 1.0);
  double out = 0;
  for (final double x in ly) {
    out += v(x);
  }
  out /= ly.length;
  final double target =
      dark ? math.min(0.35, math.max(out, src * 1.6)) : src * 0.95;
  double g = 1.0;
  if (target > out && out > 0.005) {
    // find the gamma that really lands the sample average on the target
    double lo = 0.2, hi = 1.0;
    for (int it = 0; it < 14; it++) {
      final double mid = (lo + hi) / 2;
      double mm = 0;
      for (final double x in ly) {
        mm += math.pow(v(x), mid);
      }
      if (mm / ly.length > target) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    g = (lo + hi) / 2;
  }
  if (!dark && out > src * 1.06) {
    // bright photo: a filter may not make it much brighter than it was,
    // so skies and skin keep their detail instead of washing out
    final double cap = src * 1.06;
    double lo = 1.0, hi = 3.0;
    for (int it = 0; it < 14; it++) {
      final double mid = (lo + hi) / 2;
      double mm = 0;
      for (final double x in ly) {
        mm += math.pow(v(x), mid);
      }
      if (mm / ly.length > cap) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    g = (lo + hi) / 2;
  }
  List<double> gains = <double>[1, 1, 1];
  {
    final List<double> mf = <double>[0, 0, 0];
    for (int i = 0; i < n; i++) {
      mf[0] += math.pow(v(fr[i]), g);
      mf[1] += math.pow(v(fg[i]), g);
      mf[2] += math.pow(v(fb[i]), g);
    }
    final double mo = (so[0] + so[1] + so[2]) / 3;
    final double mfa = (mf[0] + mf[1] + mf[2]) / 3;
    if (mo > 0 && mfa > 0) {
      gains = <double>[
        for (int c = 0; c < 3; c++)
          (1 + ((so[c] / mo) / math.max(mf[c] / mfa, 1e-3) - 1) * (dark ? 0.9 : 0.6))
              .clamp(dark ? 0.4 : 0.7, dark ? 2.2 : 1.4)
              .toDouble()
      ];
    }
  }
  double sc = 0, oc = 0;
  for (int i = 0, k = 0; i + 3 < srcPx.length && k < n; i += 4 * 7, k++) {
    final double r = srcPx[i].toDouble(), gg = srcPx[i + 1].toDouble(), bl = srcPx[i + 2].toDouble();
    sc += math.sqrt(math.pow(-0.168736 * r - 0.331264 * gg + 0.5 * bl, 2) +
        math.pow(0.5 * r - 0.418688 * gg - 0.081312 * bl, 2));
    final double a = fr[k] * 255, b = fg[k] * 255, c = fb[k] * 255;
    oc += math.sqrt(math.pow(-0.168736 * a - 0.331264 * b + 0.5 * c, 2) +
        math.pow(0.5 * a - 0.418688 * b - 0.081312 * c, 2));
  }
  final double mono = sc > 0 ? oc / sc : 1.0;
  return FilterGrade(bp, g, gains, dark ? 0.9 : 0.0, mono > 0.15 ? 0.6 : 0.0);
}

/// Applies a filter table to RGBA pixels. [strength] 0 = untouched,
/// 1 = the filter as designed, above 1 pushes it further (clamped).
/// Works in slices so the screen stays responsive on big photos.
double _gv(Float32List t, double x) {
  final double c = x < 0 ? 0 : (x > 255 ? 255 : x);
  final int i0 = c.floor();
  final int i1 = i0 < 255 ? i0 + 1 : 255;
  return t[i0] + (t[i1] - t[i0]) * (c - i0);
}

Future<Uint8List> applyFilterPixels(
    Uint8List src, Uint8List table, double strength,
    {FilterGrade grade = FilterGrade.none}) async =>
    applyFilterPixelsSync(src, table, strength, grade: grade);

/// The same pass, synchronous, so it can run on another isolate. One pass over
/// every pixel, no awaits: a drag step never touches the UI thread.
Uint8List applyFilterPixelsSync(
    Uint8List src, Uint8List table, double strength,
    {FilterGrade grade = FilterGrade.none}) {
  // strength 0 is "untouched": the grade, the colour rules and the dither
  // must not move a single byte
  if (strength <= 0) return Uint8List.fromList(src);
  final Uint8List out = Uint8List(src.length);
  final List<Float32List> gl = <Float32List>[Float32List(256), Float32List(256), Float32List(256)];
  final double bp = grade.blackPoint * 255;
  for (int k = 0; k < 256; k++) {
    final double v = ((k - bp) / (255 - bp)).clamp(0.0, 1.0);
    final double pv = 255 * math.pow(v, grade.gamma).toDouble();
    for (int c = 0; c < 3; c++) {
      gl[c][k] = (pv * grade.gains[c]).clamp(0.0, 255.0).toDouble();
    }
  }
  final List<double> res = <double>[0, 0, 0];
  final int n = src.length;
  int next = 0;
  while (next < n) {
    final int end = math.min(n, next + 4 * 150000);
    for (int i = next; i < end; i += 4) {
      final int r = src[i], g = src[i + 1], b = src[i + 2];
      _lookup(table, r, g, b, res);
      final double fr = r + (_gv(gl[0], res[0]) - r) * strength;
      final double fg = g + (_gv(gl[1], res[1]) - g) * strength;
      final double fb = b + (_gv(gl[2], res[2]) - b) * strength;
      double or = fr, og = fg, ob = fb;
      if (grade.shadowFloor > 0) {
        // dark photo: keep 45% of the photo's own colour at the new
        // brightness, so a filter never turns the scene into a colour swap
        final double l0 = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final double l1 = 0.2126 * fr + 0.7152 * fg + 0.0722 * fb;
        if (l0 > 1) {
          final double sc = math.min(l1 / l0, 6.0);
          or = fr * 0.55 + r * sc * 0.45;
          og = fg * 0.55 + g * sc * 0.45;
          ob = fb * 0.55 + b * sc * 0.45;
        }
      }
      if (grade.shadowFloor > 0) {
        final double ls = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final double lo = 0.2126 * or + 0.7152 * og + 0.0722 * ob;
        final double want = ls * grade.shadowFloor;
        if (lo < want) {
          // lift with neutral light so hue and noise are not amplified
          final double add = want - lo;
          or += add;
          og += add;
          ob += add;
        }
      }
      if (grade.shadowFloor <= 0) {
        // bright photo: keep 35% of the photo's own colour so hair and skin
        // stay near their real hue, and never lift the darker half of the
        // picture more than 28 levels (no grey veil over the whole photo)
        final double m0 = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final double m1 = 0.2126 * or + 0.7152 * og + 0.0722 * ob;
        if (m0 > 1) {
          final double k = m1 / m0;
          or = or * 0.65 + r * k * 0.35;
          og = og * 0.65 + g * k * 0.35;
          ob = ob * 0.65 + b * k * 0.35;
        }
        final double m2 = 0.2126 * or + 0.7152 * og + 0.0722 * ob;
        final double allow = m0 < 100 ? 0.0 : (m0 - 100) * 0.7;
        if (m0 < 140 && m2 > m0 + allow && m2 > 1) {
          final double f = (m0 + allow) / m2;
          or *= f;
          og *= f;
          ob *= f;
        }
      }
      if (grade.shadowFloor <= 0) {
        // bright photo: soft shoulder per pixel so a filter never blows a
        // sky or a face out to white; hue is kept by scaling all channels
        final double l0 = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final double l1 = 0.2126 * or + 0.7152 * og + 0.0722 * ob;
        final double mx = math.max(or, math.max(og, ob));
        final double limit = math.min(236.0, l0 + 14.0);
        if (l1 > limit || mx > 244) {
          double sc = 1.0;
          if (l1 > limit && l1 > 1) {
            final double room = 250.0 - limit;
            final double nl = limit + room * (1 - math.exp(-(l1 - limit) / room)) * 0.6;
            sc = nl / l1;
          }
          if (mx * sc > 244) sc = 244 / mx;
          or *= sc;
          og *= sc;
          ob *= sc;
        }
      }
      {
        // shared rule for every filter: hue stays within 20 degrees of the
        // photo's own, colour strength within 125% of the photo's own
        final double y0 = 0.299 * r + 0.587 * g + 0.114 * b;
        final double cb0 = -0.168736 * r - 0.331264 * g + 0.5 * b;
        final double cr0 = 0.5 * r - 0.418688 * g - 0.081312 * b;
        final double y1 = 0.299 * or + 0.587 * og + 0.114 * ob;
        double cb1 = -0.168736 * or - 0.331264 * og + 0.5 * ob;
        double cr1 = 0.5 * or - 0.418688 * og - 0.081312 * ob;
        final double m0 = math.sqrt(cb0 * cb0 + cr0 * cr0);
        final double m1 = math.sqrt(cb1 * cb1 + cr1 * cr1);
        if (m1 > 0.5 || (grade.minChroma > 0 && m0 > 6)) {
          final double lim = m0 * 1.0 + 1.5;
          double mag = m1 > lim ? lim : m1;
          if (grade.minChroma > 0 && m0 > 6 && mag < m0 * grade.minChroma) {
            mag = m0 * grade.minChroma;
          }
          double ang = m1 > 0.5 ? math.atan2(cr1, cb1) : math.atan2(cr0, cb0);
          if (m0 > 0.3) {
            final double a0 = math.atan2(cr0, cb0);
            double d = ang - a0;
            while (d > math.pi) {
              d -= 2 * math.pi;
            }
            while (d < -math.pi) {
              d += 2 * math.pi;
            }
            double tdeg = 14.0;
            {
              final double mxc = math.max(r, math.max(g, b)).toDouble();
              final double mnc = math.min(r, math.min(g, b)).toDouble();
              if (mxc - mnc > 4) {
                double hh;
                final double dd = mxc - mnc;
                if (mxc == r.toDouble()) {
                  hh = 60.0 * (((g - b) / dd) % 6.0);
                } else if (mxc == g.toDouble()) {
                  hh = 60.0 * ((b - r) / dd + 2);
                } else {
                  hh = 60.0 * ((r - g) / dd + 4);
                }
                if (hh < 0) hh += 360;
                if (hh >= 190 && hh <= 300) tdeg = 6.0;
              }
            }
            final double maxd = tdeg * math.pi / 180;
            if (d > maxd) d = maxd;
            if (d < -maxd) d = -maxd;
            ang = a0 + d;
          }
          cb1 = mag * math.cos(ang);
          cr1 = mag * math.sin(ang);
          or = y1 + 1.402 * cr1;
          og = y1 - 0.344136 * cb1 - 0.714136 * cr1;
          ob = y1 + 1.772 * cb1;
        }
        // keep hair and shadows from going darker than the photo's own
        if (grade.shadowFloor <= 0 && y0 < 140 && y1 < y0 - 15 && y1 > 0.5) {
          final double add = (y0 - 15) - y1;
          or += add;
          og += add;
          ob += add;
        }
        if (grade.shadowFloor > 0) {
          // dark photo: a sky may not jump to more than about twice its own
          // light, so it does not look cut out of a dark picture
          final double yy = 0.299 * or + 0.587 * og + 0.114 * ob;
          final double capy = y0 * 2.0 + 12;
          if (yy > capy && yy > 1) {
            final double f = capy / yy;
            or *= f;
            og *= f;
            ob *= f;
          }
        }
        // tiny dither so smooth skies and water do not band
        final double dn = (((i >> 2) * 2654435761) & 1023) / 1023.0 - 0.5;
        or += dn * 2.0;
        og += dn * 2.0;
        ob += dn * 2.0;
      }
      out[i] = or < 0 ? 0 : (or > 255 ? 255 : or.round());
      out[i + 1] = og < 0 ? 0 : (og > 255 ? 255 : og.round());
      out[i + 2] = ob < 0 ? 0 : (ob > 255 ? 255 : ob.round());
      out[i + 3] = src[i + 3];
    }
    next = end;
  }
  return out;
}

/// Filter on a decoded picture -> new picture of the same size.
Future<ui.Image> filterImage(ui.Image src, Uint8List table, double strength,
    {FilterGrade grade = FilterGrade.none}) async {
  final Uint8List px = await rawRgba(src);
  final Uint8List out = await applyFilterPixels(px, table, strength, grade: grade);
  return imageFromPixels(out, src.width, src.height);
}

Future<Uint8List?> encodePngBytes(ui.Image img) async {
  final ByteData? d = await img.toByteData(format: ui.ImageByteFormat.png);
  return d?.buffer.asUint8List();
}

/// Longest side of the on-screen preview, in pixels.
const int kFilterPreviewSide = 900;
/// Working copy while the finger is on the strength slider. A full pass runs
/// once the finger lifts.
const int kFilterDragSide = 480;
const int kFilterThumbSide = 140;

Future<ui.Image> scaleToLongSide(ui.Image src, int side) async {
  final int longest = math.max(src.width, src.height);
  if (longest <= side) return src;
  final int w = src.width >= src.height
      ? side
      : math.max(1, (src.width * side / src.height).round());
  return scaleImage(src, w);
}


/// Isolate entry for one drag or preview pass:
/// [src, table, strength, blackPoint, gamma, g0, g1, g2, shadowFloor, minChroma]
Uint8List filterPixelsJob(List<dynamic> a) {
  return applyFilterPixelsSync(
    a[0] as Uint8List,
    a[1] as Uint8List,
    a[2] as double,
    grade: FilterGrade(
      a[3] as double,
      a[4] as double,
      <double>[a[5] as double, a[6] as double, a[7] as double],
      a[8] as double,
      a[9] as double,
    ),
  );
}

/// Isolate entry for the photo grade, which depends only on the photo and the
/// style: [src, table] in, the grade's numbers out.
List<double> filterGradeJob(List<dynamic> a) {
  final FilterGrade g = photoGrade(a[0] as Uint8List, a[1] as Uint8List);
  return <double>[g.blackPoint, g.gamma, g.gains[0], g.gains[1], g.gains[2], g.shadowFloor, g.minChroma];
}
