part of '../quick_tools.dart';

/* ------------------------------------------------------------------ */
/* Reshape: squeeze or stretch the photo without cropping it           */
/* ------------------------------------------------------------------ */

class ReshapeScreen extends StatefulWidget {
  final String title;
  const ReshapeScreen({super.key, this.title = ''});

  @override
  State<ReshapeScreen> createState() => _ReshapeScreenState();
}

class _ReshapeScreenState extends State<ReshapeScreen> {
  final GlobalKey _shot = GlobalKey();
  late PhotoRef _photo = const PhotoRef.empty();
  double _wide = 1.0;
  double _tall = 1.0;
  double _ratio = 3 / 4;

  Future<void> _load(PhotoRef p) async {
    double r = 3 / 4;
    try {
      final Uint8List bytes = p.bytes ?? await fetchBytes(p.url!);
      final ui.Codec c = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo f = await c.getNextFrame();
      r = f.image.width / f.image.height;
      f.image.dispose();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _photo = p;
        _ratio = r;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _wide = double.tryParse(Uri.base.queryParameters['wide'] ?? '') ?? 1.0;
    _tall = double.tryParse(Uri.base.queryParameters['tall'] ?? '') ?? 1.0;
    defaultPhoto().then(_load);
  }

  Future<Uint8List?> _export() async {
    if (_photo.isEmpty) return null;
    try {
      final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
      final ui.Size dims0 = await imageDimsOf(bytes);
      final int w0 = dims0.width.round(), h0 = dims0.height.round();
      double ow = w0 * _wide, oh = h0 * _tall;
      final double big = ow > oh ? ow : oh;
      // keep the photo's own resolution: only shrink when the transform itself
      // would make the result bigger than the source
      final double srcBig = w0 > h0 ? w0.toDouble() : h0.toDouble();
      if (big > srcBig) {
        ow = ow * srcBig / big;
        oh = oh * srcBig / big;
      }
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.Image src = (await codec.getNextFrame()).image;
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas cv = Canvas(rec);
      cv.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, w0.toDouble(), h0.toDouble()),
        Rect.fromLTWH(0, 0, ow.roundToDouble(), oh.roundToDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final ui.Image out = await rec.endRecording().toImage(ow.round(), oh.round());
      final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List();
    } catch (e) {
      kLastFillError = '$e';
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final double shown = _ratio * _wide / _tall;
    return ToolScaffold(
      dirty: _wide != 1.0 || _tall != 1.0,
      what: tr('This reshape will be lost.'),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: widget.title,
      subtitle: tr('slim or widen, then save'),
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() {
                _wide = 1.0;
                _tall = 1.0;
              }),
              child: Text(tr('Reset')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (!await askDiscardEdits(context, dirty: _wide != 1.0 || _tall != 1.0, what: tr('This reshape will be lost.'))) return;
                final PhotoRef? p = await pickPhoto();
                if (p != null && mounted) {
                  setState(() {
                    _wide = 1.0;
                    _tall = 1.0;
                  });
                  await _load(p);
                }
              },
              child: Text(tr('Pick photo')),
            ),
          ),
        ],
      ),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: AspectRatio(
              aspectRatio: shown,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(t.radius),
                child: _photo.build(fit: BoxFit.fill, theme: t),
              ),
            ),
          ),
        ),
        sliderRow(t, tr('Width'), _wide, 0.7, 1.3, (double v) => setState(() => _wide = v)),
        sliderRow(t, tr('Height'), _tall, 0.7, 1.3, (double v) => setState(() => _tall = v)),
        const SizedBox(height: 8),
        Text(tr('The whole photo is kept, nothing is cropped.'), style: labelStyle(t, size: 11, muted: true)),
      ],
    );
  }
}

