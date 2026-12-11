import 'dart:math' as math;
import 'dart:typed_data';

/* ------------------------------------------------------------------ */
/* Spot fill: exemplar (PatchMatch) inpainting                         */
/*                                                                     */
/* Kept free of Flutter types so the same code can be exercised on a   */
/* plain pixel buffer in a test.                                       */
/* ------------------------------------------------------------------ */

/// Last crop and paste geometry of [spotFill], for the device log.
String kLastFillLog = '';

/// Binary mask from the painted alpha, dilated by [r] pixels so the soft edge
/// of the stroke is covered too (1 = fill, 0 = keep).
Uint8List dilateMask(Uint8List mask, int w, int h, int r) {
  final Uint8List bin = Uint8List(w * h);
  for (int i = 0; i < w * h; i++) {
    bin[i] = mask[i * 4 + 3] > 100 ? 1 : 0;
  }
  return dilateBin(bin, w, h, r);
}

/// Dilation of a 0/1 mask by a (2r+1)^2 square.
Uint8List dilateBin(Uint8List bin, int w, int h, int r) {
  if (r <= 0) return bin;
  final Uint8List tmp = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    int sum = 0;
    for (int x = -r; x <= r; x++) {
      sum += bin[y * w + x.clamp(0, w - 1)];
    }
    for (int x = 0; x < w; x++) {
      tmp[y * w + x] = sum > 0 ? 1 : 0;
      sum -= bin[y * w + (x - r).clamp(0, w - 1)];
      sum += bin[y * w + (x + r + 1).clamp(0, w - 1)];
    }
  }
  final Uint8List out = Uint8List(w * h);
  for (int x = 0; x < w; x++) {
    int sum = 0;
    for (int y = -r; y <= r; y++) {
      sum += tmp[y.clamp(0, h - 1) * w + x];
    }
    for (int y = 0; y < h; y++) {
      out[y * w + x] = sum > 0 ? 1 : 0;
      sum -= tmp[(y - r).clamp(0, h - 1) * w + x];
      sum += tmp[(y + r + 1).clamp(0, h - 1) * w + x];
    }
  }
  return out;
}

/// Grows the stroke onto the object it sits on, using the two colours that are
/// actually there: the colour under the stroke (the thing to remove) and the
/// colour of the ring just outside it (the background). A pixel joins when it
/// looks more like the object than the background, so a dark paddle on water
/// is taken whole even when the brush was smaller than it, and the water is
/// left alone. No usable contrast means no growth.
Uint8List growByColor(Uint8List px, int w, int h, Uint8List seed, int maxReach) {
  final int n = w * h;
  int painted = 0;
  double sr = 0, sg = 0, sb = 0;
  for (int i = 0; i < n; i++) {
    if (seed[i] == 0) continue;
    painted++;
    sr += px[i * 4];
    sg += px[i * 4 + 1];
    sb += px[i * 4 + 2];
  }
  if (painted == 0) return seed;
  final double orr = sr / painted, og = sg / painted, ob = sb / painted;

  final int ringR = math.max(4, maxReach ~/ 3);
  final Uint8List wide = dilateBin(seed, w, h, ringR);
  double rr = 0, rg = 0, rb = 0;
  int ringN = 0;
  for (int i = 0; i < n; i++) {
    if (wide[i] == 0 || seed[i] != 0) continue;
    rr += px[i * 4];
    rg += px[i * 4 + 1];
    rb += px[i * 4 + 2];
    ringN++;
  }
  if (ringN < 16) return seed;
  rr /= ringN;
  rg /= ringN;
  rb /= ringN;
  final double contrast = math.sqrt(
      (orr - rr) * (orr - rr) + (og - rg) * (og - rg) + (ob - rb) * (ob - rb));
  if (contrast < 16) return seed;

  final int maxArea = painted * 8;
  final Uint8List out = Uint8List.fromList(seed);
  final Int32List depth = Int32List(n);
  final List<int> q = <int>[];
  for (int i = 0; i < n; i++) {
    if (seed[i] == 0) continue;
    depth[i] = 1;
    q.add(i);
  }
  int head = 0, added = 0;
  final List<int> dx = <int>[-1, 1, 0, 0], dy = <int>[0, 0, -1, 1];
  while (head < q.length && added < maxArea) {
    final int i = q[head++];
    final int y = i ~/ w, x = i % w;
    if (depth[i] >= maxReach) continue;
    final int r0 = px[i * 4], g0 = px[i * 4 + 1], b0 = px[i * 4 + 2];
    for (int d = 0; d < 4; d++) {
      final int nx = x + dx[d], ny = y + dy[d];
      if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
      final int j = ny * w + nx;
      if (out[j] != 0) continue;
      final int r = px[j * 4], g = px[j * 4 + 1], b = px[j * 4 + 2];
      final double dObj = math.sqrt(
          (r - orr) * (r - orr) + (g - og) * (g - og) + (b - ob) * (b - ob));
      final double dBg = math.sqrt(
          (r - rr) * (r - rr) + (g - rg) * (g - rg) + (b - rb) * (b - rb));
      if (dObj + 8 >= dBg) continue;
      if ((r - r0).abs() + (g - g0).abs() + (b - b0).abs() > 60) continue;
      out[j] = 1;
      depth[j] = depth[i] + 1;
      added++;
      q.add(j);
    }
  }
  return out;
}

/// Seeds the hole with real pixels shifted off the hole (above, below, left,
/// right), so the search starts from texture rather than flat colour.
void seedFill(Float32List cur, int w, int h, Uint8List hole) {
  int y0 = h, y1 = -1, x0 = w, x1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
    }
  }
  if (y1 < 0) return;
  final int dy = (y1 - y0) + 2, dx = (x1 - x0) + 2;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (hole[i] == 0) continue;
      int sy = -1, sx = -1;
      if (y - dy >= 0 && hole[(y - dy) * w + x] == 0) {
        sy = y - dy; sx = x;
      } else if (y + dy < h && hole[(y + dy) * w + x] == 0) {
        sy = y + dy; sx = x;
      } else if (x - dx >= 0 && hole[y * w + (x - dx)] == 0) {
        sy = y; sx = x - dx;
      } else if (x + dx < w && hole[y * w + (x + dx)] == 0) {
        sy = y; sx = x + dx;
      } else {
        for (int xx = x - 1; xx >= 0; xx--) {
          if (hole[y * w + xx] == 0) { sy = y; sx = xx; break; }
        }
        if (sy < 0) {
          for (int xx = x + 1; xx < w; xx++) {
            if (hole[y * w + xx] == 0) { sy = y; sx = xx; break; }
          }
        }
      }
      if (sy < 0) continue;
      final int s = (sy * w + sx) * 3;
      cur[i * 3] = cur[s];
      cur[i * 3 + 1] = cur[s + 1];
      cur[i * 3 + 2] = cur[s + 2];
    }
  }
}

