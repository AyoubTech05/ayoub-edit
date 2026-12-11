import 'dart:math' as math;
import 'dart:typed_data';

/// Colour swap, kept Flutter-free so tests and the phone run the same code.
///
/// The stroke only says where to look. What gets recoloured is the object it
/// sits on: a region grown from the stroke along colour and edge similarity,
/// refined to a soft edge at full resolution with a guided filter, with hair
/// left alone. Only hue and chroma change; luminance is carried through
/// untouched so folds, seams and highlights survive the recolour.

/// Rec.601 luminance, 0..255.
double luma(num r, num g, num b) => 0.299 * r + 0.587 * g + 0.114 * b;

class RecolourResult {
  RecolourResult(this.px, this.regionPx, this.region, this.alpha,
      {this.tol = 0, this.refR = 0, this.refG = 0, this.refB = 0});
  double tol, refR, refG, refB;
  final Uint8List px;
  final int regionPx;
  final Uint8List region;
  final Float32List alpha;
}

/// Box blur of a single-channel plane, run over horizontal bands so a 12 MP
/// photo never needs more than a few band-sized buffers.
void _boxBlurPlane(Float32List src, Float32List dst, int w, int h, int r) {
  if (r <= 0) {
    dst.setRange(0, w * h, src);
    return;
  }
  final Float32List tmp = Float32List(w * h);
  // horizontal
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    double sum = 0;
    for (int x = -r; x <= r; x++) {
      sum += src[row + x.clamp(0, w - 1)];
    }
    for (int x = 0; x < w; x++) {
      tmp[row + x] = sum / (2 * r + 1);
      sum -= src[row + (x - r).clamp(0, w - 1)];
      sum += src[row + (x + r + 1).clamp(0, w - 1)];
    }
  }
  // vertical
  for (int x = 0; x < w; x++) {
    double sum = 0;
    for (int y = -r; y <= r; y++) {
      sum += tmp[y.clamp(0, h - 1) * w + x];
    }
    for (int y = 0; y < h; y++) {
      dst[y * w + x] = sum / (2 * r + 1);
      sum -= tmp[(y - r).clamp(0, h - 1) * w + x];
      sum += tmp[(y + r + 1).clamp(0, h - 1) * w + x];
    }
  }
}

/// Soft coverage of a painted stroke: the stroke blurred twice, then scaled so
/// its middle reaches full strength whatever the brush size. Used by hair
/// colour, where the stroke decides how far the change reaches and the hair
/// mask decides which pixels are hair.
Float32List strokeCoverage(Uint8List stroke, int w, int h, int radius) {
  final Float32List a = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    a[i] = stroke[i] > 0 ? 1.0 : 0.0;
  }
  final Float32List b = Float32List(w * h);
  _boxBlurPlane(a, b, w, h, radius);
  _boxBlurPlane(b, a, w, h, radius);
  double peak = 0;
  for (int i = 0; i < w * h; i++) {
    if (a[i] > peak) peak = a[i];
  }
  if (peak > 0) {
    final double k = 1.0 / peak;
    for (int i = 0; i < w * h; i++) {
      a[i] = (a[i] * k).clamp(0.0, 1.0);
    }
  }
  return a;
}

/// Guided filter: turns a hard painted region into a soft alpha that follows
/// the photo's own edges. `guide` is luminance 0..1, `mask` is 0..1.
Float32List guidedRefine(Float32List guide, Float32List mask, int w, int h,
    {int radius = 10, double eps = 0.0016}) {
  final Float32List meanI = Float32List(w * h);
  final Float32List meanP = Float32List(w * h);
  final Float32List corrI = Float32List(w * h);
  final Float32List corrIP = Float32List(w * h);
  final Float32List prod = Float32List(w * h);
  final Float32List ii = Float32List(w * h);
  _boxBlurPlane(guide, meanI, w, h, radius);
  _boxBlurPlane(mask, meanP, w, h, radius);
  for (int i = 0; i < w * h; i++) {
    ii[i] = guide[i] * guide[i];
    prod[i] = guide[i] * mask[i];
  }
  _boxBlurPlane(ii, corrI, w, h, radius);
  _boxBlurPlane(prod, corrIP, w, h, radius);
  final Float32List a = Float32List(w * h);
  final Float32List b = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    final double varI = corrI[i] - meanI[i] * meanI[i];
    final double covIP = corrIP[i] - meanI[i] * meanP[i];
    final double ai = covIP / (varI + eps);
    a[i] = ai;
    b[i] = meanP[i] - ai * meanI[i];
  }
  final Float32List meanA = Float32List(w * h);
  final Float32List meanB = Float32List(w * h);
  _boxBlurPlane(a, meanA, w, h, radius);
  _boxBlurPlane(b, meanB, w, h, radius);
  final Float32List out = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    final double v = meanA[i] * guide[i] + meanB[i];
    out[i] = v.isFinite ? v.clamp(0.0, 1.0) : 0.0;
  }
  return out;
}

