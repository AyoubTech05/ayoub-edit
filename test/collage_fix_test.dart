import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/parts/collage.dart';
import 'package:photoedit/tools.dart' show partsText;

bool _latin(String s) => RegExp(r'[A-Za-z]').hasMatch(s);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decode size follows the cells of the layout, not the six-cell list', () {
    // the old code read the length of the fixed six-cell list, so every layout decoded at 1800 px
    expect(collageDecodeCap(2), 3000, reason: 'a 2-cell collage is saved 2000 px across a cell');
    expect(collageDecodeCap(3), 2400);
    expect(collageDecodeCap(5), 2400);
    expect(collageDecodeCap(6), 1800);
    expect(collageDecodeCap(2), greaterThanOrEqualTo(2000));
  });

  test('filling a cell never asks to throw the whole collage away', () {
    for (final bool undo in <bool>[false, true]) {
      for (final bool has in <bool>[false, true]) {
        expect(collageNeedsDiscardPrompt(undoNotEmpty: undo, cellHasPhoto: has), false);
      }
    }
  });

  test('every Collage string reads in Arabic with no Latin letters, and in English with no Arabic', () {
    final List<String> bad = <String>[];
    appLang.value = Lang.ar;
    for (final String s in kCollageStrings) {
      final String a = partsText(s, <Object>[3]);
      if (_latin(a)) bad.add('AR: $s -> $a');
    }
    appLang.value = Lang.en;
    for (final String s in kCollageStrings) {
      if (RegExp(r'[\u0600-\u06FF]').hasMatch(partsText(s))) bad.add('EN: $s');
    }
    appLang.value = Lang.ar;
    expect(bad, isEmpty);
  });
}
