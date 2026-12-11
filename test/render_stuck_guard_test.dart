import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The preview must never stay locked. In effect.dart a render that throws
/// used to leave _rendering true, so every later render only marked dirty and
/// returned and the preview stopped updating for the life of the screen.
void main() {
  final String effect = File('lib/parts/effect.dart').readAsStringSync();
  final String filters = File('lib/parts/filters.dart').readAsStringSync();

  test('effect: the render flag is cleared in a finally, not on the happy path only', () {
    final int i = effect.indexOf('Future<void> _renderImpl');
    final String body = effect.substring(i, i + 900);
    expect(body.contains('try {'), isTrue);
    expect(body.contains('} finally {'), isTrue);
    final int f = body.indexOf('} finally {');
    expect(body.substring(f, f + 200).contains('_rendering = false;'), isTrue);
  });

  test('filters: the decoded table image is disposed on every path', () {
    final int i = filters.indexOf('Future<Uint8List?> loadFilterTable');
    final String body = filters.substring(i, i + 900);
    expect(body.contains('} finally {'), isTrue);
    final int f = body.indexOf('} finally {');
    expect(body.substring(f, f + 200).contains('dispose()'), isTrue);
  });
}
