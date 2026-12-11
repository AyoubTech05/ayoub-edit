part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* Stickers: pick a pack, tap to place, drag / pinch / rotate, save    */
/* ------------------------------------------------------------------ */

/// Plain readable pack name from the pack id in the supplied stickers file.
const Map<String, String> _kPackNames = <String, String>{
  'occasion-stickers': 'Occasions',
  'tet-sticker': 'Lunar New Year',
  'draw': 'Doodles',
  'songkran': 'Water Festival',
  'women-day': "Women's Day",
  'mother-day': "Mother's Day",
  '2-9-sticker': 'Party',
  'onomatopoeias-sticker': 'Sound Words',
  'for-sale-sticker': 'For Sale',
  'retro-positive-lettering-sticker': 'Retro Lettering',
  'lettering-and-positivity-sticker': 'Positive Words',
  'lettering-and-greetings-sticker': 'Greetings',
  'cute-plump-seal-stickers': 'Seals',
  'yellow-cat-activity-sticker': 'Yellow Cat',
  'animals-hugging-food-sticker': 'Animals and Food',
  'bernie-the-cat-summer-sticker': 'Bernie Summer',
  'bernie-the-cat-business-sticker': 'Bernie at Work',
  'ronnie-the-bunny-emoticons-sticker': 'Ronnie the Bunny',
  'cute-avocado-sticker': 'Avocado',
  'speech-bubble-sticker': 'Speech Bubbles',
  'typography-sticker': 'Typography',
  'quotes-sticker': 'Quotes',
  'animal-gif': 'Animals',
  'white-line-gif': 'White Line',
};

String _stickerPackName(String id, int dupIndex) {
  final String? fixed = _kPackNames[id];
  if (fixed != null) return dupIndex > 0 ? '$fixed ${dupIndex + 1}' : fixed;
  String s = id.replaceAll('_', '-').toLowerCase();
  final RegExp noise = RegExp(r'(^|-)(stickers?|gif)(?=-|$)');
  s = s.replaceAll(noise, '');
  s = s.replaceAll(RegExp(r'^-+|-+$'), '');
  final List<String> parts = s.split('-').where((String e) => e.isNotEmpty).toList();
  if (parts.isEmpty || parts.every((String e) => int.tryParse(e) != null)) {
    return 'Sticker set ${dupIndex + 1}';
  }
  final String name = parts.map((String e) => e[0].toUpperCase() + e.substring(1)).join(' ');
  return dupIndex > 0 ? '$name ${dupIndex + 1}' : name;
}

class _PackInfo {
  final String name;
  final String icon;
  final List<String> urls;
  const _PackInfo(this.name, this.icon, this.urls);
}

class _Alpha {
  final Uint8List a;
  final int w, h;
  final Rect bounds; // opaque bounds in image pixels
  const _Alpha(this.a, this.w, this.h, this.bounds);

  /// True when something visible is at (x, y) image px, or just beside it so thin shapes stay tappable.
  bool opaqueNear(double x, double y, double reach) {
    final int r = reach.round().clamp(0, 30);
    for (int dy = -r; dy <= r; dy += 3) {
      for (int dx = -r; dx <= r; dx += 3) {
        final int px = (x + dx).round(), py = (y + dy).round();
        if (px < 0 || py < 0 || px >= w || py >= h) continue;
        if (a[py * w + px] > 24) return true;
      }
    }
    return false;
  }
}

class _Placed {
  final String url;
  final ui.Image image;
  final _Alpha info;
  double cx; // centre, fraction of photo width
  double cy; // centre, fraction of photo height
  double size; // sticker width as fraction of photo width
  double rot; // radians
  _Placed(this.url, this.image, this.info, this.cx, this.cy, this.size, this.rot);
  _Placed copy() => _Placed(url, image, info, cx, cy, size, rot);

  /// Opaque bounds relative to the sticker centre, for a sticker drawn sw wide.
  Rect localBounds(double sw) {
    final double k = sw / image.width;
    final Rect b = info.bounds;
    return Rect.fromLTRB((b.left - image.width / 2) * k, (b.top - image.height / 2) * k,
        (b.right - image.width / 2) * k, (b.bottom - image.height / 2) * k);
  }
  // height / width of the sticker bitmap
  double get aspect => image.height / image.width;
}