/// Grow a painted stroke into the object it sits on.
///
/// Neighbours join while they still look like what was painted and do not cross
/// a strong edge, so the region stops at a jacket seam or at hair instead of
/// running off across the photo.
/// Last growth statistics: tolerance and the reference colour. Read by the
/// harness so a leak can be traced to a number instead of a guess.
List<double> growStats = <double>[0, 0, 0, 0];

/// Pixels within [steps] of the paint. The recolour is clipped to this, so no
/// growth, guide or feather can carry the colour to the far side of a photo.
Uint8List reachMask(Uint8List stroke, int w, int h, int steps) {
  final Uint8List out = Uint8List(w * h);
  final Int32List dist = Int32List(w * h)..fillRange(0, w * h, -1);
  final List<int> q = <int>[];
  for (int i = 0; i < w * h; i++) {
    if (stroke[i] != 0) {
      dist[i] = 0;
      out[i] = 1;
      q.add(i);
    }
  }
  int head = 0;
  while (head < q.length) {
    final int i = q[head++];
    final int d = dist[i];
    if (d >= steps) continue;
    final int y = i ~/ w, x = i % w;
    if (x > 0) {
      final int j = i - 1;
      if (dist[j] < 0) {
        dist[j] = d + 1;
        out[j] = 1;
        q.add(j);
      }
    }
    if (x < w - 1) {
      final int j = i + 1;
      if (dist[j] < 0) {
        dist[j] = d + 1;
        out[j] = 1;
        q.add(j);
      }
    }
    if (y > 0) {
      final int j = i - w;
      if (dist[j] < 0) {
        dist[j] = d + 1;
        out[j] = 1;
        q.add(j);
      }
    }
    if (y < h - 1) {
      final int j = i + w;
      if (dist[j] < 0) {
        dist[j] = d + 1;
        out[j] = 1;
        q.add(j);
      }
    }
  }
  return out;
}

