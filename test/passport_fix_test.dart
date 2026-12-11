import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';

const Map<String, dynamic> _row = <String, dynamic>{
  'country': 'Egypt',
  'document_type': 'Passport',
  'width': 35,
  'height': 45,
  'unit': 'mm',
  'background': 'white',
  'head_height_min': 32,
  'head_height_max': 36,
  'eye_position_min': 25,
  'eye_position_max': 30,
  'print_finish': 'glossy/matte',
  'purpose': 'print',
  'json_data': <String, dynamic>{'dpi': 300},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('requirement lines are English in English and Arabic in Arabic, from one parsed row', () {
    appLang.value = Lang.en;
    final List<String> en = passportRequirementLines(_row);
    expect(en, <String>[
      'Size: 35 x 45 mm',
      'Background: White',
      'Head: 32 to 36 mm, chin to top of hair',
      'Eyes: 25 to 30 mm up from the bottom edge',
      'Print: Glossy or matte',
    ]);
    appLang.value = Lang.ar;
    final List<String> ar = passportRequirementLines(_row);
    expect(ar.length, en.length);
    for (final String l in ar) {
      expect(RegExp(r'[A-Za-z]').hasMatch(l), false, reason: 'Latin letters in the Arabic line: $l');
    }
    expect(passportSizeText(_row), contains('مم'));
  });

  test('every Passport string reads in Arabic with no Latin letters, and in English with no Arabic', () {
    final List<String> bad = <String>[];
    appLang.value = Lang.ar;
    for (final String s in kPassportStrings) {
      if (RegExp(r'[A-Za-z]').hasMatch(partsText(s))) bad.add('AR: $s');
    }
    appLang.value = Lang.en;
    for (final String s in kPassportStrings) {
      if (RegExp(r'[\u0600-\u06FF]').hasMatch(partsText(s))) bad.add('EN: $s');
    }
    appLang.value = Lang.ar;
    expect(bad, isEmpty);
  });

  test('an untouched photo starts with the head on the guide, never leaving the photo', () {
    const double iw = 3000, ih = 4000, aspect = 35 / 45;
    final double h = iw / aspect; // window height at 1x (the photo is narrower than the window ratio)
    // head top at y 400, guide wants it 10 % of the window below the top edge
    final (double, double) f = passportAutoFrame(iw, ih, aspect, 400, 1500, 0.10);
    final double top = f.$2 * ih - h / 2;
    expect((400 - top) / h, closeTo(0.10, 1e-6), reason: 'head top must sit on the guide');
    expect(f.$1, closeTo(0.5, 1e-9));
    // a head too low to reach the guide: the window stops at the photo edge
    final (double, double) g = passportAutoFrame(iw, ih, aspect, 3000, 1500, 0.10);
    expect(g.$2 * ih + h / 2, lessThanOrEqualTo(ih + 1e-6));
    expect(g.$2 * ih - h / 2, greaterThanOrEqualTo(-1e-6));
    // head off to the side: window follows it but stays inside
    final (double, double) s = passportAutoFrame(4000, 3000, aspect, 300, 3900, 0.1);
    expect(s.$1 * 4000 + (3000 * aspect) / 2, lessThanOrEqualTo(4000 + 1e-6));
  });
}
