import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/services.dart';

/// A string that reaches the screen through tr() must have an Arabic entry.
/// Without this, tr() returns the English and Arabic users get English.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Names that are the same in both languages on purpose.
  const Set<String> sameInBoth = <String>{
    'PhotoStudio',
    'Instagram',
    'Facebook',
    'TikTok',
    'WhatsApp',
    'AI',
    'PNG',
    'JPEG',
    'EN',
  };

  test('every tr() literal in lib has an Arabic entry', () {
    appLang.value = Lang.ar;
    final RegExp re = RegExp(r"\btr\('((?:[^'\\]|\\.)*)'\)|\btrf\('((?:[^'\\]|\\.)*)'");
    final Set<String> seen = <String>{};
    final List<String> missing = <String>[];
    for (final FileSystemEntity e
        in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final String src = e.readAsStringSync();
      for (final RegExpMatch m in re.allMatches(src)) {
        // the source text carries \n as two characters; the string it means has
        // a real newline, so unescape before looking it up
        final String raw = m.group(1) ?? m.group(2) ?? '';
        final String k = raw.replaceAll('\\n', '\n').replaceAll("\\'", "'");
        if (k.isEmpty || !seen.add(k)) continue;
        if (sameInBoth.contains(k)) continue;
        if (tr(k) == k) missing.add('$k   (${e.path})');
      }
    }
    print('I18N literals checked ${seen.length}, missing ${missing.length}');
    for (final String m in missing) {
      print('  MISSING $m');
    }
    expect(missing, isEmpty, reason: 'Arabic entries are missing for the keys above');
  });

  test('every service and section label is translated', () {
    appLang.value = Lang.ar;
    final List<String> bad = <String>[];
    for (final ServiceSection s in kServiceSections) {
      if (tr(s.key) == s.key && !sameInBoth.contains(s.key)) bad.add('section ${s.key}');
      for (final Service it in s.items) {
        if (tr(it.key) == it.key && !sameInBoth.contains(it.key)) bad.add('service ${it.key}');
      }
    }
    print('I18N services checked, missing ${bad.length}');
    for (final String b in bad) {
      print('  MISSING $b');
    }
    expect(bad, isEmpty);
  });
}
