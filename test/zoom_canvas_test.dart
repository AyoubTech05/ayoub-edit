// Gesture behaviour of the painting canvas: one finger paints, two fingers
// zoom and cancel the stroke that was already going, double tap resets.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/zoom_canvas.dart';

void main() {
  testWidgets('one finger paints, two fingers zoom and drop the stroke',
      (WidgetTester tester) async {
    final List<String> log = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          height: 300,
          child: ZoomPaintCanvas(
            onStrokeStart: (Offset o) => log.add('start ${o.dx.round()},${o.dy.round()}'),
            onStrokePoint: (Offset o) => log.add('point ${o.dx.round()},${o.dy.round()}'),
            onStrokeCancel: () => log.add('cancel'),
            onStrokeEnd: () => log.add('end'),
            child: const ColoredBox(color: Colors.blue),
          ),
        ),
      ),
    ));

    // one finger: paints, never cancels
    final TestGesture g1 = await tester.startGesture(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 16));
    for (int i = 0; i < 6; i++) {
      await g1.moveBy(const Offset(8, 4));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g1.up();
    await tester.pumpAndSettle();
    // let the double-tap window close before the next gesture
    await tester.pump(const Duration(milliseconds: 500));
    expect(log.where((String s) => s.startsWith('point')).length, greaterThan(0));
    expect(log.contains('cancel'), isFalse);

    // two fingers: the stroke is dropped and the picture zooms
    log.clear();
    final TestGesture a = await tester.startGesture(const Offset(140, 150));
    await tester.pump(const Duration(milliseconds: 16));
    for (int i = 0; i < 4; i++) {
      await a.moveBy(const Offset(0, 6));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(log.where((String s) => s.startsWith('point')).isNotEmpty, isTrue);
    final TestGesture b = await tester.startGesture(const Offset(160, 150));
    await tester.pump(const Duration(milliseconds: 16));
    await a.moveBy(const Offset(-40, 0));
    await b.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(log.contains('cancel'), isTrue);
    final List<String> after = log.sublist(log.indexOf('cancel') + 1);
    expect(after.where((String s) => s.startsWith('point')).isEmpty, isTrue);
    final Transform t = tester.widget<Transform>(find.descendant(
        of: find.byType(ZoomPaintCanvas), matching: find.byType(Transform)).first);
    expect(t.transform.getMaxScaleOnAxis(), greaterThan(1.05));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();

    // double tap: back to the whole photo
    await tester.tapAt(const Offset(150, 150));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(const Offset(150, 150));
    await tester.pumpAndSettle();
    final Transform t2 = tester.widget<Transform>(find.descendant(
        of: find.byType(ZoomPaintCanvas), matching: find.byType(Transform)).first);
    expect(t2.transform.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
  });
}
