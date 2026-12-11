part of '../quick_tools.dart';

/* ------------------------------------------------------------------ */
/* Split view: two photos side by side                                 */
/* ------------------------------------------------------------------ */

class SplitViewScreen extends StatefulWidget {
  final String title;
  const SplitViewScreen({super.key, this.title = ''});

  @override
  State<SplitViewScreen> createState() => _SplitViewScreenState();
}

class _SplitViewScreenState extends State<SplitViewScreen> {
  final GlobalKey _shot = GlobalKey();
  late PhotoRef _left = const PhotoRef.empty();
  late PhotoRef _right = const PhotoRef.empty();
  bool _vertical = false;
  /// True once the user has put their own photo in either half. Only then is
  /// there an edit to lose, so only then does leaving ask.
  bool _changed = false;
  // the frame takes the photo's own shape: two halves side by side need twice
  // the width, stacked need half the height, or each half crops the picture.
  double _srcAspect = 3 / 4;

  void _readAspect(PhotoRef p) {
    photoAspect(p).then((double? a) {
      if (mounted && a != null && a > 0) setState(() => _srcAspect = a);
    });
  }

  double get _frameAspect {
    final double r = _vertical ? _srcAspect / 2 : _srcAspect * 2;
    return r.clamp(0.5, 2.2).toDouble();
  }

  @override
  void initState() {
    super.initState();
    // Two different real photos, bundled, so the frame reads as a frame and
    // works with no network. The fallback keeps one photo rather than an empty
    // half if an asset is ever missing.
    showcasePhoto(1).then((PhotoRef? a) async {
      final PhotoRef? b = await showcasePhoto(2);
      final PhotoRef? fallback = (a == null || b == null) ? await defaultPhoto() : null;
      final PhotoRef l = a ?? fallback ?? const PhotoRef.empty();
      final PhotoRef r = b ?? fallback ?? const PhotoRef.empty();
      if (!mounted) return;
      setState(() {
        _left = l;
        _right = r;
      });
      _readAspect(l);
    });
  }

  Widget _slot(PhotoRef p, void Function(PhotoRef) set) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          // Nothing to lose until the user has changed a half, so a first tap
          // must never ask about discarding edits that do not exist.
          if (!await askDiscardEdits(context, dirty: _changed, what: tr('This split view will be lost.'))) return;
          final PhotoRef? q = await pickPhoto();
          if (q != null && mounted) {
            setState(() => _changed = true);
            set(q);
            _readAspect(q);
          }
        },
        child: p.build(theme: currentTheme),
      );

  Future<Uint8List?> _export() => splitCompositeBytes(
        _left,
        _right,
        vertical: _vertical,
        srcAspect: _srcAspect,
        background: currentTheme.bg,
      );

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    // A visible seam: without it two similar photos read as one picture
    // duplicated, which is what he saw.
    final Widget seam = Container(
      width: _vertical ? double.infinity : 3,
      height: _vertical ? 3 : double.infinity,
      color: t.bg,
    );
    final List<Widget> sides = <Widget>[
      Expanded(child: _slot(_left, (PhotoRef p) => setState(() => _left = p))),
      seam,
      Expanded(child: _slot(_right, (PhotoRef p) => setState(() => _right = p))),
    ];
    return ToolScaffold(
      dirty: _changed,
      what: tr('This split view will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: widget.title,
      subtitle: tr('two photos in one frame'),
      bottom: OutlinedButton(
        onPressed: () => setState(() => _vertical = !_vertical),
        child: Text(_vertical ? tr('Side by side') : tr('Top and bottom')),
      ),
      children: <Widget>[
        ShotAspect(
          shotKey: _shot,
          aspectRatio: _frameAspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: _vertical ? Column(children: sides) : Row(children: sides),
          ),
        ),
        const SizedBox(height: 8),
        Text(tr('Tap either half to choose its photo.'), style: labelStyle(t, size: 11, muted: true)),
      ],
    );
  }
}