/// PatchMatch fill. Each hole pixel takes the best matching patch from the
/// known pixels around it (propagate, random search), and the overlapping
/// patches are averaged back, so the fill carries the real texture of its
/// surroundings instead of a flat smear.
///
/// Multi-scale: the hole is filled at a quarter and then half size first and
/// that result seeds the full-resolution pass. One single-scale pass over a big
/// hole averages into a smooth blob; the coarse levels give the fill the large
/// structure (ripple direction, grass flow) and the fine level puts the texture
/// back.
void exemplarFill(Uint8List px, int w, int h, Uint8List hole, int search,
    {int sourceGap = 0, Uint8List? srcBad}) {
  final int n = w * h;
  int count = 0, y0 = h, y1 = -1, x0 = w, x1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      count++;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
    }
  }
  if (count == 0) return;
  final int span = math.max(x1 - x0, y1 - y0) + 1;

  // ---- pyramid -------------------------------------------------------
  final List<Float32List> imgs = <Float32List>[];
  final List<Uint8List> masks = <Uint8List>[];
  final List<int> ws = <int>[], hs = <int>[];
  imgs.add(_toFloat(px, n));
  masks.add(hole);
  ws.add(w);
  hs.add(h);
  int cw = w, ch = h;
  int cspan = span;
  while (cspan > 40 && cw > 32 && ch > 32 && imgs.length < 3) {
    final (Float32List, Uint8List, int, int) d = _down2(imgs.last, masks.last, cw, ch);
    imgs.add(d.$1);
    masks.add(d.$2);
    cw = d.$3;
    ch = d.$4;
    ws.add(cw);
    hs.add(ch);
    cspan = (cspan / 2).ceil();
  }

  int? medY, medX;

  // ---- coarse to fine -------------------------------------------------
  for (int l = imgs.length - 1; l >= 0; l--) {
    final Float32List img = imgs[l];
    final Uint8List m = masks[l];
    final int lw = ws[l], lh = hs[l];
    if (l == imgs.length - 1) {
      seedFill(img, lw, lh, m);
    } else {
      _up2Into(img, lw, lh, imgs[l + 1], ws[l + 1], hs[l + 1], m);
    }
    final int lspan = _maskSpan(m, lw, lh);
    final int rad = (lspan ~/ 12).clamp(4, 8);
    final int iters = l == 0 ? 4 : 2;
    final bool detail = l == 0;
    final Int32List? med = _pmRun(img, lw, lh, m, rad, iters, math.max(search, lw ~/ 2), detail);
    if (med != null) {
      medY = med[0];
      medX = med[1];
    }
  }

  final Float32List full = imgs.first;

  // Clone fallback: when the patch fill comes out flatter than the pixels
  // around the hole, one offset that most of the hole agreed on is copied over
  // instead. Averaged patches read as a pale blob on rippled water; a single
  // copy keeps the ripples, at the cost of repeating them.
  final int? my = medY, mx = medX;
  if (my != null && mx != null) {
    double vFill = 0, vClone = 0, vRing = 0;
    int nf = 0, nr = 0;
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final int i = y * w + x;
        if (hole[i] == 0) {
          if (_nearHole(hole, w, h, x, y, 6)) {
            vRing += _localVar(full, w, x, y);
            nr++;
          }
          continue;
        }
        vFill += _localVar(full, w, x, y);
        final int sy = (y + my).clamp(1, h - 2), sx = (x + mx).clamp(1, w - 2);
        if (hole[sy * w + sx] == 0) {
          vClone += _localVar(full, w, sx, sy);
        } else {
          vClone += _localVar(full, w, x, y);
        }
        nf++;
      }
    }
    if (nf > 0 && nr > 0) {
      final double mf = vFill / nf, mc = vClone / nf, mr = vRing / nr;
      final bool useClone = mf < mr * 0.7 && mc > mf;
      for (int i = 0; i < n; i++) {
        if (hole[i] == 0) continue;
        final int y = i ~/ w, x = i % w;
        final int sy = (y + my).clamp(1, h - 2), sx = (x + mx).clamp(1, w - 2);
        final int q = i * 3;
        if (useClone && hole[sy * w + sx] == 0) {
          final int s = (sy * w + sx) * 3;
          full[q] = full[s];
          full[q + 1] = full[s + 1];
          full[q + 2] = full[s + 2];
        }
      }
    }
  }

  for (int i = 0; i < n; i++) {
    if (hole[i] == 0) continue;
    final int p = i * 4, q = i * 3;
    px[p] = full[q].round().clamp(0, 255);
    px[p + 1] = full[q + 1].round().clamp(0, 255);
    px[p + 2] = full[q + 2].round().clamp(0, 255);
  }
}


bool _nearHole(Uint8List hole, int w, int h, int x, int y, int r) {
  for (int dy = -r; dy <= r; dy += 2) {
    for (int dx = -r; dx <= r; dx += 2) {
      final int yy = y + dy, xx = x + dx;
      if (yy < 0 || yy >= h || xx < 0 || xx >= w) continue;
      if (hole[yy * w + xx] != 0) return true;
    }
  }
  return false;
}

double _localVar(Float32List img, int w, int x, int y) {
  double s = 0, s2 = 0;
  int c = 0;
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      final int i = ((y + dy) * w + (x + dx)) * 3;
      final double l = img[i] * 0.299 + img[i + 1] * 0.587 + img[i + 2] * 0.114;
      s += l;
      s2 += l * l;
      c++;
    }
  }
  final double m = s / c;
  return s2 / c - m * m;
}

Float32List _toFloat(Uint8List px, int n) {
  final Float32List out = Float32List(n * 3);
  for (int i = 0; i < n; i++) {
    final int p = i * 4, q = i * 3;
    out[q] = px[p].toDouble();
    out[q + 1] = px[p + 1].toDouble();
    out[q + 2] = px[p + 2].toDouble();
  }
  return out;
}

(Float32List, Uint8List, int, int) _down2(Float32List img, Uint8List mask, int w, int h) {
  final int dw = w ~/ 2, dh = h ~/ 2;
  final Float32List out = Float32List(dw * dh * 3);
  final Uint8List m = Uint8List(dw * dh);
  for (int y = 0; y < dh; y++) {
    for (int x = 0; x < dw; x++) {
      int sr = 0, sg = 0, sb = 0, c = 0, mc = 0;
      for (int dy = 0; dy < 2; dy++) {
        for (int dx = 0; dx < 2; dx++) {
          final int sy = y * 2 + dy, sx = x * 2 + dx;
          final int si = sy * w + sx;
          sr += img[si * 3].round();
          sg += img[si * 3 + 1].round();
          sb += img[si * 3 + 2].round();
          c++;
          if (mask[si] != 0) mc++;
        }
      }
      final int di = y * dw + x;
      out[di * 3] = sr / c;
      out[di * 3 + 1] = sg / c;
      out[di * 3 + 2] = sb / c;
      m[di] = mc > 0 ? 1 : 0;
    }
  }
  return (out, m, dw, dh);
}

/// Upsamples the coarser level's colours into the hole pixels of this level.
void _up2Into(Float32List img, int w, int h, Float32List coarse, int cw, int ch, Uint8List mask) {
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (mask[i] == 0) continue;
      final double fx = (x + 0.5) / 2 - 0.5, fy = (y + 0.5) / 2 - 0.5;
      final int x0 = fx.floor().clamp(0, cw - 1), y0 = fy.floor().clamp(0, ch - 1);
      final int x1 = (x0 + 1).clamp(0, cw - 1), y1 = (y0 + 1).clamp(0, ch - 1);
      final double tx = (fx - x0).clamp(0.0, 1.0), ty = (fy - y0).clamp(0.0, 1.0);
      for (int c = 0; c < 3; c++) {
        final double a = coarse[(y0 * cw + x0) * 3 + c], b = coarse[(y0 * cw + x1) * 3 + c];
        final double cc = coarse[(y1 * cw + x0) * 3 + c], d = coarse[(y1 * cw + x1) * 3 + c];
        img[i * 3 + c] = (a * (1 - tx) + b * tx) * (1 - ty) + (cc * (1 - tx) + d * tx) * ty;
      }
    }
  }
}

int _maskSpan(Uint8List mask, int w, int h) {
  int y0 = h, y1 = -1, x0 = w, x1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (mask[y * w + x] == 0) continue;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
    }
  }
  if (y1 < 0) return 0;
  return math.max(x1 - x0, y1 - y0) + 1;
}

