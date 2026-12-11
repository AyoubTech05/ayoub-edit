import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'save_error.dart';
import 'save_stub.dart' if (dart.library.html) 'save_web.dart' as saver;

/// Wraps a preview so it can be captured as a PNG at print resolution.
class Shot extends StatelessWidget {
  final GlobalKey shotKey;
  final Widget child;
  const Shot({super.key, required this.shotKey, required this.child});

  @override
  Widget build(BuildContext context) => RepaintBoundary(key: shotKey, child: child);
}

class ShotResult {
  final Uint8List bytes;
  final int width;
  final int height;
  const ShotResult(this.bytes, this.width, this.height);
  String get sizeLabel => '${width} x $height, ${(bytes.length / 1024).toStringAsFixed(0)} KB';
}

Future<ShotResult?> captureShot(GlobalKey key, {double pixelRatio = 2.5}) async {
  final BuildContext? ctx = key.currentContext;
  if (ctx == null) return null;
  final RenderObject? ro = ctx.findRenderObject();
  if (ro is! RenderRepaintBoundary) return null;
  final Stopwatch sw = Stopwatch()..start();
  final ui.Image img = await ro.toImage(pixelRatio: pixelRatio);
  final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
  final int w = img.width;
  final int h = img.height;
  img.dispose();
  if (data == null) return null;
  // one stopwatch line per save so the device log shows what a save costs
  debugPrint('speed capture-ms ${sw.elapsedMilliseconds} ${w}x$h');
  return ShotResult(data.buffer.asUint8List(), w, h);
}

/// Captures the preview and hands the PNG to the platform saver.
Future<ShotResult?> saveShot(GlobalKey key, String name) async {
  final ShotResult? shot = await captureShot(key);
  if (shot == null) return null;
  if (kForceBlankSave || !await pngHasContent(shot.bytes)) return null;
  await saver.savePng(shot.bytes, name);
  return shot;
}

/// Same layout as AspectRatio, wrapped in a RepaintBoundary for capture.
class ShotAspect extends StatelessWidget {
  final GlobalKey shotKey;
  final double aspectRatio;
  final Widget child;
  const ShotAspect({
    super.key,
    required this.shotKey,
    required this.aspectRatio,
    required this.child,
  });

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(key: shotKey, child: AspectRatio(aspectRatio: aspectRatio, child: child));
}

/// Saves encoded image bytes (PNG) through the platform saver.
/// Bumped after every successful save. A screen that guards its work keeps a
/// snapshot of its values and refreshes it when this changes, so saving then
/// leaving is immediate and changing anything after that asks again.
final ValueNotifier<int> savedTick = ValueNotifier<int>(0);

Future<String> saveBytes(Uint8List bytes, String name) async {
  // A write that fails must never look like a save: the reason lands in
  // kSaveFailMessage, which every screen's snackbar already reads.
  try {
    final String out = await saver.savePng(bytes, name);
    savedTick.value = savedTick.value + 1;
    return out;
  } on SaveFailed catch (e) {
    kSaveFailMessage = e.message;
    debugPrint('save failed: ${e.message}');
    return '';
  } catch (e) {
    kSaveFailMessage = 'Could not save the photo. Try again.';
    debugPrint('save failed: $e');
    return '';
  }
}

/// Test hook: when true, the next checked save pretends the picture is blank.
bool get kForceBlankSave =>
    const bool.fromEnvironment('SEG_STUB') && Uri.base.queryParameters['forceblank'] == '1';

/// True when the picture has at least a few pixels that are visible and not
/// near-black. A flat, non-black wrong picture still passes this check.
Future<bool> pngHasContent(Uint8List png) async {
  try {
    final ui.Codec c = await ui.instantiateImageCodec(png, targetWidth: 96);
    final ui.FrameInfo f = await c.getNextFrame();
    final ByteData? d = await f.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    f.image.dispose();
    if (d == null) return false;
    int good = 0;
    for (int i = 0; i + 3 < d.lengthInBytes; i += 4) {
      final int a = d.getUint8(i + 3);
      if (a < 16) continue;
      if (d.getUint8(i) + d.getUint8(i + 1) + d.getUint8(i + 2) > 36) good++;
    }
    return good >= 8;
  } catch (_) {
    return false;
  }
}

/// Saves only a picture that has content. Returns false (and writes nothing)
/// when the picture is blank.
Future<bool> saveChecked(Uint8List bytes, String name) async {
  if (kForceBlankSave || !await pngHasContent(bytes)) return false;
  final String out = await saveBytes(bytes, name);
  return out.isNotEmpty;
}

/// Why the last save did not happen, in English; every screen's snackbar translates it.
String? kSaveFailMessage;

/// Set by an export that had to save smaller than the original; the shared Save toast says so.
bool kSaveScaled = false;
