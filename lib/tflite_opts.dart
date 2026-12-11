import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:tflite_flutter/tflite_flutter.dart';

/// Interpreter options that let a model run through XNNPACK when this build of
/// the runtime carries it. The models here are convolution-heavy, which is the
/// case XNNPACK is built for; the reference CPU kernels do the same maths one
/// scalar at a time. Every caller still falls back to the plain options when
/// the delegate is not available, so a device that cannot use it keeps working.
class TfLiteOpts {
  /// Delegates must outlive the interpreter that uses them, and must not
  /// outlive it either: each one is held against the interpreter it was built
  /// for and released with it. A plain growing list leaked one set of delegates
  /// per model load for the life of the process.
  static final Map<Interpreter, List<Delegate>> _owned = <Interpreter, List<Delegate>>{};
  static final List<Delegate> _pending = <Delegate>[];

  /// Hands the delegates created for the interpreter that was just built.
  static void _adopt(Interpreter itp) {
    if (_pending.isEmpty) return;
    _owned[itp] = List<Delegate>.of(_pending);
    _pending.clear();
  }

  /// Forgets the delegates that belong to [itp] once its interpreter is closed.
  /// This runtime's Delegate has no close(), so the interpreter going away is
  /// what frees them; what this stops is the static list growing without end.
  static void release(Interpreter itp) {
    _owned.remove(itp);
  }

  /// False when the device reports a software GL driver. Set once at startup
  /// from the renderer string; while it is true the GPU delegate is not offered.
  static bool gpuAllowed = true;

  /// True when the renderer string names a software driver, which allocates
  /// host memory instead of using a GPU.
  static bool isSoftwareGl(String? renderer) {
    if (renderer == null || renderer.isEmpty) return false;
    final String r = renderer.toLowerCase();
    return r.contains('swiftshader') ||
        r.contains('android emulator') ||
        r.contains('llvmpipe') ||
        r.contains('software');
  }

  /// Options with XNNPACK added, or null when it could not be created.
  static InterpreterOptions? fast(int threads) {
    try {
      final XNNPackDelegate d = XNNPackDelegate();
      final InterpreterOptions o = InterpreterOptions()..threads = threads;
      o.addDelegate(d);
      _pending.add(d);
      return o;
    } catch (e) {
      debugPrint('tflite: xnnpack unavailable: $e');
      return null;
    }
  }

  static InterpreterOptions plain(int threads) => InterpreterOptions()..threads = threads;

  /// The delegate that actually ran, so a log line can never claim one that
  /// silently failed to apply.
  static String lastUsed = 'none';

  static InterpreterOptions? gpu(int threads) {
    try {
      final GpuDelegateV2 d = GpuDelegateV2(
        options: GpuDelegateOptionsV2(isPrecisionLossAllowed: true),
      );
      final InterpreterOptions o = InterpreterOptions()..threads = threads;
      o.addDelegate(d);
      _pending.add(d);
      return o;
    } catch (e) {
      debugPrint('tflite: gpu delegate unavailable: $e');
      return null;
    }
  }

  /// Builds an interpreter with XNNPACK and retries on the plain kernels if
  /// that fails, so a delegate problem can never take a working tool away.
  /// Runs one inference of zeros through [itp] and returns how long it took and
  /// what it produced. Used to compare delegates on the machine in front of us.
  static (int, Float32List) _probe(Interpreter itp) {
    final List<int> shape = itp.getInputTensor(0).shape;
    final List<int> oshape = itp.getOutputTensor(0).shape;
    int n = 1;
    for (final int d in shape) {
      n *= d;
    }
    int on = 1;
    for (final int d in oshape) {
      on *= d;
    }
    final Float32List inBuf = Float32List(n);
    for (int i = 0; i < n; i++) {
      inBuf[i] = 0.5;
    }
    final Float32List outBuf = Float32List(on);
    itp.allocateTensors();
    final Stopwatch sw = Stopwatch()..start();
    itp.run(inBuf.reshape(shape), outBuf.reshape(oshape));
    return (sw.elapsedMilliseconds, outBuf);
  }