/// One PatchMatch level: propagate, random search, vote. Mutates [img].
Int32List? _pmRun(Float32List cur, int w, int h, Uint8List hole, int rad, int iters, int search, bool detail,
    {int sourceGap = 0, Uint8List? srcBad}) {
  final int n = w * h;
  int count = 0;
  for (int i = 0; i < n; i++) {
    if (hole[i] != 0) count++;
  }
  if (count == 0) return null;

  final Int32List ys = Int32List(count), xs = Int32List(count);
  final Int32List idxOf = Int32List(n);
  for (int i = 0; i < n; i++) {
    idxOf[i] = -1;
  }
  int k = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      ys[k] = y;
      xs[k] = x;
      idxOf[y * w + x] = k;
      k++;
    }
  }

  const int stride = 2;
  final List<int> ody = <int>[], odx = <int>[];
  for (int dy = -rad; dy <= rad; dy += stride) {
    for (int dx = -rad; dx <= rad; dx += stride) {
      ody.add(dy);
      odx.add(dx);
    }
  }
  final int samples = ody.length;

  // a source patch has to sit clear of the hole and of the image edge
  final Uint8List blocked = dilateBin(hole, w, h, math.max(1, sourceGap));
  final Int32List ii = Int32List((w + 1) * (h + 1));
  for (int y = 0; y < h; y++) {
    int rowSum = 0;
    for (int x = 0; x < w; x++) {
      rowSum += blocked[y * w + x];
      ii[(y + 1) * (w + 1) + x + 1] = ii[y * (w + 1) + x + 1] + rowSum;
    }
  }

  int rectSum(int x0, int y0, int x1, int y1) =>
      ii[(y1 + 1) * (w + 1) + x1 + 1] -
      ii[y0 * (w + 1) + x1 + 1] -
      ii[(y1 + 1) * (w + 1) + x0] +
      ii[y0 * (w + 1) + x0];

  bool ok(int y, int x, int oy, int ox) {
    final int py = y + oy, qx = x + ox;
    if (py < rad || py >= h - rad || qx < rad || qx >= w - rad) return false;
    if (srcBad != null && srcBad[py * w + qx] != 0) return false;
    return rectSum(qx - rad, py - rad, qx + rad, py + rad) == 0;
  }

  double cost(int i, int oy, int ox) {
    final int y = ys[i], x = xs[i];
    double s = 0;
    for (int t = 0; t < samples; t++) {
      final int ty = (y + ody[t]).clamp(0, h - 1), tx = (x + odx[t]).clamp(0, w - 1);
      final int sy = (y + oy + ody[t]).clamp(0, h - 1), sx = (x + ox + odx[t]).clamp(0, w - 1);
      final int a = (ty * w + tx) * 3, b = (sy * w + sx) * 3;
      final double d0 = cur[a] - cur[b], d1 = cur[a + 1] - cur[b + 1], d2 = cur[a + 2] - cur[b + 2];
      s += d0 * d0 + d1 * d1 + d2 * d2;
    }
    // prefer nearby sources: a far-away bright patch can match a small window
    // and still be the wrong texture for this spot
    final double dist = math.sqrt((oy * oy + ox * ox).toDouble());
    return s * (1.0 + 0.8 * dist / (search + 1));
  }

  final Float32List bestC = Float32List(count);
  final Int32List bestY = Int32List(count), bestX = Int32List(count);
  int seed = 20260405;
  int rnd(int m) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed % m;
  }

  for (int i = 0; i < count; i++) {
    int oy = rnd(2 * search + 1) - search, ox = rnd(2 * search + 1) - search;
    int guard = 0;
    while (!ok(ys[i], xs[i], oy, ox) && guard < 60) {
      oy = rnd(2 * search + 1) - search;
      ox = rnd(2 * search + 1) - search;
      guard++;
    }
    bestY[i] = oy;
    bestX[i] = ox;
    bestC[i] = ok(ys[i], xs[i], oy, ox) ? cost(i, oy, ox) : 1e18;
  }

  for (int it = 0; it < iters; it++) {
    final int step = it.isEven ? 1 : -1;
    for (int c = 0; c < count; c++) {
      final int i = it.isEven ? c : count - 1 - c;
      final int y = ys[i], x = xs[i];
      double bc = bestC[i];
      int by = bestY[i], bx = bestX[i];
      for (int d = 0; d < 4; d++) {
        final int ddy = d < 2 ? 0 : (d == 2 ? -step : step);
        final int ddx = d < 2 ? (d == 0 ? -step : step) : 0;
        final int yy = y + ddy, xx = x + ddx;
        if (yy < 0 || yy >= h || xx < 0 || xx >= w) continue;
        final int j = idxOf[yy * w + xx];
        if (j < 0) continue;
        final int oy = bestY[j] + ddy, ox = bestX[j] + ddx;
        if (!ok(y, x, oy, ox)) continue;
        final double cc = cost(i, oy, ox);
        if (cc < bc) {
          bc = cc;
          by = oy;
          bx = ox;
        }
      }
      int radius = search;
      while (radius > 1) {
        final int oy = (by + rnd(2 * radius + 1) - radius).clamp(-search, search);
        final int ox = (bx + rnd(2 * radius + 1) - radius).clamp(-search, search);
        if (ok(y, x, oy, ox)) {
          final double cc = cost(i, oy, ox);
          if (cc < bc) {
            bc = cc;
            by = oy;
            bx = ox;
          }
        }
        radius ~/= 2;
      }
      bestC[i] = bc;
      bestY[i] = by;
      bestX[i] = bx;
    }
    // vote: average every source patch that covers a hole pixel
    final Float32List acc = Float32List(n * 3);
    final Float32List cnt = Float32List(n);
    for (int i = 0; i < count; i++) {
      final int y = ys[i], x = xs[i], oy = bestY[i], ox = bestX[i];
      for (int t = 0; t < samples; t++) {
        final int ty = y + ody[t], tx = x + odx[t];
        if (ty < 0 || ty >= h || tx < 0 || tx >= w) continue;
        if (hole[ty * w + tx] == 0) continue;
        final int sy = (y + oy + ody[t]).clamp(0, h - 1), sx = (x + ox + odx[t]).clamp(0, w - 1);
        final int d = (ty * w + tx) * 3, s = (sy * w + sx) * 3;
        acc[d] += cur[s];
        acc[d + 1] += cur[s + 1];
        acc[d + 2] += cur[s + 2];
        cnt[ty * w + tx] += 1;
      }
    }
    // the last pass keeps the winning patch's own detail: averaging alone
    // softens the texture into a smear, which is exactly what this replaces
    final bool last = detail && it == iters - 1;
    for (int i = 0; i < n; i++) {
      final double c0 = cnt[i];
      if (c0 <= 0) continue;
      final int q = i * 3;
      double r = acc[q] / c0, g = acc[q + 1] / c0, b = acc[q + 2] / c0;
      final int j = idxOf[i];
      if (last && j >= 0) {
        // Texture transfer: keep the filled colour (so the tone is right) and
        // add the winning patch's own local contrast back on top. Averaging
        // alone flattens water into a pale blob; this puts the ripple grain
        // and the grass blades back.
        final int sy = (ys[j] + bestY[j]).clamp(0, h - 1);
        final int sx = (xs[j] + bestX[j]).clamp(0, w - 1);
        double mr = 0, mg = 0, mb = 0;
        int mc = 0;
        for (int t = 0; t < samples; t++) {
          final int py = (sy + ody[t]).clamp(0, h - 1), pxx = (sx + odx[t]).clamp(0, w - 1);
          final int s = (py * w + pxx) * 3;
          mr += cur[s];
          mg += cur[s + 1];
          mb += cur[s + 2];
          mc++;
        }
        final int s0 = (sy * w + sx) * 3;
        r += cur[s0] - mr / mc;
        g += cur[s0 + 1] - mg / mc;
        b += cur[s0 + 2] - mb / mc;
      }
      cur[q] = r;
      cur[q + 1] = g;
      cur[q + 2] = b;
    }
  }
  if (!detail) return null;
  // the offset most of the hole agreed on, used by the clone fallback
  final Int32List oys = Int32List(count), oxs = Int32List(count);
  for (int i = 0; i < count; i++) {
    oys[i] = bestY[i];
    oxs[i] = bestX[i];
  }
  final Int32List sortedY = Int32List.fromList(oys)..sort();
  final Int32List sortedX = Int32List.fromList(oxs)..sort();
  return Int32List.fromList(<int>[sortedY[count ~/ 2], sortedX[count ~/ 2]]);
}


/// Grows the painted stroke into the object it sits on: connected pixels whose
/// colour is close to the colour under the stroke join the hole. Painting a
/// paddle's middle then removes the whole paddle instead of leaving its tip,
/// and the growth is capped so it cannot run off into the background.
Uint8List growToObject(Uint8List px, int w, int h, Uint8List mask, int maxGrow, {double tol = 30}) {
  final int n = w * h;
  final Uint8List out = Uint8List(n);
  final List<int> rs = <int>[], gs = <int>[], bs = <int>[];
  int painted = 0;
  for (int i = 0; i < n; i++) {
    if (mask[i * 4 + 3] <= 100) continue;
    painted++;
    rs.add(px[i * 4]);
    gs.add(px[i * 4 + 1]);
    bs.add(px[i * 4 + 2]);
  }
  if (painted == 0) return out;
  rs.sort();
  gs.sort();
  bs.sort();
  final double refR = rs[rs.length ~/ 2].toDouble();
  final double refG = gs[gs.length ~/ 2].toDouble();
  final double refB = bs[bs.length ~/ 2].toDouble();
  final double t2 = tol * tol * 3;

  final Int32List dist = Int32List(n);
  for (int i = 0; i < n; i++) {
    dist[i] = -1;
  }
  final List<int> queue = <int>[];
  int grown = 0;
  for (int i = 0; i < n; i++) {
    if (mask[i * 4 + 3] <= 100) continue;
    out[i] = 1;
    dist[i] = 0;
    queue.add(i);
    grown++;
  }
  // never let the grow take more than a dozen times the painted area
  final int maxArea = painted * 2;
  int head = 0;
  while (head < queue.length) {
    final int i = queue[head++];
    final int d = dist[i];
    if (d >= maxGrow) continue;
    final int y = i ~/ w, x = i % w;
    for (int dy = -1; dy <= 1; dy++) {
      for (int dx = -1; dx <= 1; dx++) {
        final int yy = y + dy, xx = x + dx;
        if (yy < 0 || yy >= h || xx < 0 || xx >= w) continue;
        final int j = yy * w + xx;
        if (out[j] != 0) continue;
        final double dr = px[j * 4] - refR, dg = px[j * 4 + 1] - refG, db = px[j * 4 + 2] - refB;
        if (dr * dr + dg * dg + db * db > t2) continue;
        // smoothness: the object's own pixels barely differ from their
        // neighbour, while its outline against the background is a hard step.
        // Without this the grow walks out of a dark object into dark water or
        // a dark sky and swallows a whole corner of the photo.
        final int di = i * 4, dj = j * 4;
        if ((px[dj] - px[di]).abs() > 9 || (px[dj + 1] - px[di + 1]).abs() > 9 || (px[dj + 2] - px[di + 2]).abs() > 9) {
          continue;
        }
        if (grown >= maxArea) continue;
        out[j] = 1;
        grown++;
        dist[j] = d + 1;
        queue.add(j);
      }
    }
  }
  return out;
}

