part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Cutout background / Blur background                                  */
/*                                                                      */
/* One pixel pipeline (p8Render*) is used by BOTH the preview and Save,  */
/* so what you see is what is written. Preview runs on a small copy of   */
/* the photo, Save runs the same code on the full-size photo. All sizes  */
/* (blur, feather) are fractions of the long side, so both match.        */
/* ------------------------------------------------------------------ */

class P8Img {
  final int w, h;
  final Uint8List rgba;
  P8Img(this.w, this.h, this.rgba);
}

Future<void> p8Yield() => Future<void>.delayed(Duration.zero);

/// Decode bytes, shrinking so the long side is at most [maxSide] (never enlarges).
Future<P8Img> p8Decode(Uint8List bytes, int maxSide) async {
  final ui.Size dims0 = await imageDimsOf(bytes);
  final int w0 = dims0.width.round(), h0 = dims0.height.round();
  final int long = w0 > h0 ? w0 : h0;
  final double sc = long > maxSide ? maxSide / long : 1.0;
  final int w = (w0 * sc).round(), h = (h0 * sc).round();
  final ui.Codec codec = sc < 1.0
      ? await ui.instantiateImageCodec(bytes, targetWidth: w, targetHeight: h)
      : await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo fi = await codec.getNextFrame();
  final ByteData? bd = await fi.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final int fw = fi.image.width, fh = fi.image.height;
  fi.image.dispose();
  if (bd == null) throw StateError('decode failed');
  return P8Img(fw, fh, bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes));
}

