import 'package:flutter_test/flutter_test.dart';
import 'package:photoedit/tflite_opts.dart';

void main() {
  test('software GL renderers are refused, real ones are not', () {
    expect(TfLiteOpts.isSoftwareGl('SwiftShader Device (Subzero)'), isTrue);
    expect(TfLiteOpts.isSoftwareGl('Android Emulator OpenGL ES Translator (Google Inc., '
        'Android Emulator OpenGL ES Translator)'), isTrue);
    expect(TfLiteOpts.isSoftwareGl('llvmpipe (LLVM 15.0.7, 256 bits)'), isTrue);
    expect(TfLiteOpts.isSoftwareGl('Mali-G78 MP14'), isFalse);
    expect(TfLiteOpts.isSoftwareGl('Adreno (TM) 650'), isFalse);
    expect(TfLiteOpts.isSoftwareGl(null), isFalse);
    expect(TfLiteOpts.isSoftwareGl(''), isFalse);
  });
}
