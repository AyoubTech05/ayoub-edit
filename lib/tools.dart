import 'dart:async';
import 'dart:isolate' show TransferableTypedData;
import 'edge_blend.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb, compute, debugPrint;
import 'package:flutter/material.dart';

import 'i18n.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:image_picker/image_picker.dart';

import 'perm_stub.dart' if (dart.library.io) 'perm_native.dart';
import 'seg_stub.dart' if (dart.library.io) 'seg_native.dart';
import 'mem_stub.dart' if (dart.library.io) 'mem_native.dart';
import 'sr_stub.dart' if (dart.library.io) 'sr_native.dart';

import 'datasets.dart';
import 'models.dart';
import 'export.dart';
import 'fast_enhance.dart';
import 'tflite_opts.dart';
import 'features.dart';
import 'variants.dart';
import 'widgets.dart';
import 'zoom_canvas.dart';

part 'parts/adjust.dart';
part 'parts/relight.dart';
part 'parts/light_match.dart';
part 'parts/polaroid.dart';
part 'parts/confetti.dart';
part 'parts/enhancer.dart';
part 'parts/segmentation.dart';
part 'parts/crop.dart';
part 'parts/text_overlay.dart';
part 'parts/effect.dart';
part 'parts/ai_style.dart';
part 'parts/selective.dart';
part 'parts/stickers.dart';
part 'parts/passport.dart';
part 'parts/ai_sky.dart';

/* ------------------------------------------------------------------ */
/* shared photo source                                                 */
/* ------------------------------------------------------------------ */

/// Lets a failure speak from code that has no context, such as a pick that
/// returns nothing: silence looks like a button that does not work.
final GlobalKey<ScaffoldMessengerState> kAppMessenger =
    GlobalKey<ScaffoldMessengerState>();

class PhotoRef {
  final String? url;
  final Uint8List? bytes;
  const PhotoRef.url(this.url) : bytes = null;
  const PhotoRef.bytes(this.bytes) : url = null;
  const PhotoRef.empty()
      : url = null,
        bytes = null;

  bool get isEmpty => url == null && bytes == null;

  Widget build({BoxFit fit = BoxFit.cover, VTheme? theme, int? cacheLong, double? aspect}) {
    if (bytes != null) {
      // A photo that fails to decode must say so. Without this the widget
      // paints nothing at all and the screen looks broken with no message.
      final bool portrait = aspect != null && aspect < 1.0;
      return Image.memory(
        bytes!,
        cacheWidth: cacheLong == null || portrait ? null : cacheLong,
        cacheHeight: cacheLong != null && portrait ? cacheLong : null,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (BuildContext c, Object e, StackTrace? st) {
          debugPrint('photo decode failed: $e');
          final VTheme th = theme ?? currentTheme;
          return ColoredBox(
            color: th.surfaceAlt,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  tr('This photo could not be opened. Try another one.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: th.text),
                ),
              ),
            ),
          );
        },
      );
    }
    if (url != null) {
      return Image.network(
        url!,
        fit: fit,
        loadingBuilder: (BuildContext c, Widget child, ImageChunkEvent? p) =>
            p == null ? child : const ColoredBox(color: Color(0xFF1C1C1E)),
        errorBuilder: (BuildContext c, Object e, StackTrace? st) => ColoredBox(
          color: const Color(0xFF2A2A2E),
          child: Center(child: Icon(Icons.broken_image_outlined, size: 24, color: Colors.white54)),
        ),
      );
    }
    // Nothing picked yet: say so instead of leaving a black hole.
    final VTheme t = theme ?? currentTheme;
    return ColoredBox(
      color: t.surfaceAlt,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.image_outlined, size: 26, color: t.muted),
            const SizedBox(height: 6),
            Text(tr('No photo yet'), style: TextStyle(fontSize: 11, color: t.text)),
            const SizedBox(height: 2),
            Text(tr('Use Pick photo below'), style: TextStyle(fontSize: 10, color: t.muted)),
          ],
        ),
      ),
    );
  }
}