/// The whole spot-fill pipeline on a plain pixel buffer: dilate the painted
/// mask, fill the hole with real patches from its surroundings (exemplar /
/// PatchMatch), blend the boundary difference in, feather and composite.
/// Returns the filled RGBA image, or null when the painted area is too big.
void smoothGrainFill(
  Uint8List px,
  int w,
  int h,
  Uint8List hole,
  Uint8List? srcBad,
  double ringR,
  double ringG,
  double ringB,
  math.Random rnd,
) {
  // ---- smooth base
  final int f = math.max(1, (math.max(w, h) / 48).ceil());
  final int cw = (w / f).ceil(), ch = (h / f).ceil();
  final Float32List cr = Float32List(cw * ch);
  final Float32List cg = Float32List(cw * ch);
  final Float32List cb = Float32List(cw * ch);
  final Uint8List cm = Uint8List(cw * ch);
  final Int32List cc = Int32List(cw * ch);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      final int ci = (y ~/ f) * cw + (x ~/ f);
      if (hole[i] != 0) {
        cm[ci] = 1;
        continue;
      }
      // Pixels that look like the removed object are not background: leaving
      // them out of the boundary is what stops a leftover rim of the object
      // from setting the tone of the fill.
      if (srcBad != null && srcBad[i] != 0) {
        cm[ci] = 1;
        continue;
      }
      cr[ci] += px[i * 4];
      cg[ci] += px[i * 4 + 1];
      cb[ci] += px[i * 4 + 2];
      cc[ci]++;
    }
  }
  for (int i = 0; i < cw * ch; i++) {
    if (cc[i] > 0) {
      cr[i] /= cc[i];
      cg[i] /= cc[i];
      cb[i] /= cc[i];
    } else {
      cr[i] = ringR.toDouble();
      cg[i] = ringG.toDouble();
      cb[i] = ringB.toDouble();
    }
  }
  final int passes = (5 * math.max(cw, ch)).clamp(80, 900).toInt();
  final Float32List nr = Float32List(cw * ch);
  final Float32List ng = Float32List(cw * ch);
  final Float32List nb = Float32List(cw * ch);
  for (int pass = 0; pass < passes; pass++) {
    nr.setRange(0, cw * ch, cr);
    ng.setRange(0, cw * ch, cg);
    nb.setRange(0, cw * ch, cb);
    for (int y = 0; y < ch; y++) {
      for (int x = 0; x < cw; x++) {
        final int i = y * cw + x;
        if (cm[i] == 0) continue;
        final int a = y * cw + (x > 0 ? x - 1 : x);
        final int b2 = y * cw + (x < cw - 1 ? x + 1 : x);
        final int c2 = (y > 0 ? y - 1 : y) * cw + x;
        final int d2 = (y < ch - 1 ? y + 1 : y) * cw + x;
        cr[i] = (nr[a] + nr[b2] + nr[c2] + nr[d2]) * 0.25;
        cg[i] = (ng[a] + ng[b2] + ng[c2] + ng[d2]) * 0.25;
        cb[i] = (nb[a] + nb[b2] + nb[c2] + nb[d2]) * 0.25;
      }
    }
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (hole[i] == 0) continue;
      final double fx = (x / f).clamp(0.0, (cw - 1).toDouble());
      final double fy = (y / f).clamp(0.0, (ch - 1).toDouble());
      final int x0 = fx.floor(), y0 = fy.floor();
      final int x1 = (x0 + 1).clamp(0, cw - 1), y1 = (y0 + 1).clamp(0, ch - 1);
      final double tx = fx - x0, ty = fy - y0;
      double r = 0, g = 0, b = 0;
      for (int k = 0; k < 4; k++) {
        final int xi = k & 1, yi = k >> 1;
        final double wgt = (xi == 0 ? 1 - tx : tx) * (yi == 0 ? 1 - ty : ty);
        final int ci = (yi == 0 ? y0 : y1) * cw + (xi == 0 ? x0 : x1);
        r += cr[ci] * wgt;
        g += cg[ci] * wgt;
        b += cb[ci] * wgt;
      }
      px[i * 4] = r.round().clamp(0, 255);
      px[i * 4 + 1] = g.round().clamp(0, 255);
      px[i * 4 + 2] = b.round().clamp(0, 255);
    }
  }

  // ---- real grain from the band
  final Float32List blur = Float32List(w * h * 3);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      int sr = 0, sg = 0, sb = 0, n = 0;
      for (int dy = -1; dy <= 1; dy++) {
        final int yy = (y + dy).clamp(0, h - 1);
        for (int dx = -1; dx <= 1; dx++) {
          final int xx = (x + dx).clamp(0, w - 1);
          final int j = (yy * w + xx) * 4;
          sr += px[j];
          sg += px[j + 1];
          sb += px[j + 2];
          n++;
        }
      }
      final int i = (y * w + x) * 3;
      blur[i] = sr / n;
      blur[i + 1] = sg / n;
      blur[i + 2] = sb / n;
    }
  }
  int hx0 = w, hy0 = h, hx1 = -1, hy1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      if (x < hx0) hx0 = x;
      if (x > hx1) hx1 = x;
      if (y < hy0) hy0 = y;
      if (y > hy1) hy1 = y;
    }
  }
  if (hx1 < 0) return;
  final int spanX = hx1 - hx0 + 1, spanY = hy1 - hy0 + 1;
  // small blemish: finer blocks, so the grain matches the skin's own texture
  // instead of reading as a smooth disc
  final int blk = math.max(4, math.min(12, (math.min(spanX, spanY) / 6).round()));
  // A big hole gets less grain: copied high frequency over a wide area reads as
  // speckle, and a large area is a smooth fill by nature.
  final double grainW = math.min(spanX, spanY) < 120 ? 1.0 : 0.45;
  for (int by = hy0; by <= hy1; by += blk) {
    for (int bx = hx0; bx <= hx1; bx += blk) {
      // one source for the whole block, so the grain stays coherent
      int ax = -1, ay = -1;
      for (int t = 0; t < 64; t++) {
        final int side = rnd.nextInt(4);
        final int off = math.max(6, (math.min(spanX, spanY) * 0.5).round()) +
            rnd.nextInt(math.max(1, math.min(spanX, spanY)));
        int px2, py2;
        if (side < 2) {
          px2 = (side == 0 ? hx0 - off : hx1 + off).clamp(1, w - 2);
          py2 = (hy0 - 8 + rnd.nextInt(spanY + 16)).clamp(1, h - 2);
        } else {
          py2 = (side == 2 ? hy0 - off : hy1 + off).clamp(1, h - 2);
          px2 = (hx0 - 8 + rnd.nextInt(spanX + 16)).clamp(1, w - 2);
        }
        if (hole[py2 * w + px2] != 0) continue;
        if (srcBad != null && srcBad[py2 * w + px2] != 0) continue;
        ax = px2;
        ay = py2;
        break;
      }
      if (ax < 0) continue;
      for (int y = by; y < math.min(by + blk, hy1 + 1); y++) {
        for (int x = bx; x < math.min(bx + blk, hx1 + 1); x++) {
          final int i = y * w + x;
          if (hole[i] == 0) continue;
          final int sy = (ay + (y - by)).clamp(1, h - 2);
          final int sx = (ax + (x - bx)).clamp(1, w - 2);
          final int j = sy * w + sx;
          for (int c = 0; c < 3; c++) {
            // Grain only: the band's high frequency, never its structure. A
            // patch of hair or a seam copied in whole is what turned a cheek
            // into a mosaic on the device.
            final double grain = px[j * 4 + c] - blur[j * 3 + c];
            final double v = px[i * 4 + c] + grain * grainW;
            px[i * 4 + c] = v.round().clamp(0, 255);
          }
        }
      }
    }
  }
}

