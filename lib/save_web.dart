import 'dart:html' as html;
import 'dart:typed_data';

import 'save_error.dart';

Future<String> savePng(Uint8List bytes, String name) async {
  try {
  final html.Blob blob = html.Blob(<Object>[bytes], 'image/png');
  final String url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..download = name
    ..click();
  html.Url.revokeObjectUrl(url);
  return 'saved';
  } catch (e) {
    throw const SaveFailed('Could not save the photo. Try again.');
  }
}
