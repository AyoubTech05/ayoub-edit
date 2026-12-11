import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/quick_tools.dart';

/// The preset chips on the tone tools (Gentle, Natural, Night, Soft, Balanced,
/// Strong, Light, Medium) were drawn from the English key with no translation.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const List<String> keys = <String>[
    'Gentle', 'Natural', 'Night', 'Soft', 'Balanced', 'Strong', 'Light', 'Medium',
  ];
  test('every tone preset chip reads in Arabic and stays English in English', () {
    appLang.value = Lang.ar;
    for (final String k in keys) {
      final String t = tonePresetLabel(k);
      expect(t, isNot(k), reason: k);
      expect(RegExp(r'[A-Za-z]').hasMatch(t), isFalse, reason: '$k -> $t');
    }
    appLang.value = Lang.en;
    for (final String k in keys) {
      expect(tonePresetLabel(k), k);
    }
  });

  test('the preset keys in tone.dart are all covered', () {
    final String src = File('lib/parts/tone.dart').readAsStringSync();
    final Set<String> used = RegExp(r"MapEntry<String, _ToneParams>\('(\w+)'")
        .allMatches(src).map((RegExpMatch m) => m.group(1)!).toSet();
    expect(used.difference(keys.toSet()), isEmpty);
  });
}