Future<ui.Image> p8ToUi(Uint8List rgba, int w, int h) {
  final Completer<ui.Image> c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

Future<Uint8List?> p8ToPng(Uint8List rgba, int w, int h) async {
  final ui.Image im = await p8ToUi(rgba, w, h);
  final ByteData? bd = await im.toByteData(format: ui.ImageByteFormat.png);
  im.dispose();
  return bd?.buffer.asUint8List();
}

/// One connected region of a person mask, measured for the keep/drop decision.
/// These are exactly the numbers a phone can log on a real photo, so the rule
/// below is set with evidence, not taste.
class P8MaskRegion {
  /// Pixels at or above the region confidence.
  final int area;
  /// area / (w * h): how much of the frame the region covers.
  final double frameShare;
  /// area / largest region's area: 1.0 for the subject itself.
  final double relLargest;
  /// Bounding box, inclusive.
  final int minX, minY, maxX, maxY;
  /// The box reaches a frame edge (a real subject is often cut by the frame).
  final bool touchesFrame;
  /// The box meets the largest region's box (a stray island usually sits apart).
  final bool touchesSubjectBox;
  const P8MaskRegion(this.area, this.frameShare, this.relLargest, this.minX,
      this.minY, this.maxX, this.maxY, this.touchesFrame, this.touchesSubjectBox);
}

/// Connected regions of [m] at confidence [at], largest first.
List<P8MaskRegion> p8MeasureRegions(Float32List m, int w, int h, {double at = 0.3}) {
  final List<P8MaskRegion> out = List<P8MaskRegion>.of(_p8Regions(m, w, h, at).byId);
  out.sort((P8MaskRegion a, P8MaskRegion b) => b.area.compareTo(a.area));
  return out;
}

/// THE keep/drop rule for mask regions: one place, one line, on purpose.
/// Its inputs are the measured numbers above; when the device's mask logs land,
/// this is the only line that changes, plus one test. Current rule: keep any
/// region at least [keepFrac] (10%) of the largest, so a second person is
/// never removed.
bool p8KeepRegion(P8MaskRegion r, {double keepFrac = 0.10}) =>
    r.relLargest >= keepFrac;

/// Labels each pixel at or above [at] with its connected region id, -1 elsewhere.
Int32List _p8LabelRegions(Float32List m, int w, int h, double at) {
  final int n = w * h;
  final Int32List lab = Int32List(n)..fillRange(0, n, -1);
  final Int32List q = Int32List(n);
  int id = 0;
  for (int i = 0; i < n; i++) {
    if (m[i] < at || lab[i] != -1) continue;
    int head = 0, tail = 0;
    q[tail++] = i;
    lab[i] = id;
    while (head < tail) {
      final int c = q[head++];
      final int x = c % w, y = c ~/ w;
      if (x > 0 && lab[c - 1] == -1 && m[c - 1] >= at) { lab[c - 1] = id; q[tail++] = c - 1; }
      if (x < w - 1 && lab[c + 1] == -1 && m[c + 1] >= at) { lab[c + 1] = id; q[tail++] = c + 1; }
      if (y > 0 && lab[c - w] == -1 && m[c - w] >= at) { lab[c - w] = id; q[tail++] = c - w; }
      if (y < h - 1 && lab[c + w] == -1 && m[c + w] >= at) { lab[c + w] = id; q[tail++] = c + w; }
    }
    id++;
  }
  return lab;
}

class _P8Labelled {
  final Int32List lab;
  final List<P8MaskRegion> byId; // measured regions, indexed by label id
  const _P8Labelled(this.lab, this.byId);
}

/// Labels the regions once and measures each: area, frame share, size relative
/// to the largest, bounding box, frame contact and subject-box contact.
_P8Labelled _p8Regions(Float32List m, int w, int h, double at) {
  final int n = w * h;
  final Int32List lab = _p8LabelRegions(m, w, h, at);
  int count = 0;
  for (int i = 0; i < n; i++) {
    if (lab[i] + 1 > count) count = lab[i] + 1;
  }
  final List<int> area = List<int>.filled(count, 0);
  final List<int> minX = List<int>.filled(count, w);
  final List<int> minY = List<int>.filled(count, h);
  final List<int> maxX = List<int>.filled(count, -1);
  final List<int> maxY = List<int>.filled(count, -1);
  for (int i = 0; i < n; i++) {
    final int l = lab[i];
    if (l == -1) continue;
    final int x = i % w, y = i ~/ w;
    area[l]++;
    if (x < minX[l]) minX[l] = x;
    if (y < minY[l]) minY[l] = y;
    if (x > maxX[l]) maxX[l] = x;
    if (y > maxY[l]) maxY[l] = y;
  }
  int big = 0, bigId = 0;
  for (int l = 0; l < count; l++) {
    if (area[l] > big) {
      big = area[l];
      bigId = l;
    }
  }
  final List<P8MaskRegion> byId = <P8MaskRegion>[];
  for (int l = 0; l < count; l++) {
    final bool touchesSubject = l == bigId ||
        (minX[l] <= maxX[bigId] &&
            maxX[l] >= minX[bigId] &&
            minY[l] <= maxY[bigId] &&
            maxY[l] >= minY[bigId]);
    byId.add(P8MaskRegion(
      area[l],
      area[l] / n,
      big == 0 ? 0 : area[l] / big,
      minX[l],
      minY[l],
      maxX[l],
      maxY[l],
      minX[l] == 0 || minY[l] == 0 || maxX[l] == w - 1 || maxY[l] == h - 1,
      touchesSubject,
    ));
  }
  return _P8Labelled(lab, byId);
}

/// Drops stray islands from a person mask. Regions are found at confidence 0.3
/// and measured; each one is kept or dropped by [p8KeepRegion], the single
/// documented decision point. Faint fringe next to a dropped island (up to
/// 4 px) is cleared too.
Float32List p8KeepIslands(Float32List m, int w, int h, {double keepFrac = 0.10}) {
  final int n = w * h;
  final _P8Labelled r = _p8Regions(m, w, h, 0.3);
  if (r.byId.length < 2) return m;
  final Int32List lab = r.lab;
  final List<bool> keep = <bool>[
    for (final P8MaskRegion region in r.byId) p8KeepRegion(region, keepFrac: keepFrac),
  ];
  if (!keep.contains(false)) return m;
  // Spread labels 4 px into faint pixels so dropped islands lose their fringe too.
  for (int it = 0; it < 4; it++) {
    final Int32List nl = Int32List.fromList(lab);
    for (int i = 0; i < n; i++) {
      if (lab[i] != -1 || m[i] <= 0.02) continue;
      final int x = i % w, y = i ~/ w;
      int l = -1;
      if (x > 0 && lab[i - 1] != -1) l = lab[i - 1];
      else if (x < w - 1 && lab[i + 1] != -1) l = lab[i + 1];
      else if (y > 0 && lab[i - w] != -1) l = lab[i - w];
      else if (y < h - 1 && lab[i + w] != -1) l = lab[i + w];
      if (l != -1) nl[i] = l;
    }
    lab.setAll(0, nl);
  }
  final Float32List o = Float32List.fromList(m);
  for (int i = 0; i < n; i++) {
    if (lab[i] != -1 && !keep[lab[i]]) o[i] = 0;
  }
  return o;
}

double p8Smooth(double lo, double hi, double v) {
  final double t = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Separable box blur, edge-clamped, repeated [passes] times (3 ~ gaussian).
void p8BoxBlur(Float32List a, int w, int h, int r, int passes) {
  if (r < 1) return;
  final int rr = math.min(r, (math.min(w, h) - 1) ~/ 2).clamp(1, 100000);
  final double inv = 1.0 / (2 * rr + 1);
  final Float32List row = Float32List(w);
  final Float32List col = Float32List(h);
  for (int p = 0; p < passes; p++) {
    for (int y = 0; y < h; y++) {
      final int b = y * w;
      double s = 0;
      for (int k = -rr; k <= rr; k++) {
        s += a[b + (k < 0 ? 0 : (k > w - 1 ? w - 1 : k))];
      }
      for (int x = 0; x < w; x++) {
        row[x] = s * inv;
        final int add = x + rr + 1 > w - 1 ? w - 1 : x + rr + 1;
        final int sub = x - rr < 0 ? 0 : x - rr;
        s += a[b + add] - a[b + sub];
      }
      for (int x = 0; x < w; x++) {
        a[b + x] = row[x];
      }
    }
    for (int x = 0; x < w; x++) {
      double s = 0;
      for (int k = -rr; k <= rr; k++) {
        s += a[(k < 0 ? 0 : (k > h - 1 ? h - 1 : k)) * w + x];
      }
      for (int y = 0; y < h; y++) {
        col[y] = s * inv;
        final int add = y + rr + 1 > h - 1 ? h - 1 : y + rr + 1;
        final int sub = y - rr < 0 ? 0 : y - rr;
        s += a[add * w + x] - a[sub * w + x];
      }
      for (int y = 0; y < h; y++) {
        a[y * w + x] = col[y];
      }
    }
  }
}

Float32List p8ResizeMask(Float32List m, int w0, int h0, int w1, int h1) {
  if (w0 == w1 && h0 == h1) return Float32List.fromList(m);
  final Float32List o = Float32List(w1 * h1);
  for (int y = 0; y < h1; y++) {
    final double fy = ((y + 0.5) * h0 / h1 - 0.5).clamp(0.0, h0 - 1.0);
    final int y0 = fy.floor();
    final int y1 = y0 + 1 > h0 - 1 ? h0 - 1 : y0 + 1;
    final double ty = fy - y0;
    for (int x = 0; x < w1; x++) {
      final double fx = ((x + 0.5) * w0 / w1 - 0.5).clamp(0.0, w0 - 1.0);
      final int x0 = fx.floor();
      final int x1 = x0 + 1 > w0 - 1 ? w0 - 1 : x0 + 1;
      final double tx = fx - x0;
      final double top = m[y0 * w0 + x0] * (1 - tx) + m[y0 * w0 + x1] * tx;
      final double bot = m[y1 * w0 + x0] * (1 - tx) + m[y1 * w0 + x1] * tx;
      o[y * w1 + x] = top * (1 - ty) + bot * ty;
    }
  }
  return o;
}

/// Colour of the area around a region, spread into it:
/// blur(rgb * weight) / blur(weight). Returns rgb planes (3 * w*h) + weight plane.
List<Float32List> p8SpreadColour(Uint8List rgba, int w, int h, Float32List weight, int r, int passes) {
  final int n = w * h;
  final Float32List wt = Float32List.fromList(weight);
  p8BoxBlur(wt, w, h, r, passes);
  final List<Float32List> out = <Float32List>[];
  for (int c = 0; c < 3; c++) {
    final Float32List pl = Float32List(n);
    for (int i = 0; i < n; i++) {
      pl[i] = rgba[i * 4 + c] * weight[i];
    }
    p8BoxBlur(pl, w, h, r, passes);
    for (int i = 0; i < n; i++) {
      pl[i] = wt[i] > 1e-4 ? pl[i] / wt[i] : -1;
    }
    out.add(pl);
  }
  out.add(wt);
  return out;
}

/// Subject opacity from the raw model confidence: firm interior, soft edge, pulled in a hair
/// so no background colour is kept at the border (that is what made the bright halo).
Float32List p8SubjectAlpha(Float32List raw, int w, int h, double softness) {
  final int n = w * h;
  final int long = w > h ? w : h;
  final Float32List a = Float32List(n);
  for (int i = 0; i < n; i++) {
    a[i] = p8Smooth(0.35, 0.65, raw[i]);
  }
  final int r = math.max(1, (long * (0.002 + 0.010 * softness)).round());
  p8BoxBlur(a, w, h, r, 2);
  for (int i = 0; i < n; i++) {
    a[i] = p8Smooth(0.12, 0.88, a[i]);
  }
  return a;
}

/// Blurred background with the subject composited back. [amount] 0..1 maps to a blur radius of
/// 0..3.5% of the long side, the same at every resolution.
Uint8List p8RenderBlur(P8Img im, Float32List alpha, double amount, double softness) {
  final int w = im.w, h = im.h, n = w * h;
  final int long = w > h ? w : h;
  final int r = math.max(1, (long * 0.035 * amount).round());
  // Weight: where the background is (subject area widened so it never bleeds into the blur).
  final Float32List wide = Float32List.fromList(alpha);
  p8BoxBlur(wide, w, h, math.max(1, (long * 0.006).round()), 2);
  final Float32List bgw = Float32List(n);
  for (int i = 0; i < n; i++) {
    bgw[i] = (1.0 - (wide[i] * 2.2).clamp(0.0, 1.0)) + 1e-3;
  }
  final List<Float32List> bg = p8SpreadColour(im.rgba, w, h, bgw, r, 3);
  double avg0 = 0, avg1 = 0, avg2 = 0, sw = 0;
  for (int i = 0; i < n; i += 7) {
    avg0 += im.rgba[i * 4] * bgw[i];
    avg1 += im.rgba[i * 4 + 1] * bgw[i];
    avg2 += im.rgba[i * 4 + 2] * bgw[i];
    sw += bgw[i];
  }
  if (sw < 1e-6) sw = 1;
  avg0 /= sw;
  avg1 /= sw;
  avg2 /= sw;
  final Uint8List out = Uint8List(n * 4);
  for (int i = 0; i < n; i++) {
    final double a = alpha[i];
    double br = bg[0][i], bgc = bg[1][i], bb = bg[2][i];
    if (br < 0 || bg[3][i] < 1e-3) {
      br = avg0;
      bgc = avg1;
      bb = avg2;
    }
    out[i * 4] = (im.rgba[i * 4] * a + br * (1 - a)).round().clamp(0, 255);
    out[i * 4 + 1] = (im.rgba[i * 4 + 1] * a + bgc * (1 - a)).round().clamp(0, 255);
    out[i * 4 + 2] = (im.rgba[i * 4 + 2] * a + bb * (1 - a)).round().clamp(0, 255);
    out[i * 4 + 3] = 255;
  }
  return out;
}

/// Subject on a clear, white or black background. mode 0 = clear (transparent PNG).
/// Edge colours are taken from inside the subject so no old-background fringe remains.
Uint8List p8RenderCutout(P8Img im, Float32List alpha, int mode) {
  final int w = im.w, h = im.h, n = w * h;
  final int long = w > h ? w : h;
  final Float32List core = Float32List(n);
  for (int i = 0; i < n; i++) {
    core[i] = alpha[i] > 0.90 ? 1.0 : 0.0;
  }
  final List<Float32List> ext =
      p8SpreadColour(im.rgba, w, h, core, math.max(3, (long * 0.010).round()), 2);
  final Uint8List out = Uint8List(n * 4);
  final int bgv = mode == 1 ? 255 : 0;
  for (int i = 0; i < n; i++) {
    final double a = p8Smooth(0.45, 1.0, alpha[i]);
    double r = im.rgba[i * 4].toDouble(), g = im.rgba[i * 4 + 1].toDouble(), b = im.rgba[i * 4 + 2].toDouble();
    if (a < 0.995 && ext[0][i] >= 0) {
      final double k = ((1 - a) * 6).clamp(0.0, 1.0);
      r = r * (1 - k) + ext[0][i] * k;
      g = g * (1 - k) + ext[1][i] * k;
      b = b * (1 - k) + ext[2][i] * k;
    }
    if (mode == 0) {
      out[i * 4] = r.round().clamp(0, 255);
      out[i * 4 + 1] = g.round().clamp(0, 255);
      out[i * 4 + 2] = b.round().clamp(0, 255);
      out[i * 4 + 3] = (a * 255).round().clamp(0, 255);
    } else {
      out[i * 4] = (r * a + bgv * (1 - a)).round().clamp(0, 255);
      out[i * 4 + 1] = (g * a + bgv * (1 - a)).round().clamp(0, 255);
      out[i * 4 + 2] = (b * a + bgv * (1 - a)).round().clamp(0, 255);
      out[i * 4 + 3] = 255;
    }
  }
  return out;
}

/// Heavy work runs off the UI thread (compute) with plain typed lists.
Uint8List p8BlurJob(List<dynamic> a) {
  final P8Img im = P8Img(a[1] as int, a[2] as int, a[0] as Uint8List);
  return p8RenderLens(im, a[3] as Float32List, a[4] as int, a[5] as int, a[6] as double, a[7] as double);
}

Uint8List p8CutJob(List<dynamic> a) {
  final P8Img im = P8Img(a[1] as int, a[2] as int, a[0] as Uint8List);
  final double soft = a[6] as double;
  final Float32List raw =
      p8ResizeMask(a[3] as Float32List, a[4] as int, a[5] as int, im.w, im.h);
  // Same guided-filter matte the Blur path uses: the soft model edge snaps to real edges
  // (hair, flower stems) instead of staying a smooth blob, which is what left the pale halo.
  final Float32List matte = p8RefineMatte(im.rgba, im.w, im.h, raw);
  final int long = math.max(im.w, im.h);
  // Soft edge keeps its meaning: 0 is a firm edge, 1 feathers it.
  p8BoxBlur(matte, im.w, im.h, math.max(1, (long * (0.0015 + 0.007 * soft)).round()), 1);
  final Float32List al = Float32List(im.w * im.h);
  final double lo = 0.42 - 0.22 * soft, hi = 0.58 + 0.22 * soft;
  // Pulled in slightly: a cut-out must not keep the old background colour at its border.
  final double pull = 0.08 * (1.0 - 0.5 * soft);
  for (int i = 0; i < al.length; i++) {
    al[i] = p8Smooth(lo, hi, (matte[i] - pull).clamp(0.0, 1.0));
  }
  final Uint8List out = p8RenderCutout(im, al, a[7] as int);
  if (a.length > 8 && a[8] == true && a[7] == 0) {
    // Preview only: show transparency as a checkerboard in plain opaque pixels,
    // so the screen never depends on how alpha is blended.
    final int cell = math.max(6, (math.max(im.w, im.h) / 40).round());
    for (int y = 0; y < im.h; y++) {
      for (int x = 0; x < im.w; x++) {
        final int i = (y * im.w + x) * 4;
        final double al8 = out[i + 3] / 255.0;
        final int bg = (((x ~/ cell) + (y ~/ cell)) & 1) == 0 ? 237 : 201;
        for (int k = 0; k < 3; k++) {
          out[i + k] = (out[i + k] * al8 + bg * (1 - al8)).round();
        }
        out[i + 3] = 255;
      }
    }
  }
  return out;
}

/// Share of the frame (0..1) that will actually RENDER as subject on screen,
/// measured by running the exact [p8CutJob] alpha chain (guided-filter matte,
/// feather blur, smoothstep, edge pull) and counting pixels whose final alpha
/// exceeds half. This is the number a mask log should quote when the question
/// is "what will the user see".
///
/// Do not confuse this with [P8MaskRegion.frameShare] or any share-of-pixels
/// above a confidence threshold (the segmenter's `_share`, the "opaque" figure
/// in the mask log): those count CONFIDENCE, this counts RENDERED ALPHA, and
/// the matte chain between them is not monotone in any per-pixel way a
/// threshold captures. The trap both directions: a pixel at confidence 0.55
/// is "not opaque" by a >0.5 metric yet renders at ~95% alpha after the
/// smoothsteps, so a mask can log "31% opaque" and fill the whole screen;
/// and a mask that logs "69% opaque" really will keep ~69% of the photo, so
/// a clean cutout screenshot can never be the render of such a mask.
double p8VisibleCutShare(Uint8List rgba, int w, int h, Float32List mask,
    int maskW, int maskH, double soft) {
  final Uint8List cut =
      p8CutJob(<dynamic>[rgba, w, h, mask, maskW, maskH, soft, 0]);
  int on = 0;
  for (int i = 3; i < cut.length; i += 4) {
    if (cut[i] > 128) on++;
  }
  return on / (w * h);
}

/// Share of the frame (0..1) the detector marks as subject.
/// Nothing recognisable as a person was found. A refusal leaves the user with
/// nothing, so Blur falls back to a portrait-style focus area instead: a
/// feathered ellipse around the middle of the frame, a little above centre
/// where subjects usually sit.
Float32List p8FocusMask(int w, int h) {
  final Float32List m = Float32List(w * h);
  final double cx = w * 0.5, cy = h * 0.46;
  final double rx = w * 0.34, ry = h * 0.40;
  const double feather = 0.18;
  for (int y = 0; y < h; y++) {
    final double dy = (y - cy) / ry;
    for (int x = 0; x < w; x++) {
      final double dx = (x - cx) / rx;
      final double d = math.sqrt(dx * dx + dy * dy);
      double v = (1.0 + feather - d) / (2 * feather);
      if (v < 0) v = 0;
      if (v > 1) v = 1;
      m[y * w + x] = v * v * (3 - 2 * v);
    }
  }
  return m;
}

double p8Share(Float32List m) {
  int on = 0, n = 0;
  for (int i = 0; i < m.length; i += 3) {
    n++;
    if (m[i] > 0.5) on++;
  }
  return n == 0 ? 0 : on / n;
}

class _SegParams {
  final double blur;
  final double soft;
  final int bg;
  const _SegParams(this.blur, this.soft, this.bg);
}

class SegToolScreen extends StatefulWidget {
  final Variant variant;
  final bool blur;
  const SegToolScreen({super.key, required this.variant, this.blur = false});

  @override
  State<SegToolScreen> createState() => _SegToolScreenState();
}

class _SegToolScreenState extends State<SegToolScreen> {
  int get _previewSide => previewLongSide(context, fallback: 720);
  final GlobalKey _shot = GlobalKey();
  PhotoRef _photo = const PhotoRef.empty();
  Uint8List? _photoBytes;
  Segmenter? _seg;
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;

  // Detection result for the current photo (kept so sliders never re-run the model).
  Float32List? _raw;
  int _rawW = 0, _rawH = 0;

  P8Img? _prev;
  ui.Image? _shown; // rendered preview
  bool _applied = false;
  /// True once the cutout has been written; a save clears the leave question.
  bool _saved = false;

  void _onSaved() {
    if (mounted) setState(() => _saved = true);
  }

  bool _noSubject = false;
  _SegParams _p = const _SegParams(0.5, 0.5, 0);
  final List<_SegParams?> _undo = <_SegParams?>[]; // null = before it was applied
  bool _rendering = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    savedTick.addListener(_onSaved);
    _loadModel();
    defaultPhoto().then((PhotoRef p) => _setPhoto(p));
  }

  @override
  void dispose() {
    savedTick.removeListener(_onSaved);
    _shown?.dispose();
    super.dispose();
  }

  void _loadModel() {
    debugPrint('seg: load start');
    setState(() {
      _loading = true;
      _failed = false;
    });
    Segmenter.load().then((Segmenter? s) {
      if (!mounted) return;
      setState(() {
        _seg = s;
        _loading = false;
        _failed = s == null;
      });
    });
  }

  Future<void> _setPhoto(PhotoRef p) async {
    final Uint8List? b = p.bytes ?? (p.url != null ? await fetchBytes(p.url!) : null);
    if (!mounted || b == null) return;
    final P8Img small = await p8Decode(b, _previewSide);
    if (!mounted) return;
    setState(() {
      _photo = p;
      _photoBytes = b;
      _prev = small;
      _raw = null;
      _shown?.dispose();
      _shown = null;
      _applied = false;
      _noSubject = false;
      _undo.clear();
    });
  }

  /// Person confidence at model size (<= 1024 long side), same on phone and harness.
  Future<void> _detect() async {
    if (_raw != null || _photoBytes == null || _seg == null) return;
    final P8Img d = await p8Decode(_photoBytes!, 1024);
    Float32List m;
    // Harness only: a mask computed offline with the same model can be supplied (?mask=<png url>).
    const bool harness = bool.fromEnvironment('SEG_STUB');
    final String? hook = harness ? Uri.base.queryParameters['mask'] : null;
    if (hook != null && hook.isNotEmpty) {
      final P8Img mi = await p8Decode(await fetchBytes(hook), 4096);
      m = Float32List(mi.w * mi.h);
      for (int i = 0; i < m.length; i++) {
        m[i] = mi.rgba[i * 4] / 255.0;
      }
      _rawW = mi.w;
      _rawH = mi.h;
    } else {
      m = await _seg!.mask(d.rgba, d.w, d.h);
      _rawW = d.w;
      _rawH = d.h;
    }
    final Float32List kept = p8KeepIslands(m, _rawW, _rawH);
    _raw = kept;
    final int before = _countOpaque(m);
    final int after = _countOpaque(kept);
    debugPrint('seg: mask ${_rawW}x$_rawH, opaque ${(before * 100 / (_rawW * _rawH)).toStringAsFixed(1)}% '
        '-> ${(after * 100 / (_rawW * _rawH)).toStringAsFixed(1)}%, '
        'components ${_maskComponents(kept, _rawW, _rawH)}');
  }

  /// Opaque pixels at the half-alpha line, for the mask log.
  static int _countOpaque(Float32List m) {
    int c = 0;
    for (int i = 0; i < m.length; i++) {
      if (m[i] >= 0.5) c++;
    }
    return c;
  }

  /// The biggest few mask regions with their boxes, so a report about a mask
  /// that keeps the wrong things can be checked against numbers instead of a
  /// picture: 'seg: mask region 1 42.3% at 280,0 205x683'.
  static String _maskComponents(Float32List m, int w, int h) {
    final Int32List lab = Int32List(w * h)..fillRange(0, w * h, -1);
    final List<int> area = <int>[];
    final List<List<int>> box = <List<int>>[];
    final Int32List q = Int32List(w * h);
    for (int i = 0; i < w * h; i++) {
      if (m[i] < 0.5 || lab[i] != -1) continue;
      final int id = area.length;
      int head = 0, tail = 0, cnt = 0;
      int x0 = w, y0 = h, x1 = -1, y1 = -1;
      q[tail++] = i;
      lab[i] = id;
      while (head < tail) {
        final int c = q[head++];
        cnt++;
        final int x = c % w, y = c ~/ w;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
        if (x > 0 && lab[c - 1] == -1 && m[c - 1] >= 0.5) { lab[c - 1] = id; q[tail++] = c - 1; }
        if (x < w - 1 && lab[c + 1] == -1 && m[c + 1] >= 0.5) { lab[c + 1] = id; q[tail++] = c + 1; }
        if (y > 0 && lab[c - w] == -1 && m[c - w] >= 0.5) { lab[c - w] = id; q[tail++] = c - w; }
        if (y < h - 1 && lab[c + w] == -1 && m[c + w] >= 0.5) { lab[c + w] = id; q[tail++] = c + w; }
      }
      area.add(cnt);
      box.add(<int>[x0, y0, x1 - x0 + 1, y1 - y0 + 1]);
    }
    final List<int> order = <int>[for (int i = 0; i < area.length; i++) i]
      ..sort((int a, int b) => area[b].compareTo(area[a]));
    final StringBuffer sb = StringBuffer('${area.length}');
    for (int k = 0; k < order.length && k < 3; k++) {
      final int id = order[k];
      sb.write(' | ${(area[id] * 100 / (w * h)).toStringAsFixed(1)}% at '
          '${box[id][0]},${box[id][1]} ${box[id][2]}x${box[id][3]}');
    }
    return sb.toString();
  }

  Future<Uint8List> _renderPixels(P8Img im, _SegParams p, {bool preview = false}) {
    return widget.blur
        ? compute<List<dynamic>, Uint8List>(
            p8BlurJob, <dynamic>[im.rgba, im.w, im.h, _raw!, _rawW, _rawH, p.blur, p.soft])
        : compute<List<dynamic>, Uint8List>(
            p8CutJob, <dynamic>[im.rgba, im.w, im.h, _raw!, _rawW, _rawH, p.soft, p.bg, preview]);
  }

  Future<void> _renderPreview() => timedPreview('segment', _renderPreviewImpl);

  Future<void> _renderPreviewImpl() async {
    if (_rendering) {
      _dirty = true;
      return;
    }
    final P8Img? im = _prev;
    if (im == null || _raw == null) return;
    _rendering = true;
    try {
      do {
        _dirty = false;
        final Uint8List px = await _renderPixels(im, _p, preview: true);
        final ui.Image ui1 = await p8ToUi(px, im.w, im.h);
        if (!mounted) {
          ui1.dispose();
        } else if (mounted) {
          setState(() {
            _shown?.dispose();
            _shown = ui1;
          });
        }
      } while (_dirty && mounted);
    } finally {
      _rendering = false;
    }
  }

  Future<void> _run() async {
    if (_busy || _seg == null || _photoBytes == null) return;
    setState(() => _busy = true);
    try {
      await _detect();
      double share = p8Share(_raw!);
      if (share < 0.02 || share > 0.85) {
        if (!widget.blur) {
          if (!mounted) return;
          if (mounted) setState(() => _noSubject = true);
          return;
        }
        // Blur with no person found: give a usable result rather than a refusal.
        _raw = p8FocusMask(_rawW, _rawH);
        share = p8Share(_raw!);
        debugPrint('blur focus fallback: no person found, ellipse share '
            '${share.toStringAsFixed(3)}');
      }
      _noSubject = false;
      if (!_applied) _undo.add(null);
      _applied = true;
      _saved = false;
      await _renderPreview();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('That did not work on this photo'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _commitBefore() {
    _undo.add(_p);
  }

  void _change(_SegParams p) {
    setState(() {
      _p = p;
    });
    _renderPreview();
  }

  Future<void> _undoStep() async {
    if (_undo.isEmpty) return;
    final _SegParams? last = _undo.removeLast();
    if (last == null) {
      setState(() {
        _applied = false;
        _shown?.dispose();
        _shown = null;
      });
    } else {
      setState(() => _p = last);
      await _renderPreview();
    }
  }

  /// Full-size result, same pipeline as the preview.
  Future<Uint8List?> _export() async {
    if (_photoBytes == null || _seg == null) return null;
    try {
      await _detect();
      final double sh = p8Share(_raw!);
      if (sh < 0.02 || sh > 0.85) return null;
    } catch (_) {
      return null;
    }
    // Full size first; smaller sizes only if the phone cannot hold it, and the
    // user is told when that happens.
    for (final int side in saveSteps(await pickCappedFirst())) {
      try {
        final P8Img full = await p8Decode(_photoBytes!, side);
        final Uint8List px = await _renderPixels(full, _p);
        final Uint8List? png = await p8ToPng(px, full.w, full.h);
        if (png != null) {
          await noteSaveSize(_photoBytes, math.max(full.w, full.h));
          final ui.Size sd = await imageDimsOf(_photoBytes!);
          debugPrint('speed segment-save-size ${full.w}x${full.h} (side $side, source ${math.max(sd.width, sd.height).round()})');
          return png;
        }
      } catch (e) {
        debugPrint('segment save at side $side failed: $e');
      }
    }
    return null;
  }

  Widget _stage(VTheme t) {
    final P8Img? im = _prev;
    if (im == null) {
      return PinnedPreview(child: Center(child: AspectRatio(aspectRatio: 3 / 4, child: _photo.build(theme: t))));
    }
    final bool showResult = _applied && _shown != null;
    final Widget orig = compareOriginal(_photoBytes!, previewLongSide(context, fallback: 720));
    final Widget content = showResult
        ? CompareView(theme: t, original: orig, edited: RawImage(image: _shown, fit: BoxFit.contain))
        : orig;
    return PinnedPreview(child: Center(child: AspectRatio(
      aspectRatio: im.w / im.h,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            content,
          ],
        ),
      ),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final bool ready = !_busy && !_loading && !_failed && _photoBytes != null;
    return ToolScaffold(
      dirty: _applied && !_saved,
      what: tr('This cutout will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: tr(widget.blur ? 'Blur background' : 'Cutout background'),
      subtitle: widget.blur ? tr('keep the subject sharp') : tr('keep the subject, drop the rest'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: FilledButton(
              onPressed: !ready
                  ? null
                  : _run,
              child: Text(_busy
                  ? tr('Working...')
                  : tr(widget.blur ? 'Blur background' : 'Cut out subject')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: _undo.isEmpty ? null : _undoStep,
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _applied && !_saved, what: 'This cutout will be lost.')) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) await _setPhoto(p);
              },
              child: Text(tr('Pick photo')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        _stage(t),
        if (_applied && widget.blur)
          sliderRow(t, tr('Blur'), _p.blur, 0.1, 1.0, (double v) => _change(_SegParams(v, _p.soft, _p.bg)),
              onStart: _commitBefore),
        if (_applied)
          sliderRow(t, tr('Soft edge'), _p.soft, 0.0, 1.0, (double v) => _change(_SegParams(_p.blur, v, _p.bg)),
              onStart: _commitBefore),
        if (_applied && !widget.blur)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(<String>[tr('Transparent'), tr('White'), tr('Black')][i]),
                      selected: _p.bg == i,
                      onSelected: (bool _) {
                        _commitBefore();
                        _change(_SegParams(_p.blur, _p.soft, i));
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (_applied && !_noSubject)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                tr('Parts of your subject may be missing or extra things may be included. This works best when the subject stands apart from the background.'),
                style: TextStyle(color: t.muted, fontSize: 12)),
          ),
        if (_noSubject)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('We could not find a clear subject in this photo. Try again or pick another photo.'),
                style: TextStyle(color: t.muted, fontSize: 12)),
          ),
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(tr('This tool could not start.'), style: TextStyle(color: t.muted, fontSize: 12)),
                ),
                TextButton(onPressed: _loadModel, child: Text(tr('Try again'))),
              ],
            ),
          ),
        if (_loading)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('Getting ready...'), style: TextStyle(color: t.muted, fontSize: 12)),
          ),
      ],
    );
  }
}


