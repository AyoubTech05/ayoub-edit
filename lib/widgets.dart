import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'i18n.dart';
import 'tools.dart' show PhotoRef, pickPhoto, kPreviewHeightFraction;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'datasets.dart';
import 'models.dart';
import 'variants.dart';

const Color kBg = Color(0xFF0D1210);
const Color kCard = Color(0xFF141D19);
const Color kLine = Color(0xFF1F2C26);
const Color kMuted = Color(0xFF7D9188);
const Color kKey = Color(0xFF79A08C);
const Color kAccent = Color(0xFF8FF0BB);
const Color kText = Color(0xFFE7EFE9);

const TextStyle kMono = TextStyle(fontSize: 11, color: kText, height: 1.3);
const TextStyle kMonoMuted = TextStyle(fontSize: 11, color: kMuted, height: 1.3);
const TextStyle kKeyStyle = TextStyle(fontSize: 10, color: kKey, height: 1.3);

Color colorFromHex(String hex, {Color fallback = const Color(0xFF000000)}) {
  var h = hex.trim();
  if (h.startsWith('#')) h = h.substring(1);
  if (h.length == 6) h = 'FF$h';
  if (h.length != 8) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(v);
}

String formatValue(dynamic v) {
  if (v == null) return 'null';
  if (v is String) return v.isEmpty ? '""' : v;
  if (v is num || v is bool) return v.toString();
  return jsonEncode(v);
}


/* ------------------------------------------------------------------ */
/* themed chrome shared by the collection screens                      */
/* ------------------------------------------------------------------ */

/// One header + scrolling body in the look of the selected variant, so the
/// collection screens stop falling back to the stock Material app bar.
Widget themedShell(
  BuildContext context,
  VTheme t, {
  required String title,
  String? subtitle,
  Widget? body,
  List<Widget>? children,
  Widget? bottom,
}) {
  final Widget content = body ??
      ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: children ?? const <Widget>[],
      );
  final bool dark = t.bg.computeLuminance() < 0.5;
  return Theme(
    data: ThemeData(
      useMaterial3: true,
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 128)),
      colorScheme: ColorScheme.fromSeed(
        seedColor: t.accent,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      scaffoldBackgroundColor: t.bg,
    ),
    child: Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: t.glass
            ? Container(decoration: kGlassBackdrop, child: _shellBody(context, t, title, subtitle, content, bottom))
            : _shellBody(context, t, title, subtitle, content, bottom),
      ),
    ),
  );
}

Widget _shellBody(BuildContext context, VTheme t, String title, String? subtitle, Widget content, Widget? bottom) {
  return Column(
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 8),
        child: Row(
          children: <Widget>[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(Icons.arrow_back, color: t.text, size: 20),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: headingStyle(t, size: 15)),
                  if (subtitle != null)
                    Text(tr(subtitle), maxLines: 1, overflow: TextOverflow.ellipsis, style: labelStyle(t, size: 11, muted: true)),
                ],
              ),
            ),
          ],
        ),
      ),
      Expanded(child: content),
      if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 14), child: bottom),
    ],
  );
}

/// A quiet grey block used while real data is still loading.
Widget skeletonBox(VTheme t, {double width = double.infinity, double height = 10}) {
  return Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: t.surfaceAlt,
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

/// Placeholder grid shown while a dataset is still being read.
Widget skeletonGrid(VTheme t) {
  return GridView.builder(
    padding: const EdgeInsets.all(10),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 0.70,
    ),
    itemCount: 9,
    itemBuilder: (BuildContext c, int i) => Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(t.radius),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: skeletonBox(t, height: double.infinity)),
          const SizedBox(height: 7),
          skeletonBox(t, width: 54, height: 8),
        ],
      ),
    ),
  );
}