Uint8List growRegion(
  Uint8List px,
  int w,
  int h,
  Uint8List stroke,
  int brushPx, {
  double? refR,
  double? refG,
  double? refB,
}) {
  double sr = 0, sg = 0, sb = 0;
  int n = 0;
  for (int i = 0; i < w * h; i++) {
    if (stroke[i] == 0) continue;
    sr += px[i * 4];
    sg += px[i * 4 + 1];
    sb += px[i * 4 + 2];
    n++;
  }
  if (n == 0) return Uint8List(w * h);
  // A stroke that clips something else (a sliver of sky at the edge of the
  // leaves) must not drag that into the recolour. Two passes: throw out the
  // stroke pixels whose colour points a different way, then take the reference
  // from what is left.
  final Uint8List stroke2 = Uint8List.fromList(stroke);
  {
    double mR = sr / n, mG = sg / n, mB = sb / n;
    for (int pass = 0; pass < 2; pass++) {
      final double mcb = -0.168736 * mR - 0.331264 * mG + 0.5 * mB;
      final double mcr = 0.5 * mR - 0.418688 * mG - 0.081312 * mB;
      final double mmag = math.sqrt(mcb * mcb + mcr * mcr);
      double kR = 0, kG = 0, kB = 0;
      int kn = 0;
      for (int i = 0; i < w * h; i++) {
        if (stroke2[i] == 0) continue;
        final double pr = px[i * 4].toDouble(), pg = px[i * 4 + 1].toDouble();
        final double pb = px[i * 4 + 2].toDouble();
        final double cb = -0.168736 * pr - 0.331264 * pg + 0.5 * pb;
        final double cr = 0.5 * pr - 0.418688 * pg - 0.081312 * pb;
        final double mag = math.sqrt(cb * cb + cr * cr);
        if (mmag > 12) {
          final bool sameWay =
              mag > mmag * 0.30 && (cb * mcb + cr * mcr) / (mag * mmag) > 0.45;
          if (!sameWay) {
            stroke2[i] = 0;
            continue;
          }
        }
        kR += pr;
        kG += pg;
        kB += pb;
        kn++;
      }
      if (kn < 16) break;
      mR = kR / kn;
      mG = kG / kn;
      mB = kB / kn;
    }
    sr = 0;
    sg = 0;
    sb = 0;
    n = 0;
    for (int i = 0; i < w * h; i++) {
      if (stroke2[i] == 0) continue;
      sr += px[i * 4];
      sg += px[i * 4 + 1];
      sb += px[i * 4 + 2];
      n++;
    }
    if (n == 0) return Uint8List(w * h);
  }
  final double r0 = refR ?? sr / n, g0 = refG ?? sg / n, b0 = refB ?? sb / n;
  // how much the painted object varies: a jacket has folds, a wall does not
  double spread = 0;
  for (int i = 0; i < w * h; i++) {
    if (stroke2[i] == 0) continue;
    final double dr = px[i * 4] - r0, dg = px[i * 4 + 1] - g0, db = px[i * 4 + 2] - b0;
    spread += dr * dr + dg * dg + db * db;
  }
  // Chroma is what says "same thing"; brightness varies freely across folds and
  // highlights, so the luma gate is wide and the chroma gate is tight. A pure
  // distance in RGB let the growth run from green leaves into blue sky, because
  // the leaves' own spread made the tolerance enormous.
  final double cb0 = -0.168736 * r0 - 0.331264 * g0 + 0.5 * b0;
  final double cr0 = 0.5 * r0 - 0.418688 * g0 - 0.081312 * b0;
  final double y0 = luma(r0, g0, b0);
  final double spreadRms = math.sqrt(spread / n);
  final double chromaTol = (16.0 + spreadRms * 0.45).clamp(16.0, 30.0);
  final double refMag = math.sqrt(cb0 * cb0 + cr0 * cr0);
  final double lumaTol = (46.0 + spreadRms * 1.4).clamp(46.0, 120.0);
  final double tol = chromaTol;
  growStats = <double>[chromaTol, r0, g0, b0];

  final Uint8List region = Uint8List(w * h);
  final Int32List depth = Int32List(w * h);
  final List<int> q = <int>[];
  for (int i = 0; i < w * h; i++) {
    if (stroke2[i] == 0) continue;
    region[i] = 1;
    q.add(i);
  }
  // The depth limit only bounds cost. It used to be a few brush widths, which
  // cut the region off in a straight line across the object; that straight edge
  // is what read as a pasted rectangle on the phone.
  final int maxDepth = (brushPx * 0.45).round().clamp(24, 600);
  int head = 0;
  while (head < q.length) {
    final int i = q[head++];
    final int d = depth[i];
    if (d >= maxDepth) continue;
    final int y = i ~/ w, x = i % w;
    final double ci = luma(px[i * 4], px[i * 4 + 1], px[i * 4 + 2]);
    for (int k = -1; k <= 1; k++) {
      for (int m = -1; m <= 1; m++) {
        if (k == 0 && m == 0) continue;
        final int yy = y + k, xx = x + m;
        if (yy < 0 || yy >= h || xx < 0 || xx >= w) continue;
        final int j = yy * w + xx;
        if (region[j] != 0) continue;
        final int p = j * 4;
        final double pr = px[p].toDouble(), pg = px[p + 1].toDouble(), pb = px[p + 2].toDouble();
        final double cb = -0.168736 * pr - 0.331264 * pg + 0.5 * pb;
        final double cr = 0.5 * pr - 0.418688 * pg - 0.081312 * pb;
        final double dcb = cb - cb0, dcr = cr - cr0;
        if (dcb * dcb + dcr * dcr > chromaTol * chromaTol) continue;
        // A strongly coloured object does not grow into colourless things: pale
        // sky and white clouds have almost no chroma, so they fail here even
        // when they happen to be as bright as the object.
        if (refMag > 12) {
          final double mag = math.sqrt(cb * cb + cr * cr);
          if (mag < refMag * 0.40) continue;
          if ((cb * cb0 + cr * cr0) / (mag * refMag) < 0.5) continue;
        }
        final double cj = luma(pr, pg, pb);
        if ((cj - y0).abs() > lumaTol) continue;
        // do not step over a hard edge: the neighbour must not jump away from
        // the pixel we came from
        if ((cj - ci).abs() > lumaTol * 0.6) continue;
        region[j] = 1;
        depth[j] = d + 1;
        q.add(j);
      }
    }
  }
  // A recolour may not flood the photo. When the growth has taken more than a
  // third of the frame it has stopped following an object and become a global
  // filter (which is what turned a whole photo grey on the phone), so it is cut
  // back to the paint's own neighbourhood.
  int grown = 0;
  for (int i = 0; i < w * h; i++) {
    if (region[i] != 0) grown++;
  }
  if (grown > w * h * 0.30) {
    final int cap2 = math.max(brushPx, 40);
    for (int i = 0; i < w * h; i++) {
      if (region[i] != 0 && depth[i] > cap2) region[i] = 0;
    }
  }
  return region;
}

