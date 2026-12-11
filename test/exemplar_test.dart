// Round-trips a pixel buffer through the on-device exemplar fill so the Dart
// port can be compared against the prototype that tuned it. Not part of the
// app; run with `flutter test test/exemplar_test.dart`.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/exemplar.dart';

void main() {
  test('exemplar fill matches the prototype', () {
    final Uint8List raw = File('/tmp/bl/pm_case.bin').readAsBytesSync();
    final ByteData bd = ByteData.sublistView(raw);
    final int w = bd.getInt32(0, Endian.little);
    final int h = bd.getInt32(4, Endian.little);
    final int n = w * h;
    final Uint8List px = Uint8List.fromList(raw.sublist(8, 8 + n * 4));
    final Uint8List hole = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 5));
    int holes = 0;
    for (int i = 0; i < n; i++) {
      if (hole[i] != 0) holes++;
    }
    expect(holes, greaterThan(0));

    final Stopwatch sw = Stopwatch()..start();
    exemplarFill(px, w, h, hole, 96);
    sw.stop();
    // ignore: avoid_print
    print('dart exemplar: ${sw.elapsedMilliseconds} ms for $holes px (${w}x$h)');
    File('/tmp/bl/dart_out.rgba').writeAsBytesSync(px);
    File('/tmp/bl/dart_meta.txt').writeAsStringSync('$w $h $holes ${sw.elapsedMilliseconds}\n');
  });
  paddleCase();
  skinCase();
  canoeCase();
  strokeCases();
}

// Second case: a dark object on water with a stroke bigger than the object,
// which is what the device showed as a dark disc.
void paddleCase() {
  test('spot fill on a dark object over water', () {
    final Uint8List raw = File('/tmp/bl/paddle_case.bin').readAsBytesSync();
    final ByteData bd = ByteData.sublistView(raw);
    final int w = bd.getInt32(0, Endian.little);
    final int h = bd.getInt32(4, Endian.little);
    final int n = w * h;
    final Uint8List px = Uint8List.fromList(raw.sublist(8, 8 + n * 4));
    final Uint8List mask = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 8));
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List? out = spotFill(px, w, h, mask, strokeRad: 55, feather: 18);
    sw.stop();
    // ignore: avoid_print
    print('spotFill paddle: ${sw.elapsedMilliseconds} ms');
    expect(out, isNotNull);
    File('/tmp/bl/paddle_out.rgba').writeAsBytesSync(out!);
    final Uint8List? out2 = spotFill(px, w, h, mask, strokeRad: 55, feather: 18, membrane: false);
    File('/tmp/bl/paddle_out_nomem.rgba').writeAsBytesSync(out2!);
  });
}

// Exact device case: the canoe photo with the same dab the device agent used.
void canoeCase() {
  test('spot fill on the canoe paddle', () {
    final Uint8List raw = File('/tmp/bl/canoe_case.bin').readAsBytesSync();
    final ByteData bd = ByteData.sublistView(raw);
    final int w = bd.getInt32(0, Endian.little);
    final int h = bd.getInt32(4, Endian.little);
    final int n = w * h;
    final Uint8List px = Uint8List.fromList(raw.sublist(8, 8 + n * 4));
    final Uint8List mask = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 8));
    final Stopwatch sw = Stopwatch()..start();
    final Uint8List? out = spotFill(px, w, h, mask, strokeRad: 45, feather: 24);
    sw.stop();
    // ignore: avoid_print
    print('spotFill canoe: ${sw.elapsedMilliseconds} ms');
    File('/tmp/bl/canoe_out.rgba').writeAsBytesSync(out!);
  });
}

// Real device cases: a stroke over the whole object, not a small dab.
void strokeCases() {
  for (final List<Object> c in <List<Object>>[
    <Object>['case_canoe', 55],
    <Object>['case_city', 90],
  ]) {
    final String name = c[0] as String;
    final int rad = c[1] as int;
    test('spot fill on $name', () {
      final Uint8List raw = File('/tmp/bl/$name.bin').readAsBytesSync();
      final ByteData bd = ByteData.sublistView(raw);
      final int w = bd.getInt32(0, Endian.little);
      final int h = bd.getInt32(4, Endian.little);
      final int n = w * h;
      final Uint8List px = Uint8List.fromList(raw.sublist(8, 8 + n * 4));
      final Uint8List mask = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 8));
      final Stopwatch sw = Stopwatch()..start();
      final Uint8List? out = spotFill(px, w, h, mask, strokeRad: rad, feather: 16);
      sw.stop();
      // ignore: avoid_print
      print('spotFill $name: ${sw.elapsedMilliseconds} ms');
      File('/tmp/bl/${name}_out.rgba').writeAsBytesSync(out!);
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}

// Device case 3: two small strokes on a cheek. A small blemish must heal
// without touching anything around it.
void skinCase() {
  for (final int rad in <int>[20, 34, 45]) {
    test('spot fill on skin, brush $rad', () {
      final Uint8List raw = File('/tmp/bl/case_skin.bin').readAsBytesSync();
      final ByteData bd = ByteData.sublistView(raw);
      final int w = bd.getInt32(0, Endian.little);
      final int h = bd.getInt32(4, Endian.little);
      final int n = w * h;
      final Uint8List px = Uint8List.fromList(raw.sublist(8, 8 + n * 4));
      final Uint8List mask = Uint8List.fromList(raw.sublist(8 + n * 4, 8 + n * 8));
      final Stopwatch sw = Stopwatch()..start();
      final Uint8List? out = spotFill(px, w, h, mask, strokeRad: rad, feather: 16);
      sw.stop();
      // ignore: avoid_print
      print('spotFill skin$rad: ${sw.elapsedMilliseconds} ms');
      File('/tmp/bl/skin${rad}_out.rgba').writeAsBytesSync(out!);
      File('/tmp/bl/skin${rad}_src.rgba').writeAsBytesSync(px);
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
