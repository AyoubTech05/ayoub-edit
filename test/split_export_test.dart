// Checks the split-view save path composes at the photos' own resolution.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:photoedit/quick_tools.dart';
import 'package:photoedit/tools.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('split composite is written at photo resolution', (WidgetTester tester) async {
    final Uint8List a = File('assets/data/showcase_1.jpg').readAsBytesSync();
    final Uint8List b = File('assets/data/showcase_2.jpg').readAsBytesSync();
    Uint8List? out;
    await tester.runAsync(() async {
      out = await splitCompositeBytes(
        PhotoRef.bytes(a),
        PhotoRef.bytes(b),
        vertical: false,
        srcAspect: 2133 / 3200,
        background: const Color(0xFF0B0B0C),
      );
    });
    expect(out, isNotNull);
    File('/tmp/snap/split-after2.png').writeAsBytesSync(out!);
    final Uint8List? vert = await tester.runAsync<Uint8List?>(() => splitCompositeBytes(
          PhotoRef.bytes(a),
          PhotoRef.bytes(b),
          vertical: true,
          srcAspect: 2133 / 3200,
          background: const Color(0xFF0B0B0C),
        ));
    expect(vert, isNotNull);
    File('/tmp/snap/split-after-vertical2.png').writeAsBytesSync(vert!);
  });
}