/// Width/height of a photo, read from a small probe decode (cheap: the codec
/// is asked for a narrow width, so the frame is a thumbnail). Screens use this
/// so the preview box takes the photo's own shape instead of a fixed 3:4.
/// Returns null when the photo cannot be read; callers keep their default.
Future<double?> photoAspect(PhotoRef p) async {
  if (p.isEmpty) return null;
  try {
    final Uint8List b = p.bytes ?? await fetchBytes(p.url!);
    final ui.Codec c = await ui.instantiateImageCodec(b, targetWidth: 256);
    final ui.FrameInfo f = await c.getNextFrame();
    final double a = f.image.width / f.image.height;
    f.image.dispose();
    return a > 0 ? a : null;
  } catch (_) {
    return null;
  }
}


/// How the last pick ended, by name. Every way a pick can come back without a
/// photo ends in the same place (the same screen, one Arabic/English message, one
/// log line naming the case), so a failed pick is never silent.
enum PickCase {
  chosen,
  cancelled,
  permissionRefused,
  pluginError,
  emptyFile,
  undecodable,
  readFailed,
}

PickCase kLastPickCase = PickCase.chosen;

/// The platform picker. Tests replace it; the app uses image_picker.
Future<XFile?> Function(ImageSource source) kPickImage =
    (ImageSource source) => ImagePicker().pickImage(source: source);

/// Reads the file the picker returned. Tests replace it.
Future<Uint8List> Function(XFile f) kReadPicked = (XFile f) => f.readAsBytes();

