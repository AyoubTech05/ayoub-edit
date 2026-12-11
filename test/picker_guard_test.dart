import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/widgets.dart';

/// A pick must never wipe the work on the screen without a question.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<bool>> run(WidgetTester tester, bool dirty, {String? tap}) async {
    final List<bool> answers = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext c) => TextButton(
            onPressed: () async {
              answers.add(await askDiscardEdits(c, dirty: dirty, what: 'This cutout will be lost.'));
            },
            child: const Text('pick'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('pick'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    if (tap != null) {
      await tester.tap(find.text(tap));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    return answers;
  }

  testWidgets('dirty screen asks, and Keep editing keeps the work', (WidgetTester tester) async {
    final List<bool> a = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext c) => TextButton(
            onPressed: () async {
              a.add(await askDiscardEdits(c, dirty: true, what: 'This cutout will be lost.'));
            },
            child: const Text('pick'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('pick'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Replace this photo?'), findsOneWidget);
    expect(find.text('This cutout will be lost.'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(a.single, isFalse, reason: 'keep means the picker must not open');
  });

  testWidgets('dirty screen, Discard lets the new photo through', (WidgetTester tester) async {
    final List<bool> a = await run(tester, true, tap: 'Discard');
    expect(a.single, isTrue);
  });

  testWidgets('a clean screen asks nothing', (WidgetTester tester) async {
    final List<bool> a = await run(tester, false);
    expect(find.text('Replace this photo?'), findsNothing);
    expect(a.single, isTrue);
  });
}
