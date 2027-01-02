import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Approved brand palette constants (Concept F · Option 4: Midnight Navy & Coral).
abstract final class BrandColors {
  static const Color navy = Color(0xFF0F213B);
  static const Color navySlate = Color(0xFF1F3F6B);
  static const Color coral = Color(0xFFF06E53);
  static const Color peach = Color(0xFFFFB199);
  static const Color frost = Color(0xFFCBD8E8);
}

/// Compact, low-RAM rounded app icon widget for the cold-boot loading screen.
///
/// Decodes `assets/icon/icon_app.png` (256x256) capped to display size via [cacheWidth]
/// and gracefully falls back to the pure vector [BrandMark] if assets are unavailable.
class BrandAppIcon extends StatelessWidget {
  const BrandAppIcon({
    super.key,
    required this.size,
    this.borderRadius,
  });

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? (size * 0.28);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final cachePx = math.max(64, (size * dpr).round());

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        'assets/icon/icon_app.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: cachePx,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[BrandColors.navy, BrandColors.navySlate],
            ),
          ),
          padding: EdgeInsets.all(size * 0.12),
          child: const BrandMark(),
        ),
      ),
    );
  }
}

/// Pure vector CustomPainter rendering Concept F (Diagonal Tablet + 7.5u split capsule).
///
/// Set [tightBounds] to `true` for bare lockups so the symbol aligns edge-to-edge
/// with adjacent wordmark/date text without extra `256×256` padding.
class BrandMark extends StatelessWidget {
  const BrandMark({
    super.key,
    this.size,
    this.height,
    this.tightBounds = false,
    this.reversedThin = true,
    this.tabletColor = BrandColors.peach,
    this.capsuleColor = Colors.white,
    this.hollowColor = Colors.white,
  });

  final double? size;
  final double? height;
  final bool tightBounds;
  final bool reversedThin;
  final Color tabletColor;
  final Color capsuleColor;
  final Color hollowColor;

  // Tight geometric aspect ratio of Concept F (width / height)
  static const double _tightAspectNormal = 214.90 / 147.80;
  static const double _tightAspectThin = 213.34 / 145.74;

  @override
  Widget build(BuildContext context) {
    final aspect = tightBounds
        ? (reversedThin ? _tightAspectThin : _tightAspectNormal)
        : 1.0;
    final w = height != null ? height! * aspect : size;
    final h = height ?? size;

    final painter = CustomPaint(
      painter: _ConceptFPainter(
        tightBounds: tightBounds,
        reversedThin: reversedThin,
        tabletColor: tabletColor,
        capsuleColor: capsuleColor,
        hollowColor: hollowColor,
      ),
      size: (w != null && h != null) ? Size(w, h) : Size.infinite,
    );
    return (w != null && h != null) ? SizedBox(width: w, height: h, child: painter) : painter;
  }
}

class _ConceptFPainter extends CustomPainter {
  const _ConceptFPainter({
    required this.tightBounds,
    required this.reversedThin,
    required this.tabletColor,
    required this.capsuleColor,
    required this.hollowColor,
  });

  final bool tightBounds;
  final bool reversedThin;
  final Color tabletColor;
  final Color capsuleColor;
  final Color hollowColor;