void _noPhotoMessage(PickCase why) {
  kLastPickCase = why;
  debugPrint('pick: no photo, case ${why.name}');
  final String text = why == PickCase.permissionRefused
      ? tr('Could not open your photos. Try again.')
      : tr('No photo was chosen.');
  kAppMessenger.currentState?.showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> _decodes(Uint8List b) async {
  try {
    final ui.Codec c = await ui.instantiateImageCodec(b, targetWidth: 64);
    final ui.FrameInfo f = await c.getNextFrame();
    final bool ok = f.image.width > 0 && f.image.height > 0;
    f.image.dispose();
    return ok;
  } catch (_) {
    return false;
  }
}

Future<PhotoRef?> pickPhoto({ImageSource source = ImageSource.gallery}) async {
  XFile? f;
  try {
    f = await kPickImage(source);
  } catch (e) {
    // The plugin reports a bad Uri ("no_valid_image_uri"), an already-active
    // pick or a failed launch as an exception.
    debugPrint('pick failed in the picker: $e');
    _noPhotoMessage(PickCase.pluginError);
    return null;
  }
  if (f == null) {
    // Cancelled, or the system gave nothing back (result not OK, no data).
    // The only other cause we can tell apart is a refused permission.
    final bool refused = !await photosPermissionGranted();
    _noPhotoMessage(refused ? PickCase.permissionRefused : PickCase.cancelled);
    return null;
  }
  Uint8List raw;
  try {
    raw = await kReadPicked(f);
  } catch (e) {
    debugPrint('pick failed reading ${f.name}: $e');
    _noPhotoMessage(PickCase.readFailed);
    return null;
  }
  if (raw.isEmpty) {
    _noPhotoMessage(PickCase.emptyFile);
    return null;
  }
  Uint8List b;
  try {
    b = await normalizeUpright(raw);
  } catch (e) {
    debugPrint('pick failed normalising ${f.name}: $e');
    b = raw;
  }
  if (!await _decodes(b)) {
    _noPhotoMessage(PickCase.undecodable);
    return null;
  }
  kLastPickCase = PickCase.chosen;
  // The size the app actually got, before anything touches it: a report about
  // a photo saving smaller than it should has to start from this line.
  debugPrint('pick: ${f.name} ${b.length} B');
  return PhotoRef.bytes(b);
}

/// Android can destroy the app while the system picker is on screen (memory
/// pressure); the result then waits in the plugin. Call once at start-up: it
/// logs that this happened and says no photo came back, instead of leaving the
/// user on an app that silently forgot the pick. Returns the photo if the plugin
/// kept one.
Future<PhotoRef?> recoverLostPick() async {
  try {
    final LostDataResponse r = await ImagePicker().retrieveLostData();
    if (r.isEmpty) return null;
    final XFile? f = r.file;
    if (f == null) {
      debugPrint('pick: app was recreated during a pick, plugin error ${r.exception}');
      _noPhotoMessage(PickCase.pluginError);
      return null;
    }
    final Uint8List raw = await kReadPicked(f);
    if (raw.isEmpty || !await _decodes(raw)) {
      _noPhotoMessage(PickCase.undecodable);
      return null;
    }
    debugPrint('pick: recovered ${f.name} after the app was recreated');
    return PhotoRef.bytes(await normalizeUpright(raw));
  } catch (e) {
    debugPrint('pick: lost-data check failed: $e');
    return null;
  }
}

/// A photo the user just picked, for the screen that opens next. It is handed
/// over once and then cleared, so a pick made inside one tool never silently
/// becomes the photo in the next tool.
Uint8List? _seededBytes;

/// Records the photo the user picked for the tool that is opening now.
void setDefaultPhoto(Uint8List bytes) => _seededBytes = bytes;

/// True while a photo the user picked is waiting for the next screen. A screen
/// uses it to tell the user's own photo from the bundled showcase.
bool get hasSeededPhoto => _seededBytes != null;

/// The photo picked for this screen, if any, taken once.
Uint8List? takeSeededPhoto() {
  final Uint8List? b = _seededBytes;
  _seededBytes = null;
  return b;
}

const bool _harnessBuild = bool.fromEnvironment('SEG_STUB');

/// Every tool opens on a real photo, so a first tap lands in the tool instead of
/// in the system picker. Changing the photo happens inside the tool.
Future<void> openWithPhoto(BuildContext context, Widget page) async {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

/// A bundled showcase photo by number, used where a screen needs two different
/// real photos at once (split view, collage). Null when the asset is missing.
Future<PhotoRef?> showcasePhoto(int n) async {
  try {
    final ByteData d = await rootBundle.load('assets/data/showcase_$n.jpg');
    return PhotoRef.bytes(d.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

Future<PhotoRef> defaultPhoto() async {
  final Uint8List? seeded = takeSeededPhoto();
  if (seeded != null) return PhotoRef.bytes(seeded);
  // test hook: ?src=<url> opens a specific photo (used by the QA harness only)
  final String? src = Uri.base.queryParameters['src'];
  if (src != null && src.isNotEmpty) {
    try {
      final Uint8List b = await fetchBytes(src);
      return PhotoRef.bytes(b);
    } catch (_) {}
  }
  // The photo he chose ships with the app: every tool opens on it, so no tool
  // ever starts on an empty preview and the first tap never opens a picker.
  try {
    final ByteData d = await rootBundle.load('assets/data/showcase_1.jpg');
    return PhotoRef.bytes(d.buffer.asUint8List());
  } catch (_) {
    // fall through to the online sample
  }
  final String u = await samplePhotoUrl();
  try {
    final Uint8List b = await fetchBytes(u);
    return PhotoRef.bytes(b);
  } catch (_) {
    return PhotoRef.url(u);
  }
}

/* ------------------------------------------------------------------ */
/* colour matrices                                                     */
/* ------------------------------------------------------------------ */

List<double> _mul(List<double> a, List<double> b) {
  final List<double> out = List<double>.filled(20, 0);
  for (int r = 0; r < 4; r++) {
    for (int c = 0; c < 5; c++) {
      double v = 0;
      for (int k = 0; k < 4; k++) {
        v += a[r * 5 + k] * b[k * 5 + c];
      }
      if (c == 4) v += a[r * 5 + 4];
      out[r * 5 + c] = v;
    }
  }
  return out;
}

List<double> identityMatrix() => <double>[
      1, 0, 0, 0, 0, //
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];

List<double> brightnessMatrix(double v) {
  final double o = v * 90;
  return <double>[1, 0, 0, 0, o, 0, 1, 0, 0, o, 0, 0, 1, 0, o, 0, 0, 0, 1, 0];
}

List<double> contrastMatrix(double c) {
  final double o = 128 * (1 - c);
  return <double>[c, 0, 0, 0, o, 0, c, 0, 0, o, 0, 0, c, 0, o, 0, 0, 0, 1, 0];
}

List<double> saturationMatrix(double s) {
  const double lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final double ir = (1 - s) * lr, ig = (1 - s) * lg, ib = (1 - s) * lb;
  return <double>[
    ir + s, ig, ib, 0, 0, //
    ir, ig + s, ib, 0, 0,
    ir, ig, ib + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

List<double> temperatureMatrix(double t) {
  final double rg = 1 + t * 0.30;
  final double bg = 1 - t * 0.30;
  return <double>[rg, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, bg, 0, 0, 0, 0, 0, 1, 0];
}

List<double> gainMatrix(double r, double g, double b) =>
    <double>[r, 0, 0, 0, 0, 0, g, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, 1, 0];

/// Grey-world white balance gains read from the actual pixels of the photo.
Future<List<double>> whiteBalanceGains(PhotoRef photo) async {
  try {
    final Uint8List bytes = photo.bytes ?? await fetchBytes(photo.url!);
    final dynamic img = await decodeImage(bytes);
    final Uint8List rgba = await rawRgba(img);
    double sr = 0, sg = 0, sb = 0;
    int n = 0;
    for (int i = 0; i + 3 < rgba.length; i += 16) {
      sr += rgba[i];
      sg += rgba[i + 1];
      sb += rgba[i + 2];
      n++;
    }
    if (n == 0) return <double>[1, 1, 1];
    final double mr = sr / n, mg = sg / n, mb = sb / n;
    final double grey = (mr + mg + mb) / 3;
    double clampGain(double v) => v.clamp(0.7, 1.5);
    double amp(double g) => (1 + (g - 1) * 1.55).clamp(0.7, 1.5);
    return <double>[
      amp(clampGain(grey / math.max(mr, 1))),
      amp(clampGain(grey / math.max(mg, 1))),
      amp(clampGain(grey / math.max(mb, 1))),
    ];
  } catch (_) {
    return <double>[1, 1, 1];
  }
}

/* ------------------------------------------------------------------ */
/* undo                                                                */
/* ------------------------------------------------------------------ */

mixin Undoable<T extends StatefulWidget> on State<T> {
  final List<void Function()> _steps = <void Function()>[];

  void record(void Function() restore) {
    _steps.add(restore);
    if (_steps.length > 40) _steps.removeAt(0);
  }

  bool get canUndo => _steps.isNotEmpty;

  void undo() {
    if (_steps.isEmpty) return;
    final void Function() restore = _steps.removeLast();
    setState(restore);
  }
}

/* ------------------------------------------------------------------ */
/* shared chrome                                                       */
/* ------------------------------------------------------------------ */

/// A tool can set this before its export returns null to explain why (reset on read).

class ToolScaffold extends StatelessWidget {
  final VTheme theme;
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? bottom;
  final GlobalKey? shotKey;
  /// When set, Save runs the edit on the original pixels instead of screenshotting the preview.
  final Future<Uint8List?> Function()? onExport;
  /// True while this screen holds a change the user would lose on a stray back.
  final bool dirty;
  /// What that change is, in the user's words.
  final String what;
  const ToolScaffold({
    super.key,
    required this.theme,
    required this.title,
    this.subtitle,
    required this.children,
    this.bottom,
    this.shotKey,
    this.onExport,
    this.dirty = false,
    this.what = 'This edit will be lost.',
  });

  static final ValueNotifier<bool> _saving = ValueNotifier<bool>(false);

  /// True while a save is running. Screens use it to disable any button that
  /// would start work on buffers the save is reading.
  static ValueNotifier<bool> get saving => _saving;

  Future<void> _save(BuildContext context) async {
    if (_saving.value) return;
    _saving.value = true;
    // the export runs on this isolate, so give the spinner one painted frame
    // before the heavy work starts: a 12 MP save otherwise looks hung
    await WidgetsBinding.instance.endOfFrame;
    try {
      await _save2(context);
    } finally {
      _saving.value = false;
    }
  }

  Future<void> _save2(BuildContext context) async {
    final String name = 'photoedit-${DateTime.now().millisecondsSinceEpoch}.png';
    final Future<Uint8List?> Function()? ex = onExport;
    kSaveScaled = false;
    if (ex != null) {
      kSaveFailMessage = null;
      final Stopwatch sw = Stopwatch()..start();
      Uint8List? b;
      try {
        b = await ex();
      } catch (e, st) {
        // An export that throws must say so: a Save that does nothing is the
        // worst outcome there is.
        debugPrint('save export threw: $e $st');
        kSaveFailMessage ??= 'Could not save the photo. Try again.';
        b = null;
      }
      debugPrint('save timing: bytes ready ${sw.elapsedMilliseconds} ms'
          '${b == null ? ' (nothing to save)' : ' (${b.length ~/ 1024} KB)'}');
      if (b != null) {
        final int tReady = sw.elapsedMilliseconds;
        final bool ok = await saveChecked(b, name);
        debugPrint('save timing: checked and written ${sw.elapsedMilliseconds} ms '
            '(blank check + write ${sw.elapsedMilliseconds - tReady} ms)');
        // the pill must go the moment the write is done, before anything else
        _saving.value = false;
        if (!context.mounted) return;
        if (!ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(kSaveFailMessage ?? 'That did not work on this photo'))),
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(kSaveScaled ? tr('Saved at a smaller size to fit this device.') : tr('Saved to your photos')),
          ),
        );
        return;
      }
    }
    if (ex != null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(kSaveFailMessage ?? 'That did not work on this photo'))),
      );
      return;
    }
    final ShotResult? r = await saveShot(shotKey!, name);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: Uri.base.queryParameters['autosave'] == '1'
            ? const Duration(hours: 1)
            : const Duration(seconds: 3),
        content: Text(r == null
            ? tr('That did not work on this photo')
            : (tr('Saved to your photos'))),
      ),
    );
  }

  static bool _autoSaveDone = false;

  @override
  Widget build(BuildContext context) {
    // dev deep link: ?autosave=1 saves once after the preview settles
    if (shotKey != null && !_autoSaveDone && Uri.base.queryParameters['autosave'] == '1') {
      _autoSaveDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final int d = int.tryParse(Uri.base.queryParameters['autodelay'] ?? '') ?? 2;
        await Future<void>.delayed(Duration(seconds: d));
        if (context.mounted) await _save(context);
      });
    }
    final Widget body = Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.arrow_back, color: theme.text, size: 20),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: headingStyle(theme, size: 15)),
                    if (subtitle != null)
                      Text(tr(subtitle!), maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle(theme, size: 11, muted: true)),
                  ],
                ),
              ),
              if (shotKey != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: ValueListenableBuilder<bool>(valueListenable: _saving, builder: (BuildContext c, bool busy, Widget? _) => FilledButton.icon(
                    onPressed: busy ? null : () => _save(context),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.download_outlined, size: 16),
                    label: Text(busy ? tr('Saving') : tr('Save')),
                  )),
                ),
            ],
          ),
        ),
        if (children.isNotEmpty && (children.first is ShotAspect || children.first is PinnedPreview))
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * kPreviewHeightFraction,
              child: children.first is PinnedPreview ? children.first : Center(child: children.first),
            ),
          ),
        Expanded(
            child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                children: (children.isNotEmpty && (children.first is ShotAspect || children.first is PinnedPreview))
                    ? children.sublist(1)
                    : children)),
      ],
    );
    // The action row is the scaffold's own bottom bar, not the tail of the
    // body. A message floats above a bottom bar; over the body it sat on top
    // of the buttons and ate the tap, so a tap on Remove spot did nothing at
    // all and the screen looked broken.
    final Widget? bottomBar = bottom == null
        ? null
        : Container(
            decoration: BoxDecoration(
              color: theme.bg,
              border: Border(top: BorderSide(color: theme.border.withOpacity(0.5), width: 1)),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[bottom!]),
            ),
          );
    final bool dark = theme.bg.computeLuminance() < 0.5;
    return LeaveGuard(
        dirty: dirty,
        what: tr(what),
        child: Theme(
      data: ThemeData(
        useMaterial3: true,
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 16)),
        colorScheme: ColorScheme.fromSeed(
          seedColor: theme.accent,
          brightness: dark ? Brightness.dark : Brightness.light,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            backgroundColor: theme.accent,
            foregroundColor: dark ? Colors.black : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(theme.variant == Variant.brutal ? 0 : 14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            foregroundColor: theme.text,
            side: BorderSide(color: theme.border, width: theme.borderWidth == 0 ? 1 : theme.borderWidth),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(theme.variant == Variant.brutal ? 0 : 14),
            ),
          ),
        ),
        textSelectionTheme: TextSelectionThemeData(cursorColor: theme.accent),
      ),
      child: Scaffold(
        backgroundColor: theme.bg,
        bottomNavigationBar: bottomBar,
        body: SafeArea(
          child: theme.glass ? Container(decoration: kGlassBackdrop, child: body) : body,
        ),
      ),
    ),
      );
  }
}

