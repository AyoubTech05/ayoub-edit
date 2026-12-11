import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

const String kModel = '/tmp/snap/app/assets/models/enhance_x4.tflite';

Float32List makeTile(int n) {
  final Float32List f = Float32List(n * n * 3);
  for (int i = 0; i < f.length; i++) {
    f[i] = ((i * 37) % 255) / 255.0;
  }
  return f;
}

void main() {
  test('one tile, threads only versus XNNPACK', () async {
    final Uint8List model = File(kModel).readAsBytesSync();
    final Float32List inTile = makeTile(256);

    Future<void> run(String label, InterpreterOptions opts) async {
      final Interpreter itp = Interpreter.fromBuffer(model, options: opts);
      final List<int> ishape = itp.getInputTensor(0).shape;
      final List<int> oshape = itp.getOutputTensor(0).shape;
      print('BENCH $label input $ishape output $oshape');
      final Uint8List inBytes = inTile.buffer.asUint8List();
      final int outLen = oshape.reduce((int a, int b) => a * b);
      final Uint8List outBytes = Uint8List(outLen * 4);
      // warm up once so the first run's allocation is not counted
      itp.runForMultipleInputs(<Object>[inBytes], <int, Object>{0: outBytes});
      final Stopwatch sw = Stopwatch()..start();
      for (int i = 0; i < 3; i++) {
        itp.runForMultipleInputs(<Object>[inBytes], <int, Object>{0: outBytes});
      }
      print('BENCH $label ${sw.elapsedMilliseconds ~/ 3}ms per tile');
      itp.close();
    }

    await run('threads4', InterpreterOptions()..threads = 4);
    try {
      await run('threads4+xnnpack', InterpreterOptions()
        ..threads = 4
        ..addDelegate(XNNPackDelegate()));
    } catch (e) {
      print('BENCH xnnpack FAILED $e');
    }
    try {
      await run('threads1+xnnpack', InterpreterOptions()
        ..threads = 1
        ..addDelegate(XNNPackDelegate()));
    } catch (e) {
      print('BENCH xnnpack1 FAILED $e');
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
