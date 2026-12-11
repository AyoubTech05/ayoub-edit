import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/screens.dart';

void main() {
  test('strength 0 returns the photo byte for byte', () {
    final Uint8List table = Uint8List(512 * 512 * 4);
    for (int i = 0; i < table.length; i += 4) {
      table[i] = 255 - (i ~/ 4 % 256);
      table[i + 1] = (i ~/ 4) % 256;
      table[i + 2] = (i ~/ 7) % 256;
      table[i + 3] = 255;
    }
    final Uint8List src = Uint8List(64 * 64 * 4);
    for (int i = 0; i < src.length; i += 4) {
      src[i] = (i * 7) % 256;
      src[i + 1] = (i * 3) % 256;
      src[i + 2] = (i * 5) % 256;
      src[i + 3] = 255;
    }
    final Uint8List out = applyFilterPixelsSync(src, table, 0.0, grade: photoGrade(src, table));
    expect(out, equals(src));
    expect(identical(out, src), isFalse);
  });
}
