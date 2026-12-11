import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/variants.dart';
import 'package:photoedit/screens.dart';
import 'package:photoedit/quick_tools.dart';

/// Shell and navigation fixes. Each test names the defect it keeps fixed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final String editor = File('lib/parts/editor.dart').readAsStringSync();
  final String split = File('lib/parts/split_view.dart').readAsStringSync();

  test('save failure message is translated, not shown in English', () {
    expect(editor.contains("_say(kSaveFailMessage ??"), isFalse);
    expect(editor.contains("_say(tr(kSaveFailMessage ??"), isTrue);
    appLang.value = Lang.ar;
    expect(tr('Could not save the photo. Try again.'), isNot('Could not save the photo. Try again.'));
  });

  test('editor: a failed pick clears the old photo so it cannot be saved as the new one', () {
    final int i = editor.indexOf('} catch (_) {', editor.indexOf('Future<void> _load'));
    final String block = editor.substring(i, i + 900);
    expect(block.contains('_full = null;'), isTrue);
    expect(block.contains('_result = null;'), isTrue);
  });

  test('editor: a late pass for the old photo is dropped on reload', () {
    final int i = editor.indexOf('Future<void> _load');
    expect(editor.substring(i, i + 900).contains('_token++;'), isTrue);
  });

  test('editor: the style the user arrived with is rendered after load', () {
    expect(editor.contains('if (_selected > 0) _kick();'), isTrue);
  });

  test('editor: the tool bar and strip keep readable type and a real tap height', () {
    expect(editor.contains('fontSize: 9,'), isFalse);
    expect(editor.contains('Expanded(child: _photoArea(t))'), isTrue);
    expect(editor.contains('const Spacer()'), isFalse);
  });

  test('editor: start/end positioning so Arabic mirrors the overlays', () {
    expect(editor.contains('left: 10,'), isFalse);
    expect(editor.contains('right: 10,'), isFalse);
  });

  test('editor: a URL photo is handed to the tool it opens', () {
    expect(editor.contains('fetchBytes(_photo.url!)'), isTrue);
  });

  testWidgets('editor opens on a small phone without overflow', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(540, 960);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    appLang.value = Lang.ar;
    await tester.pumpWidget(const MaterialApp(
      home: EditorScreen(variant: Variant.darkPro, category: 'Analog'),
    ));
    for (int i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNull);
  });
}
