import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/home.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/variants.dart';

void main() {
  testWidgets('home in Arabic on a small screen', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    appLang.value = Lang.ar;
    await tester.pumpWidget(MaterialApp(home: HomeScreen(variant: Variant.darkPro, onOpenDataset: (String f) {})));
    await tester.pump(const Duration(milliseconds: 300));
    final Iterable<Text> texts = tester.widgetList<Text>(find.byType(Text));
    final List<String> shown = texts.map((Text t) => t.data ?? '').where((String s) => s.isNotEmpty).toList();
    print('TEXTS: ${shown.take(30).join(' | ')}');
    final bool anyEnglish = shown.any((String s) => const <String>['Spot heal','Enhancer','Confetti','Polaroid','Split view','Skin smooth','Light Match','Relight','All tools','Try it','Spotlight','Photo looks','Creative editing','Sticker packs','Portrait touch-ups'].contains(s));
    print('ENGLISH LEFT: $anyEnglish');
    expect(tester.takeException(), isNull);
    appLang.value = Lang.en;
  });
}