// A brush smaller than the object leaves the object's rim and tip behind, and
// the fill then copies those pixels back in. Grow the hole onto the object
// itself: walk out from the stroke while the pixel still looks more like the
// stroke than like the background around it, stop on the jump at the object's
// edge, then close the small gap that leaves.
Uint8List growOntoObject(Uint8List px, int w, int h, Uint8List hole,
    {int maxGrow = 72, int close = 3, Uint8List? allow}) {
  final Uint8List ring = dilateBin(hole, w, h, 10);
  double hr = 0, hg = 0, hb = 0;
  int hn = 0;
  double rr = 0, rg = 0, rb = 0;
  int rn = 0;
  for (int i = 0; i < w * h; i++) {
    if (hole[i] != 0) {
      hr += px[i * 4];
      hg += px[i * 4 + 1];
      hb += px[i * 4 + 2];
      hn++;
    } else if (ring[i] != 0) {
      rr += px[i * 4];
      rg += px[i * 4 + 1];
      rb += px[i * 4 + 2];
      rn++;
    }
  }
  if (hn == 0 || rn < 32) return hole;
  hr /= hn;
  hg /= hn;
  hb /= hn;
  rr /= rn;
  rg /= rn;
  rb /= rn;
  final Uint8List out = Uint8List.fromList(hole);
  List<int> front = <int>[];
  for (int i = 0; i < w * h; i++) {
    if (out[i] != 0) front.add(i);
  }
  for (int step = 0; step < maxGrow && front.isNotEmpty; step++) {
    final List<int> next = <int>[];
    for (final int i in front) {
      final int x = i % w, y = i ~/ w;
      final double cr = px[i * 4].toDouble(), cg = px[i * 4 + 1].toDouble(), cb = px[i * 4 + 2].toDouble();
      for (int d = 0; d < 4; d++) {
        final int nx = x + (d == 0 ? -1 : (d == 1 ? 1 : 0));
        final int ny = y + (d == 2 ? -1 : (d == 3 ? 1 : 0));
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final int j = ny * w + nx;
        if (out[j] != 0) continue;
        // Growth can never leave the small disc around the stroke. On skin the
        // ring is a different colour on every side (hair, shadow, cheek), which
        // is what let an earlier version walk across half the face.
        if (allow != null && allow[j] == 0) continue;
        final double pr = px[j * 4].toDouble(), pg = px[j * 4 + 1].toDouble(), pb = px[j * 4 + 2].toDouble();
        final double dObj = math.sqrt((pr - hr) * (pr - hr) + (pg - hg) * (pg - hg) + (pb - hb) * (pb - hb));
        final double dRing = math.sqrt((pr - rr) * (pr - rr) + (pg - rg) * (pg - rg) + (pb - rb) * (pb - rb));
        final double dEdge = math.sqrt((pr - cr) * (pr - cr) + (pg - cg) * (pg - cg) + (pb - cb) * (pb - cb));
        if (dObj >= dRing * 0.55) continue;
        if (dEdge > 26) continue;
        out[j] = 1;
        next.add(j);
      }
    }
    front = next;
  }
  return close > 0 ? dilateBin(out, w, h, close) : out;
}

/// Soft edge for a fill: distance from the hole's edge, ramped so the fill is
/// full strength inside and blends over [radius] pixels at the rim. A wide,
/// curved ramp is what keeps the fill from reading as a pasted shape.
Uint8List _featherAlpha(Uint8List hole, int w, int h, int radius) {
  final Uint8List alpha = Uint8List(w * h);
  final Int32List dist = Int32List(w * h);
  const int big = 1 << 20;
  for (int i = 0; i < w * h; i++) {
    dist[i] = hole[i] == 0 ? 0 : big;
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int i = y * w + x;
      if (dist[i] == 0) continue;
      int d = dist[i];
      if (x > 0 && dist[i - 1] + 1 < d) d = dist[i - 1] + 1;
      if (y > 0 && dist[i - w] + 1 < d) d = dist[i - w] + 1;
      dist[i] = d;
    }
  }
  for (int y = h - 1; y >= 0; y--) {
    for (int x = w - 1; x >= 0; x--) {
      final int i = y * w + x;
      if (dist[i] == 0) continue;
      int d = dist[i];
      if (x < w - 1 && dist[i + 1] + 1 < d) d = dist[i + 1] + 1;
      if (y < h - 1 && dist[i + w] + 1 < d) d = dist[i + w] + 1;
      dist[i] = d;
    }
  }
  final double r = math.max(1, radius).toDouble();
  for (int i = 0; i < w * h; i++) {
    if (hole[i] == 0) continue;
    double t = (dist[i] / r).clamp(0.0, 1.0);
    t = t * t * (3 - 2 * t);
    alpha[i] = (t * 255).round().clamp(0, 255);
  }
  return alpha;
}