final Map<String, ui.Image> _stickerImageCache = <String, ui.Image>{};
final Map<String, _Alpha> _stickerAlphaCache = <String, _Alpha>{};

Future<ui.Image> _stickerImage(String url) async {
  final ui.Image? c = _stickerImageCache[url];
  if (c != null) return c;
  final ui.Image im = await decodeImage(await fetchBytes(url));
  final Uint8List rgba = await rawRgba(im);
  final int w = im.width, h = im.height;
  final Uint8List a = Uint8List(w * h);
  int minX = w, minY = h, maxX = -1, maxY = -1;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int v = rgba[(y * w + x) * 4 + 3];
      a[y * w + x] = v;
      if (v > 24) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  final Rect b = maxX < 0
      ? Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble())
      : Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX + 1.0, maxY + 1.0);
  _stickerAlphaCache[url] = _Alpha(a, w, h, b);
  _stickerImageCache[url] = im;
  return im;
}

class StickersScreen extends StatefulWidget {
  final Variant variant;
  const StickersScreen({super.key, this.variant = Variant.darkPro});

  @override
  State<StickersScreen> createState() => _StickersScreenState();
}

class _StickersScreenState extends State<StickersScreen> {
  late PhotoRef _photo = const PhotoRef.empty();
  double _ratio = 3 / 4;
  List<_PackInfo> _packs = <_PackInfo>[];
  int _pack = 0;
  final List<_Placed> _items = <_Placed>[];
  int _sel = -1;
  bool _before = false;
  bool _loadingSticker = false;
  final List<List<_Placed>> _undo = <List<_Placed>>[];
  Size _box = Size.zero;
  bool _offline = false;
  double _baseSize = 0.3, _baseRot = 0;

  @override
  void initState() {
    super.initState();
    defaultPhoto().then(_load);
    _loadPacks();
  }

  Future<void> _loadPacks() async {
    try {
      final dynamic j = await loadJson('assets/data/stickers.json');
      final Map<String, int> seen = <String, int>{};
      final List<_PackInfo> out = <_PackInfo>[];
      for (final dynamic e in (j['sticker_group'] as List<dynamic>)) {
        final String id = '${e['id']}';
        final int d = seen[id] ?? 0;
        seen[id] = d + 1;
        final List<String> urls = <String>[for (final dynamic u in (e['stickers'] as List<dynamic>)) '$u'];
        if (urls.isEmpty) continue;
        out.add(_PackInfo(_stickerPackName(id, d), '${e['icon_url']}', urls));
      }
      if (!mounted) return;
      if (mounted) setState(() => _packs = out);
    } catch (_) {}
  }

