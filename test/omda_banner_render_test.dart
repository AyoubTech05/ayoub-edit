// Renders the brand banner with Flutter's own engine at 360x800 dp so the design
// can be looked at as pixels before the APK exists. Test-only, ships in nothing.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:photoedit/brand_banner.dart';
import 'package:photoedit/home.dart';
import 'package:photoedit/i18n.dart';
import 'package:photoedit/variants.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final FontLoader loader = FontLoader(family);
  for (final String p in paths) {
    final Uint8List bytes = File(p).readAsBytesSync();
    loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String path) async {
  final RenderRepaintBoundary b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List png;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 3.0);
    final ByteData? d = await img.toByteData(format: ui.ImageByteFormat.png);
    png = d!.buffer.asUint8List();
  });
  File(path).writeAsBytesSync(png);
}

void main() {
  const String roboto = '/tmp/snap/flutter/bin/cache/artifacts/material_fonts';
  const String noto = '/usr/share/fonts/truetype/noto';

  setUpAll(() async {
    await _loadFont('Roboto', <String>['$roboto/Roboto-Regular.ttf', '$roboto/Roboto-Bold.ttf']);
    await _loadFont('MaterialIcons', <String>['$roboto/../material_fonts/MaterialIcons-Regular.otf']);
    await _loadFont('NotoSansArabic', <String>[
      '$noto/NotoSansArabic-Regular.ttf',
      '$noto/NotoSansArabic-Bold.ttf',
    ]);
  });

  testWidgets('the whole strip is the tap target', (WidgetTester tester) async {
    int taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topCenter,
              child: AyoubBanner(theme: kVariants[0], onOpen: () {
                taps++;
              }),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    final Rect r = tester.getRect(find.byType(AyoubBanner));
    // Edge midpoints, a point well inside a corner, and the centre: the strip
    // body must answer all of them. The rounded corner pixels themselves are
    // clipped by the tile's radius, which is why the exact corners are not used.
    final List<Offset> points = <Offset>[
      Offset(r.center.dx, r.top + 3),
      Offset(r.center.dx, r.bottom - 3),
      Offset(r.left + 3, r.center.dy),
      Offset(r.right - 3, r.center.dy),
      Offset(r.left + 30, r.top + 30),
      Offset(r.right - 30, r.bottom - 30),
      r.center,
    ];
    for (final Offset p in points) {
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      // ignore: avoid_print
      print('after tap at $p -> $taps');
    }
    expect(taps, points.length);
  });

  for (final Lang lang in <Lang>[Lang.en, Lang.ar]) {
    testWidgets('home at 360x800 ${lang.name}', (WidgetTester tester) async {
      appLang.value = lang;
      await tester.binding.setSurfaceSize(const Size(360, 800));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      final GlobalKey key = GlobalKey();

      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            fontFamily: 'Roboto',
            fontFamilyFallback: const <String>['NotoSansArabic'],
            scaffoldBackgroundColor: kVariants[0].bg,
          ),
          builder: (BuildContext c, Widget? child) => Directionality(
            textDirection: appDirection,
            child: child ?? const SizedBox.shrink(),
          ),
          home: MediaQuery(
            data: const MediaQueryData(padding: EdgeInsets.only(top: 24)),
            child: Directionality(
              textDirection: appDirection,
              child: HomeScreen(variant: Variant.darkPro, onOpenDataset: (String _) {}),
            ),
          ),
        ),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      await _shot(tester, key, '/tmp/snap/b81-home-${lang.name}.png');
    });

    testWidgets('banner stills ${lang.name}', (WidgetTester tester) async {
      appLang.value = lang;
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Roboto', fontFamilyFallback: const <String>['NotoSansArabic']),
          builder: (BuildContext c, Widget? child) => Directionality(textDirection: appDirection, child: child ?? const SizedBox.shrink()),
          home: ColoredBox(
            color: kVariants[0].bg,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: AyoubBanner(theme: kVariants[0]),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 380));
        await _shot(tester, key, '/tmp/snap/banner-${lang.name}-$i.png');
      }
    });
  }
}