double _lin(double c) {
  final double v = c / 255.0;
  return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _labF(double t) =>
    t > 0.008856 ? math.pow(t, 1.0 / 3.0).toDouble() : (7.787 * t + 16.0 / 116.0);

/// sRGB to CIE Lab (D65). The tone of a fill is judged in Lab, where the
/// lightness of the water and the chroma of the haze are separate numbers.
void _rgb2lab(int r, int g, int b, Float64List o) {
  final double rl = _lin(r.toDouble()), gl = _lin(g.toDouble()), bl = _lin(b.toDouble());
  final double x = (0.4124 * rl + 0.3576 * gl + 0.1805 * bl) / 0.95047;
  final double y = (0.2126 * rl + 0.7152 * gl + 0.0722 * bl);
  final double z = (0.0193 * rl + 0.1192 * gl + 0.9505 * bl) / 1.08883;
  final double fx = _labF(x), fy = _labF(y), fz = _labF(z);
  o[0] = 116.0 * fy - 16.0;
  o[1] = 500.0 * (fx - fy);
  o[2] = 200.0 * (fy - fz);
}

/// CIE Lab back to sRGB.
void _lab2rgb(double L, double a, double bb, Float64List o) {
  final double fy = (L + 16.0) / 116.0;
  final double fx = fy + a / 500.0;
  final double fz = fy - bb / 200.0;
  double inv(double t) {
    final double t3 = t * t * t;
    return t3 > 0.008856 ? t3 : (116.0 * t - 16.0) / 903.3;
  }

  final double x = inv(fx) * 0.95047, y = inv(fy), z = inv(fz) * 1.08883;
  final double rl = 3.2406 * x - 1.5372 * y - 0.4986 * z;
  final double gl = -0.9689 * x + 1.8758 * y + 0.0415 * z;
  final double bl = 0.0557 * x - 0.2040 * y + 1.0570 * z;
  double gam(double v) {
    final double c = v.clamp(0.0, 1.0);
    return c <= 0.0031308 ? 12.92 * c : 1.055 * math.pow(c, 1.0 / 2.4).toDouble() - 0.055;
  }

  o[0] = gam(rl) * 255.0;
  o[1] = gam(gl) * 255.0;
  o[2] = gam(bl) * 255.0;
}


/// Full-resolution heal fill.
///
/// The fill is a Laplace solve on the real pixel grid: every hole pixel becomes
/// the smooth interpolation of the real pixels that touch the hole, so the fill
/// meets the photo exactly where it touches it and takes its tone from there.
/// No downsampled average of the surroundings and no ring median, which is what
/// painted a brown bruise on a cheek and a grey cloud on water.
///
/// A large hole is solved coarse-to-fine first, because plain diffusion needs
/// thousands of passes to reach the middle of it and 80 passes leaves a smear
/// with the boundary colour only at the rim. Grain comes from the same narrow
/// band, gated by tone, so it never copies a dark strand onto skin.
void healFill(Uint8List px, int w, int h, Uint8List hole, math.Random rnd) {
  int hx0 = w, hy0 = h, hx1 = -1, hy1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      if (x < hx0) hx0 = x;
      if (x > hx1) hx1 = x;
      if (y < hy0) hy0 = y;
      if (y > hy1) hy1 = y;
    }
  }
  if (hx1 < 0) return;
  final int spanW = hx1 - hx0 + 1, spanH = hy1 - hy0 + 1;

  // Seed every hole pixel from the nearest real pixel: spread inwards from the
  // hole's edge, so the solve starts from the colours that actually surround it.
  final List<int> q = <int>[];
  final Uint8List seen = Uint8List(w * h);
  final Int32List origin = Int32List(w * h);
  for (int y = hy0; y <= hy1; y++) {
    for (int x = hx0; x <= hx1; x++) {
      final int i = y * w + x;
      if (hole[i] == 0) continue;
      int sr = 0, sg = 0, sb = 0, n = 0, first = -1;
      for (int d = 0; d < 4; d++) {
        final int nx = x + (d == 0 ? -1 : (d == 1 ? 1 : 0));
        final int ny = y + (d == 2 ? -1 : (d == 3 ? 1 : 0));
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final int j = ny * w + nx;
        if (hole[j] != 0) continue;
        sr += px[j * 4];
        sg += px[j * 4 + 1];
        sb += px[j * 4 + 2];
        if (first < 0) first = j;
        n++;
      }
      if (n == 0) continue;
      origin[i] = first;
      px[i * 4] = sr ~/ n;
      px[i * 4 + 1] = sg ~/ n;
      px[i * 4 + 2] = sb ~/ n;
      seen[i] = 1;
      q.add(i);
    }
  }
  int head = 0;
  while (head < q.length) {
    final int i = q[head++];
    final int x = i % w, y = i ~/ w;
    for (int d = 0; d < 4; d++) {
      final int nx = x + (d == 0 ? -1 : (d == 1 ? 1 : 0));
      final int ny = y + (d == 2 ? -1 : (d == 3 ? 1 : 0));
      if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
      final int j = ny * w + nx;
      if (hole[j] == 0 || seen[j] != 0) continue;
      px[j * 4] = px[i * 4];
      px[j * 4 + 1] = px[i * 4 + 1];
      px[j * 4 + 2] = px[i * 4 + 2];
      origin[j] = origin[i];
      seen[j] = 1;
      q.add(j);
    }
  }

  const double omega = 1.8;
  void sweep(int x0, int y0, int x1, int y1, int passes) {
    for (int pass = 0; pass < passes; pass++) {
      final bool fwd = pass.isEven;
      for (int k = 0; k <= y1 - y0; k++) {
        final int y = fwd ? y0 + k : y1 - k;
        for (int m = 0; m <= x1 - x0; m++) {
          final int x = fwd ? x0 + m : x1 - m;
          final int i = y * w + x;
          if (hole[i] == 0) continue;
          final int p = i * 4;
          final int l = x > 0 ? i - 1 : i;
          final int r = x < w - 1 ? i + 1 : i;
          final int u = y > 0 ? i - w : i;
          final int dn = y < h - 1 ? i + w : i;
          for (int c = 0; c < 3; c++) {
            final double avg = (px[l * 4 + c] + px[r * 4 + c] + px[u * 4 + c] + px[dn * 4 + c]) * 0.25;
            final double v = px[p + c] + omega * (avg - px[p + c]);
            px[p + c] = v.round().clamp(0, 255);
          }
        }
      }
    }
  }

  // Coarse pass for a big hole: solve on a grid whose cell is f pixels, then
  // let that be the starting point of the full-resolution solve.
  final int f = math.max(1, (math.max(spanW, spanH) / 72).ceil());
  if (f > 1) {
    final int gx0 = hx0 - f, gy0 = hy0 - f;
    final int gw = ((spanW + 2 * f) / f).ceil() + 1;
    final int gh = ((spanH + 2 * f) / f).ceil() + 1;
    final Float32List cr = Float32List(gw * gh), cg = Float32List(gw * gh), cb = Float32List(gw * gh);
    final Uint8List chole = Uint8List(gw * gh);
    for (int j = 0; j < gh; j++) {
      for (int i = 0; i < gw; i++) {
        final int sx = (gx0 + i * f).clamp(0, w - 1);
        final int sy = (gy0 + j * f).clamp(0, h - 1);
        final int si = sy * w + sx;
        final int ci = j * gw + i;
        if (hole[si] != 0) {
          chole[ci] = 1;
        } else {
          cr[ci] = px[si * 4].toDouble();
          cg[ci] = px[si * 4 + 1].toDouble();
          cb[ci] = px[si * 4 + 2].toDouble();
        }
      }
    }
    // unknown cells start from the nearest known cell's colour
    final List<int> cq = <int>[];
    final Uint8List cseen = Uint8List(gw * gh);
    for (int j = 0; j < gh; j++) {
      for (int i = 0; i < gw; i++) {
        final int ci = j * gw + i;
        if (chole[ci] == 0) continue;
        bool edge = false;
        for (int d = 0; d < 4 && !edge; d++) {
          final int ni = i + (d == 0 ? -1 : (d == 1 ? 1 : 0));
          final int nj = j + (d == 2 ? -1 : (d == 3 ? 1 : 0));
          if (ni < 0 || nj < 0 || ni >= gw || nj >= gh) continue;
          if (chole[nj * gw + ni] == 0) edge = true;
        }
        if (!edge) continue;
        int n = 0;
        double sr = 0, sg = 0, sb = 0;
        for (int d = 0; d < 4; d++) {
          final int ni = i + (d == 0 ? -1 : (d == 1 ? 1 : 0));
          final int nj = j + (d == 2 ? -1 : (d == 3 ? 1 : 0));
          if (ni < 0 || nj < 0 || ni >= gw || nj >= gh) continue;
          final int nci = nj * gw + ni;
          if (chole[nci] != 0) continue;
          sr += cr[nci];
          sg += cg[nci];
          sb += cb[nci];
          n++;
        }
        if (n == 0) continue;
        cr[ci] = sr / n;
        cg[ci] = sg / n;
        cb[ci] = sb / n;
        cseen[ci] = 1;
        cq.add(ci);
      }
    }
    int ch2 = 0;
    while (ch2 < cq.length) {
      final int ci = cq[ch2++];
      final int i = ci % gw, j = ci ~/ gw;
      for (int d = 0; d < 4; d++) {
        final int ni = i + (d == 0 ? -1 : (d == 1 ? 1 : 0));
        final int nj = j + (d == 2 ? -1 : (d == 3 ? 1 : 0));
        if (ni < 0 || nj < 0 || ni >= gw || nj >= gh) continue;
        final int nci = nj * gw + ni;
        if (chole[nci] == 0 || cseen[nci] != 0) continue;
        cr[nci] = cr[ci];
        cg[nci] = cg[ci];
        cb[nci] = cb[ci];
        cseen[nci] = 1;
        cq.add(nci);
      }
    }
    for (int pass = 0; pass < 260; pass++) {
      for (int j = 1; j < gh - 1; j++) {
        for (int i = 1; i < gw - 1; i++) {
          final int ci = j * gw + i;
          if (chole[ci] == 0) continue;
          final double ar = (cr[ci - 1] + cr[ci + 1] + cr[ci - gw] + cr[ci + gw]) * 0.25;
          final double ag = (cg[ci - 1] + cg[ci + 1] + cg[ci - gw] + cg[ci + gw]) * 0.25;
          final double ab = (cb[ci - 1] + cb[ci + 1] + cb[ci - gw] + cb[ci + gw]) * 0.25;
          cr[ci] += omega * (ar - cr[ci]);
          cg[ci] += omega * (ag - cg[ci]);
          cb[ci] += omega * (ab - cb[ci]);
        }
      }
    }
    // bilinear lift of the coarse solution to every hole pixel
    for (int y = hy0; y <= hy1; y++) {
      for (int x = hx0; x <= hx1; x++) {
        final int i = y * w + x;
        if (hole[i] == 0) continue;
        final double fx = (x - gx0) / f, fy = (y - gy0) / f;
        final int i0 = fx.floor().clamp(0, gw - 2), j0 = fy.floor().clamp(0, gh - 2);
        final double tx = (fx - i0).clamp(0.0, 1.0), ty = (fy - j0).clamp(0.0, 1.0);
        final int a = j0 * gw + i0, b = a + 1, c2 = a + gw, d = c2 + 1;
        final double r = (cr[a] * (1 - tx) + cr[b] * tx) * (1 - ty) + (cr[c2] * (1 - tx) + cr[d] * tx) * ty;
        final double g2 = (cg[a] * (1 - tx) + cg[b] * tx) * (1 - ty) + (cg[c2] * (1 - tx) + cg[d] * tx) * ty;
        final double b2 = (cb[a] * (1 - tx) + cb[b] * tx) * (1 - ty) + (cb[c2] * (1 - tx) + cb[d] * tx) * ty;
        px[i * 4] = r.round().clamp(0, 255);
        px[i * 4 + 1] = g2.round().clamp(0, 255);
        px[i * 4 + 2] = b2.round().clamp(0, 255);
      }
    }
  }

  // Full-resolution solve: the coarse guess is already smooth, so this only has
  // to make the fill meet the real pixels at the edge exactly.
  final int passes = math.max(spanW, spanH).clamp(48, 240);
  sweep(hx0, hy0, hx1, hy1, passes);

  // Texture. The Laplace fill is smooth, so detail is mirrored in from the real
  // photo around it: every filled pixel takes its high frequency from the point
  // reflected across the hole's own edge, found by walking outwards along the
  // same line until real pixels are reached. Mirrored detail continues the
  // neighbour's grain and edges and stays spatially coherent, so there is no
  // speckle and no pasted patch. Only the detail is added, never the colour.
  final Uint8List ring3 = dilateBin(hole, w, h, 3);
  final Uint8List ringBand = dilateBin(hole, w, h, 8);
  // detail at the scale a photo's grain and edges live at: the pixel against
  // its 5 px neighbourhood, which carries texture without the flat colour
  double hpAt(int i, int c) {
    final int x = i % w, y = i ~/ w;
    int sm = 0, n = 0;
    for (int dy = -2; dy <= 2; dy++) {
      final int yy = (y + dy).clamp(0, h - 1);
      for (int dx = -2; dx <= 2; dx++) {
        final int xx = (x + dx).clamp(0, w - 1);
        sm += px[(yy * w + xx) * 4 + c];
        n++;
      }
    }
    return px[i * 4 + c] - sm / n;
  }

  // how much detail the real surroundings carry, and the fill's own mean there
  final Float64List ringHpSq = Float64List(3);
  final Float64List ringMean = Float64List(3);
  final Float64List ringSq = Float64List(3);
  int ringN = 0;
  for (int y = math.max(0, hy0 - 8); y <= math.min(h - 1, hy1 + 8); y++) {
    for (int x = math.max(0, hx0 - 8); x <= math.min(w - 1, hx1 + 8); x++) {
      final int i = y * w + x;
      if (hole[i] != 0 || ringBand[i] == 0) continue;
      for (int c = 0; c < 3; c++) {
        final double h2 = hpAt(i, c);
        ringHpSq[c] += h2 * h2;
        final double v = px[i * 4 + c].toDouble();
        ringMean[c] += v;
        ringSq[c] += v * v;
      }
      ringN++;
    }
  }
  if (ringN > 24) {
    for (int c = 0; c < 3; c++) {
      ringMean[c] /= ringN;
      ringSq[c] = math.sqrt(math.max(0.0, ringSq[c] / ringN - ringMean[c] * ringMean[c]));
      ringHpSq[c] = math.sqrt(ringHpSq[c] / ringN);
    }
    final Float64List addSq = Float64List(3);
    final List<int> mirror = List<int>.filled(w * h, -1);
    int addN = 0;
    for (int y = hy0; y <= hy1; y++) {
      for (int x = hx0; x <= hx1; x++) {
        final int i = y * w + x;
        if (hole[i] == 0) continue;
        final int o = origin[i];
        if (o <= 0) continue;
        final int ox = o % w, oy = o ~/ w;
        int mx = 2 * ox - x, my = 2 * oy - y;
        // keep walking the same line outwards until real pixels are reached
        for (int t = 0; t < 96; t++) {
          if (mx < 1 || my < 1 || mx > w - 2 || my > h - 2) break;
          if (hole[my * w + mx] == 0) break;
          mx += (mx >= x ? 1 : -1) * (math.max(1, (ox - x).abs()));
          my += (my >= y ? 1 : -1) * (math.max(1, (oy - y).abs()));
        }
        if (mx < 1 || my < 1 || mx > w - 2 || my > h - 2) continue;
        if (hole[my * w + mx] != 0) continue;
        final int m = my * w + mx;
        mirror[i] = m;
        for (int c = 0; c < 3; c++) {
          final double h2 = hpAt(m, c);
          addSq[c] += h2 * h2;
        }
        addN++;
      }
    }
    if (addN > 0) {
      final Float64List gain = Float64List(3);
      for (int c = 0; c < 3; c++) {
        final double s = math.sqrt(addSq[c] / addN);
        gain[c] = s < 0.4 ? 0.0 : (ringHpSq[c] / s).clamp(0.6, 5.0);
      }
      final Float64List fillMean = Float64List(3);
      int fn = 0;
      for (int y = hy0; y <= hy1; y++) {
        for (int x = hx0; x <= hx1; x++) {
          final int i = y * w + x;
          if (hole[i] == 0) continue;
          final int m = mirror[i];
          if (m >= 0) {
            for (int c = 0; c < 3; c++) {
              if (gain[c] == 0) continue;
              final double v = px[i * 4 + c] + hpAt(m, c) * gain[c];
              px[i * 4 + c] = v.round().clamp(0, 255);
            }
          }
          for (int c = 0; c < 3; c++) {
            fillMean[c] += px[i * 4 + c];
          }
          fn++;
        }
      }
      // the fill's mean is put on the ring's, so the patch is neither lighter
      // nor darker than the photo around it
      if (fn > 0) {
        for (int c = 0; c < 3; c++) {
          fillMean[c] /= fn;
        }
        for (int y = hy0; y <= hy1; y++) {
          for (int x = hx0; x <= hx1; x++) {
            final int i = y * w + x;
            if (hole[i] == 0) continue;
            for (int c = 0; c < 3; c++) {
              final double v = px[i * 4 + c] + (ringMean[c] - fillMean[c]);
              // the shift may not carry the fill outside the ring's own colour
              // range: a near-black ring keeps a near-black fill
              final double lo = ringMean[c] - 3 * ringSq[c] - 6;
              final double hi = ringMean[c] + 3 * ringSq[c] + 6;
              px[i * 4 + c] = v.round().clamp(lo.floor(), hi.ceil()).clamp(0, 255);
            }
          }
        }
      }
    }
  }
}

