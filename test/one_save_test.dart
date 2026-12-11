import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// One save path per screen: the scaffold's Save. A second button wrote the
/// same bytes twice, which is how one tap left image.png and image (1).png.
void main() {
  test('enhancer has exactly one save call and no second save button', () {
    final String src = File('lib/parts/enhancer.dart').readAsStringSync();
    expect('saveChecked('.allMatches(src).length, 1,
        reason: 'enhancer must write through exactly one save call');
    expect(src.contains('onPressed: _saveResult'), isFalse,
        reason: 'no button may call the screen save directly');
    expect(RegExp(r"tr\('Save'\)").hasMatch(src), isFalse,
        reason: 'the scaffold owns the Save button, not the screen body');
  });
}