Widget statusChip(VTheme t, FeatureStatus s) => const SizedBox.shrink();

Widget sectionTitle(VTheme t, String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(text, style: headingStyle(t, size: 14)),
    );

Widget sliderRow(VTheme t, String label, double value, double min, double max, ValueChanged<double> onChanged,
    {VoidCallback? onStart, VoidCallback? onEnd}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(child: Text(tr(label), style: labelStyle(t, size: 12))),
        ],
      ),
      DragSlider(
        value: value,
        min: min,
        max: max,
        onChanged: onChanged,
        onStart: onStart,
        onEnd: onEnd,
      ),
    ],
  );
}


/// One stopwatch line per preview pass so the device log carries real numbers
/// ("speed <name>-preview-ms <ms>"). Passes that return at once because
/// another render is running are not logged.
Future<void> timedPreview(String name, Future<void> Function() f) async {
  final Stopwatch sw = Stopwatch()..start();
  await f();
  if (sw.elapsedMilliseconds >= 5) debugPrint('speed $name-preview-ms ${sw.elapsedMilliseconds}');
}

/// Largest long side a save may allocate, chosen BEFORE any big buffer is made.
/// A native out-of-memory kill cannot be caught, so the size is picked from the
/// phone's own memory and never tried and retried. Measured: a 12 MP Cutout peaks
/// near 546 MB, about 45 bytes per pixel; 60 is used here to leave a margin.
///   6 GB class and above: up to 4400 px, 4 to 6 GB: 3000, below 4 GB: 2400,
///   and never more than 45 percent of the memory that is free right now.
Future<int> pickSaveSide() async {
  int side = 4400;
  final (int, int)? mem = await readMemMb();
  if (mem != null) {
    final int total = mem.$1, avail = mem.$2;
    side = total >= 5500 ? 4400 : (total >= 3500 ? 3000 : 2400);
    final double fitPx = avail * 1048576 * 0.45 / 60;
    final int fitSide = math.sqrt(fitPx * 4 / 3).floor();
    if (fitSide < side) side = math.max(1800, fitSide);
  }
  debugPrint('speed save-pick $side (memory ${mem?.$1 ?? '?'} MB total, ${mem?.$2 ?? '?'} MB free)');
  return side;
}