/* ------------------------------------------------------------------ */
/* Blur quality pass: edge-aware matte, depth falloff, lens-like blur   */
/* ------------------------------------------------------------------ */

/// Box mean of [a] (edge-clamped), one pass.
void _boxMean(Float32List a, int w, int h, int r) => p8BoxBlur(a, w, h, r, 1);

Float32List _downAvg(Float32List src, int w, int h, int f, int ww, int hh) {
  final Float32List o = Float32List(ww * hh);
  for (int y = 0; y < hh; y++) {
    for (int x = 0; x < ww; x++) {
      double s = 0;
      int n = 0;
      for (int yy = y * f; yy < math.min(h, y * f + f); yy++) {
        for (int xx = x * f; xx < math.min(w, x * f + f); xx++) {
          s += src[yy * w + xx];
          n++;
        }
      }
      o[y * ww + x] = n == 0 ? 0 : s / n;
    }
  }
  return o;
}

double _bil(Float32List a, int w, int h, double fx, double fy) {
  fx = fx.clamp(0.0, w - 1.0);
  fy = fy.clamp(0.0, h - 1.0);
  final int x0 = fx.floor(), y0 = fy.floor();
  final int x1 = x0 + 1 > w - 1 ? w - 1 : x0 + 1, y1 = y0 + 1 > h - 1 ? h - 1 : y0 + 1;
  final double tx = fx - x0, ty = fy - y0;
  return (a[y0 * w + x0] * (1 - tx) + a[y0 * w + x1] * tx) * (1 - ty) +
      (a[y1 * w + x0] * (1 - tx) + a[y1 * w + x1] * tx) * ty;
}

