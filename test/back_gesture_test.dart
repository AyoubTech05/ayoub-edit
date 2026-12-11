import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/variants.dart';
import 'package:photoedit/widgets.dart';

/// A swipe that starts inside Android's 20 dp back zone must not move a slider,
/// and a back while the edit is unsaved must ask before leaving.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpSlider(WidgetTester tester, List<double> out) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(540, 960),
          devicePixelRatio: 1.0,
          viewPadding: EdgeInsets.only(top: 24, bottom: 16),
          systemGestureInsets: EdgeInsets.only(left: 20, right: 20),
        ),
        // the exact shape of the Filters strength row: 18 dp of screen padding
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: <Widget>[
                const Text('Strength'),
                Expanded(
                  child: StatefulBuilder(
                    builder: (BuildContext c, StateSetter s) {
                      return DragSlider(
                        value: out[0],
                        min: 0,
                        max: 1.15,
                        onChanged: (double v) => s(() => out[0] = v),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('a touch in the back-gesture zone does not drag the slider', (WidgetTester tester) async {
    final List<double> v = <double>[1.0];
    await pumpSlider(tester, v);
    final RenderBox box = tester.renderObject<RenderBox>(find.byType(DragSlider).first);
    final Offset tl = box.localToGlobal(Offset.zero);
    final double y = tl.dy + box.size.height / 2;
    final RenderBox sb = tester.renderObject<RenderBox>(find.byType(Slider).first);
    final double rightGap = 540 - (sb.localToGlobal(Offset.zero).dx + sb.size.width);
    expect(rightGap, greaterThanOrEqualTo(32.0),
        reason: 'the slider touch area must sit at least 32 dp clear of the edge');

    // 8 dp from the right edge: inside the 20 dp back zone, inside the row's
    // padding, and no longer part of the slider's touch area.
    await tester.dragFrom(Offset(540 - 8, y), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(v[0], 1.0, reason: 'a drag that starts in the back zone must not reach the slider');

    // the same drag further in, on the track, still works
    await tester.dragFrom(Offset(540 - 80, y), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(v[0], lessThan(1.0), reason: 'the slider itself must still respond away from the edge');
  });

  testWidgets('back with an unsaved edit asks first', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final GlobalKey<NavigatorState> nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: Scaffold(
        body: Builder(
          builder: (BuildContext c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
              builder: (_) => const EditorScreen(variant: Variant.darkPro, category: 'Analog'),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(EditorScreen), findsOneWidget);

    // pick a style: the strip tiles select on pointer down
    final Finder tiles = find.descendant(
        of: find.byType(ListView), matching: find.byType(GestureDetector));
    debugPrint('DBG tiles=${tiles.evaluate().length}');
    expect(tiles, findsWidgets);
    tester.widget<GestureDetector>(tiles.at(1)).onTapDown!(TapDownDetails());
    await tester.pump(const Duration(milliseconds: 150));

    // a back while the edit is unsaved
    nav.currentState!.maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    debugPrint('DBG dialog=${find.text('Leave without saving?').evaluate().length}');
    expect(find.text('Leave without saving?'), findsOneWidget,
        reason: 'a back with an unsaved edit must ask instead of discarding');
    expect(find.byType(EditorScreen), findsOneWidget, reason: 'the editor is still open');

    await tester.tap(find.text('Keep editing'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(EditorScreen), findsOneWidget, reason: 'keeping the edit keeps the screen');
    expect(find.text('Leave without saving?'), findsNothing);

    // and Leave really leaves
    nav.currentState!.maybePop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(EditorScreen), findsNothing, reason: 'Leave closes the editor');
  });
}
