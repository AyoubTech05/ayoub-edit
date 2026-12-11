import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/variants.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/home.dart';
import 'package:photoedit/services.dart';

/// Walks what the screen actually renders, in Arabic, and lists every visible string that still
/// has a Latin letter in it. This is a behaviour check, not a grep: it reads the built Text widgets.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> dump(WidgetTester tester, String name, Widget Function() make) async {
    appLang.value = Lang.ar;
    final List<String> bad = <String>[];
    String err = '';
    try {
      await tester.pumpWidget(MaterialApp(locale: const Locale('ar'), home: make()));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      for (final Element e in find.byType(Text).evaluate()) {
        final Text t = e.widget as Text;
        final String? s = t.data ?? t.textSpan?.toPlainText();
        if (s != null && s.trim().isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(s)) bad.add(s.trim());
      }
    } catch (e) {
      err = 'THREW $e';
    }
    print('ARSCREEN $name latin=${bad.length} $err ${bad.join(" | ")}');
    if (name == 'Home') {
      // The language button now says إنجليزي in Arabic, so the home screen has
      // no Latin text at all, not even the language code.
      expect(bad, <String>[], reason: 'Home: $name');
    } else if (name == 'FiltersEditor') {
      // Filter names come from the filter data file and are not translated (open naming question).
      final List<String> rest = bad.where((String x) => !RegExp(r'^Analog \d+$').hasMatch(x)).toList();
      expect(rest, <String>[], reason: 'Filters editor: only data filter names may stay Latin');
    } else {
      expect(bad, <String>[], reason: 'Arabic screen $name still shows Latin text');
    }
  }

  final Variant v = Variant.values.first;

  testWidgets('arabic screens have no latin text', (WidgetTester tester) async {
    await dump(tester, 'Adjust', () => AdjustmentsScreen(variant: v));
    await dump(tester, 'Cutout', () => SegToolScreen(variant: v));
    await dump(tester, 'Enhancer', () => EnhancerScreen(variant: v));
    await dump(tester, 'AiSky', () => AiSkyScreen(variant: v));
    await dump(tester, 'Polaroid', () => PolaroidScreen(variant: v));
    await dump(tester, 'Text', () => TextScreen(variant: v));
    await dump(tester, 'Crop', () => CropScreen(variant: v));
    await dump(tester, 'Selective', () => SelectiveScreen(variant: v));
    await dump(tester, 'Relight', () => RelightScreen(variant: v));
    await dump(tester, 'LightMatch', () => LightMatchScreen(variant: v));
    await dump(tester, 'Stickers', () => StickersScreen(variant: v));
    await dump(tester, 'FiltersEditor', () => EditorScreen(variant: v, category: 'Filters'));
    await dump(tester, 'Home', () => HomeScreen(variant: v, onOpenDataset: (String f) {}));
    await dump(tester, 'AllServices', () => ServicesScreen(variant: v, onOpenDataset: (String f) {}));
  });
}
