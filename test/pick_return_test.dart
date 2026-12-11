import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/tools.dart';

/// Every way a pick can come back without a photo ends the same way: null to
/// the caller (so the user stays on the screen), one message in the current
/// language, and a case name for the log.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Uint8List> png() async {
    final ui.PictureRecorder r = ui.PictureRecorder();
    Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = Colors.red);
    final ui.Image im = await r.endRecording().toImage(8, 8);
    return (await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Future<String?> run(WidgetTester t, Future<XFile?> Function(ImageSource) pick,
      {Future<Uint8List> Function(XFile)? read}) async {
    appLang.value = Lang.ar;
    await t.pumpWidget(MaterialApp(scaffoldMessengerKey: kAppMessenger, home: const Scaffold(body: SizedBox())));
    kPickImage = pick;
    if (read != null) kReadPicked = read;
    final PhotoRef? p = await t.runAsync<PhotoRef?>(() => pickPhoto());
    await t.pump();
    return p == null ? 'null' : 'photo';
  }

  tearDown(() {
    kPickImage = (ImageSource s) => ImagePicker().pickImage(source: s);
    kReadPicked = (XFile f) => f.readAsBytes();
  });

  testWidgets('result null / cancelled: back on screen with the Arabic message', (WidgetTester t) async {
    expect(await run(t, (_) async => null), 'null');
    expect(kLastPickCase, PickCase.cancelled);
    expect(find.text('لم يتم اختيار صورة.'), findsOneWidget);
  });

  testWidgets('plugin exception (no valid uri, activity already active): same ending', (WidgetTester t) async {
    expect(await run(t, (_) async => throw Exception('no_valid_image_uri')), 'null');
    expect(kLastPickCase, PickCase.pluginError);
    expect(find.text('لم يتم اختيار صورة.'), findsOneWidget);
  });

  testWidgets('uri resolves but the read throws: same ending', (WidgetTester t) async {
    expect(
        await run(t, (_) async => XFile.fromData(Uint8List(3), name: 'a.jpg'),
            read: (XFile f) async => throw Exception('EACCES')),
        'null');
    expect(kLastPickCase, PickCase.readFailed);
    expect(find.text('لم يتم اختيار صورة.'), findsOneWidget);
  });

  testWidgets('uri resolves to zero bytes: not handed on as a photo', (WidgetTester t) async {
    expect(
        await run(t, (_) async => XFile.fromData(Uint8List(0), name: 'a.jpg'),
            read: (XFile f) async => Uint8List(0)),
        'null');
    expect(kLastPickCase, PickCase.emptyFile);
    expect(find.text('لم يتم اختيار صورة.'), findsOneWidget);
  });

  testWidgets('bytes that decode to nothing: not handed on as a photo', (WidgetTester t) async {
    final Uint8List junk = Uint8List.fromList(List<int>.filled(200, 7));
    expect(
        await run(t, (_) async => XFile.fromData(junk, name: 'a.jpg'), read: (XFile f) async => junk),
        'null');
    expect(kLastPickCase, PickCase.undecodable);
    expect(find.text('لم يتم اختيار صورة.'), findsOneWidget);
  });

  testWidgets('a good photo still comes back', (WidgetTester t) async {
    final Uint8List good = (await t.runAsync(png))!;
    expect(await run(t, (_) async => XFile.fromData(good, name: 'a.png'), read: (XFile f) async => good), 'photo');
    expect(kLastPickCase, PickCase.chosen);
    expect(find.text('لم يتم اختيار صورة.'), findsNothing);
  });

  test('the message exists in Arabic', () {
    appLang.value = Lang.ar;
    expect(tr('No photo was chosen.'), isNot('No photo was chosen.'));
  });
}
