import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/main.dart';
import 'package:photoedit/datasets.dart';
import 'package:photoedit/models.dart';
import 'package:photoedit/widgets.dart';

/// Every collection tile must land somewhere that does something. The bug this
/// guards: DetailScreen had a catch-all page with a preview and no action, so a
/// tile could push a page and still be a dead tap.
///
/// One test per collection: a single loop over all of them ran past the test
/// cap, and a guard that cannot finish guards nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Kinds that are reference material on purpose: no tap, no ripple.
  const Set<String> referenceOnly = <String>{'categories', 'devices', 'banner'};

  for (final Dataset d in DATASETS) {
    testWidgets('tap guard: ${d.file}', (WidgetTester tester) async {
      appLang.value = Lang.ar;
      final List<ProtoItem> items = await tester.runAsync(
          () async => d.build(await loadJson(d.asset))) ?? <ProtoItem>[];
      if (items.isEmpty) {
        print('TAPGUARD ${d.file}: empty, nothing to check');
        return;
      }
      final String kind = items.first.kind;
      if (referenceOnly.contains(kind)) {
        print('TAPGUARD ${d.file} ($kind): reference only, no tap expected');
        expect(find.byType(TileCard), findsNothing);
        return;
      }
      await tester.pumpWidget(MaterialApp(locale: const Locale('ar'), home: FileScreen(d)));
      // A collection can render as a grid of cards or as a list of rows
      // (passport specs do), so the guard has to accept either.
      final Finder anyTile = find.byWidgetPredicate((Widget w) => w is TileCard || w is ListRow);
      for (int i = 0; i < 8 && anyTile.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      final Finder tile = anyTile.first;
      expect(tile.evaluate(), isNotEmpty, reason: '${d.file} rendered no tile');
      await tester.tap(tile, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final bool shell =
          find.byKey(const ValueKey<String>('detail-shell')).evaluate().isNotEmpty;
      print('TAPGUARD ${d.file} ($kind): ${shell ? 'DEAD, opens the shell' : 'opens a working screen'}');
      expect(shell, isFalse, reason: '${d.file} ($kind) opens the catch-all shell');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
