import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// Source-level guards for three light-family defects whose behaviour needs a
/// mounted screen and a photo decode (confirm on device or emulator too).
void main() {
  test('light match: discard prompt text goes through tr()', () {
    final String s = File('lib/parts/light_match.dart').readAsStringSync();
    expect(RegExp(r"what:\s*'").hasMatch(s), isFalse);
  });

  test('light match: loading a new photo clears the old result and cancels its render', () {
    final String s = File('lib/parts/light_match.dart').readAsStringSync();
    final String load = s.substring(s.indexOf('Future<void> _load'), s.indexOf('void _schedule'));
    expect(load.contains('_shown = null'), isTrue);
    expect(load.contains('_gen++'), isTrue);
  });

  test('adjust: a render for the old photo cannot land on a newly picked one', () {
    final String s = File('lib/parts/adjust.dart').readAsStringSync();
    expect(s.contains('_photoGen++'), isTrue);
    expect(s.contains('pg != _photoGen'), isTrue);
  });

  test('tone: a preview for the old photo is dropped after a new pick', () {
    final String s = File('lib/parts/tone.dart').readAsStringSync();
    expect(s.contains('identical(src, _src)'), isTrue);
    // the look is measured inside the try, so a throw cannot leave _rendering stuck
    final String run = s.substring(s.indexOf('Future<void> _runPreview'), s.indexOf('_ToneLook _lookFor'));
    expect(run.indexOf('try {') < run.indexOf('_lookFor(src, w, h)'), isTrue);
  });
}
