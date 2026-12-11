import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/variants.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/services.dart';
import 'package:photoedit/features.dart';

/// A tile must open its tool in Arabic too. The label is translated, so a tap that
/// branched on the label would fall through and close the sheet with nothing shown.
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

  test('tile keys stay English while the label is translated', () {
    appLang.value = Lang.ar;
    for (final ServiceSection s in kServiceSections) {
      for (final Service it in s.items) {
        expect(RegExp(r'[A-Za-z]').hasMatch(it.key), isTrue, reason: 'key must be the English name');
        expect(it.label, tr(it.key));
      }
    }
    for (final FeatureSpec f in <FeatureSpec>[...kBigFeatures, ...kSmallFeatures]) {
      expect(RegExp(r'[A-Za-z]').hasMatch(f.key), isTrue);
      expect(f.label, tr(f.key));
    }
  });

  testWidgets('tapping the first service tile in Arabic opens something', (WidgetTester tester) async {
    appLang.value = Lang.ar;
    final _Count obs = _Count();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      navigatorObservers: <NavigatorObserver>[obs],
      home: ServicesScreen(variant: Variant.values.first, onOpenDataset: (String f) {}),
    ));
    await tester.pump(const Duration(milliseconds: 60));
    final Finder first = find.byType(InkWell).first;
    expect(first, findsOneWidget);
    await tester.tap(first, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    print('ARTAP pushes=${obs.pushes} dialogs=${find.byType(AlertDialog).evaluate().length}');
    expect(obs.pushes + find.byType(AlertDialog).evaluate().length, greaterThan(0),
        reason: 'the tap must reach the tool, not fall through to the default');
  });
}