/// Empty state: says what is missing and what to do next.
Widget emptyState(
  VTheme t, {
  IconData icon = Icons.image_outlined,
  String title = '',
  String note = '',
}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 30, color: t.muted),
          const SizedBox(height: 10),
          Text(title.isEmpty ? tr('Nothing here yet') : title,
              textAlign: TextAlign.center, style: labelStyle(t, size: 13)),
          if (note.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(note, textAlign: TextAlign.center, style: labelStyle(t, size: 10, muted: true)),
          ],
        ],
      ),
    ),
  );
}

/// Filled, rounded text field in the current theme instead of the stock
/// underlined one.
Widget themedField(
  VTheme t, {
  String? hint,
  TextEditingController? controller,
  ValueChanged<String>? onChanged,
}) {
  final BorderRadius r = BorderRadius.circular(t.variant == Variant.brutal ? 0 : 10);
  OutlineInputBorder b(Color c) => OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c));
  return TextField(
    controller: controller,
    onChanged: onChanged,
    style: TextStyle(fontSize: 12, color: t.text),
    decoration: InputDecoration(
      isDense: true,
      hintText: hint,
      hintStyle: TextStyle(fontSize: 12, color: t.muted),
      filled: true,
      fillColor: t.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: b(t.border),
      enabledBorder: b(t.border),
      focusedBorder: b(t.accent),
    ),
  );
}

/* ------------------------------------------------------------------ */
/* field rows                                                          */
/* ------------------------------------------------------------------ */

class FieldRows extends StatelessWidget {
  final Map<String, dynamic> data;
  final List<String> skip;
  const FieldRows(this.data, {super.key, this.skip = const <String>[]});

