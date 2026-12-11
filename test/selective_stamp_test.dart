// Selective edit: a photo's stamp decides which strokes and which preview
// cache belong to it. The stamp was 'bytes:<length>', so two picked photos
// with the same byte length collided: strokes from the old photo survived
// onto the new one and the new photo was shown the old photo's preview.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tools.dart';

void main() {
  test('two photos with the same byte length get different stamps', () {
    final PhotoRef a =
        PhotoRef.bytes(Uint8List.fromList(List<int>.generate(1000, (int i) => i % 256)));
    final PhotoRef b =
        PhotoRef.bytes(Uint8List.fromList(List<int>.generate(1000, (int i) => (i + 1) % 256)));
    expect(selectivePhotoStamp(a) == selectivePhotoStamp(b), isFalse,
        reason: 'equal-length photos must not share a stamp');
  });

  test('the same bytes keep the same stamp', () {
    final Uint8List b = Uint8List.fromList(List<int>.generate(1000, (int i) => i % 256));
    expect(selectivePhotoStamp(PhotoRef.bytes(b)),
        selectivePhotoStamp(PhotoRef.bytes(Uint8List.fromList(b))));
  });

  test('a url photo is stamped by its url', () {
    expect(selectivePhotoStamp(const PhotoRef.url('https://x/a.jpg')),
        'https://x/a.jpg');
    expect(
        selectivePhotoStamp(const PhotoRef.url('https://x/a.jpg')) ==
            selectivePhotoStamp(const PhotoRef.url('https://x/b.jpg')),
        isFalse);
  });
}
