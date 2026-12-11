// Selective edit: one filter decides which strokes and points count, used by
// both the preview and the save. Before, the preview kept out-of-frame points
// the save dropped and never clamped centres, so the two could draw different
// masks at the frame edge.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('out-of-frame points are dropped, the rest of the stroke stays', () {
    final SelectiveKept k = selectiveKeptStrokes(
      <List<Offset>>[
        <Offset>[const Offset(0.5, 0.5), const Offset(1.5, 0.5), const Offset(0.6, 0.5)],
      ],
      <double>[0.1],
      <String>['s'],
      's',
    );
    expect(k.strokes.length, 1);
    expect(k.strokes.single.length, 2);
    expect(k.keptPts, 2);
    expect(k.droppedPts, 1);
    expect(k.rfUsed, 0.1);
  });

  test('a stroke painted on another photo is dropped whole', () {
    final SelectiveKept k = selectiveKeptStrokes(
      <List<Offset>>[
        <Offset>[const Offset(0.5, 0.5)],
        <Offset>[const Offset(0.4, 0.4)],
      ],
      <double>[0.1, 0.2],
      <String>['old', 'new'],
      'new',
    );
    expect(k.foreign, 1);
    expect(k.strokes.length, 1);
    expect(k.strokes.single.single, const Offset(0.4, 0.4));
    expect(k.rfUsed, 0.2);
  });

  test('a stroke fully out of frame does not set the brush', () {
    final SelectiveKept k = selectiveKeptStrokes(
      <List<Offset>>[
        <Offset>[const Offset(1.5, 0.5), const Offset(1.6, 0.5)],
      ],
      <double>[0.4],
      <String>['s'],
      's',
    );
    expect(k.strokes, isEmpty);
    expect(k.rfUsed, 0,
        reason: 'a stroke nothing survives of must not widen the feather');
  });

  test('the mask path clamps near-edge centres into the frame', () {
    final SelectiveKept k = selectiveKeptStrokes(
      <List<Offset>>[
        <Offset>[const Offset(1.01, 0.5)],
      ],
      <double>[0.1],
      <String>['s'],
      's',
    );
    final Path p = selectiveMaskPath(k, 100, 200);
    // short side is 100, so the radius is 10 px and the centre clamps to x=100
    expect(p.contains(const Offset(99, 100)), isTrue);
    expect(p.contains(const Offset(50, 100)), isFalse);
  });
}
