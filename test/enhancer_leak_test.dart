import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Each Enhancer visit used to leave an interpreter, its isolate and its
/// delegates behind, so the app grew with use rather than with photo size.
void main() {
  final String sr = File('lib/sr_native.dart').readAsStringSync();
  final String stub = File('lib/sr_stub.dart').readAsStringSync();
  final String enh = File('lib/parts/enhancer.dart').readAsStringSync();
  final String opts = File('lib/tflite_opts.dart').readAsStringSync();

  test('SuperRes can be closed, on both the real and the stub implementation', () {
    expect(sr.contains('Future<void> close() async'), isTrue);
    expect(sr.contains('TfLiteOpts.release(_itp)'), isTrue);
    expect(sr.contains('_itp.close()'), isTrue);
    expect(stub.contains('Future<void> close() async'), isTrue);
  });

  test('the Enhancer screen closes the model it loaded when it goes away', () {
    final int i = enh.indexOf('void dispose()');
    final String body = enh.substring(i, i + 320);
    expect(body.contains('_sr?.close()'), isTrue);
  });

  test('delegates are held against their interpreter, not in a list that only grows', () {
    expect(opts.contains('static final List<Delegate> _held'), isFalse);
    expect(opts.contains('_owned'), isTrue);
    expect(opts.contains('static void release(Interpreter itp)'), isTrue);
  });
}
