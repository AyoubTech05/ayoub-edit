import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/main.dart';
import 'package:photoedit/datasets.dart';
import 'package:photoedit/models.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/widgets.dart';

/// A style tile must open the style editor, in Arabic, on the user's photo.
/// The bug he hit: the tile opened an info page with no action at all.
class _Count extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> r, Route<dynamic>? p) {
    pushes++;
    super.didPush(r, p);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no dropped look reaches the styles list', () async {
    final Dataset d = DATASETS.firstWhere((Dataset x) => x.file == 'styles.json');
    final List<ProtoItem> items = await d.build(await loadJson(d.asset));
    final List<String> names = items.map((ProtoItem i) => i.cap).toList();
    print('STYLES visible ${names.length}: ${names.join(", ")}');
    for (final String gone in aiStyleDroppedNames) {
      expect(names.contains(gone), isFalse, reason: '$gone must not be listed');
    }
    expect(names.length, greaterThan(0), reason: 'the list must not be emptied');
  });

  test('every listed style maps to its own recipe, not the fallback', () async {
    final Dataset d = DATASETS.firstWhere((Dataset x) => x.file == 'styles.json');
    final List<ProtoItem> items = await d.build(await loadJson(d.asset));
    final Set<String> keys = <String>{};
    for (final ProtoItem i in items) {
      final String k = aiStyleKey(i.cap);
      expect(k, isNot('paint'), reason: '${i.cap} fell through to the default look');
      keys.add(k);
    }
    print('STYLES keys ${keys.length} distinct of ${items.length}');
    expect(keys.length, items.length, reason: 'two styles must not share one look');
  });

  testWidgets('tapping the first style tile in Arabic opens the style editor',
      (WidgetTester tester) async {
    appLang.value = Lang.ar;
    final Dataset d = DATASETS.firstWhere((Dataset x) => x.file == 'styles.json');
    final _Count obs = _Count();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      navigatorObservers: <NavigatorObserver>[obs],
      home: FileScreen(d),
    ));
    // the list loads its JSON from the bundle: let real async work finish
    for (int i = 0; i < 20 && find.byType(TileCard).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    print('STYLES tiles=${find.byType(TileCard).evaluate().length}');
    final Finder tile = find.byType(TileCard).first;
    expect(tile, findsOneWidget, reason: 'the styles list must render a tile');
    await tester.tap(tile, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final int shells = find.byType(LookScreen).evaluate().length;
    print('STYLES after tap: detail=${find.byType(DetailScreen).evaluate().length} '
        'aistyle=${find.byType(AiStyleScreen).evaluate().length} '
        'texts=${find.byType(Text).evaluate().length}');
    print('STYLES tap pushes=${obs.pushes} lookScreens=$shells');
    expect(obs.pushes, greaterThan(0), reason: 'the tap must push a screen');
    expect(shells, 1, reason: 'the pushed screen must be the style editor, not the info shell');
  });
}