/// First save attempt for the four services that used to cap at 3000 px:
/// AI Sky, Blur BG, Cutout and the segmentation path Hair. Full size when the
/// phone can hold it, and never below 3000, so this can only raise what those
/// services save, never lower it.
Future<int> pickCappedFirst() async {
  final int p = await pickSaveSide();
  final int first = p >= 4400 ? (1 << 30) : math.max(3000, p);
  debugPrint('speed save-first ${first > (1 << 29) ? 'full' : '$first'} (pick $p, floor 3000)');
  return first;
}

/// The sizes a save may try: the chosen one first, then smaller ones, as a
/// second safety net for failures the app can actually catch.
List<int> saveSteps(int first) {
  final List<int> out = <int>[first];
  for (final int s in const <int>[3000, 2400, 1800]) {
    if (s < first) out.add(s);
  }
  return out;
}

/// Marks the save as smaller than the photo that went in, so the user is told.
/// [outLong] is the long side of what was actually written.
/// Records that the saved picture is smaller than the photo the user brought in,
/// so the save message can say so. [srcLong] is the long side of that photo when
/// the screen already knows it (a screen that applied an edit at a smaller size
/// still has to report against the original).
Future<void> noteSaveSize(Uint8List? photoBytes, int outLong, {int? srcLong}) async {
  int src = srcLong ?? 0;
  if (src <= 0) {
    if (photoBytes == null) return;
    try {
      final ui.Size d = await imageDimsOf(photoBytes);
      src = math.max(d.width, d.height).round();
    } catch (e) {
      debugPrint('save note: source size unreadable ($e)');
      return;
    }
  }
  final bool smaller = outLong < src * 0.99;
  if (smaller) kSaveScaled = true;
  debugPrint('save note: out $outLong source $src ${smaller ? 'SMALLER' : 'same'}');
}

