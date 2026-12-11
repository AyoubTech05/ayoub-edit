// The island filter's keep/drop rule is a single decision point
// (p8KeepRegion) over measured region numbers (p8MeasureRegions), so the
// rule can be set from the device's mask logs instead of taste. These pin the
// measurements, the current default rule, and the case that matters most:
// two people in frame, where both must survive.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

Float32List _rects(int w, int h, List<List<int>> rs, {double v = 1.0}) {
  final Float32List m = Float32List(w * h);
  for (final List<int> r in rs) {
    for (int y = r[1]; y <= r[3]; y++) {
      for (int x = r[0]; x <= r[2]; x++) {
        m[y * w + x] = v;
      }
    }
  }
  return m;
}

double _sum(Float32List m, int w, List<int> r) {
  double s = 0;
  for (int y = r[1]; y <= r[3]; y++) {
    for (int x = r[0]; x <= r[2]; x++) {
      s += m[y * w + x];
    }
  }
  return s;
}

void main() {
  test('regions are measured: area, share, box, frame and subject contact', () {
    const int w = 40, h = 40;
    final Float32List m = _rects(w, h, <List<int>>[
      <int>[0, 0, 9, 9], // 10x10 at the corner: touches the frame
      <int>[20, 20, 24, 24], // 5x5, apart from the subject
    ]);
    final List<P8MaskRegion> rs = p8MeasureRegions(m, w, h);
    expect(rs.length, 2);
    final P8MaskRegion big = rs[0], small = rs[1];
    expect(big.area, 100);
    expect(big.frameShare, closeTo(100 / 1600, 1e-9));
    expect(big.relLargest, 1.0);
    expect(big.touchesFrame, isTrue);
    expect(big.touchesSubjectBox, isTrue);
    expect(small.area, 25);
    expect(small.relLargest, closeTo(0.25, 1e-9));
    expect(<int>[small.minX, small.minY, small.maxX, small.maxY],
        <int>[20, 20, 24, 24]);
    expect(small.touchesFrame, isFalse);
    expect(small.touchesSubjectBox, isFalse);
  });

  test('the decision point: the default rule keeps at 10% of the largest', () {
    P8MaskRegion region(double rel) =>
        P8MaskRegion(0, 0, rel, 0, 0, 0, 0, false, false);
    expect(p8KeepRegion(region(1.0)), isTrue);
    expect(p8KeepRegion(region(0.10)), isTrue);
    expect(p8KeepRegion(region(0.09)), isFalse);
    expect(p8KeepRegion(region(0.09), keepFrac: 0.05), isTrue);
  });

  test('two people in frame: both survive the filter', () {
    const int w = 100, h = 60;
    const List<int> person1 = <int>[5, 10, 20, 50]; // 656 px
    const List<int> person2 = <int>[70, 15, 80, 45]; // 341 px, 0.52 of person1
    final Float32List m = _rects(w, h, <List<int>>[person1, person2]);
    final Float32List out = p8KeepIslands(m, w, h);
    expect(_sum(out, w, person1), 656);
    expect(_sum(out, w, person2), 341,
        reason: 'a second person must never be removed');
  });

  test('a tiny island is dropped, its faint fringe cleared, the subject kept', () {
    const int w = 100, h = 60;
    const List<int> person = <int>[5, 10, 20, 50];
    const List<int> island = <int>[80, 5, 82, 7]; // 9 px, ~1.4% of the person
    final Float32List m = _rects(w, h, <List<int>>[person, island]);
    m[6 * w + 83] = 0.1; // faint fringe hugging the island
    m[20 * w + 21] = 0.1; // faint fringe hugging the person
    final Float32List out = p8KeepIslands(m, w, h);
    expect(_sum(out, w, person), 656, reason: 'the subject is untouched');
    expect(_sum(out, w, island), 0, reason: 'the island is gone');
    expect(out[6 * w + 83], 0, reason: 'the island fringe goes with it');
    expect(out[20 * w + 21], closeTo(0.1, 1e-6), reason: 'the subject fringe stays');
  });

  test('a single region is returned untouched', () {
    const int w = 30, h = 30;
    final Float32List m = _rects(w, h, <List<int>>[
      <int>[5, 5, 20, 20],
    ]);
    final Float32List out = p8KeepIslands(m, w, h);
    for (int i = 0; i < w * h; i++) {
      expect(out[i], m[i]);
    }
  });
}
