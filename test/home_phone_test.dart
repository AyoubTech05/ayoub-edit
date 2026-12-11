import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/home.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/variants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final String home = File('lib/home.dart').readAsStringSync();

  test('home: look names are drawn through effectText, the raw name opens the look', () {
    expect(home.contains('label: effectText(asString(m[\'label\']))'), isTrue);
    expect(home.contains('lookName('), isFalse);
    expect(home.contains('EffectScreen(name: asString(m[\'label\']))'), isTrue);
    appLang.value = Lang.en;
    expect(effectText('Anything'), 'Anything');
  });

  test('home: no tiny type or sub-44dp header controls', () {
    expect(RegExp(r'fontSize: ([1-9]|10),').hasMatch(home), isFalse);
    expect(home.contains('width: 34,'), isFalse);
    expect(home.contains('height: 34,'), isFalse);
  });

  test('home: tools grid is three across, not four 77dp cards', () {
    expect(home.contains('(c.maxWidth - gap * 3) / 4'), isFalse);
    expect(home.contains('minHeight: 104'), isTrue);
  });

  testWidgets('home opens at phone width in Arabic with no overflow, tool tiles >= 44dp',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2160); // 360x720 dp
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    appLang.value = Lang.ar;
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(variant: Variant.darkPro, onOpenDataset: (String f) {}),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    final Finder tile = find.text(tr('Confetti'));
    expect(tile, findsOneWidget);
    final Size s = tester.getSize(find.ancestor(of: tile, matching: find.byType(Container)).first);
    expect(s.height, greaterThanOrEqualTo(44));
    expect(s.width, greaterThanOrEqualTo(90));
  });
}