/// Shared preview height: fraction of the screen height. One value for every screen.
const double kPreviewHeightFraction = 0.46;

/// One shared before/after view: a draggable vertical divider with a handle,
/// small Original / Edited labels, and pinch zoom that moves both sides together.
class CompareView extends StatefulWidget {
  final Widget original;
  final Widget edited;
  final VTheme theme;
  const CompareView({super.key, required this.original, required this.edited, required this.theme});
  @override
  State<CompareView> createState() => _CompareViewState();
}

class _CompareViewState extends State<CompareView> {
  double _pos = 0.5;
  final TransformationController _tc = TransformationController();

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  Widget _layer(Widget w) => InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 6,
        child: SizedBox.expand(child: w),
      );

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext c, BoxConstraints k) {
      final double w = k.maxWidth;
      final double x = (_pos * w).clamp(0.0, w);
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _layer(widget.edited),
          ClipRect(clipper: _LeftClip(x), child: _layer(widget.original)),
          Positioned(left: x - 1, top: 0, bottom: 0, width: 2, child: const IgnorePointer(child: ColoredBox(color: Colors.white))),
          Positioned(left: 8, top: 8, child: IgnorePointer(child: _chip(tr('Original')))),
          Positioned(right: 8, top: 8, child: IgnorePointer(child: _chip(tr('Edited')))),
          Positioned(
            left: x - 32,
            top: 0,
            bottom: 0,
            width: 64,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (DragUpdateDetails d) {
                final RenderBox? rb = c.findRenderObject() as RenderBox?;
                if (rb == null) return;
                final double lx = rb.globalToLocal(d.globalPosition).dx;
                setState(() => _pos = (lx / w).clamp(0.0, 1.0));
              },
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x66000000), blurRadius: 6)],
                  ),
                  child: Icon(Icons.swap_horiz, size: 20, color: widget.theme.accent),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _LeftClip extends CustomClipper<Rect> {
  final double x;
  _LeftClip(this.x);
  @override
  Rect getClip(Size s) => Rect.fromLTWH(0, 0, x, s.height);
  @override
  bool shouldReclip(_LeftClip o) => o.x != x;
}