/// Recolour the region around a painted stroke.
///
/// [stroke] is one byte per pixel, non-zero where painted. [hair] is an
/// optional hair confidence map (1 = hair) sampled bilinearly; hair is left
/// alone. Luminance is preserved exactly: only Cb/Cr move.
RecolourResult recolourSwap(
  Uint8List px,
  int w,
  int h,
  Uint8List stroke,
  int brushPx,
  double swR,
  double swG,
  double swB,
  double strength, {
  Float32List? hair,
  int hw = 0,
  int hh = 0,
  bool hairIsTarget = false,
  int refineRadius = 10,
}) {
  final Uint8List region = growRegion(px, w, h, stroke, brushPx);
  final List<double> stats = growStats;
  int regionPx = 0;
  double sr = 0, sg = 0, sb = 0, sl = 0;
  int n = 0;
  for (int i = 0; i < w * h; i++) {
    if (region[i] == 0) continue;
    regionPx++;
    sr += px[i * 4];
    sg += px[i * 4 + 1];
    sb += px[i * 4 + 2];
    sl += luma(px[i * 4], px[i * 4 + 1], px[i * 4 + 2]);
    n++;
  }
  if (n == 0) {
    return RecolourResult(px, 0, region, Float32List(w * h));
  }
  final double refL = (sl / n).clamp(8.0, 248.0);

  // soft edge at full resolution, following the photo's own edges
  final Float32List guide = Float32List(w * h);
  final Float32List hard = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    guide[i] = luma(px[i * 4], px[i * 4 + 1], px[i * 4 + 2]) / 255.0;
    hard[i] = region[i] == 0 ? 0.0 : 1.0;
  }
  final Float32List alpha = guidedRefine(guide, hard, w, h, radius: refineRadius);
  // hard clip: nothing outside the paint's own neighbourhood is touched
  final Uint8List reach = reachMask(stroke, w, h, math.max((brushPx * 0.9).round(), 28));
  for (int i = 0; i < w * h; i++) {
    if (reach[i] == 0) alpha[i] = 0;
  }
  if (hairIsTarget && hair != null && hw > 0 && hh > 0) {
    // Hair colour: colour matching alone left streaks, because neighbouring
    // strands differ. The stroke says how far the change reaches and the hair
    // mask (applied in the pixel loop below) says which pixels are hair, so the
    // change is even across the hair the user painted.
    final Float32List cover =
        strokeCoverage(stroke, w, h, math.max(3, (brushPx * 0.5).round()));
    alpha.setAll(0, cover);
  }

  // swatch chroma, capped so the result stays a colour and not a neon sign
  final double swCb = (-0.168736 * swR - 0.331264 * swG + 0.5 * swB);
  final double swCr = (0.5 * swR - 0.418688 * swG - 0.081312 * swB);
  final double swMag = math.sqrt(swCb * swCb + swCr * swCr);
  const double cap = 60.0;
  final double k0 = swMag > cap ? cap / swMag : 1.0;
  final double gain = (strength.clamp(0.0, 1.0)) * 1.25 * k0;

  final Uint8List out = Uint8List.fromList(px);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      double a = alpha[i];
      if (a <= 0.004) continue;
      if (hair != null && hw > 0 && hh > 0) {
        final double fx = (x / w) * (hw - 1), fy = (y / h) * (hh - 1);
        final int x0 = fx.floor().clamp(0, hw - 1), y0 = fy.floor().clamp(0, hh - 1);
        final int x1 = (x0 + 1).clamp(0, hw - 1), y1 = (y0 + 1).clamp(0, hh - 1);
        final double tx = fx - x0, ty = fy - y0;
        final double hm = (hair[y0 * hw + x0] * (1 - tx) + hair[y0 * hw + x1] * tx) * (1 - ty) +
            (hair[y1 * hw + x0] * (1 - tx) + hair[y1 * hw + x1] * tx) * ty;
        // hair is excluded softly: a strand over the object keeps its colour
        // Colour swap keeps hair out of the change; hair colour is the
        // opposite: only hair may change, so the mask selects instead of
        // protecting. Passing the hair mask as a protector made hair colour
        // recolour the skin and background around the hair and leave the hair
        // itself untouched (measured: 84 of 9024 hair pixels moved).
        final double hc = hm.clamp(0.0, 1.0);
        a *= hairIsTarget ? hc : (1.0 - hc);
      }
      if (a <= 0.004) continue;
      final int p = i * 4;
      final double r = px[p].toDouble(), g = px[p + 1].toDouble(), b = px[p + 2].toDouble();
      final double yy = luma(r, g, b);
      // keep the photo's own light: chroma follows the swatch, brightness does
      // not move at all, so folds and highlights stay where they were
      final double shade = (yy / refL).clamp(0.55, 1.6);
      final double cb = swCb * gain * (0.72 + 0.28 * shade);
      final double cr = swCr * gain * (0.72 + 0.28 * shade);
      final double nr = yy + 1.402 * cr;
      final double ng = yy - 0.344136 * cb - 0.714136 * cr;
      final double nb = yy + 1.772 * cb;
      out[p] = (r + (nr - r) * a).round().clamp(0, 255);
      out[p + 1] = (g + (ng - g) * a).round().clamp(0, 255);
      out[p + 2] = (b + (nb - b) * a).round().clamp(0, 255);
    }
  }
  return RecolourResult(out, regionPx, region, alpha,
      tol: stats[0], refR: stats[1], refG: stats[2], refB: stats[3]);
}

