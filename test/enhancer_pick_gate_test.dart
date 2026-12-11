import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Pick photo button on the Enhancer is the only route to the user's own
/// photo. It must never be disabled, and it must not put a confirmation in
/// front of a photo the user never chose.
void main() {
  final String enhancer = File('lib/parts/enhancer.dart').readAsStringSync();

  test('the Pick photo button is not gated on a running pass', () {
    expect(enhancer.contains('onPressed: _busy'), isFalse,
        reason: 'a disabled button swallows the tap and says nothing');
    expect(enhancer.contains('final PhotoRef? picked = await pickPhoto();'), isTrue);
  });

  test('only a photo the user made is protected by the replace question', () {
    expect(enhancer.contains('dirty: _autoStarted && !_saved'), isFalse,
        reason: 'the showcase is not the user\'s photo');
    expect(enhancer.contains('dirty: _userPhoto && _autoStarted && !_saved'), isTrue,
        reason: 'the leave question is about the user\'s own photo');
    expect(enhancer.contains('if (_userPhoto &&'), isTrue);
    expect(enhancer.contains('dirty: true,'), isTrue);
  });

  test('only one pass runs at a time', () {
    expect(enhancer.contains('_queuedAuto = true'), isTrue,
        reason: 'a second pass must wait for the abandoned one to stop');
    expect(enhancer.contains('_maybeAuto();'), isTrue);
  });

  test('confetti asks only when the user changed something, not because a photo is open', () {
    final String confetti = File('lib/parts/confetti.dart').readAsStringSync();
    expect(confetti.contains('dirty: _img != null'), isFalse,
        reason: 'a photo being open is not an edit');
    expect(confetti.contains('confettiIsDirty(_sig, _savedSig)'), isTrue);
  });

  test('a pass for a replaced photo cannot write its result', () {
    expect(enhancer.contains('final int gen = ++_passGen;'), isTrue);
    expect(enhancer.contains('if (mounted && gen == _passGen)'), isTrue);
    expect(enhancer.contains('_passGen++;'), isTrue);
  });
}