/// Subject matte refined against the photo (fast guided filter on the brightness):
/// the soft model edge snaps to real edges such as hair, without a hard cut-out look.
Float32List p8RefineMatte(Uint8List rgba, int w, int h, Float32List raw) {
  final int n = w * h;
  final int long = math.max(w, h);
  final Float32List p0 = Float32List(n);
  for (int i = 0; i < n; i++) {
    p0[i] = p8Smooth(0.25, 0.75, raw[i]);
  }
  final int s = math.max(1, long ~/ 640);
  final int lw = (w + s - 1) ~/ s, lh = (h + s - 1) ~/ s;
  final Float32List g0 = Float32List(n);
  for (int i = 0; i < n; i++) {
    g0[i] = (0.299 * rgba[i * 4] + 0.587 * rgba[i * 4 + 1] + 0.114 * rgba[i * 4 + 2]) / 255.0;
  }
  final Float32List I = _downAvg(g0, w, h, s, lw, lh);
  final Float32List P = _downAvg(p0, w, h, s, lw, lh);
  final int r = math.max(2, (long / s * 0.010).round());
  final Float32List mI = Float32List.fromList(I), mP = Float32List.fromList(P);
  final Float32List cII = Float32List(lw * lh), cIP = Float32List(lw * lh);
  for (int i = 0; i < lw * lh; i++) {
    cII[i] = I[i] * I[i];
    cIP[i] = I[i] * P[i];
  }
  _boxMean(mI, lw, lh, r);
  _boxMean(mP, lw, lh, r);
  _boxMean(cII, lw, lh, r);
  _boxMean(cIP, lw, lh, r);
  const double eps = 0.0006;
  final Float32List A = Float32List(lw * lh), B = Float32List(lw * lh);
  for (int i = 0; i < lw * lh; i++) {
    final double v = cII[i] - mI[i] * mI[i];
    final double c = cIP[i] - mI[i] * mP[i];
    A[i] = c / (v + eps);
    B[i] = mP[i] - A[i] * mI[i];
  }
  _boxMean(A, lw, lh, r);
  _boxMean(B, lw, lh, r);
  final Float32List q = Float32List(n);
  for (int y = 0; y < h; y++) {
    final double fy = (y + 0.5) / s - 0.5;
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      final double fx = (x + 0.5) / s - 0.5;
      final double v = _bil(A, lw, lh, fx, fy) * g0[i] + _bil(B, lw, lh, fx, fy);
      // keep the refinement close to the model: it may sharpen the edge, not invent subject
      final double lim = p0[i];
      q[i] = (v.clamp(0.0, 1.0) * 0.8 + lim * 0.2).clamp(0.0, 1.0);
    }
  }
  for (int i = 0; i < n; i++) {
    q[i] = p8Smooth(0.08, 0.92, q[i]);
  }
  return q;
}

