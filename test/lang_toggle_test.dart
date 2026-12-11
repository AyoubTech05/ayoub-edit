import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/main.dart';

/// The device found this on b79: tapping عربي made the tool screens Arabic but
/// left the home screen in English, the pill still reading عربي, and the layout
/// unmirrored. A screenshot of the home screen alone cannot catch it, because
/// the strings were all translated; the subtree simply never rebuilt.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the language toggle changes the screen the user is looking at',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    appLang.value = Lang.en;

    await tester.pumpWidget(const ProtoApp());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('PHOTO EDITOR'), findsWidgets,
        reason: 'the app opens in English when the language is English');
    final BuildContext enCtx = tester.element(find.text('PHOTO EDITOR').first);
    expect(Directionality.of(enCtx), TextDirection.ltr);

    await tester.tap(find.text('عربي'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('محرر الصور'), findsWidgets,
        reason: 'the home heading must be Arabic after the tap');
    final BuildContext arCtx = tester.element(find.text('محرر الصور').first);
    expect(Directionality.of(arCtx), TextDirection.rtl,
        reason: 'the layout must mirror to right-to-left');
    expect(find.text('إنجليزي'), findsWidgets,
        reason: 'the pill must say what the next tap will do');

    appLang.value = Lang.en;
  });
}
