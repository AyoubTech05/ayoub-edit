import 'dart:math' as math;
import 'dart:typed_data';

/// Square dilation of a 0/1 map by [r] pixels (separable running window).
Uint8List segDilate(Uint8List b, int w, int h, int r) {
  if (r <= 0) return b;
  final Uint8List t = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    final int row = y * w;
    final Int32List pre = Int32List(w + 1);
    for (int x = 0; x < w; x++) {
      pre[x + 1] = pre[x] + b[row + x];
    }
    for (int x = 0; x < w; x++) {
      final int lo = math.max(0, x - r), hi = math.min(w, x + r + 1);
      t[row + x] = pre[hi] - pre[lo] > 0 ? 1 : 0;
    }
  }
  final Uint8List o = Uint8List(w * h);
  final Int32List pre = Int32List(h + 1);
  for (int x = 0; x < w; x++) {
    for (int y = 0; y < h; y++) {
      pre[y + 1] = pre[y] + t[y * w + x];
    }
    for (int y = 0; y < h; y++) {
      final int lo = math.max(0, y - r), hi = math.min(h, y + r + 1);
      o[y * w + x] = pre[hi] - pre[lo] > 0 ? 1 : 0;
    }
  }
  return o;
}

/// Combines two person masks (both w*h, 0..1).
/// [crisp] is the sharp-edged one (selfie model): it is the base.
/// [broad] is the coarse one (model A): it adds (1) a whole person the crisp one missed,
/// and (2) confident pixels that touch the crisp subject (heads, hats, hands it dropped).
Float32List segMerge(Float32List crisp, Float32List broad, int w, int h) {
  final int n = w * h;
  final int long = math.max(w, h);
  final Float32List out = Float32List.fromList(crisp);
  // 1. broad regions with little overlap with the crisp subject
  final Int32List lab = Int32List(n)..fillRange(0, n, -1);
  final Int32List q = Int32List(n);
  final Uint8List extra = Uint8List(n);
  for (int i = 0; i < n; i++) {
    if (broad[i] <= 0.5 || lab[i] != -1) continue;
    int head = 0, tail = 0;
    q[tail++] = i;
    lab[i] = i;
    int inCrisp = 0;
    while (head < tail) {
      final int c = q[head++];
      if (crisp[c] > 0.5) inCrisp++;
      final int x = c % w, y = c ~/ w;
      if (x > 0 && lab[c - 1] == -1 && broad[c - 1] > 0.5) { lab[c - 1] = i; q[tail++] = c - 1; }
      if (x < w - 1 && lab[c + 1] == -1 && broad[c + 1] > 0.5) { lab[c + 1] = i; q[tail++] = c + 1; }
      if (y > 0 && lab[c - w] == -1 && broad[c - w] > 0.5) { lab[c - w] = i; q[tail++] = c - w; }
      if (y < h - 1 && lab[c + w] == -1 && broad[c + w] > 0.5) { lab[c + w] = i; q[tail++] = c + w; }
    }
    if (tail >= n * 0.01 && inCrisp / tail < 0.3) {
      for (int k = 0; k < tail; k++) {
        extra[q[k]] = 1;
      }
    }
  }
  final Uint8List ex = segDilate(extra, w, h, 3);
  for (int i = 0; i < n; i++) {
    if (ex[i] == 1) out[i] = math.max(out[i], broad[i]);
  }
  // 2. confident broad pixels next to the crisp subject
  final Uint8List core = Uint8List(n);
  for (int i = 0; i < n; i++) {
    core[i] = crisp[i] > 0.5 ? 1 : 0;
  }
  final Uint8List near = segDilate(core, w, h, math.max(3, (long * 0.03).round()));
  for (int i = 0; i < n; i++) {
    if (near[i] == 1 && broad[i] > 0.85) out[i] = math.max(out[i], broad[i]);
  }
  return out;
}

Uint8List _segBin(Float32List m) {
  final Uint8List b = Uint8List(m.length);
  for (int i = 0; i < m.length; i++) {
    b[i] = m[i] > 0.5 ? 1 : 0;
  }
  return b;
}