  Offset _rot(double cx, double cy, double lx, double ly, double deg) {
    final r = deg * math.pi / 180.0;
    final c = math.cos(r);
    final s = math.sin(r);
    return Offset(cx + lx * c - ly * s, cy + lx * s + ly * c);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Exact Concept F geometry matching medicine-reminder-horizontal-{light,dark}.svg
    const sqrtHalf = 0.7071067811865476;
    const capLen = 182.0;
    final capThick = reversedThin ? 58.2 : 60.0;
    final r = capThick / 2.0;
    final wGap = reversedThin ? 14.0 : 13.5;
    final dEnd = capLen / 2.0 - r;
    const fcx = 162.0;
    const fcy = 125.0;
    final ldx = fcx - dEnd * sqrtHalf;
    final ldy = fcy + dEnd * sqrtHalf;
    final tabR = reversedThin ? 33.2 : 34.0;
    final tabGap = reversedThin ? 15.5 : 15.0;
    const drop = 12.0;
    final tabCx = ldx - (r + tabGap + tabR) * sqrtHalf - drop * sqrtHalf;
    final tabCy = ldy - (r + tabGap + tabR) * sqrtHalf + drop * sqrtHalf;
    final groove = reversedThin ? 11.0 : 10.5;
    final wall = 7.5 * (reversedThin ? 0.96 : 1.0);

    canvas.save();
    if (tightBounds) {
      final minX = tabCx - tabR;
      final maxX = fcx + dEnd * sqrtHalf + r;
      final minY = fcy - dEnd * sqrtHalf - r;
      final maxY = fcy + dEnd * sqrtHalf + r;
      final bw = maxX - minX;
      final bh = maxY - minY;
      final s = math.min(size.width / bw, size.height / bh);
      canvas.translate((size.width - bw * s) / 2.0, (size.height - bh * s) / 2.0);
      canvas.scale(s, s);
      canvas.translate(-minX, -minY);
    } else {
      final s = math.min(size.width, size.height) / 256.0;
      canvas.translate((size.width - 256.0 * s) / 2.0, (size.height - 256.0 * s) / 2.0);
      canvas.scale(s, s);
    }

    // 1. Diagonal scored round tablet (+45°)
    final hgTab = groove / 2.0;
    final dxTab = math.sqrt(tabR * tabR - hgTab * hgTab);
    final tl = _rot(tabCx, tabCy, -dxTab, -hgTab, 45.0);
    final tr = _rot(tabCx, tabCy, dxTab, -hgTab, 45.0);
    final br = _rot(tabCx, tabCy, dxTab, hgTab, 45.0);
    final bl = _rot(tabCx, tabCy, -dxTab, hgTab, 45.0);

    final tabletPath = Path()
      ..moveTo(tl.dx, tl.dy)
      ..arcToPoint(tr, radius: Radius.circular(tabR))
      ..close()
      ..moveTo(br.dx, br.dy)
      ..arcToPoint(bl, radius: Radius.circular(tabR))
      ..close();
    canvas.drawPath(tabletPath, Paint()..color = tabletColor);

    // 2. Solid lower capsule half (-45°)
    final xo = capLen / 2.0 - r;
    final hg = wGap / 2.0;
    final p1 = _rot(fcx, fcy, -xo, -r, -45.0);
    final p2 = _rot(fcx, fcy, -hg, -r, -45.0);
    final p3 = _rot(fcx, fcy, -hg, r, -45.0);
    final p4 = _rot(fcx, fcy, -xo, r, -45.0);
    final solidPath = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..arcToPoint(p1, radius: Radius.circular(r))
      ..close();
    canvas.drawPath(solidPath, Paint()..color = capsuleColor);

    // 3. Sleek hollow upper dome (-45°, evenOdd cutout)
    final hp1 = _rot(fcx, fcy, hg, -r, -45.0);
    final hp2 = _rot(fcx, fcy, xo, -r, -45.0);
    final hp3 = _rot(fcx, fcy, xo, r, -45.0);
    final hp4 = _rot(fcx, fcy, hg, r, -45.0);
    final ir = r - wall;
    final ix = hg + wall;
    final ip1 = _rot(fcx, fcy, ix, -ir, -45.0);
    final ip2 = _rot(fcx, fcy, xo, -ir, -45.0);
    final ip3 = _rot(fcx, fcy, xo, ir, -45.0);
    final ip4 = _rot(fcx, fcy, ix, ir, -45.0);

    final hollowPath = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(hp1.dx, hp1.dy)
      ..lineTo(hp2.dx, hp2.dy)
      ..arcToPoint(hp3, radius: Radius.circular(r))
      ..lineTo(hp4.dx, hp4.dy)
      ..close()
      ..moveTo(ip1.dx, ip1.dy)
      ..lineTo(ip2.dx, ip2.dy)
      ..arcToPoint(ip3, radius: Radius.circular(ir))
      ..lineTo(ip4.dx, ip4.dy)
      ..close();
    canvas.drawPath(hollowPath, Paint()..color = hollowColor);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ConceptFPainter oldDelegate) =>
      oldDelegate.tightBounds != tightBounds ||
      oldDelegate.reversedThin != reversedThin ||
      oldDelegate.tabletColor != tabletColor ||
      oldDelegate.capsuleColor != capsuleColor ||
      oldDelegate.hollowColor != hollowColor;
}