Uint8List? spotFill(
  Uint8List px,
  int w,
  int h,
  Uint8List mask, {
  required int strokeRad,
  required int feather,
  bool limitArea = false,
  bool membrane = true,
}) {
  // Only the painted area gets filled: no object growth, no bounding box, no
  // patch matching. The brush is the mask, one pixel wider than the paint.
  final Uint8List hole = dilateBin(dilateMask(mask, w, h, 0), w, h, 1);

  int hx0 = w, hy0 = h, hx1 = -1, hy1 = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (hole[y * w + x] == 0) continue;
      if (x < hx0) hx0 = x;
      if (x > hx1) hx1 = x;
      if (y < hy0) hy0 = y;
      if (y > hy1) hy1 = y;
    }
  }
  if (hx1 < 0) throw StateError('nothing painted');

  // Work on the hole's neighbourhood only, so cost stays with the stroke.
  final int span0 = math.max(hx1 - hx0, hy1 - hy0);
  final int margin = (span0 * 0.6).round().clamp(24, 120);
  final int rx0 = math.max(0, hx0 - margin), ry0 = math.max(0, hy0 - margin);
  final int rx1 = math.min(w - 1, hx1 + margin), ry1 = math.min(h - 1, hy1 + margin);
  final int rw = rx1 - rx0 + 1, rh = ry1 - ry0 + 1;
  final Uint8List rpx = Uint8List(rw * rh * 4);
  final Uint8List rhole = Uint8List(rw * rh);
  for (int y = 0; y < rh; y++) {
    final int src = ((ry0 + y) * w + rx0) * 4;
    rpx.setRange(y * rw * 4, (y + 1) * rw * 4, px, src);
    final int msrc = (ry0 + y) * w + rx0;
    rhole.setRange(y * rw, (y + 1) * rw, hole, msrc);
  }

  // Full-resolution Laplace fill from the real pixels touching the hole, plus
  // grain from the same narrow band.
  kLastFillLog = 'heal crop at $rx0,$ry0 size ${rw}x$rh hole '
      '${hx0 - rx0},${hy0 - ry0}-${hx1 - rx0},${hy1 - ry0} margin $margin';
  healFill(rpx, rw, rh, rhole, math.Random(11));

  final Uint8List filled = Uint8List.fromList(px);
  for (int y = 0; y < rh; y++) {
    for (int x = 0; x < rw; x++) {
      if (rhole[y * rw + x] == 0) continue;
      final int di = ((ry0 + y) * w + rx0 + x) * 4;
      final int si = (y * rw + x) * 4;
      filled[di] = rpx[si];
      filled[di + 1] = rpx[si + 1];
      filled[di + 2] = rpx[si + 2];
    }
  }

  // Feather inside the mask only, and never so wide that the fill stops being
  // opaque in the middle: a small blemish keeps a solid core and a few pixels
  // of ramp, so nothing under it shows through.
  final int holeThin = math.max(2, math.min(hx1 - hx0 + 1, hy1 - hy0 + 1));
  final int fr = math.max(1, math.min(feather, math.min(14, holeThin ~/ 4)));
  final Uint8List alpha = _featherAlpha(hole, w, h, fr);
  final Uint8List out = Uint8List.fromList(px);
  for (int i = 0; i < w * h; i++) {
    final int a = alpha[i];
    if (a == 0) continue;
    final int p4 = i * 4;
    out[p4] = ((filled[p4] * a) + (px[p4] * (255 - a))) ~/ 255;
    out[p4 + 1] = ((filled[p4 + 1] * a) + (px[p4 + 1] * (255 - a))) ~/ 255;
    out[p4 + 2] = ((filled[p4 + 2] * a) + (px[p4 + 2] * (255 - a))) ~/ 255;
  }

  // Hard clip: past the mask grown by the feather width the saved pixel is the
  // source pixel, whatever the fill did to its working crop.
  final Uint8List allow = dilateBin(hole, w, h, fr + 2);
  for (int i = 0; i < w * h; i++) {
    if (allow[i] != 0) continue;
    final int p4 = i * 4;
    out[p4] = px[p4];
    out[p4 + 1] = px[p4 + 1];
    out[p4 + 2] = px[p4 + 2];
    out[p4 + 3] = px[p4 + 3];
  }

  return out;
}