// ---------------------------------------------------------------------------
// Memory-capped pipeline for a phone.
//
// A 12 MP photo cannot afford six full-size float planes (the guided filter
// alone would be about 200 MB). So the region and its soft edge are solved on a
// working copy small enough to be cheap, then the recolour is applied at full
// resolution in row bands, straight into the caller's pixels.
// ---------------------------------------------------------------------------

/// Apply the recolour to rows [y0, y1) of [px], in place.
///
/// [alphaBand] holds one value per pixel of those rows, row-major from y0.
void _applyRows(
  Uint8List px,
  int w,
  int h,
  int y0,
  int y1,
  Float32List alphaBand,
  Float32List? hair,
  int hw,
  int hh,
  double swCb,
  double swCr,
  double gain,
  double refL, {
  bool hairIsTarget = false,
}) {
  final bool useHair = hair != null && hw > 0 && hh > 0;
  for (int y = y0; y < y1; y++) {
    final int bandRow = (y - y0) * w;
    for (int x = 0; x < w; x++) {
      double a = alphaBand[bandRow + x];
      if (a <= 0.004) continue;
      if (useHair) {
        final double fx = (x / w) * (hw - 1), fy = (y / h) * (hh - 1);
        final int x0 = fx.floor().clamp(0, hw - 1), y0h = fy.floor().clamp(0, hh - 1);
        final int x1 = (x0 + 1).clamp(0, hw - 1), y1h = (y0h + 1).clamp(0, hh - 1);
        final double tx = fx - x0, ty = fy - y0h;
        final double hm = (hair[y0h * hw + x0] * (1 - tx) + hair[y0h * hw + x1] * tx) * (1 - ty) +
            (hair[y1h * hw + x0] * (1 - tx) + hair[y1h * hw + x1] * tx) * ty;
        // Colour swap keeps hair out of the change; hair colour is the
        // opposite: only hair may change, so the mask selects instead of
        // protecting. Passing the hair mask as a protector made hair colour
        // recolour the skin and background around the hair and leave the hair
        // itself untouched (measured: 84 of 9024 hair pixels moved).
        final double hc = hm.clamp(0.0, 1.0);
        a *= hairIsTarget ? hc : (1.0 - hc);
      }
      if (a <= 0.004) continue;
      final int p = (y * w + x) * 4;
      final double r = px[p].toDouble(), g = px[p + 1].toDouble(), b = px[p + 2].toDouble();
      final double yy = luma(r, g, b);
      final double shade = (yy / refL).clamp(0.55, 1.6);
      final double cb = swCb * gain * (0.72 + 0.28 * shade);
      final double cr = swCr * gain * (0.72 + 0.28 * shade);
      final double nr = yy + 1.402 * cr;
      final double ng = yy - 0.344136 * cb - 0.714136 * cr;
      final double nb = yy + 1.772 * cb;
      px[p] = (r + (nr - r) * a).round().clamp(0, 255);
      px[p + 1] = (g + (ng - g) * a).round().clamp(0, 255);
      px[p + 2] = (b + (nb - b) * a).round().clamp(0, 255);
    }
  }
}

