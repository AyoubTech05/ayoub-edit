import 'dart:html' as html;

/// Web build: the browser keeps the choice.
Future<String?> readLang() async {
  try {
    return html.window.localStorage['photo_lang'];
  } catch (_) {
    return null;
  }
}

Future<void> writeLang(String code) async {
  try {
    html.window.localStorage['photo_lang'] = code;
  } catch (_) {}
}