  @override
  Widget build(BuildContext context) {
    final keys = data.keys.where((k) => !skip.contains(k)).toList();
    return Container(
      decoration: BoxDecoration(
        color: kCard,
        border: Border.all(color: kLine),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < keys.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                      color: i == keys.length - 1 ? Colors.transparent : kLine),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 118,
                    child: Text(keys[i], style: kKeyStyle),
                  ),
                  Expanded(
                    child: SelectableText(formatValue(data[keys[i]]),
                        style: kMono),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* composition geometry                                                */
/* ------------------------------------------------------------------ */

class GeometryPainter extends CustomPainter {
  final Layout layout;
  final Map<int, ui.Image> images;
  GeometryPainter(this.layout, {this.images = const <int, ui.Image>{}});

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / (layout.width == 0 ? 1 : layout.width);
    final sy = size.height / (layout.height == 0 ? 1 : layout.height);
    canvas.drawRect(
        Offset.zero & size, Paint()..color = colorFromHex(layout.backgroundColor));
    final fill = Paint()..color = const Color(0xFF22322B);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = const Color(0xFF4F9C74);
    for (int idx = 0; idx < layout.concepts.length; idx++) {
      final Concept k = layout.concepts[idx];
      final ImageRef? im = k.image;
      if (im == null) continue;
      final double w = im.width * k.position.scale * sx;
      final double h = im.height * k.position.scale * sy;
      final double cx = k.position.cx * size.width;
      final double cy = k.position.cy * size.height;
      final Rect rect = Rect.fromCenter(
          center: Offset(cx, cy), width: w, height: h);
      canvas.save();
      if (k.position.rotation != 0) {
        canvas.translate(cx, cy);
        canvas.rotate(k.position.rotation * math.pi / 180);
        canvas.translate(-cx, -cy);
      }
      final ui.Image? loaded = images[idx];
      if (loaded != null) {
        canvas.drawImageRect(
          loaded,
          Rect.fromLTWH(
              0, 0, loaded.width.toDouble(), loaded.height.toDouble()),
          rect,
          Paint()..filterQuality = FilterQuality.medium,
        );
      } else {
        canvas.drawRect(rect, fill);
        canvas.drawRect(rect, stroke);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant GeometryPainter old) =>
      old.layout != layout || old.images.length != images.length;
}

/// Same geometry, but with the concept images fetched from the verified base.
class LayoutView extends StatefulWidget {
  final Layout layout;
  final String base;
  final bool loadImages;
  const LayoutView(this.layout, {super.key, this.base = '', this.loadImages = false});

  @override
  State<LayoutView> createState() => _LayoutViewState();
}

class _LayoutViewState extends State<LayoutView> {
  final Map<int, ui.Image> _images = <int, ui.Image>{};

  @override
  void initState() {
    super.initState();
    if (widget.loadImages) _load();
  }

  Future<void> _load() async {
    for (int i = 0; i < widget.layout.concepts.length; i++) {
      final ImageRef? im = widget.layout.concepts[i].image;
      if (im == null) continue;
      try {
        final Uint8List bytes = await fetchBytes(widget.base + im.path);
        final ui.Image img = await decodeImage(bytes);
        if (!mounted) return;
        setState(() => _images[i] = img);
      } catch (_) {
        // file missing on the CDN: the flat slot stays visible
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final double ratio =
        (widget.layout.height == 0) ? 1 : widget.layout.width / widget.layout.height;
    return AspectRatio(
      aspectRatio: ratio,
      child: CustomPaint(painter: GeometryPainter(widget.layout, images: _images)),
    );
  }
}

class GeometryView extends StatelessWidget {
  final Layout layout;
  const GeometryView(this.layout, {super.key});

  @override
  Widget build(BuildContext context) {
    final double ratio =
        (layout.height == 0) ? 1 : layout.width / layout.height;
    return AspectRatio(
      aspectRatio: ratio,
      child: CustomPaint(painter: GeometryPainter(layout)),
    );
  }
}

/* ------------------------------------------------------------------ */
/* tiles                                                               */
/* ------------------------------------------------------------------ */

Widget _missing(String text) {
  return const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[Color(0xFF1D2A24), Color(0xFF101614)],
      ),
    ),
    child: Center(
      child: Icon(Icons.image_outlined, size: 18, color: Color(0xFF4A5A52)),
    ),
  );
}

Widget thumbFor(ProtoItem item) {
  final String? url = item.imageUrl;
  if (url != null && url.isNotEmpty) {
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
          _missing(url),
    );
  }
  if (item.layout != null) {
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Center(child: GeometryView(item.layout!)),
    );
  }
  return _missing(item.pathText ?? 'null');
}

class TileCard extends StatelessWidget {
  final ProtoItem item;
  /// Null for reference tiles: no ripple, no press state, nothing to tap.
  final VoidCallback? onTap;
  const TileCard({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: currentTheme.surface,
          border: Border.all(color: currentTheme.border),
          borderRadius: BorderRadius.circular(currentTheme.radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AspectRatio(aspectRatio: 1, child: thumbFor(item)),
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 6, 7, 0),
              child: Text(
                item.cap,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w600, color: currentTheme.text),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 1, 7, 7),
              child: Text(
                item.sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: currentTheme.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ListRow extends StatelessWidget {
  final ProtoItem item;
  /// Null for reference rows: no ripple, no press state, nothing to tap.
  final VoidCallback? onTap;
  const ListRow({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final String? url = item.imageUrl;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: currentTheme.surface,
          border: Border.all(color: currentTheme.border),
          borderRadius: BorderRadius.circular(currentTheme.radius),
        ),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 44,
                height: 44,
                child: (url != null && url.isNotEmpty)
                    ? Image.network(url,
                        fit: BoxFit.cover,
                        errorBuilder: (BuildContext c, Object e,
                                StackTrace? s) =>
                            _missing(url))
                    : const ColoredBox(color: Color(0xFF0A0F0D)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(item.cap,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: currentTheme.text)),
                  Text(item.sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: currentTheme.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* sticker wall + before/after previews                                */
/* ------------------------------------------------------------------ */

class StickerWall extends StatelessWidget {
  final List<String> urls;
  const StickerWall(this.urls, {super.key});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        for (final String u in urls)
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              color: kCard,
              border: Border.all(color: kLine),
              borderRadius: BorderRadius.circular(9),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.network(u,
                fit: BoxFit.contain,
                errorBuilder:
                    (BuildContext c, Object e, StackTrace? s) => _missing(u)),
          ),
      ],
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
        child: Text(text,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: kKey)),
      );
}

class NetworkImageBlock extends StatelessWidget {
  final String url;
  const NetworkImageBlock(this.url, {super.key});
  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: const Color(0xFF0A0F0D),
        child: Image.network(url,
            fit: BoxFit.contain,
            errorBuilder:
                (BuildContext c, Object e, StackTrace? s) => _missing(url)),
      ),
    );
  }
}

