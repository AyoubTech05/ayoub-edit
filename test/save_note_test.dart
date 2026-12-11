import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/export.dart' show kSaveScaled;
import 'package:photoedit/tools.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the save note fires only when the picture is smaller than the photo', () async {
    final Uint8List bytes = File('/tmp/snap/big12mp.jpg').readAsBytesSync();
    expect(bytes.isNotEmpty, true);

    kSaveScaled = false;
    await noteSaveSize(bytes, 3000);
    expect(kSaveScaled, true, reason: '4000 source saved at 3000 must be reported');

    kSaveScaled = false;
    await noteSaveSize(bytes, 3000, srcLong: 3000);
    expect(kSaveScaled, false, reason: 'a screen that already applied at 3000 must not claim a shrink');

    kSaveScaled = false;
    await noteSaveSize(bytes, 4000);
    expect(kSaveScaled, false, reason: 'full size must not be reported as smaller');

    kSaveScaled = false;
    await noteSaveSize(bytes, 3000, srcLong: 4000);
    expect(kSaveScaled, true, reason: 'applied-then-saved must still report against the original');
  });

  test('the pick and the floor', () async {
    final int pick = await pickSaveSide();
    final int first = await pickCappedFirst();
    // ignore: avoid_print
    print('PICK $pick FIRST $first');
    expect(pick >= 2400, true);
    expect(first == (1 << 30) || first >= 3000, true, reason: 'never below the floor of 3000');
  });
}
