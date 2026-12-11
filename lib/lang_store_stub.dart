import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The chosen language survives a restart in the app's own support folder.
Future<String?> readLang() async {
  try {
    final Directory d = await getApplicationSupportDirectory();
    final File f = File('${d.path}/language.txt');
    if (!await f.exists()) return null;
    return (await f.readAsString()).trim();
  } catch (_) {
    return null;
  }
}

Future<void> writeLang(String code) async {
  try {
    final Directory d = await getApplicationSupportDirectory();
    await File('${d.path}/language.txt').writeAsString(code);
  } catch (_) {}
}