/// Distance (in pixels of this grid) from each pixel to the nearest subject pixel.
Float32List _distanceToSubject(Float32List a, int w, int h) {
  const double big = 1e9;
  final Float32List d = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    d[i] = a[i] > 0.5 ? 0 : big;
  }
  const double c1 = 1.0, c2 = 1.4142;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      double v = d[i];
      if (x > 0) v = math.min(v, d[i - 1] + c1);
      if (y > 0) {
        v = math.min(v, d[i - w] + c1);
        if (x > 0) v = math.min(v, d[i - w - 1] + c2);
        if (x < w - 1) v = math.min(v, d[i - w + 1] + c2);
      }
      d[i] = v;
    }
  }
  for (int y = h - 1; y >= 0; y--) {
    for (int x = w - 1; x >= 0; x--) {
      final int i = y * w + x;
      double v = d[i];
      if (x < w - 1) v = math.min(v, d[i + 1] + c1);
      if (y < h - 1) {
        v = math.min(v, d[i + w] + c1);
        if (x < w - 1) v = math.min(v, d[i + w + 1] + c2);
        if (x > 0) v = math.min(v, d[i + w - 1] + c2);
      }
      d[i] = v;
    }
  }
  return d;
}


List<Float32List> _downRgb(Uint8List rgba, int w, int h, int f, int ww, int hh) {
  final List<Float32List> o = <Float32List>[Float32List(ww * hh), Float32List(ww * hh), Float32List(ww * hh)];
  for (int y = 0; y < hh; y++) {
    for (int x = 0; x < ww; x++) {
      double r = 0, g = 0, b = 0;
      int c = 0;
      for (int yy = y * f; yy < math.min(h, y * f + f); yy++) {
        for (int xx = x * f; xx < math.min(w, x * f + f); xx++) {
          final int k = (yy * w + xx) * 4;
          r += rgba[k];
          g += rgba[k + 1];
          b += rgba[k + 2];
          c++;
        }
      }
      final int i = y * ww + x;
      if (c > 0) {
        o[0][i] = r / c;
        o[1][i] = g / c;
        o[2][i] = b / c;
      }
    }
  }
  return o;
}

