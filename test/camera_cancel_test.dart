import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photoedit/home.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';
import 'package:photoedit/variants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cancelling the camera does not open a second picker',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1233, 2673); // 411x891 dp, a common phone
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    appLang.value = Lang.en;

    final List<ImageSource> calls = <ImageSource>[];
    // The user cancels: nothing comes back from the camera.
    kPickImage = (ImageSource s) async {
      calls.add(s);
      return null;
    };
    addTearDown(() => kPickImage = (ImageSource s) => ImagePicker().pickImage(source: s));

    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(variant: Variant.darkPro, onOpenDataset: (String f) {}),
    ));
    await tester.pumpAndSettle();

    final Finder camera = find.byIcon(Icons.photo_camera_outlined);
    // The home screen is a lazy ListView; the camera row sits below the fold at
    // phone width, so it has to be scrolled into existence before it can be tapped.
    await tester.dragUntilVisible(
        camera, find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(camera, findsOneWidget);
    // runAsync lets the handler's real futures (the permission check) finish;
    // pumpAndSettle alone only drains frames.
    await tester.runAsync(() async {
      await tester.tap(camera);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(calls, <ImageSource>[ImageSource.camera],
        reason: 'a cancelled camera must not fall through to the gallery picker');
    expect(kLastPickCase, PickCase.cancelled);
  });

  test('the fall-through only exists for a camera that could not launch', () {
    final String home = File('lib/home.dart').readAsStringSync();
    expect(home.contains('p ??= await pickPhoto();'), isFalse);
    expect(home.contains('kLastPickCase == PickCase.pluginError'), isTrue);
  });
}
