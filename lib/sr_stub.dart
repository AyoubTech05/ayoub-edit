import 'dart:typed_data';

/// Web fallback: TFLite needs dart:ffi, which does not exist on the web.
class SuperRes {
  static Future<SuperRes?> load() async => null;
  Future<void> close() async {}
  bool get isWeb => true;

  Future<Uint8List> enhance(
    Uint8List rgba,
    int w,
    int h, {
    void Function(double done)? onProgress,
  }) async =>
      throw UnsupportedError('Enhancement runs in the Android app.');
}
