// Masking screens: every user-facing string must reach the screen through
// tr(), so the Arabic build never shows English. The busy button on the
// Cutout/Blur screen showed a raw 'Working...' because it sat outside tr().
//
// A literal is user-facing prose when it contains a space; it is translated
// when it is wrapped in tr()/trf() itself, or handed to a helper that
// translates inside (ToolScaffold's subtitle, askDiscardEdits' what).
// debugPrint output is diagnostics, not prose.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no user-facing prose bypasses tr() in the masking screens', () {
    final RegExp lit = RegExp(r"'((?:[^'\\]|\\.)*)'");
    const List<String> translatedBy = <String>[
      'tr(',
      'trf(',
      'debugPrint',
      'print(',
      'what:', // askDiscardEdits and ToolScaffold translate this one inside
      'subtitle:', // ToolScaffold translates this one inside
      'StateError(', // exception text, never shown
    ];
    final List<String> bare = <String>[];
    for (final String path in <String>[
      'lib/parts/segmentation.dart',
      'lib/parts/selective.dart',
    ]) {
      // strip comments first: apostrophes in prose comments would otherwise
      // pair up and look like string literals
      String src = File(path).readAsStringSync();
      src = src.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ');
      src = src.split('\n').map((String line) {
        final int i = line.indexOf('//');
        return i >= 0 ? line.substring(0, i) : line;
      }).join('\n');
      for (final RegExpMatch m in lit.allMatches(src)) {
        final String s = m.group(1)!;
        // prose: a phrase, or a sentence/ellipsis ending like 'Working...'
        final bool prose = s.contains(' ') ||
            s.endsWith('.') ||
            s.endsWith('!') ||
            s.endsWith('?');
        if (!prose || s.contains(r'${')) continue;
        if (!RegExp(r'^[A-Za-z]').hasMatch(s)) continue;
        final int from = m.start - 40 < 0 ? 0 : m.start - 40;
        final String before = src.substring(from, m.start);
        // a literal continuing the previous one inherits its context
        if (before.trimRight().endsWith("'")) continue;
        if (translatedBy.any(before.contains)) continue;
        bare.add('"$s"   ($path)');
      }
    }
    for (final String b in bare) {
      print('BARE $b');
    }
    expect(bare, isEmpty,
        reason: 'these strings bypass tr() and stay English in the Arabic build');
  });

  test('the busy label has an Arabic entry', () {
    appLang.value = Lang.ar;
    expect(tr('Working...'), isNot('Working...'));
  });
}