/// Marks the photo preview a tool wants pinned at the top of its screen.
class PinnedPreview extends StatelessWidget {
  final Widget child;
  const PinnedPreview({super.key, required this.child});
  @override
  Widget build(BuildContext context) => SizedBox.expand(child: child);
}

/// One-tap Compare for tools where the finger paints on the photo (a drag divider would fight the brush).
/// Same chip, same place, same meaning everywhere: Compare shows the true original, tap again for the edit.
class CompareChip extends StatelessWidget {
  final bool showingOriginal;
  final void Function(bool held) onHold;
  final VTheme theme;
  const CompareChip({super.key, required this.showingOriginal, required this.onHold, required this.theme});
  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned(
          left: 8,
          top: 8,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(10)),
              child: Text(showingOriginal ? tr('Original') : tr('Edited'),
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
        Positioned(
          bottom: 10,
          right: 10,
          child: Center(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => onHold(true),
              onPointerUp: (_) => onHold(false),
              onPointerCancel: (_) => onHold(false),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: showingOriginal ? theme.accent : const Color(0x99000000),
                  borderRadius: BorderRadius.circular(theme.variant == Variant.brutal ? 0 : 20),
                ),
                child: Text(tr('Hold to compare'),
                    style: TextStyle(fontSize: 11, color: showingOriginal ? Colors.black : Colors.white)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
