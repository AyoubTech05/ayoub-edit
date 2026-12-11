import 'dart:typed_data';

/// Web stub: no on-device model, so Hair Colour falls back to the person mask.
class HairSeg {
  static Future<HairSeg?> load() async => null;

  Future<Float32List> mask(Uint8List rgba, int w, int h) async => Float32List(w * h);
}