class _LensParts {
  final Float32List alpha;
  final List<Float32List> bg; // work grid (ww x hh) blurred background colour
  final List<Float32List> ext; // work grid interior colour for edge pixels
  final int f, ww, hh;
  _LensParts(this.alpha, this.bg, this.ext, this.f, this.ww, this.hh);
}

/// The blur's soft-edge control: feathers the refined matte before anything
/// reads it. softness 0 keeps the refined edge (the matte is returned as is),
/// 1 feathers it wide. Same convention as the cutout's Soft edge slider.
Float32List p8FeatherMatte(Float32List alpha, int w, int h, double softness) {
  final int long = math.max(w, h);
  final int r = (long * 0.015 * softness).round();
  if (r < 1) return alpha;
  final Float32List o = Float32List.fromList(alpha);
  p8BoxBlur(o, w, h, r, 2);
  return o;
}

/// Blurred background with the subject composited back, lens-like:
/// a round (disc) blur whose bright highlights bloom, growing gradually with distance from the subject.
/// [amount] 0..1 sets the largest blur (0..3.5% x 2.2 of the long side), same at every resolution.
/// Heavy steps run on a reduced copy (long side <= 1600); the full-size photo is only composited.
Uint8List p8RenderLens(P8Img im, Float32List rawSmall, int mw, int mh, double amount, double softness,
    {double depth = 1.0, double bloom = 1.0}) {
  final int W = im.w, H = im.h;
  final int f0 = math.max(1, (math.max(W, H) / 1600).ceil());
  final int sw = (W + f0 - 1) ~/ f0, sh = (H + f0 - 1) ~/ f0;
  final List<Float32List> sc = _downRgb(im.rgba, W, H, f0, sw, sh);
  final Uint8List srgba = Uint8List(sw * sh * 4);
  for (int i = 0; i < sw * sh; i++) {
    srgba[i * 4] = sc[0][i].round().clamp(0, 255);
    srgba[i * 4 + 1] = sc[1][i].round().clamp(0, 255);
    srgba[i * 4 + 2] = sc[2][i].round().clamp(0, 255);
    srgba[i * 4 + 3] = 255;
  }
  final Float32List rawS = p8ResizeMask(rawSmall, mw, mh, sw, sh);
  final _LensParts lp = _lensCore(P8Img(sw, sh, srgba), rawS, amount, depth, bloom, softness);
  final int n = W * H;
  final Uint8List out = Uint8List(n * 4);
  final double inv = 1.0 / f0;
  for (int y = 0; y < H; y++) {
    final double sy = (y + 0.5) * inv - 0.5;
    final double fy = (y + 0.5) / (f0 * lp.f) - 0.5;
    for (int x = 0; x < W; x++) {
      final int i = y * W + x;
      final double sx = (x + 0.5) * inv - 0.5;
      final double a = _bil(lp.alpha, sw, sh, sx, sy);
      final int q = i * 4;
      if (a > 0.999) {
        out[q] = im.rgba[q];
        out[q + 1] = im.rgba[q + 1];
        out[q + 2] = im.rgba[q + 2];
        out[q + 3] = 255;
        continue;
      }
      final double fx = (x + 0.5) / (f0 * lp.f) - 0.5;
      double fr0 = im.rgba[q].toDouble(), fg0 = im.rgba[q + 1].toDouble(), fb0 = im.rgba[q + 2].toDouble();
      if (a < 0.98) {
        // ext holds -1 where the subject has no solid interior in reach (a
        // faint or thin detection). Pulling from it there used to darken the
        // edge toward black; keep the photo's own colour instead.
        final double e0 = _bil(lp.ext[0], lp.ww, lp.hh, fx, fy);
        if (e0 >= 0) {
          final double k = ((1 - a) * 3).clamp(0.0, 1.0);
          fr0 = fr0 * (1 - k) + e0 * k;
          fg0 = fg0 * (1 - k) + _bil(lp.ext[1], lp.ww, lp.hh, fx, fy) * k;
          fb0 = fb0 * (1 - k) + _bil(lp.ext[2], lp.ww, lp.hh, fx, fy) * k;
        }
      }
      final double br = _bil(lp.bg[0], lp.ww, lp.hh, fx, fy);
      final double bgc = _bil(lp.bg[1], lp.ww, lp.hh, fx, fy);
      final double bb = _bil(lp.bg[2], lp.ww, lp.hh, fx, fy);
      out[q] = (fr0 * a + br * (1 - a)).round().clamp(0, 255);
      out[q + 1] = (fg0 * a + bgc * (1 - a)).round().clamp(0, 255);
      out[q + 2] = (fb0 * a + bb * (1 - a)).round().clamp(0, 255);
      out[q + 3] = 255;
    }
  }
  return out;
}

