import 'dart:async';

import 'package:flutter/material.dart';

/// The canvas every painting tool paints on.
///
/// One finger paints. Two fingers pinch to zoom and drag to pan, and a second
/// finger landing cancels whatever stroke was in progress so a pinch can never
/// leave a painted line behind. Double tap goes back to the whole photo.
///
/// Painting coordinates are handed back in the child's own space, so a stroke
/// lands in the same place whether the photo is zoomed or not.
class ZoomPaintCanvas extends StatefulWidget {
  const ZoomPaintCanvas({
    super.key,
    required this.child,
    this.onStrokeStart,
    this.onStrokePoint,
    this.onStrokeCancel,
    this.onStrokeEnd,
    this.maxScale = 5,
  });

  final Widget child;
  final void Function(Offset local)? onStrokeStart;
  final void Function(Offset local)? onStrokePoint;
  final void Function()? onStrokeCancel;
  final void Function()? onStrokeEnd;
  final double maxScale;

  @override
  State<ZoomPaintCanvas> createState() => _ZoomPaintCanvasState();
}

class _ZoomPaintCanvasState extends State<ZoomPaintCanvas> {
  double _scale = 1;
  Offset _offset = Offset.zero;

  double _startScale = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;

  bool _painting = false;
  int _pointers = 0;
  int _tapAt = 0;
  Offset _tapPos = Offset.zero;
  Offset _downPos = Offset.zero;
  Size _box = Size.zero;
  // A tap is a dab, but a double tap means "show the whole photo". The dab is
  // held open for the double-tap window so the second tap can take it back
  // instead of leaving a dot behind.
  Timer? _tapTimer;
  bool _tapOpen = false;
  bool _noPaint = false;
  bool _moved = false;

  Offset _toChild(Offset p) => (p - _offset) / _scale;

  Offset _clamp(Offset o, double s) {
    if (s <= 1.0001 || _box.width <= 0 || _box.height <= 0) {
      return Offset.zero;
    }
    final double maxX = _box.width * (s - 1);
    final double maxY = _box.height * (s - 1);
    return Offset(o.dx.clamp(-maxX, 0.0), o.dy.clamp(-maxY, 0.0));
  }

  void _down(PointerDownEvent e) {
    _pointers++;
    _downPos = e.localPosition;
    if (_pointers == 1) {
      final int now = DateTime.now().millisecondsSinceEpoch;
      if (_tapOpen && now - _tapAt < 320 && (e.localPosition - _tapPos).distance < 44) {
        // second tap of a double tap: drop the dab the first tap left
        _tapTimer?.cancel();
        _tapTimer = null;
        _tapOpen = false;
        _noPaint = true;
        widget.onStrokeCancel?.call();
        _tapAt = 0;
        _resetZoom();
      } else {
        _noPaint = false;
        _flushTap();
      }
    }
    // the moment a second finger touches, whatever is being painted is not
    // wanted any more: a pinch must never leave a line behind
    if (_pointers >= 2 && _painting) {
      _painting = false;
      widget.onStrokeCancel?.call();
    }
  }

  void _up(PointerEvent e) {
    if (_pointers > 0) _pointers--;
  }

  /// Commits a held-back tap dab now.
  void _flushTap() {
    if (!_tapOpen) return;
    _tapOpen = false;
    _tapTimer?.cancel();
    _tapTimer = null;
    widget.onStrokeEnd?.call();
  }

  void _start(ScaleStartDetails d) {
    if (_noPaint) {
      _painting = false;
      return;
    }
    _moved = false;
    _startScale = _scale;
    _startOffset = _offset;
    _startFocal = d.localFocalPoint;
    // a second finger already down means this gesture is a zoom, not a stroke
    // two fingers anywhere on the canvas means this gesture is a zoom
    _painting = d.pointerCount <= 1 && _pointers <= 1;
    if (_painting) widget.onStrokeStart?.call(_toChild(d.localFocalPoint));
  }

  void _update(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2) {
      if (_painting) {
        // the stroke that started under the first finger is not wanted
        _painting = false;
        widget.onStrokeCancel?.call();
      }
      final double next = (_startScale * d.scale).clamp(1.0, widget.maxScale);
      final Offset childPoint = (_startFocal - _startOffset) / _startScale;
      final Offset want = d.localFocalPoint - childPoint * next;
      setState(() {
        _scale = next;
        _offset = _clamp(want, next);
      });
      return;
    }
    if (_painting && _pointers <= 1) {
      if ((d.localFocalPoint - _downPos).distance > 10) _moved = true;
      widget.onStrokePoint?.call(_toChild(d.localFocalPoint));
    }
  }

  void _end(ScaleEndDetails d) {
    if (!_painting) return;
    _painting = false;
    if (_moved) {
      widget.onStrokeEnd?.call();
      return;
    }
    // a tap: keep the dab open for the double-tap window, then commit it
    _tapAt = DateTime.now().millisecondsSinceEpoch;
    _tapPos = _downPos;
    _tapOpen = true;
    _tapTimer?.cancel();
    _tapTimer = Timer(const Duration(milliseconds: 330), () {
      _tapTimer = null;
      if (mounted) _flushTap();
    });
  }

  void _resetZoom() {
    setState(() {
      _scale = 1;
      _offset = Offset.zero;
    });
  }

  @override
  void dispose() {
    _tapTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext c, BoxConstraints cs) {
      _box = Size(cs.maxWidth, cs.maxHeight);
      return Listener(
        onPointerDown: _down,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _start,
        onScaleUpdate: _update,
        onScaleEnd: _end,
        child: ClipRect(
          child: Transform(
            alignment: Alignment.topLeft,
            transform: Matrix4.identity()
              ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
              ..scaleByDouble(_scale, _scale, 1, 1),
            child: widget.child,
          ),
        ),
        ),
      );
    });
  }
}