/// [recolourSwap] with a memory cap: [px] is recoloured in place and the
/// returned [RecolourResult.alpha] is the soft edge at working resolution.
RecolourResult recolourSwapScaled(
  Uint8List px,
  int w,
  int h,
  Uint8List stroke,
  int brushPx,
  double swR,
  double swG,
  double swB,
  double strength, {
  Float32List? hair,
  int hw = 0,
  int hh = 0,
  bool hairIsTarget = false,
  int maxPx = 3000000,
}) {
  final double swCb = (-0.168736 * swR - 0.331264 * swG + 0.5 * swB);
  final double swCr = (0.5 * swR - 0.418688 * swG - 0.081312 * swB);
  final double swMag = math.sqrt(swCb * swCb + swCr * swCr);
  const double cap = 60.0;
  final double k0 = swMag > cap ? cap / swMag : 1.0;
  final double gain = (strength.clamp(0.0, 1.0)) * 1.25 * k0;

  int f = 1;
  while ((w ~/ f) * (h ~/ f) > maxPx) {
    f++;
  }
  if (f > 1 && (w ~/ f) < 24) f = 1;
  final int sw = w ~/ f, sh = h ~/ f;

  if (f == 1) {
    final RecolourResult r = recolourSwap(px, w, h, stroke, brushPx, swR, swG, swB, strength,
        hairIsTarget: hairIsTarget,
        hair: hair, hw: hw, hh: hh);
    if (r.regionPx > 0) px.setAll(0, r.px);
    return r;
  }

  // working copy: block average of the photo, block max of the stroke
  final Uint8List small = Uint8List(sw * sh * 4);
  final Uint8List sStroke = Uint8List(sw * sh);
  for (int y = 0; y < sh; y++) {
    final int ya = y * f, yb = math.min(h, ya + f);
    for (int x = 0; x < sw; x++) {
      final int xa = x * f, xb = math.min(w, xa + f);
      int r = 0, g = 0, b = 0, al = 0, n = 0, st = 0;
      for (int yy = ya; yy < yb; yy++) {
        final int row = yy * w;
        for (int xx = xa; xx < xb; xx++) {
          final int i = row + xx;
          final int p = i * 4;
          r += px[p];
          g += px[p + 1];
          b += px[p + 2];
          al += px[p + 3];
          if (stroke[i] != 0) st = 1;
          n++;
        }
      }
      if (n == 0) n = 1;
      final int o = (y * sw + x) * 4;
      small[o] = r ~/ n;
      small[o + 1] = g ~/ n;
      small[o + 2] = b ~/ n;
      small[o + 3] = al ~/ n;
      sStroke[y * sw + x] = st;
    }
  }

  final int sBrush = (brushPx / f).round().clamp(2, 4000);
  final Uint8List region = growRegion(small, sw, sh, sStroke, sBrush);
  final List<double> stats = growStats;
  int regionPx = 0;
  double sl = 0;
  int n = 0;
  for (int i = 0; i < sw * sh; i++) {
    if (region[i] == 0) continue;
    regionPx++;
    sl += luma(small[i * 4], small[i * 4 + 1], small[i * 4 + 2]);
    n++;
  }
  if (n == 0) return RecolourResult(px, 0, region, Float32List(sw * sh));
  final double refL = (sl / n).clamp(8.0, 248.0);

  final Float32List guide = Float32List(sw * sh);
  final Float32List hard = Float32List(sw * sh);
  for (int i = 0; i < sw * sh; i++) {
    guide[i] = luma(small[i * 4], small[i * 4 + 1], small[i * 4 + 2]) / 255.0;
    hard[i] = region[i] == 0 ? 0.0 : 1.0;
  }
  // the edge is refined on the working copy, so its radius scales back up to
  // the same physical width on the full photo
  final Float32List smallAlpha = guidedRefine(guide, hard, sw, sh, radius: 10);
  final Uint8List reachS =
      reachMask(sStroke, sw, sh, math.max(((brushPx / f) * 0.9).round(), 14));
  for (int i = 0; i < sw * sh; i++) {
    if (reachS[i] == 0) smallAlpha[i] = 0;
  }
  if (hairIsTarget && hair != null && hw > 0 && hh > 0) {
    // Hair colour: colour matching alone left streaks, because neighbouring
    // strands differ. The stroke says how far the change reaches and the hair
    // mask says which pixels are hair, so the change is even across the hair
    // the user painted. The mask itself is applied in _applyRows.
    final Float32List cover =
        strokeCoverage(sStroke, sw, sh, math.max(3, (sBrush * 0.5).round()));
    smallAlpha.setAll(0, cover);
  }

  const int bandRows = 48;
  final Float32List band = Float32List(w * bandRows);
  for (int y0 = 0; y0 < h; y0 += bandRows) {
    final int y1 = math.min(h, y0 + bandRows);
    for (int y = y0; y < y1; y++) {
      final double fy = y / f;
      final int sy0 = fy.floor().clamp(0, sh - 1);
      final int sy1 = (sy0 + 1).clamp(0, sh - 1);
      final double ty = (fy - sy0).clamp(0.0, 1.0);
      final int bRow = (y - y0) * w;
      for (int x = 0; x < w; x++) {
        final double fx = x / f;
        final int sx0 = fx.floor().clamp(0, sw - 1);
        final int sx1 = (sx0 + 1).clamp(0, sw - 1);
        final double tx = (fx - sx0).clamp(0.0, 1.0);
        final double top = smallAlpha[sy0 * sw + sx0] * (1 - tx) + smallAlpha[sy0 * sw + sx1] * tx;
        final double bot = smallAlpha[sy1 * sw + sx0] * (1 - tx) + smallAlpha[sy1 * sw + sx1] * tx;
        band[bRow + x] = top * (1 - ty) + bot * ty;
      }
    }
    _applyRows(px, w, h, y0, y1, band, hair, hw, hh, swCb, swCr, gain, refL,
        hairIsTarget: hairIsTarget);
  }
  return RecolourResult(px, regionPx, region, smallAlpha,
      tol: stats[0], refR: stats[1], refG: stats[2], refB: stats[3]);
}