/* ------------------------------------------------------------------ */
/* Structure-first exemplar fill                                       */
/*                                                                     */
/* The plain patch vote fills by scan order, so nothing makes an edge   */
/* continue across the hole: a horizon dissolves into the colour most   */
/* common in the pool. This fills layer by layer instead, and inside a  */
/* layer it takes the pixel whose neighbourhood carries the strongest   */
/* structure first (confidence x isophote, Criminisi), copying a real   */
/* patch each time. Edges that run into the hole keep running.          */
/* ------------------------------------------------------------------ */

/// Fills [hole] in [px] (RGBA) from real patches, structure first.
void criminisiFill(
  Uint8List px,
  int w,
  int h,
  Uint8List hole, {
  int patch = 9,
  int candidates = 160,
  Uint8List? srcBad,
  Uint8List? localRef,
  math.Random? rng,
}) {
  final int n = w * h;
  final math.Random r = rng ?? math.Random(7);
  final Float32List img = Float32List(n * 3);
  for (int i = 0; i < n; i++) {
    img[i * 3] = px[i * 4].toDouble();
    img[i * 3 + 1] = px[i * 4 + 1].toDouble();
    img[i * 3 + 2] = px[i * 4 + 2].toDouble();
  }
  final Float32List conf = Float32List(n);
  final Uint8List known = Uint8List(n);
  int left = 0;
  int x0 = w, x1 = -1, y0 = h, y1 = -1;
  for (int i = 0; i < n; i++) {
    if (hole[i] != 0) {
      left++;
      final int x = i % w, y = i ~/ w;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    } else {
      known[i] = 1;
      conf[i] = 1;
    }
  }
  if (left == 0) return;
  final int rad = patch ~/ 2;
  double lum(int i) => 0.299 * img[i * 3] + 0.587 * img[i * 3 + 1] + 0.114 * img[i * 3 + 2];

  int guard = 0;
  while (left > 0 && guard++ < n) {
    // the current front: hole pixels that touch known pixels
    final List<int> front = <int>[];
    for (int y = y0; y <= y1; y++) {
      for (int x = x0; x <= x1; x++) {
        final int i = y * w + x;
        if (hole[i] == 0) continue;
        bool edge = false;
        for (int d = 0; d < 4 && !edge; d++) {
          final int xx = x + (d == 0 ? -1 : (d == 1 ? 1 : 0));
          final int yy = y + (d == 2 ? -1 : (d == 3 ? 1 : 0));
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          if (known[yy * w + xx] != 0) edge = true;
        }
        if (edge) front.add(i);
      }
    }
    if (front.isEmpty) break;

    // priority: confidence of the patch times the isophote strength here
    final List<double> pri = List<double>.filled(front.length, 0);
    for (int k = 0; k < front.length; k++) {
      final int i = front[k];
      final int x = i % w, y = i ~/ w;
      double cs = 0;
      int cn = 0;
      for (int dy = -rad; dy <= rad; dy++) {
        for (int dx = -rad; dx <= rad; dx++) {
          final int xx = x + dx, yy = y + dy;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          cs += conf[yy * w + xx];
          cn++;
        }
      }
      final double c = cn == 0 ? 0 : cs / cn;
      // gradient of the known surroundings
      final int xl = (x - 1).clamp(0, w - 1), xr = (x + 1).clamp(0, w - 1);
      final int yu = (y - 1).clamp(0, h - 1), yd = (y + 1).clamp(0, h - 1);
      final double gx = (lum(y * w + xr) - lum(y * w + xl)) * 0.5;
      final double gy = (lum(yd * w + x) - lum(yu * w + x)) * 0.5;
      final double g = math.sqrt(gx * gx + gy * gy);
      pri[k] = c * (g + 0.7);
    }
    final List<int> order = List<int>.generate(front.length, (int i) => i)
      ..sort((int a, int b) => pri[b].compareTo(pri[a]));

    for (final int k in order) {
      final int i = front[k];
      if (hole[i] == 0) continue;
      final int x = i % w, y = i ~/ w;
      // best real patch for this spot
      double best = double.infinity;
      int bestX = -1, bestY = -1;
      for (int strict = 1; strict >= 0 && bestX < 0; strict--) {
      for (int c = 0; c < candidates; c++) {
        // Sources come from the band around the hole, never from the object's
        // own neighbourhood (that repeats it) and never from far away (that
        // drags in structure from another part of the photo).
        final int sx;
        final int sy;
        final int spanH = math.max(1, y1 - y0), spanW = math.max(1, x1 - x0);
        final int gapMin = math.max(8, (math.max(spanH, spanW) * 0.6).round());
        final int gapMax = math.max(gapMin + 8, (math.max(spanH, spanW) * 2.5).round());
        final int side = r.nextInt(4);
        final int off = gapMin + r.nextInt(math.max(1, gapMax - gapMin));
        if (side < 2) {
          sx = (side == 0 ? x0 - off : x1 + off).clamp(rad, math.max(rad, w - 1 - rad));
          sy = (y0 - gapMin + r.nextInt(math.max(1, (y1 - y0) + 2 * gapMin)))
              .clamp(rad, math.max(rad, h - 1 - rad));
        } else {
          sy = (side == 2 ? y0 - off : y1 + off).clamp(rad, math.max(rad, h - 1 - rad));
          sx = (x0 - gapMin + r.nextInt(math.max(1, (x1 - x0) + 2 * gapMin)))
              .clamp(rad, math.max(rad, w - 1 - rad));
        }
        final int dcx = sx < x0 ? x0 - sx : (sx > x1 ? sx - x1 : 0);
        final int dcy = sy < y0 ? y0 - sy : (sy > y1 ? sy - y1 : 0);
        final int dOut = math.max(dcx, dcy);
        if (dOut > (math.max(spanH, spanW) * 1.6).round()) continue;
        bool usable = true;
        double cost = 0;
        // The place a patch is copied from has to look like the pixels this
        // spot will join. Without this the fill happily takes sky from above a
        // waterline to fill water, because the patch texture matched.
        if (localRef != null) {
          final int li = (y * w + x) * 4;
          final int si0 = sy * w + sx;
          if (li + 3 < localRef.length && localRef[li + 3] != 0) {
            final double dr = img[si0 * 3] - localRef[li];
            final double dg = img[si0 * 3 + 1] - localRef[li + 1];
            final double db = img[si0 * 3 + 2] - localRef[li + 2];
            // Capped so a tone match can never outrank real patch texture.
            final double d2 = (dr * dr + dg * dg + db * db) / 3;
            if (d2 > 2400) usable = false;
            cost += math.min(d2, 900) * patch * 0.6;
          }
        }
        for (int dy = -rad; dy <= rad && usable; dy++) {
          for (int dx = -rad; dx <= rad; dx++) {
            final int tx = x + dx, ty = y + dy;
            if (tx < 0 || ty < 0 || tx >= w || ty >= h) continue;
            final int ti = ty * w + tx;
            if (hole[ti] != 0) continue;
            final int sxx = sx + dx, syy = sy + dy;
            if (sxx < 0 || syy < 0 || sxx >= w || syy >= h) {
              usable = false;
              break;
            }
            final int si = syy * w + sxx;
            if (hole[si] != 0 || (strict == 1 && srcBad != null && srcBad[si] != 0)) {
              usable = false;
              break;
            }
            for (int ch = 0; ch < 3; ch++) {
              final double d = img[ti * 3 + ch] - img[si * 3 + ch];
              cost += d * d;
            }
          }
        }
        if (!usable) continue;
        if (cost < best) {
          best = cost;
          bestX = sx;
          bestY = sy;
        }
      }
      }
      if (bestX < 0) continue;
      double cs = 0;
      int cn = 0;
      for (int dy = -rad; dy <= rad; dy++) {
        for (int dx = -rad; dx <= rad; dx++) {
          final int tx = x + dx, ty = y + dy;
          if (tx < 0 || ty < 0 || tx >= w || ty >= h) continue;
          cs += conf[ty * w + tx];
          cn++;
        }
      }
      final double c = cn == 0 ? 0 : cs / cn;
      for (int dy = -rad; dy <= rad; dy++) {
        for (int dx = -rad; dx <= rad; dx++) {
          final int tx = x + dx, ty = y + dy;
          if (tx < 0 || ty < 0 || tx >= w || ty >= h) continue;
          final int ti = ty * w + tx;
          if (hole[ti] == 0) continue;
          final int si = (bestY + dy) * w + (bestX + dx);
          if (si < 0 || si >= n) continue;
          for (int ch = 0; ch < 3; ch++) {
            img[ti * 3 + ch] = img[si * 3 + ch];
          }
          hole[ti] = 0;
          known[ti] = 1;
          conf[ti] = c;
          left--;
        }
      }
    }
  }
  for (int i = 0; i < n; i++) {
    px[i * 4] = img[i * 3].round().clamp(0, 255);
    px[i * 4 + 1] = img[i * 3 + 1].round().clamp(0, 255);
    px[i * 4 + 2] = img[i * 3 + 2].round().clamp(0, 255);
  }
}
