// Selective edit: the decoded ui.Image objects (_img, _exact) were never
// disposed, so every exact preview render and every photo pick leaked native
// image memory. The Cutout screen disposes its own preview image; this guards
// the same discipline here. (The memory win itself shows on a device; this
// test keeps the dispose calls from silently going away.)
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decoded images are disposed', () {
    final String src = File('lib/parts/selective.dart').readAsStringSync();
    expect(src.contains('void dispose()'), isTrue,
        reason: 'the screen must release its images when it closes');
    expect(RegExp(r'_img\?\.dispose\(\)').hasMatch(src), isTrue);
    expect(RegExp(r'_exact\?\.dispose\(\)').hasMatch(src), isTrue);
  });
}