/// Composes the two photos at their own resolution on the CPU, the same
/// decode / isolate / PNG route that Cutout and Blur already save through on
/// the device. No GPU texture is made for the 13 MP result. Each half keeps the
/// frame's shape and is cover-cropped, so there is no letterbox band, and the
/// smaller photo sets the half size so nothing is enlarged.
Future<Uint8List?> splitCompositeBytes(
  PhotoRef left,
  PhotoRef right, {
  required bool vertical,
  required double srcAspect,
  required Color background,
}) async {
  try {
    if (left.isEmpty || right.isEmpty) return null;
    final Uint8List lb = left.bytes ?? await fetchBytes(left.url!);
    final Uint8List rb = right.bytes ?? await fetchBytes(right.url!);
    final P8Img a = await p8Decode(lb, 1 << 30);
    final P8Img b = await p8Decode(rb, 1 << 30);
    final double ha = srcAspect > 0 ? srcAspect : 3 / 4;
    final int halfW = vertical ? math.min(a.w, b.w) : (math.min(a.h, b.h) * ha).round();
    final int halfH = vertical ? (halfW / ha).round() : math.min(a.h, b.h);
    final int seam = math.max(2, (halfW * 0.018).round());
    final int ow = vertical ? halfW : halfW * 2 + seam;
    final int oh = vertical ? halfH * 2 + seam : halfH;
    final int bg = background.toARGB32();
    final Uint8List px = await compute<List<dynamic>, Uint8List>(_splitJob, <dynamic>[
      a.rgba, a.w, a.h, b.rgba, b.w, b.h, halfW, halfH, seam, vertical, ow, oh,
      (bg >> 16) & 255, (bg >> 8) & 255, bg & 255,
    ]);
    final Uint8List? png = await p8ToPng(px, ow, oh);
    debugPrint('split save-size ${ow}x$oh (sources ${a.w}x${a.h} and ${b.w}x${b.h})');
    return png;
  } catch (e, st) {
    debugPrint('split save failed: $e $st');
    kSaveFailMessage = 'Could not save the photo. Try again.';
    return null;
  }
}

Uint8List _splitJob(List<dynamic> a) {
  final Uint8List ra = a[0] as Uint8List, rb = a[3] as Uint8List;
  final int aw = a[1] as int, ah = a[2] as int, bw = a[4] as int, bh = a[5] as int;
  final int halfW = a[6] as int, halfH = a[7] as int, seam = a[8] as int;
  final bool vertical = a[9] as bool;
  final int ow = a[10] as int, oh = a[11] as int;
  final Uint8List out = Uint8List(ow * oh * 4);
  for (int i = 0; i < out.length; i += 4) {
    out[i] = a[12] as int;
    out[i + 1] = a[13] as int;
    out[i + 2] = a[14] as int;
    out[i + 3] = 255;
  }
  void place(Uint8List src, int sw, int sh, int dx, int dy) {
    final double sc = math.max(halfW / sw, halfH / sh);
    final double cw = halfW / sc, ch = halfH / sc;
    final double ox = (sw - cw) / 2, oy = (sh - ch) / 2;
    for (int y = 0; y < halfH; y++) {
      final double fy = math.min(sh - 1.001, oy + (y + 0.5) / sc - 0.5).clamp(0.0, sh - 1.001).toDouble();
      final int y0 = fy.floor();
      final double wy = fy - y0;
      for (int x = 0; x < halfW; x++) {
        final double fx = (ox + (x + 0.5) / sc - 0.5).clamp(0.0, sw - 1.001).toDouble();
        final int x0 = fx.floor();
        final double wx = fx - x0;
        final int i00 = (y0 * sw + x0) * 4, i01 = i00 + 4;
        final int i10 = i00 + sw * 4, i11 = i10 + 4;
        final int o = ((dy + y) * ow + dx + x) * 4;
        for (int c = 0; c < 3; c++) {
          final double top = src[i00 + c] * (1 - wx) + src[i01 + c] * wx;
          final double bot = src[i10 + c] * (1 - wx) + src[i11 + c] * wx;
          out[o + c] = (top * (1 - wy) + bot * wy + 0.5).toInt();
        }
        out[o + 3] = 255;
      }
    }
  }

  place(ra, aw, ah, 0, 0);
  if (vertical) {
    place(rb, bw, bh, 0, halfH + seam);
  } else {
    place(rb, bw, bh, halfW + seam, 0);
  }
  return out;
}