/// Second pass over the coarse model's weaker person pixels.
/// A region of model A at confidence 0.35 or more is added to [merged] only when it
/// looks like a solid body: at least 1.5% of the frame, filling at least 35% of its own
/// bounding box, and either confident on average or attached to the subject already
/// found. A detached region also has to be tall enough to be a person. Thin or noisy
/// patches never qualify, so a background with no person in it is left alone.
Float32List segBlobPass(Float32List merged, Float32List broad, int w, int h) {
  final int n = w * h;
  final double minArea = n * 0.015;
  final Int32List lab = Int32List(n)..fillRange(0, n, -1);
  final Int32List q = Int32List(n);
  final Uint8List cand = Uint8List(n);
  final Uint8List near =
      segDilate(_segBin(merged), w, h, math.max(3, (math.max(w, h) * 0.03).round()));
  for (int i = 0; i < n; i++) {
    if (broad[i] < 0.35 || lab[i] != -1) continue;
    int head2 = 0, tail = 0;
    q[tail++] = i;
    lab[i] = i;
    double sum = 0;
    int minX = w, maxX = -1, minY = h, maxY = -1;
    bool touches = false;
    while (head2 < tail) {
      final int c = q[head2++];
      sum += broad[c];
      if (near[c] == 1) touches = true;
      final int x = c % w, y = c ~/ w;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      if (x > 0 && lab[c - 1] == -1 && broad[c - 1] >= 0.35) { lab[c - 1] = i; q[tail++] = c - 1; }
      if (x < w - 1 && lab[c + 1] == -1 && broad[c + 1] >= 0.35) { lab[c + 1] = i; q[tail++] = c + 1; }
      if (y > 0 && lab[c - w] == -1 && broad[c - w] >= 0.35) { lab[c - w] = i; q[tail++] = c - w; }
      if (y < h - 1 && lab[c + w] == -1 && broad[c + w] >= 0.35) { lab[c + w] = i; q[tail++] = c + w; }
    }
    if (tail < minArea) continue;
    final int bw = maxX - minX + 1, bh = maxY - minY + 1;
    if (tail / (bw * bh) < 0.35) continue;
    final double mean = sum / tail;
    if (mean < 0.45 && !touches) continue;
    if (!touches && bh < h * 0.12) continue;
    for (int k = 0; k < tail; k++) {
      cand[q[k]] = 1;
    }
  }
  // Only what is not already subject, and only parts that stand up as a person:
  // at least 0.2% of the frame, taller than wide, and confident on average. That keeps
  // a missed walker while rejecting a boat hull or a wide patch of background.
  final Int32List alab = Int32List(n)..fillRange(0, n, -1);
  final Float32List out = Float32List.fromList(merged);
  for (int i = 0; i < n; i++) {
    if (cand[i] == 0 || merged[i] > 0.5 || alab[i] != -1) continue;
    int head2 = 0, tail = 0;
    q[tail++] = i;
    alab[i] = i;
    double sum = 0;
    int minX = w, maxX = -1, minY = h, maxY = -1;
    while (head2 < tail) {
      final int c = q[head2++];
      sum += broad[c];
      final int x = c % w, y = c ~/ w;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      if (x > 0 && alab[c - 1] == -1 && cand[c - 1] == 1 && merged[c - 1] <= 0.5) { alab[c - 1] = i; q[tail++] = c - 1; }
      if (x < w - 1 && alab[c + 1] == -1 && cand[c + 1] == 1 && merged[c + 1] <= 0.5) { alab[c + 1] = i; q[tail++] = c + 1; }
      if (y > 0 && alab[c - w] == -1 && cand[c - w] == 1 && merged[c - w] <= 0.5) { alab[c - w] = i; q[tail++] = c - w; }
      if (y < h - 1 && alab[c + w] == -1 && cand[c + w] == 1 && merged[c + w] <= 0.5) { alab[c + w] = i; q[tail++] = c + w; }
    }
    if (tail < n * 0.002) continue;
    final int bw = maxX - minX + 1, bh = maxY - minY + 1;
    if (bh < bw * 1.2) continue;
    if (sum / tail < 0.45) continue;
    for (int k = 0; k < tail; k++) {
      final int c = q[k];
      if (broad[c] > out[c]) out[c] = broad[c];
    }
  }
  return out;
}