class PreviewPairs extends StatelessWidget {
  final List<PresetPreview> previews;
  const PreviewPairs(this.previews, {super.key});
  @override
  Widget build(BuildContext context) {
    final List<Widget> out = <Widget>[];
    for (final PresetPreview p in previews) {
      if (p.imageUrl.isNotEmpty) {
        out.add(SectionLabel(tr('Before')));
        out.add(NetworkImageBlock(p.imageUrl));
      }
      if (p.resultUrl.isNotEmpty) {
        out.add(SectionLabel(tr('After')));
        out.add(NetworkImageBlock(p.resultUrl));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

/* ------------------------------------------------------------------ */
/* LUT filter demo: decode the LUT png from lut_url and apply it       */
/* ------------------------------------------------------------------ */

Future<Uint8List> fetchBytes(String url) async {
  final http.Response r = await http.get(Uri.parse(url));
  if (r.statusCode != 200) {
    throw StateError('HTTP ${r.statusCode} $url');
  }
  return r.bodyBytes;
}

Future<ui.Image> decodeImage(Uint8List bytes) async {
  final ui.Codec codec = await ui.instantiateImageCodec(bytes);
  final ui.FrameInfo frame = await codec.getNextFrame();
  return frame.image;
}

Future<ui.Image> scaleImage(ui.Image src, int width) async {
  final double ratio = src.height / src.width;
  final int w = width;
  final int h = (width * ratio).round();
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec);
  canvas.drawImageRect(
    src,
    Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  return rec.endRecording().toImage(w, h);
}

Future<Uint8List> rawRgba(ui.Image img) async {
  final ByteData? bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bd == null) throw StateError('rawRgba unavailable');
  return bd.buffer.asUint8List();
}

Future<ui.Image> imageFromPixels(Uint8List pixels, int w, int h) {
  final Completer<ui.Image> c = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888,
      (ui.Image img) => c.complete(img));
  return c.future;
}

class LutDemo extends StatefulWidget {
  final String lutUrl;
  final String sourceUrl;
  const LutDemo({super.key, required this.lutUrl, required this.sourceUrl});

  @override
  State<LutDemo> createState() => _LutDemoState();
}

class _LutDemoState extends State<LutDemo> {
  ui.Image? _before;
  ui.Image? _after;
  String? _error;
  bool _busy = true;
  Uint8List? _picked;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final Uint8List lutBytes = await fetchBytes(widget.lutUrl);
      final ui.Image lut = await decodeImage(lutBytes);
      final Uint8List srcBytes = _picked ?? await fetchBytes(widget.sourceUrl);
      final ui.Image full = await decodeImage(srcBytes);
      final ui.Image src = await scaleImage(full, 420);
      final int w = src.width;
      final int h = src.height;
      final Uint8List lutPx = await rawRgba(lut);
      final Uint8List px = await rawRgba(src);
      final Uint8List out = Uint8List.fromList(px);
      for (int i = 0; i < out.length; i += 4) {
        final int tb = out[i + 2] >> 2;
        final int tx = ((tb & 7) << 6) + (out[i] >> 2);
        final int ty = ((tb >> 3) << 6) + (out[i + 1] >> 2);
        final int o = (ty * 512 + tx) << 2;
        out[i] = lutPx[o];
        out[i + 1] = lutPx[o + 1];
        out[i + 2] = lutPx[o + 2];
      }
      final ui.Image after = await imageFromPixels(out, w, h);
      if (!mounted) return;
      setState(() {
        _before = src;
        _after = after;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  Future<void> _pick() async {
    try {
      final PhotoRef? picked = await pickPhoto();
      if (picked == null || picked.bytes == null) return;
      final Uint8List bytes = picked.bytes!;
      if (!mounted) return;
      setState(() {
        _picked = bytes;
        _busy = true;
        _error = null;
      });
      await _run();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_busy) {
      content = Padding(
        padding: const EdgeInsets.all(14),
        child: Text(tr('Applying the filter...'), style: kMonoMuted),
      );
    } else if (_error != null) {
      content = Padding(
        padding: const EdgeInsets.all(14),
        child: Text(_error!, style: const TextStyle(fontSize: 11, color: kMuted)),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SectionLabel(tr(_picked == null ? 'Original' : 'Your photo')),
          RawImage(image: _before, fit: BoxFit.contain),
          SectionLabel(tr('With filter')),
          RawImage(image: _after, fit: BoxFit.contain),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.photo_library, size: 16),
            label: Text(tr('Choose photo'), style: TextStyle(fontSize: 11)),
          ),
        ),
        content,
      ],
    );
  }
}


/* ---------- one-shot LUT application (used by the editor screen) ---------- */
final Map<String, ui.Image> _srcCache = <String, ui.Image>{};
final Map<String, Uint8List> _lutCache = <String, Uint8List>{};

Future<ui.Image> applyLutToUrl(String photoUrl, String lutUrl, {int maxSide = 480}) async {
  final String ck = maxSide == 480 ? photoUrl : '$photoUrl@$maxSide';
  ui.Image? src = _srcCache[ck];
  if (src == null) {
    final ui.Image full = await decodeImage(await fetchBytes(photoUrl));
    src = await scaleImage(full, maxSide);
    _srcCache[ck] = src;
  }
  Uint8List? lutPx = _lutCache[lutUrl];
  if (lutPx == null) {
    final ui.Image lut = await decodeImage(await fetchBytes(lutUrl));
    lutPx = await rawRgba(lut);
    _lutCache[lutUrl] = lutPx;
  }
  final int w = src.width;
  final int h = src.height;
  final Uint8List px = await rawRgba(src);
  final Uint8List out = Uint8List.fromList(px);
  for (int i = 0; i < out.length; i += 4) {
    final int tb = out[i + 2] >> 2;
    final int tx = ((tb & 7) << 6) + (out[i] >> 2);
    final int ty = ((tb >> 3) << 6) + (out[i + 1] >> 2);
    final int o = (ty * 512 + tx) << 2;
    out[i] = lutPx[o];
    out[i + 1] = lutPx[o + 1];
    out[i + 2] = lutPx[o + 2];
  }
  return imageFromPixels(out, w, h);
}

/// Reads the EXIF orientation (1..8) of a JPEG and the offset of its value, or null.
({int o, int at, bool le})? _exifOrientation(Uint8List d) {
  if (d.length < 12 || d[0] != 0xFF || d[1] != 0xD8) return null;
  int i = 2;
  while (i + 4 < d.length) {
    if (d[i] != 0xFF) return null;
    final int m = d[i + 1];
    if (m == 0xDA || m == 0xD9) return null;
    final int len = (d[i + 2] << 8) | d[i + 3];
    if (m == 0xE1 && i + 10 < d.length && d[i + 4] == 0x45 && d[i + 5] == 0x78 && d[i + 6] == 0x69 && d[i + 7] == 0x66) {
      final int t = i + 10; // TIFF header
      final bool le = d[t] == 0x49;
      int r16(int p) => le ? (d[p] | (d[p + 1] << 8)) : ((d[p] << 8) | d[p + 1]);
      int r32(int p) => le
          ? (d[p] | (d[p + 1] << 8) | (d[p + 2] << 16) | (d[p + 3] << 24))
          : ((d[p] << 24) | (d[p + 1] << 16) | (d[p + 2] << 8) | d[p + 3]);
      final int ifd = t + r32(t + 4);
      if (ifd + 2 > d.length) return null;
      final int n = r16(ifd);
      for (int k = 0; k < n; k++) {
        final int e = ifd + 2 + k * 12;
        if (e + 12 > d.length) return null;
        if (r16(e) == 0x0112) return (o: r16(e + 8), at: e + 8, le: le);
      }
      return null;
    }
    i += 2 + len;
  }
  return null;
}

/// Makes a photo's pixels upright and removes any chance of two decoders disagreeing:
/// the EXIF turn is applied by hand, the tag is cleared, and the result is stored without a tag.
/// The size the preview box is actually drawn at, in device pixels.
///
/// The box is a fixed fraction of the screen height, and device pixels are not
/// logical pixels: on a 1080-wide phone at density 2.75 that is about 1080 px
/// across, not the 400 logical pixels a layout number would suggest. Processing
/// below that size means the picture is upscaled on the way to the screen and
/// reads soft next to the photo the user started with.
int previewLongSide(BuildContext context, {int fallback = 900}) {
  try {
    final MediaQueryData m = MediaQuery.of(context);
    final double w = m.size.width * m.devicePixelRatio;
    final double h = m.size.height * m.devicePixelRatio * kPreviewHeightFraction;
    final double l = math.max(w, h);
    if (!l.isFinite || l <= 0) return fallback;
    return l.round().clamp(720, 1600);
  } catch (_) {
    return fallback;
  }
}

/// The Original half of a before/after comparison.
///
/// It is decoded to the same long side as the Edited half on purpose. Drawing
/// the Original from the full photo and the Edited from the preview hands the
/// eye a sharp picture to compare against a soft one, and the difference reads
/// as the edit losing quality even when the edit only changes colour.
Image compareOriginal(Uint8List bytes, int longSide, {double? aspect}) {
  final bool portrait = aspect != null && aspect < 1.0;
  return Image.memory(
    bytes,
    cacheWidth: portrait ? null : longSide,
    cacheHeight: portrait ? longSide : null,
    fit: BoxFit.contain,
    gaplessPlayback: true,
  );
}

/// Pixel size of an encoded photo without decoding the pixels themselves.
/// Reading the header costs a few milliseconds where a full decode of a 12 MP
/// photo costs a full pass over twelve million pixels.
Future<ui.Size> imageDimsOf(Uint8List bytes) async {
  final ui.ImmutableBuffer buf = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.ImageDescriptor d = await ui.ImageDescriptor.encoded(buf);
  final ui.Size size = ui.Size(d.width.toDouble(), d.height.toDouble());
  d.dispose();
  buf.dispose();
  return size;
}

/// Oversized photos are scaled down to [maxSide]. Photos that need nothing come back untouched.
Future<Uint8List> normalizeUpright(Uint8List bytes, {int maxSide = 4400}) async {
  try {
    final ({int o, int at, bool le})? ex = _exifOrientation(bytes);
    final int o = ex?.o ?? 1;
    if (ex != null && o >= 2 && o <= 8) {
      final Uint8List d = Uint8List.fromList(bytes);
      if (ex.le) {
        d[ex.at] = 1;
        d[ex.at + 1] = 0;
      } else {
        d[ex.at] = 0;
        d[ex.at + 1] = 1;
      }
      final ui.Image src = await decodeImage(d);
      final double w = src.width.toDouble(), h = src.height.toDouble();
      final bool swap = o >= 5;
      final double ow = swap ? h : w, oh = swap ? w : h;
      final double sc = math.max(ow, oh) > maxSide ? maxSide / math.max(ow, oh) : 1.0;
      final int tw = (ow * sc).round(), th = (oh * sc).round();
      double a = 1, b = 0, c = 0, dd = 1, tx = 0, ty = 0;
      switch (o) {
        case 2: a = -1; tx = w;
        case 3: a = -1; dd = -1; tx = w; ty = h;
        case 4: dd = -1; ty = h;
        case 5: a = 0; b = 1; c = 1; dd = 0;
        case 6: a = 0; b = -1; c = 1; dd = 0; tx = h;
        case 7: a = 0; b = -1; c = -1; dd = 0; tx = h; ty = w;
        case 8: a = 0; b = 1; c = -1; dd = 0; ty = w;
      }
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      cv.scale(sc, sc);
      cv.transform(Float64List.fromList(<double>[a, c, 0, 0, b, dd, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1]));
      cv.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
      final ui.Image out = await rec.endRecording().toImage(tw, th);
      src.dispose();
      final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
      out.dispose();
      return png == null ? bytes : png.buffer.asUint8List();
    }
    // no turn needed: only shrink an oversized photo
    final ui.Size dims0 = await imageDimsOf(bytes);
    final int w0 = dims0.width.round(), h0 = dims0.height.round();
    final int long = math.max(w0, h0);
    if (long <= maxSide) return bytes;
    final double sc = maxSide / long;
    final ui.Codec c2 = await ui.instantiateImageCodec(bytes,
        targetWidth: (w0 * sc).round(), targetHeight: (h0 * sc).round());
    final ui.Image im = (await c2.getNextFrame()).image;
    final ByteData? png = await im.toByteData(format: ui.ImageByteFormat.png);
    im.dispose();
    return png == null ? bytes : png.buffer.asUint8List();
  } catch (_) {
    return bytes;
  }
}


/// A slider whose handle belongs to the finger, not to the render.
/// The value is kept here while the finger is down, so a slow picture can never
/// hold the handle back; the screen reads the value through [onChanged] and
/// paints whenever it is ready.
class DragSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  const DragSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onStart,
    this.onEnd,
  });
  @override
  State<DragSlider> createState() => _DragSliderState();
}

