import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/services.dart';

/// One guard per Enhancer defect, so none of them comes back silently.
void main() {
  final String src = File('lib/parts/enhancer.dart').readAsStringSync();

  test('the fallback line under the preview is translated, never a bare English literal', () {
    expect(src.contains("'Enhancement runs in the Android app"), isFalse);
    expect(src.contains("'Enhancement could not start on this device.',\n            style"), isFalse);
    appLang.value = Lang.ar;
    expect(tr('Enhancement could not start on this device.'),
        isNot('Enhancement could not start on this device.'));
  });

  test('a new enhance or a new pick clears the previous save time', () {
    final int enh = src.indexOf('Future<void> _enhance()');
    final int probe = src.indexOf('Future<void> _probeTile()');
    expect(src.substring(enh, probe).contains('_elapsedMs = null'), isTrue);
    expect(RegExp(r'_autoStarted = false;\s*_elapsedMs = null;').hasMatch(src), isTrue);
  });

  test('a fresh result is not marked saved', () {
    final int enh = src.indexOf('Future<void> _enhance()');
    final int probe = src.indexOf('Future<void> _probeTile()');
    expect(src.substring(enh, probe).contains('_saved = false'), isTrue);
  });

  test('the fast save decodes at the planned size, not the full huge frame', () {
    final int f = src.indexOf('Future<Uint8List> _runFastPass');
    final int e = src.indexOf('Future<Uint8List?> _enhanceAtCap');
    expect(RegExp(r'capSide == 0\) \{[^}]*tw = srcW;[^}]*th = srcH;').hasMatch(src.substring(f, e)), isTrue);
  });

  test('decoded frames and the resampled image are released', () {
    final int e = src.indexOf('Future<Uint8List?> _enhanceAtCap');
    final int d = src.indexOf('Future<Uint8List> _detailBack');
    final String body = src.substring(e, d);
    expect('fi.image.dispose()'.allMatches(body).length, 1);
    expect(body.contains('img.dispose()'), isTrue);
  });
}
