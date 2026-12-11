import 'dart:math' as math;
import 'dart:typed_data';

/// Web fallback: the model runtime needs dart:ffi, which the web does not have.
/// Compile the web test build with --dart-define=SEG_STUB=true to exercise the
/// screen's states; the APK always uses the real model.
class Segmenter {
  static const bool harness = bool.fromEnvironment('SEG_STUB');
  static Future<Segmenter?> load() async => harness ? Segmenter._() : null;
  Segmenter._();

  Future<Float32List> mask(Uint8List rgba, int w, int h) async {
    if (!harness) throw UnsupportedError('runs in the Android app');
    final Float32List m = Float32List(w * h);
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final double dx = (x - w / 2) / (w * 0.30);
        final double dy = (y - h * 0.45) / (h * 0.42);
        m[y * w + x] = math.sqrt(dx * dx + dy * dy) < 1 ? 1 : 0;
      }
    }
    return m;
  }
}
