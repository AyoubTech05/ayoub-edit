import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/quick_tools.dart';

/// The frame must show two different photos with a visible seam, and must not
/// ask about losing edits before the user has made any.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('split view: two different bundled photos and a seam',
      (WidgetTester tester) async {
    appLang.value = Lang.ar;
    await tester.pumpWidget(const MaterialApp(home: SplitViewScreen()));
    for (int i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    final Finder imgs = find.byType(Image);
    final List<int> sizes = <int>[];
    for (final Element e in imgs.evaluate()) {
      final Image w = e.widget as Image;
      final ImageProvider p = w.image;
      sizes.add(p is MemoryImage ? p.bytes.length : -1);
    }
    print('SPLIT images: ${sizes.join(", ")}');
    expect(sizes.length, greaterThanOrEqualTo(2), reason: 'two halves, two photos');
    expect(sizes[0] == sizes[1], isFalse, reason: 'the two halves must not be the same photo');
    // the seam is a plain Container between the halves
    final Finder seam = find.byWidgetPredicate((Widget w) =>
        w is Container && w.constraints != null && w.color != null);
    print('SPLIT seam containers: ${seam.evaluate().length}');
    expect(seam.evaluate(), isNotEmpty, reason: 'no visible seam between the halves');
    // no discard prompt on a fresh screen: nothing has changed yet
    expect(find.text('OK'), findsNothing);
  });
}
