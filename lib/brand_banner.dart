import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'i18n.dart';
import 'variants.dart';

const String kBrandName = 'Ayoub Edit';
const String kBrandSubtitle = 'AI Photo Studio';

/// Brand banner for Ayoub Edit: custom vector emblem, glowing studio title,
/// and tap action to open the studio quick-settings sheet.
class AyoubBanner extends StatefulWidget {
  const AyoubBanner({super.key, required this.theme, this.onOpen});

  final VTheme theme;
  final VoidCallback? onOpen;

  @override
  State<AyoubBanner> createState() => _AyoubBannerState();
}

class _AyoubBannerState extends State<AyoubBanner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = widget.theme;
    final Color accent = t.accent;
    final bool rtl = isArabic;
    final bool darkBg = t.bg.computeLuminance() < 0.45;
    final List<Color> bgColors = t.variant == Variant.brutal
        ? const <Color>[Color(0xFF111111), Color(0xFF000000)]
        : darkBg
            ? const <Color>[Color(0xFF131A17), Color(0xFF0A0D0B)]
            : <Color>[const Color(0xFF161A18), const Color(0xFF0D100E)];

    return Semantics(
      button: true,
      label: tr('Ayoub Edit Studio'),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpen,
          child: Ink(
            height: 80,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 16),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: bgColors,
              ),
              border: Border.all(
                color: t.variant == Variant.brutal ? Colors.black : accent.withValues(alpha: 0.24),
                width: t.variant == Variant.brutal ? 2 : 1,
              ),
            ),
            child: Stack(
              children: <Widget>[
                Positioned.fill(child: _glow(accent)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: <Widget>[
                      _emblem(accent),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            _name(accent, rtl),
                            const SizedBox(height: 3),
                            Text(
                              tr(kBrandSubtitle),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.68),
                                fontWeight: FontWeight.w500,
                                letterSpacing: rtl ? 0 : 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(t.variant == Variant.brutal ? 0 : 99),
                          border: Border.all(color: accent.withValues(alpha: 0.30)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.auto_awesome, size: 13, color: accent),
                            const SizedBox(width: 5),
                            Text(
                              tr('Studio'),
                              style: TextStyle(
                                fontSize: 11,
                                color: accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emblem(Color accent) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: const Color(0xFF101614),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
        boxShadow: <BoxShadow>[
          BoxShadow(color: accent.withValues(alpha: 0.22), blurRadius: 16, spreadRadius: -3),
        ],
      ),
      child: CustomPaint(
        painter: _AyoubEmblemPainter(accent: accent),
      ),
    );
  }

  Widget _name(Color accent, bool rtl) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext c, Widget? child) {
        final double p = (_c.value * 2.0) % 1.0;
        final double wave = 0.5 + 0.5 * math.sin(p * 2 * math.pi);
        final double alpha = 0.32 + 0.26 * wave;
        final double blur = 8 + 6 * wave;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Text(
                kBrandName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.1,
                  color: accent,
                  fontWeight: FontWeight.w800,
                  letterSpacing: rtl ? 0 : 0.4,
                  shadows: <Shadow>[
                    Shadow(color: accent.withValues(alpha: alpha), blurRadius: blur),
                    Shadow(color: accent.withValues(alpha: alpha * 0.50), blurRadius: blur * 2.0),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _glow(Color accent) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext c, Widget? _) {
          final double drift = math.sin(_c.value * 2 * math.pi);
          return Align(
            alignment: Alignment(drift * 0.14, 0.2),
            child: FractionallySizedBox(
              widthFactor: 0.65,
              heightFactor: 1.6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: <Color>[
                      accent.withValues(alpha: 0.18),
                      accent.withValues(alpha: 0.04),
                      accent.withValues(alpha: 0),
                    ],
                    stops: const <double>[0, 0.55, 1],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Crisp geometric monogram ("AE" + lens ring + sparkle) drawn at any DPI.
class _AyoubEmblemPainter extends CustomPainter {
  final Color accent;
  const _AyoubEmblemPainter({required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double r = size.shortestSide * 0.36;

    final Paint ring = Paint()
      ..color = accent.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi * 0.15,
      math.pi * 1.55,
      false,
      ring,
    );

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: 'AE',
        style: TextStyle(
          color: accent,
          fontSize: size.shortestSide * 0.34,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));

    // Tiny 4-point sparkle in the top-right arc gap
    final Offset sp = Offset(center.dx + r * 0.72, center.dy - r * 0.72);
    final Paint spark = Paint()..color = accent;
    final Path p = Path()
      ..moveTo(sp.dx, sp.dy - 4)
      ..lineTo(sp.dx + 1.2, sp.dy - 1.2)
      ..lineTo(sp.dx + 4, sp.dy)
      ..lineTo(sp.dx + 1.2, sp.dy + 1.2)
      ..lineTo(sp.dx, sp.dy + 4)
      ..lineTo(sp.dx - 1.2, sp.dy + 1.2)
      ..lineTo(sp.dx - 4, sp.dy)
      ..lineTo(sp.dx - 1.2, sp.dy - 1.2)
      ..close();
    canvas.drawPath(p, spark);
  }

  @override
  bool shouldRepaint(covariant _AyoubEmblemPainter oldDelegate) =>
      oldDelegate.accent != accent;
}
