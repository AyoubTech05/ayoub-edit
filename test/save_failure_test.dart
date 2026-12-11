import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/export.dart';

/// A save that does not happen must say so. This drives the real shared save path
/// with no gallery plugin present, which is exactly what a refused write looks like.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a failing write reports a reason and returns false, never silent success', () async {
    kSaveFailMessage = null;
    // a real photo, so the blank check passes and the write itself is what fails
    final Uint8List png = File('/tmp/snap/app/photos/ppl_busy.jpg').readAsBytesSync();
    final bool ok = await saveChecked(png, 'test-save.png');
    print('SAVEFAIL ok=$ok reason=${kSaveFailMessage}');
    expect(ok, isFalse, reason: 'a write that cannot happen must not report success');
    expect(kSaveFailMessage, isNotNull, reason: 'the user must get a reason, not a silent no-op');
  });

  test('a blank picture still refuses to save', () async {
    kSaveFailMessage = null;
    final bool ok = await saveChecked(Uint8List(64), 'blank.png');
    expect(ok, isFalse);
  });
}
