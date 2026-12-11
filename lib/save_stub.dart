import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'i18n.dart';
import 'save_error.dart';

/// Device builds: save the photo to the system gallery via the gal plugin.
/// A refused permission or a failed write throws [SaveFailed] so the screen can
/// tell the user; it must never return as if the photo was written.
Future<String> savePng(Uint8List bytes, String name) async {
  bool allowed = await Gal.hasPermission();
  if (!allowed) allowed = await Gal.requestPermission();
  if (!allowed) {
    throw const SaveFailed('Allow photo access to save pictures.');
  }
  try {
    await Gal.putImageBytes(bytes, album: tr('Photo Editor'));
  } catch (e) {
    throw SaveFailed('Could not save the photo. Storage may be full.');
  }
  return name;
}