/// Colour swap and hair colour, rebuilt for robustness.
///
/// The stroke is the whole story: the change happens only inside the feathered
/// stroke, hard-clipped to the stroke dilated by a few pixels, weighted by how
/// close each pixel's colour is to the colour under the stroke, and the
/// luminance of every pixel is preserved exactly (only chroma moves). There is
/// no region growth, so nothing outside the paint can be reached, and no global
/// gain, so the frame cannot darken.
RecolourResult recolourMasked(
  Uint8List px,
  int w,
  int h,
  Uint8List stroke,
  int brushPx,
  double swR,
  double swG,
  double swB,
  double strength, {
  Float32List? hair,
  int hw = 0,
  int hh = 0,
  bool hairIsTarget = false,
  bool useSimilarity = true,
  double simSigma = 42,
  // Hair has to be able to go from black to platinum, which a chroma-only move
  // can never do: this lifts the luma toward the swatch's luma by the same mask
  // and strength, keeping each pixel's own deviation from the hair's average, so
  // strands, highlight and shadow all survive. Colour swap leaves it off, because
  // an object's shading has to stay exactly where it is.
  bool moveLuma = false,
}) {
  // reference colour: what is under the stroke
  double rr = 0, rg = 0, rb = 0;
  int rn = 0;
  for (int i = 0; i < w * h; i++) {
    if (stroke[i] == 0) continue;
    rr += px[i * 4];
    rg += px[i * 4 + 1];
    rb += px[i * 4 + 2];
    rn++;
  }
  if (rn == 0) return RecolourResult(px, 0, Uint8List(w * h), Float32List(w * h));
  rr /= rn;
  rg /= rn;
  rb /= rn;

  // The luma move is measured from the colour under the stroke. If the brush
  // also caught background, that reference is the background's brightness, not
  // the hair's, and the move collapses: a dark-brown head of hair with a bright
  // field behind it moved 3 levels instead of 68 and came out grey. When a hair
  // mask is in play, take the reference from the hair pixels under the stroke,
  // and keep the plain stroke average when there is no confident hair there.
  double? refYHair;
  if (hair != null && hw > 0 && hh > 0 && hairIsTarget) {
    double sum = 0;
    int cnt = 0;
    for (int i = 0; i < w * h; i++) {
      if (stroke[i] == 0) continue;
      final int x = i % w, y = i ~/ w;
      final double fx = (x / w) * (hw - 1), fy = (y / h) * (hh - 1);
      final int x0 = fx.floor().clamp(0, hw - 1), y0h = fy.floor().clamp(0, hh - 1);
      final int x1 = (x0 + 1).clamp(0, hw - 1), y1h = (y0h + 1).clamp(0, hh - 1);
      final double tx = fx - x0, ty = fy - y0h;
      final double hm = (hair[y0h * hw + x0] * (1 - tx) + hair[y0h * hw + x1] * tx) * (1 - ty) +
          (hair[y1h * hw + x0] * (1 - tx) + hair[y1h * hw + x1] * tx) * ty;
      if (hm < 0.5) continue;
      sum += luma(px[i * 4].toDouble(), px[i * 4 + 1].toDouble(), px[i * 4 + 2].toDouble());
      cnt++;
    }
    if (cnt >= 64 && cnt * 50 >= rn) refYHair = sum / cnt;
  }

  // The painted stroke is the whole selector: the soft edge comes from the
  // stroke alone, and the hard clip is wide enough to contain that soft edge so
  // the ramp is never truncated into a step.
  final Float32List soft =
      strokeCoverage(stroke, w, h, math.max(2, (brushPx * 0.10).round()));
  final Uint8List clip = reachMask(stroke, w, h, math.max(3, (brushPx * 0.35).round()));
  final Float32List alpha = Float32List(w * h);
  int regionPx = 0;
  for (int i = 0; i < w * h; i++) {
    if (clip[i] == 0) continue;
    regionPx++;
    alpha[i] = soft[i];
  }

  final double swCb = (-0.168736 * swR - 0.331264 * swG + 0.5 * swB);
  final double swCr = (0.5 * swR - 0.418688 * swG - 0.081312 * swB);
  final double swMag = math.sqrt(swCb * swCb + swCr * swCr);
  const double cap = 60.0;
  final double k0 = swMag > cap ? cap / swMag : 1.0;
  final double gain = (strength.clamp(0.0, 1.0)) * 1.25 * k0;
  final double tcb = swCb * gain, tcr = swCr * gain;
  final double sig2 = 2 * simSigma * simSigma;
  final double swY = luma(swR, swG, swB);
  final double refY = refYHair ?? luma(rr, rg, rb);
  final double lumaGain = moveLuma ? strength.clamp(0.0, 1.0) : 0.0;

  final Uint8List out = Uint8List.fromList(px);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      double a = alpha[i];
      if (a <= 0.004) continue;
      final int p = i * 4;
      final double r = px[p].toDouble(), g = px[p + 1].toDouble(), b = px[p + 2].toDouble();
      if (useSimilarity) {
        // optional: how much this pixel looks like the colour under the stroke.
        // Off by default for colour swap: the painted stroke alone selects.
        final double dr = r - rr, dg = g - rg, db = b - rb;
        a *= math.exp(-(dr * dr + dg * dg + db * db) / sig2);
      }
      if (hair != null && hw > 0 && hh > 0) {
        final double fx = (x / w) * (hw - 1), fy = (y / h) * (hh - 1);
        final int x0 = fx.floor().clamp(0, hw - 1), y0h = fy.floor().clamp(0, hh - 1);
        final int x1 = (x0 + 1).clamp(0, hw - 1), y1h = (y0h + 1).clamp(0, hh - 1);
        final double tx = fx - x0, ty = fy - y0h;
        final double hm = (hair[y0h * hw + x0] * (1 - tx) + hair[y0h * hw + x1] * tx) * (1 - ty) +
            (hair[y1h * hw + x0] * (1 - tx) + hair[y1h * hw + x1] * tx) * ty;
        a *= hairIsTarget ? hm.clamp(0.0, 1.0) : (1.0 - hm.clamp(0.0, 1.0));
      }
      if (a <= 0.004) continue;
      final double yy0 = luma(r, g, b);
      // The lift follows the strand: a pixel already brighter than the hair
      // under the stroke gets up to twice the lift, a shadow half. A uniform
      // lift turned near-black hair into one flat grey shape with the
      // highlights buried in it.
      final double yy = lumaGain > 0
          ? (yy0 +
                  (swY - refY) *
                      a *
                      lumaGain *
                      (0.5 + 0.5 * (refY > 1 ? (yy0 / refY).clamp(0.0, 2.0) : 1.0)))
              .clamp(0.0, 255.0)
          : yy0;
      final double cb = -0.168736 * r - 0.331264 * g + 0.5 * b;
      final double cr = 0.5 * r - 0.418688 * g - 0.081312 * b;
      double ncb = cb + (tcb - cb) * a;
      double ncr = cr + (tcr - cr) * a;
      // keep the pixel in gamut by scaling the chroma down: scaling chroma at a
      // fixed luma does not change the luma, so brightness is preserved exactly
      final double dr2 = 1.402 * ncr;
      final double dg2 = -0.344136 * ncb - 0.714136 * ncr;
      final double db2 = 1.772 * ncb;
      double lim = 1.0;
      for (final double d in <double>[dr2, dg2, db2]) {
        if (d > 1e-6) {
          final double s2 = (255 - yy) / d;
          if (s2 < lim) lim = s2;
        } else if (d < -1e-6) {
          final double s2 = yy / -d;
          if (s2 < lim) lim = s2;
        }
      }
      if (lim < 0) lim = 0;
      if (lim > 1) lim = 1;
      ncb *= lim;
      ncr *= lim;
      final double nr = yy + 1.402 * ncr;
      final double ng = yy - 0.344136 * ncb - 0.714136 * ncr;
      final double nb = yy + 1.772 * ncb;
      out[p] = nr.round().clamp(0, 255);
      out[p + 1] = ng.round().clamp(0, 255);
      out[p + 2] = nb.round().clamp(0, 255);
    }
  }
  return RecolourResult(out, regionPx, clip, alpha);
}