  Future<void> _load(PhotoRef p) async {
    double r = 3 / 4;
    try {
      final Uint8List b = p.bytes ?? await fetchBytes(p.url!);
      final ui.Image im = await decodeImage(b);
      r = im.width / im.height;
      im.dispose();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _photo = p;
        _ratio = r;
        _items.clear();
        _undo.clear();
        _sel = -1;
      });
    }
  }

  void _push() {
    _undo.add(<_Placed>[for (final _Placed p in _items) p.copy()]);
    if (_undo.length > 40) _undo.removeAt(0);
  }

  Future<void> _place(String url) async {
    if (_loadingSticker || _photo.isEmpty) return;
    setState(() => _loadingSticker = true);
    try {
      final ui.Image im = await _stickerImage(url);
      if (!mounted) return;
      setState(() {
        _push();
        // Default spot: a lower corner, inset from the edges, about a quarter of the shorter edge,
        // so a new sticker never lands on the middle of the photo where faces usually are.
        final double bw = _box.width <= 0 ? 1 : _box.width, bh = _box.height <= 0 ? 1 : _box.height;
        final double size = (0.25 * math.min(bw, bh) / bw).clamp(0.1, 0.5);
        final double sw = size * bw, sh = sw * im.height / im.width;
        final int n = _items.length;
        final double inset = 0.04 * math.min(bw, bh);
        final double fx = (n % 2 == 0) ? (bw - inset - sw / 2) : (inset + sw / 2);
        final double fy = bh - inset - sh / 2 - (n ~/ 2 % 3) * sh * 0.9;
        _items.add(_Placed(url, im, _stickerAlphaCache[url]!, (fx / bw).clamp(0.0, 1.0), (fy / bh).clamp(0.0, 1.0), size, 0));
        _sel = _items.length - 1;
        _before = false;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('That sticker did not load. Check your connection.'))));
      }
    }
    if (mounted) setState(() => _loadingSticker = false);
  }

  /// Which placed sticker is under a point (fractions of the photo box), topmost first.
  bool _active = false;
  bool _pending = false; // first finger landed near the selected sticker; a second finger turns it into a pinch

  /// True when a point is on or very near the selected sticker (used to let a two-finger pinch start slightly off it).
  bool _nearSel(Offset f) {
    if (_sel < 0 || _sel >= _items.length) return false;
    final _Placed s = _items[_sel];
    final double w = _box.width, h = _box.height, sw = s.size * w;
    final Offset d = Offset(f.dx * w - s.cx * w, f.dy * h - s.cy * h);
    final double c = math.cos(-s.rot), sn = math.sin(-s.rot);
    return s.localBounds(sw).inflate(28).contains(Offset(d.dx * c - d.dy * sn, d.dx * sn + d.dy * c));
  }

  int _hit(Offset f) {
    final double w = _box.width, h = _box.height;
    for (int i = _items.length - 1; i >= 0; i--) {
      final _Placed s = _items[i];
      final double sw = s.size * w;
      final Offset d = Offset(f.dx * w - s.cx * w, f.dy * h - s.cy * h);
      final double c = math.cos(-s.rot), sn = math.sin(-s.rot);
      final double lx = d.dx * c - d.dy * sn, ly = d.dx * sn + d.dy * c;
      if (!s.localBounds(sw).inflate(4).contains(Offset(lx, ly))) continue;
      // check the real shape, not the transparent padding
      final double k = s.image.width / sw;
      if (s.info.opaqueNear(lx * k + s.image.width / 2, ly * k + s.image.height / 2, 4 * k)) return i;
    }
    return -1;
  }

  void _delete() {
    if (_sel < 0 || _sel >= _items.length) return;
    setState(() {
      _push();
      _items.removeAt(_sel);
      _sel = -1;
    });
  }

  Future<Uint8List?> _export() async {
    if (_photo.isEmpty) return null;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Image src = await decodeImage(bytes);
      final int w = src.width, h = src.height;
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      cv.drawImage(src, Offset.zero, Paint()..filterQuality = FilterQuality.high);
      for (final _Placed s in _items) {
        final double sw = s.size * w, sh = sw * s.aspect;
        cv.save();
        cv.translate(s.cx * w, s.cy * h);
        cv.rotate(s.rot);
        cv.drawImageRect(
          s.image,
          Rect.fromLTWH(0, 0, s.image.width.toDouble(), s.image.height.toDouble()),
          Rect.fromCenter(center: Offset.zero, width: sw, height: sh),
          Paint()..filterQuality = FilterQuality.high,
        );
        cv.restore();
      }
      final ui.Image out = await rec.endRecording().toImage(w, h);
      final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } catch (e) {
      return null;
    }
  }

  Widget _canvas(VTheme t) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: AspectRatio(
          aspectRatio: _ratio,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints bc) {
              _box = Size(bc.maxWidth, bc.maxHeight);
              final double w = _box.width, h = _box.height;
              return ClipRRect(
                borderRadius: BorderRadius.circular(t.radius),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (TapUpDetails d) {
                    final int i = _hit(Offset(d.localPosition.dx / w, d.localPosition.dy / h));
                    setState(() => _sel = i);
                  },
                  onScaleStart: (ScaleStartDetails d) {
                    final int i = _hit(Offset(d.localFocalPoint.dx / w, d.localFocalPoint.dy / h));
                    if (i >= 0) _sel = i;
                    _active = i >= 0 || (d.pointerCount > 1 && _nearSel(Offset(d.localFocalPoint.dx / w, d.localFocalPoint.dy / h)));
                    _pending = !_active && _nearSel(Offset(d.localFocalPoint.dx / w, d.localFocalPoint.dy / h));
                    if (_active && _sel >= 0) {
                      _push();
                      _baseSize = _items[_sel].size;
                      _baseRot = _items[_sel].rot;
                    }
                    setState(() {});
                  },
                  onScaleUpdate: (ScaleUpdateDetails d) {
                    if (!_active && _pending && d.pointerCount > 1 && _sel >= 0 && _sel < _items.length) {
                      _active = true;
                      _push();
                      _baseSize = _items[_sel].size;
                      _baseRot = _items[_sel].rot;
                      return;
                    }
                    if (!_active || _sel < 0 || _sel >= _items.length) return;
                    final _Placed s = _items[_sel];
                    setState(() {
                      s.cx = (s.cx + d.focalPointDelta.dx / w).clamp(0.0, 1.0);
                      s.cy = (s.cy + d.focalPointDelta.dy / h).clamp(0.0, 1.0);
                      if (d.pointerCount > 1) {
                        s.size = (_baseSize * d.scale).clamp(0.05, 1.2);
                        s.rot = _baseRot + d.rotation;
                      }
                    });
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      _photo.build(fit: BoxFit.fill, theme: t),
                      if (!_before)
                        CustomPaint(
                          painter: _StickerLayer(_items, _sel, t.accent),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = themeFor(widget.variant);
    final _PackInfo? pack = _packs.isEmpty ? null : _packs[_pack];
    return ToolScaffold(
      dirty: _items.isNotEmpty,
      what: tr('These stickers will be lost.'),
      theme: t,
      shotKey: GlobalKey(),
      onExport: _export,
      title: tr('Stickers'),
      subtitle: tr('tap to add, drag and pinch to fit'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: _undo.isEmpty ? null : () => setState(() {
                _items
                  ..clear()
                  ..addAll(_undo.removeLast());
                _sel = -1;
              }),
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              onPressed: _sel < 0 ? null : _delete,
              child: Text(tr('Delete')),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _before = !_before),
              child: Text(_before ? tr('After') : tr('Before')),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _items.isNotEmpty, what: 'These stickers will be lost.')) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) await _load(p);
              },
              child: Text(tr('Photo')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        _canvas(t),
        const SizedBox(height: 10),
        SizedBox(
          height: 46,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: _packs.length,
            itemBuilder: (BuildContext c, int i) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() {
                  _pack = i;
                  _offline = false;
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: cardDecoration(t, selected: _pack == i),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 30,
                        height: 30,
                        child: Image.network(_packs[i].icon, fit: BoxFit.contain,
                            errorBuilder: (BuildContext c, Object e, StackTrace? s) => const SizedBox()),
                      ),
                      const SizedBox(width: 6),
                      Text(_packs[i].name,
                          style: TextStyle(
                              fontSize: 12,
                              color: t.variant == Variant.brutal && _pack == i ? Colors.white : t.text)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_offline)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(tr("Stickers can't load right now. Check your connection and try again."),
                style: labelStyle(t, size: 12, muted: true)),
          ),
        if (pack == null)
          const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final String u in pack.urls)
                GestureDetector(
                  onTap: () => _place(u),
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: cardDecoration(t),
                    padding: const EdgeInsets.all(4),
                    child: Image.network(u, fit: BoxFit.contain,
                        errorBuilder: (BuildContext c, Object e, StackTrace? s) {
                          if (!_offline) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !_offline) setState(() => _offline = true);
                            });
                          }
                          return Icon(Icons.cloud_off_outlined, size: 20, color: t.muted);
                        }),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _StickerLayer extends CustomPainter {
  final List<_Placed> items;
  final int sel;
  final Color accent;
  _StickerLayer(this.items, this.sel, this.accent);

  @override
  void paint(Canvas cv, Size size) {
    for (int i = 0; i < items.length; i++) {
      final _Placed s = items[i];
      final double sw = s.size * size.width, sh = sw * s.aspect;
      cv.save();
      cv.translate(s.cx * size.width, s.cy * size.height);
      cv.rotate(s.rot);
      final Rect r = Rect.fromCenter(center: Offset.zero, width: sw, height: sh);
      cv.drawImageRect(
        s.image,
        Rect.fromLTWH(0, 0, s.image.width.toDouble(), s.image.height.toDouble()),
        r,
        Paint()..filterQuality = FilterQuality.high,
      );
      if (i == sel) {
        cv.drawRect(
          s.localBounds(sw).inflate(2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = accent,
        );
      }
      cv.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
