import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/services.dart';

/// The Arabic build shows no Latin letters outside digits and units, and the
/// English build shows no Arabic letters. Checked on the real labels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  bool hasLatin(String s) => RegExp(r'[A-Za-z]').hasMatch(s);
  bool hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

  test('service and section labels in both languages', () {
    final List<String> problems = <String>[];

    appLang.value = Lang.ar;
    for (final ServiceSection s in kServiceSections) {
      if (hasLatin(s.title)) problems.add('AR section latin: ${s.title}');
      for (final Service it in s.items) {
        if (hasLatin(it.label)) problems.add('AR service latin: ${it.key} -> ${it.label}');
      }
    }

    appLang.value = Lang.en;
    for (final ServiceSection s in kServiceSections) {
      if (hasArabic(s.title)) problems.add('EN section arabic: ${s.title}');
      for (final Service it in s.items) {
        if (hasArabic(it.label)) problems.add('EN service arabic: ${it.key} -> ${it.label}');
      }
    }
    appLang.value = Lang.ar;

    print('I18N labels checked, problems ${problems.length}');
    for (final String p in problems) {
      print('  $p');
    }
    expect(problems, isEmpty);
  });
}