_LensParts _lensCore(P8Img im, Float32List raw, double amount, double depth, double bloom, double softness) {
  final int w = im.w, h = im.h;
  final int long = math.max(w, h);
  final Float32List alpha = p8FeatherMatte(p8RefineMatte(im.rgba, w, h, raw), w, h, softness);
  final double rMax = math.max(1.0, long * 0.035 * 2.2 * amount);
  // working grid: the blur radius there stays small, so the disc is cheap
  final int f = math.max(1, (rMax / 12).ceil());
  final int ww = (w + f - 1) ~/ f, hh = (h + f - 1) ~/ f;
  final Float32List ar = _downAvg(alpha, w, h, f, ww, hh);
  final Float32List wide = Float32List.fromList(ar);
  p8BoxBlur(wide, ww, hh, math.max(1, (long * 0.004 / f).round()), 2);
  final Float32List bgw = Float32List(ww * hh);
  for (int i = 0; i < ww * hh; i++) {
    bgw[i] = (1.0 - (wide[i] * 2.2).clamp(0.0, 1.0));
  }
  final List<Float32List> col = _downRgb(im.rgba, w, h, f, ww, hh);
  final Float32List lum = Float32List(ww * hh);
  for (int i = 0; i < ww * hh; i++) {
    lum[i] = (0.299 * col[0][i] + 0.587 * col[1][i] + 0.114 * col[2][i]) / 255.0;
  }
  final Float32List dist = _distanceToSubject(ar, ww, hh);
  final double dFull = math.max(2.0, long * 0.22 / f);
  final double rw = rMax / f;
  // bloom weight: highlights count for more, so they spread into soft round discs
  final Float32List wt = Float32List(ww * hh);
  for (int i = 0; i < ww * hh; i++) {
    final double hi = p8Smooth(0.72, 1.0, lum[i]);
    wt[i] = bgw[i] * (1.0 + 4.0 * bloom * hi * hi);
  }
  final Float32List oR = Float32List(ww * hh), oG = Float32List(ww * hh), oB = Float32List(ww * hh), oW = Float32List(ww * hh);
  const int taps = 56;
  final Float32List dx = Float32List(taps), dy = Float32List(taps);
  for (int k = 0; k < taps; k++) {
    final double rr = math.sqrt((k + 0.5) / taps);
    final double th = k * 2.39996323;
    dx[k] = rr * math.cos(th);
    dy[k] = rr * math.sin(th);
  }
  for (int y = 0; y < hh; y++) {
    for (int x = 0; x < ww; x++) {
      final int i = y * ww + x;
      final double t = p8Smooth(0.0, 1.0, (dist[i] / dFull).clamp(0.0, 1.0));
      final double rad = rw * (depth <= 0 ? 1.0 : (0.30 + 0.70 * t));
      double sr = 0, sg = 0, sb = 0, sw = 0;
      for (int k = 0; k < taps; k++) {
        int sx = (x + dx[k] * rad).round();
        int sy = (y + dy[k] * rad).round();
        if (sx < 0) sx = 0; else if (sx > ww - 1) sx = ww - 1;
        if (sy < 0) sy = 0; else if (sy > hh - 1) sy = hh - 1;
        final int j = sy * ww + sx;
        final double wj = wt[j];
        sr += col[0][j] * wj;
        sg += col[1][j] * wj;
        sb += col[2][j] * wj;
        sw += wj;
      }
      oR[i] = sr;
      oG[i] = sg;
      oB[i] = sb;
      oW[i] = sw;
    }
  }
  // where no background was in reach (deep inside the subject), spread what exists
  final Float32List bR = Float32List(ww * hh), bG = Float32List(ww * hh), bB = Float32List(ww * hh), bK = Float32List(ww * hh);
  for (int i = 0; i < ww * hh; i++) {
    if (oW[i] > 1e-3) {
      bR[i] = oR[i] / oW[i];
      bG[i] = oG[i] / oW[i];
      bB[i] = oB[i] / oW[i];
      bK[i] = 1;
    }
  }
  // What "background" means on this photo, for the pixels no blur sample can
  // reach: a subject that fills the frame leaves no background to sample, and
  // without a fallback those pixels used to render black. Weighted by the
  // background mask; a plain average when there is no clean background at all.
  double mR = 0, mG = 0, mB = 0, mW = 0;
  for (int i = 0; i < ww * hh; i++) {
    final double wgt = bgw[i];
    mR += col[0][i] * wgt;
    mG += col[1][i] * wgt;
    mB += col[2][i] * wgt;
    mW += wgt;
  }
  if (mW < 1e-3) {
    for (int i = 0; i < ww * hh; i++) {
      mR += col[0][i];
      mG += col[1][i];
      mB += col[2][i];
    }
    mW = (ww * hh).toDouble();
  }
  mR /= mW;
  mG /= mW;
  mB /= mW;
  // fill the holes by spreading the known colour
  final Float32List kk = Float32List.fromList(bK);
  final Float32List sR = Float32List.fromList(<double>[for (int i = 0; i < ww * hh; i++) bR[i] * bK[i]]);
  final Float32List sG = Float32List.fromList(<double>[for (int i = 0; i < ww * hh; i++) bG[i] * bK[i]]);
  final Float32List sB = Float32List.fromList(<double>[for (int i = 0; i < ww * hh; i++) bB[i] * bK[i]]);
  final int fr = math.max(2, (math.min(ww, hh) * 0.08).round());
  p8BoxBlur(kk, ww, hh, fr, 2);
  p8BoxBlur(sR, ww, hh, fr, 2);
  p8BoxBlur(sG, ww, hh, fr, 2);
  p8BoxBlur(sB, ww, hh, fr, 2);
  for (int i = 0; i < ww * hh; i++) {
    if (bK[i] == 0) {
      if (kk[i] > 1e-5) {
        bR[i] = sR[i] / kk[i];
        bG[i] = sG[i] / kk[i];
        bB[i] = sB[i] / kk[i];
      } else {
        bR[i] = mR;
        bG[i] = mG;
        bB[i] = mB;
      }
    }
  }
  // 3x3 smoothing hides the sampling grain
  for (final Float32List pl in <Float32List>[bR, bG, bB]) {
    p8BoxBlur(pl, ww, hh, 1, 1);
  }
  // edge colour: inside the subject's edge the colour comes from the subject's own interior
  final Float32List core = Float32List(ww * hh);
  for (int i = 0; i < ww * hh; i++) {
    core[i] = ar[i] > 0.97 ? 1.0 : 0.0;
  }
  final Uint8List smallRgba = Uint8List(ww * hh * 4);
  for (int i = 0; i < ww * hh; i++) {
    smallRgba[i * 4] = col[0][i].round().clamp(0, 255);
    smallRgba[i * 4 + 1] = col[1][i].round().clamp(0, 255);
    smallRgba[i * 4 + 2] = col[2][i].round().clamp(0, 255);
    smallRgba[i * 4 + 3] = 255;
  }
  final List<Float32List> ext = p8SpreadColour(smallRgba, ww, hh, core, math.max(2, (long * 0.006 / f).round()), 2);
  return _LensParts(alpha, <Float32List>[bR, bG, bB], ext, f, ww, hh);
}