class _DragSliderState extends State<DragSlider> {
  // Set while the finger is on the slider. The screen's value is adopted again
  // the moment the finger lifts, so undo and presets still show up.
  double? _held;

  // Android reads a swipe that starts near a screen edge as its back gesture.
  // Measured on the Filters row: the slider's touch box ended 18 dp from the
  // right edge, inside the 20 dp back zone. Every slider now keeps its touch
  // area this far from both edges, wherever its parent puts it.
  static const double kEdgeGap = 40;
  final GlobalKey _boxKey = GlobalKey();
  double _padLeft = 0;
  double _padRight = 0;

  void _fitEdges() {
    final BuildContext? c = _boxKey.currentContext;
    if (c == null || !mounted) return;
    final RenderBox? b = c.findRenderObject() as RenderBox?;
    if (b == null || !b.hasSize) return;
    final double w = MediaQuery.of(context).size.width;
    final Offset o = b.localToGlobal(Offset.zero);
    final double left = o.dx - _padLeft;
    final double right = o.dx + b.size.width + _padRight;
    final double wantLeft = (kEdgeGap - left).clamp(0.0, 400.0);
    final double wantRight = (kEdgeGap - (w - right)).clamp(0.0, 400.0);
    if ((wantLeft - _padLeft).abs() > 0.5 || (wantRight - _padRight).abs() > 0.5) {
      setState(() {
        _padLeft = wantLeft;
        _padRight = wantRight;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final double v = (_held ?? widget.value).clamp(widget.min, widget.max);
    WidgetsBinding.instance.addPostFrameCallback((Duration _) => _fitEdges());
    return Padding(
      padding: EdgeInsets.only(left: _padLeft, right: _padRight),
      child: KeyedSubtree(
        key: _boxKey,
        child: _slider(t, v),
      ),
    );
  }

  Widget _slider(VTheme t, double v) {
    return SliderTheme(
      data: SliderThemeData(
        activeTrackColor: t.accent,
        inactiveTrackColor: t.border,
        thumbColor: t.accent,
        overlayShape: SliderComponentShape.noOverlay,
        trackHeight: 2,
      ),
      child: Slider(
        value: v,
        min: widget.min,
        max: widget.max,
        onChangeStart: (double x) {
          setState(() => _held = x);
          widget.onStart?.call();
        },
        onChanged: (double x) {
          setState(() => _held = x);
          widget.onChanged(x);
        },
        onChangeEnd: (double x) {
          setState(() => _held = null);
          widget.onEnd?.call();
        },
      ),
    );
  }
}

/// Runs one render at a time and keeps only the newest request. A request that
/// arrives while a render is running replaces the pending one instead of
/// queueing behind it, so a drag never builds up a backlog of stale frames.
class PreviewPump {
  PreviewPump(this._run);
  final Future<void> Function() _run;
  bool _running = false;
  bool _pending = false;
  bool _disposed = false;
  bool get running => _running;
  bool get disposed => _disposed;

  void kick() {
    if (_disposed) return;
    if (_running) {
      _pending = true;
      return;
    }
    _running = true;
    _loop();
  }

  /// Stops the pump for good. Call this from the owner's dispose: a pass that
  /// is already in flight finishes, but nothing queued runs and nothing new
  /// starts, so a disposed screen can never be asked to rebuild.
  void dispose() {
    _disposed = true;
    _pending = false;
  }

  Future<void> _loop() async {
    try {
      do {
        _pending = false;
        if (_disposed) break;
        await _run();
      } while (_pending && !_disposed);
    } catch (e, st) {
      // a failed pass must never escape as an unhandled error
      debugPrint('preview pass failed: $e $st');
    } finally {
      _running = false;
    }
  }
}

/// Android reads a swipe that starts near a screen edge as its back gesture,
/// and a full-screen edit holds a photo plus every change made to it. This
/// refuses that back while there is something to lose, and asks first in words
/// that name what goes. The top-left back arrow goes through the same gate, so
/// leaving is always one deliberate tap and never a side effect of a thumb.
class LeaveGuard extends StatefulWidget {
  final bool dirty;
  final String what;
  final Widget child;
  const LeaveGuard({
    super.key,
    required this.dirty,
    required this.child,
    this.what = 'This edit will be lost.',
  });

  @override
  State<LeaveGuard> createState() => _LeaveGuardState();
}

class _LeaveGuardState extends State<LeaveGuard> {
  // Set once the user has said to leave, so the pop we then ask for is allowed.
  bool _leaving = false;

  Future<void> _ask() async {
    final VTheme t = currentTheme;
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(tr('Leave without saving?'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.text)),
        content: Text(tr(widget.what), style: TextStyle(fontSize: 13, color: t.text)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(tr('Keep editing'), style: TextStyle(color: t.accent)),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(tr('Discard'), style: TextStyle(color: t.accent)),
          ),
        ],
      ),
    );
    if (go == true && mounted) {
      setState(() => _leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _leaving || !widget.dirty,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop || _leaving) return;
        _ask();
      },
      child: widget.child,
    );
  }
}

/// Asked before a screen replaces the photo it is already working on. Same
/// wording and the same two buttons as LeaveGuard, so the app sounds like one
/// app. Returns true when it is fine to go on; a dismissed dialog counts as
/// keep, so cancelling never opens the picker.
Future<bool> askDiscardEdits(
  BuildContext context, {
  required bool dirty,
  String what = 'This edit will be lost.',
}) async {
  if (!dirty) return true;
  final VTheme t = currentTheme;
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext c) => AlertDialog(
      backgroundColor: t.surface,
      title: Text(tr('Replace this photo?'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: t.text)),
      content: Text(tr(what), style: TextStyle(fontSize: 13, color: t.text)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(c).pop(false),
          child: Text(tr('Keep editing'), style: TextStyle(color: t.accent)),
        ),
        TextButton(
          onPressed: () => Navigator.of(c).pop(true),
          child: Text(tr('Discard'), style: TextStyle(color: t.accent)),
        ),
      ],
    ),
  );
  return go == true;
}
