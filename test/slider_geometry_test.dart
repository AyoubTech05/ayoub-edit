import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/variants.dart';
import 'package:photoedit/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> measure(WidgetTester tester, Size size, double dpr, String tag) async {
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          devicePixelRatio: dpr,
          // a phone with gesture navigation: 20 dp back zones on both edges
          viewPadding: const EdgeInsets.only(top: 24, bottom: 16),
          systemGestureInsets: const EdgeInsets.only(left: 20, right: 20),
        ),
        child: const EditorScreen(variant: Variant.darkPro, category: 'Analog'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    final Finder f = find.byType(DragSlider);
    expect(f, findsWidgets, reason: 'the strength slider must be on screen');
    final RenderBox box = tester.renderObject<RenderBox>(f.first);
    final Offset tl = box.localToGlobal(Offset.zero);
    final Rect r = Rect.fromLTWH(tl.dx, tl.dy, box.size.width, box.size.height);

    final RenderBox slider = tester.renderObject<RenderBox>(find.byType(Slider).first);
    final Offset stl = slider.localToGlobal(Offset.zero);
    final Rect sr = Rect.fromLTWH(stl.dx, stl.dy, slider.size.width, slider.size.height);

    String d(double v) => v.toStringAsFixed(1);
    debugPrint('geo $tag screen=${d(size.width)}x${d(size.height)} dpr=$dpr');
    debugPrint('geo $tag dragslider hit box left=${d(r.left)} right=${d(r.right)} '
        'edge-gap-left=${d(r.left)} edge-gap-right=${d(size.width - r.right)} dp '
        'width=${d(r.width)}');
    debugPrint('geo $tag slider box left=${d(sr.left)} right=${d(sr.right)} '
        'edge-gap-right=${d(size.width - sr.right)} width=${d(sr.width)}');
    // The painted track sits inside the box by the thumb radius on each side.
    debugPrint('geo $tag track gap right ~= ${d(size.width - sr.right + 10)} dp (thumb radius 10 dp inside the box)');
  }

  testWidgets('Filters strength slider geometry on a phone', (WidgetTester tester) async {
    await measure(tester, const Size(270, 480), 2.0, 'device270dp');
    await measure(tester, const Size(393, 852), 2.75, 'phone393');
    await measure(tester, const Size(360, 780), 3.0, 'phone360');
  });
}