  /// Picks the delegate by measurement: every available delegate runs one tile,
  /// a candidate is dropped if it throws or if its output differs from the
  /// XNNPACK reference by more than [tol] on average, and the fastest survivor
  /// wins. The decision is cached for the life of the process.
  static String? _chosen;
  static Interpreter build({
    required Uint8List model,
    required int threads,
    required String tag,
    String? filePath,
    bool delegates = true,
  }) {
    Interpreter make(InterpreterOptions? o) => filePath != null
        ? Interpreter.fromFile(File(filePath), options: o)
        : Interpreter.fromBuffer(model, options: o);
    // No delegate at all: one interpreter, plain kernels, and no probe. Used by
    // the enhancer, whose model has 2.7 GiB of activations in total but needs
    // only 49 MiB at peak when buffers are reused by liveness. XNNPACK turns
    // the whole graph into one partition, so nothing is ever free and the arena
    // grows toward that 2.7 GiB; measured at 1.5 GB resident plus 710 MB swap
    // on the emulator, which is what killed the screen.
    if (!delegates) {
      final Interpreter itp = make(plain(threads));
      lastUsed = 'plain';
      debugPrint('tflite: $tag plain kernels only, no delegate, threads $threads');
      return itp;
    }
    final List<(String, InterpreterOptions? Function(int))> candidates =
        <(String, InterpreterOptions? Function(int))>[
      // XNNPACK first so it is the reference the others are judged against.
      ('xnnpack', fast),
      if (gpuAllowed) ('gpu', gpu),
      ('plain', plain),
    ];
    // The reference every other delegate is judged against.
    Float32List? ref;
    int refMs = 0;
    // One interpreter at a time. Holding every survivor until the end meant up
    // to three full arenas alive at once, and on an emulator with a software GL
    // driver that is the difference between a phone-sized spike and a process
    // the system kills.
    Interpreter? best;
    String bestName = 'plain';
    int bestMs = 1 << 30;
    for (final (String, InterpreterOptions? Function(int)) step in candidates) {
      final InterpreterOptions? o = step.$2(threads);
      if (o == null) continue;
      Interpreter? itp;
      try {
        itp = make(o);
        _adopt(itp);
        final (int ms, Float32List out) = _probe(itp);
        if (step.$1 == 'xnnpack' || ref == null) {
          ref = out;
          if (step.$1 == 'xnnpack') refMs = ms;
        } else {
          double sum = 0;
          final int n = out.length < ref.length ? out.length : ref.length;
          for (int i = 0; i < n; i++) {
            sum += (out[i] - ref[i]).abs();
          }
          final double diff = n == 0 ? 0 : sum / n;
          if (diff > 0.02) {
            debugPrint('tflite: $tag ${step.$1} rejected, output differs by '
                '${diff.toStringAsFixed(4)} from xnnpack');
            release(itp);
            itp.close();
            continue;
          }
        }
        debugPrint('tflite: $tag ${step.$1} tile $ms ms');
        if (ms < bestMs) {
          // A faster candidate replaces the one held, and the one held is
          // closed before the next is built, never after.
          if (best != null) {
            release(best);
            best.close();
          }
          best = itp;
          bestName = step.$1;
          bestMs = ms;
        } else {
          release(itp);
          itp.close();
        }
      } catch (e) {
        debugPrint('tflite: $tag ${step.$1} failed: $e');
        if (itp != null) {
          release(itp);
          itp.close();
        }
      }
    }
    if (best == null) {
      lastUsed = 'plain';
      debugPrint('tflite: $tag delegate=plain threads $threads (nothing measured)');
      return make(plain(threads));
    }
    lastUsed = bestName;
    debugPrint('tflite: $tag delegate=$bestName $bestMs ms per tile '
        '(xnnpack reference $refMs ms), threads $threads');
    return best;
  }
}
