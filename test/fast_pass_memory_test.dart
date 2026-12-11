import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The 12 MP fast save used to peak near 300 MB because every frame was copied
/// twice: once by Uint8List.fromList into the isolate argument and once by
/// compute on the way back. These guard the two changes that removed it.
void main() {
  final String enhancer = File('lib/parts/enhancer.dart').readAsStringSync();

  test('fast save moves its buffers instead of copying them', () {
    expect(enhancer.contains('Uint8List.fromList(src)'), isFalse);
    expect(enhancer.contains('TransferableTypedData.fromList'), isTrue);
    expect(enhancer.contains('_fastEnhanceJobMoved'), isTrue);
  });

  test('fast save drops the pixel buffer before the encode', () {
    final int i = enhancer.indexOf('ui.decodeImageFromPixels(out, dw, dh');
    expect(i, greaterThan(0));
    final String after = enhancer.substring(i, i + 260);
    expect(after.contains('out = Uint8List(0);'), isTrue);
    // and the buffer is no longer declared final, or that assignment cannot happen
    expect(enhancer.contains('final Uint8List out = moved.materialize()'), isFalse);
  });

  test('the moved job returns the same function as the plain job', () {
    expect(enhancer.contains('fastEnhanceRgba(src, args[1] as int, args[2] as int)'), isTrue);
  });
}
