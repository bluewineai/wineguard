import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';

enum WgIconKind {
  shield,
  analytics,
  timeline,
  branch,
  policy,
  agents,
  diagnostics,
  account,
  folder,
  folderPlus,
  chevronDown,
  chevronRight,
  search,
  check,
  close,
  warning,
  refresh,
  play,
  stop,
  undo,
  rewind,
  copy,
  lock,
  unlock,
  database,
  tag,
  stash,
  updateArrow,
  panelLeft,
  command,
  terminal,
  minimize,
  maximize,
  externalLink,
  deepLink,
}

/// Crisp vector icon rendered with [CustomPaint] (zero Material icon font).
class WgIcon extends StatelessWidget {
  const WgIcon(
    this.kind, {
    super.key,
    this.size = 15,
    this.color = WgColors.textSecondary,
    this.strokeWidth = 1.5,
  });

  final WgIconKind kind;
  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _WgIconPainter(
          kind: kind,
          color: color,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _WgIconPainter extends CustomPainter {
  const _WgIconPainter({
    required this.kind,
    required this.color,
    required this.strokeWidth,
  });

  final WgIconKind kind;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (kind) {
      case WgIconKind.shield:
        final path = Path()
          ..moveTo(w * 0.5, h * 0.1)
          ..lineTo(w * 0.85, h * 0.24)
          ..lineTo(w * 0.85, h * 0.52)
          ..quadraticBezierTo(w * 0.85, h * 0.78, w * 0.5, h * 0.92)
          ..quadraticBezierTo(w * 0.15, h * 0.78, w * 0.15, h * 0.52)
          ..lineTo(w * 0.15, h * 0.24)
          ..close();
        canvas.drawPath(path, paint);
        canvas.drawLine(Offset(w * 0.37, h * 0.52), Offset(w * 0.47, h * 0.62), paint);
        canvas.drawLine(Offset(w * 0.47, h * 0.62), Offset(w * 0.65, h * 0.41), paint);
        break;
      case WgIconKind.analytics:
        canvas.drawLine(Offset(w * 0.16, h * 0.82), Offset(w * 0.84, h * 0.82), paint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.2, h * 0.5, w * 0.14, h * 0.32),
            const Radius.circular(1.5),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.43, h * 0.3, w * 0.14, h * 0.52),
            const Radius.circular(1.5),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.66, h * 0.2, w * 0.14, h * 0.62),
            const Radius.circular(1.5),
          ),
          paint,
        );
        break;
      case WgIconKind.timeline:
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.36, paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.28), Offset(w * 0.5, h * 0.5), paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.5), Offset(w * 0.66, h * 0.6), paint);
        break;
      case WgIconKind.branch:
        canvas.drawCircle(Offset(w * 0.3, h * 0.26), w * 0.1, paint);
        canvas.drawCircle(Offset(w * 0.3, h * 0.74), w * 0.1, paint);
        canvas.drawCircle(Offset(w * 0.72, h * 0.34), w * 0.1, paint);
        canvas.drawLine(Offset(w * 0.3, h * 0.36), Offset(w * 0.3, h * 0.64), paint);
        final curve = Path()
          ..moveTo(w * 0.3, h * 0.64)
          ..quadraticBezierTo(w * 0.3, h * 0.46, w * 0.62, h * 0.36);
        canvas.drawPath(curve, paint);
        break;
      case WgIconKind.policy:
        canvas.drawLine(Offset(w * 0.18, h * 0.3), Offset(w * 0.82, h * 0.3), paint);
        canvas.drawLine(Offset(w * 0.18, h * 0.5), Offset(w * 0.82, h * 0.5), paint);
        canvas.drawLine(Offset(w * 0.18, h * 0.7), Offset(w * 0.82, h * 0.7), paint);
        canvas.drawCircle(Offset(w * 0.36, h * 0.3), w * 0.08, fillPaint);
        canvas.drawCircle(Offset(w * 0.66, h * 0.5), w * 0.08, fillPaint);
        canvas.drawCircle(Offset(w * 0.44, h * 0.7), w * 0.08, fillPaint);
        break;
      case WgIconKind.agents:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.24, h * 0.24, w * 0.52, h * 0.52),
            const Radius.circular(2),
          ),
          paint,
        );
        for (final pos in <double>[0.38, 0.62]) {
          canvas.drawLine(Offset(w * pos, h * 0.12), Offset(w * pos, h * 0.24), paint);
          canvas.drawLine(Offset(w * pos, h * 0.76), Offset(w * pos, h * 0.88), paint);
          canvas.drawLine(Offset(w * 0.12, h * pos), Offset(w * 0.24, h * pos), paint);
          canvas.drawLine(Offset(w * 0.76, h * pos), Offset(w * 0.88, h * pos), paint);
        }
        break;
      case WgIconKind.diagnostics:
        final pulse = Path()
          ..moveTo(w * 0.12, h * 0.52)
          ..lineTo(w * 0.32, h * 0.52)
          ..lineTo(w * 0.44, h * 0.24)
          ..lineTo(w * 0.58, h * 0.78)
          ..lineTo(w * 0.7, h * 0.52)
          ..lineTo(w * 0.88, h * 0.52);
        canvas.drawPath(pulse, paint);
        break;
      case WgIconKind.account:
        canvas.drawCircle(Offset(w * 0.5, h * 0.34), w * 0.16, paint);
        final arc = Path()
          ..moveTo(w * 0.2, h * 0.84)
          ..quadraticBezierTo(w * 0.2, h * 0.6, w * 0.5, h * 0.6)
          ..quadraticBezierTo(w * 0.8, h * 0.6, w * 0.8, h * 0.84);
        canvas.drawPath(arc, paint);
        break;
      case WgIconKind.folder:
      case WgIconKind.folderPlus:
        final folder = Path()
          ..moveTo(w * 0.14, h * 0.26)
          ..lineTo(w * 0.4, h * 0.26)
          ..lineTo(w * 0.48, h * 0.36)
          ..lineTo(w * 0.86, h * 0.36)
          ..lineTo(w * 0.86, h * 0.78)
          ..lineTo(w * 0.14, h * 0.78)
          ..close();
        canvas.drawPath(folder, paint);
        if (kind == WgIconKind.folderPlus) {
          canvas.drawLine(Offset(w * 0.5, h * 0.48), Offset(w * 0.5, h * 0.66), paint);
          canvas.drawLine(Offset(w * 0.41, h * 0.57), Offset(w * 0.59, h * 0.57), paint);
        }
        break;
      case WgIconKind.chevronDown:
        canvas.drawLine(Offset(w * 0.26, h * 0.38), Offset(w * 0.5, h * 0.64), paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.64), Offset(w * 0.74, h * 0.38), paint);
        break;
      case WgIconKind.chevronRight:
        canvas.drawLine(Offset(w * 0.38, h * 0.26), Offset(w * 0.64, h * 0.5), paint);
        canvas.drawLine(Offset(w * 0.64, h * 0.5), Offset(w * 0.38, h * 0.74), paint);
        break;
      case WgIconKind.search:
        canvas.drawCircle(Offset(w * 0.44, h * 0.44), w * 0.24, paint);
        canvas.drawLine(Offset(w * 0.62, h * 0.62), Offset(w * 0.84, h * 0.84), paint);
        break;
      case WgIconKind.check:
        canvas.drawLine(Offset(w * 0.22, h * 0.54), Offset(w * 0.42, h * 0.74), paint);
        canvas.drawLine(Offset(w * 0.42, h * 0.74), Offset(w * 0.8, h * 0.3), paint);
        break;
      case WgIconKind.close:
        canvas.drawLine(Offset(w * 0.24, h * 0.24), Offset(w * 0.76, h * 0.76), paint);
        canvas.drawLine(Offset(w * 0.76, h * 0.24), Offset(w * 0.24, h * 0.76), paint);
        break;
      case WgIconKind.warning:
        final tri = Path()
          ..moveTo(w * 0.5, h * 0.16)
          ..lineTo(w * 0.86, h * 0.82)
          ..lineTo(w * 0.14, h * 0.82)
          ..close();
        canvas.drawPath(tri, paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.42), Offset(w * 0.5, h * 0.58), paint);
        canvas.drawCircle(Offset(w * 0.5, h * 0.7), w * 0.04, fillPaint);
        break;
      case WgIconKind.refresh:
        final arc = Rect.fromCircle(center: Offset(w * 0.5, h * 0.5), radius: w * 0.32);
        canvas.drawArc(arc, -1.2, 4.7, false, paint);
        canvas.drawLine(Offset(w * 0.68, h * 0.18), Offset(w * 0.76, h * 0.32), paint);
        canvas.drawLine(Offset(w * 0.76, h * 0.32), Offset(w * 0.6, h * 0.34), paint);
        break;
      case WgIconKind.play:
        final tri = Path()
          ..moveTo(w * 0.32, h * 0.22)
          ..lineTo(w * 0.78, h * 0.5)
          ..lineTo(w * 0.32, h * 0.78)
          ..close();
        canvas.drawPath(tri, paint);
        break;
      case WgIconKind.stop:
        canvas.drawRect(Rect.fromLTWH(w * 0.26, h * 0.26, w * 0.48, h * 0.48), paint);
        break;
      case WgIconKind.undo:
      case WgIconKind.rewind:
        final arc = Rect.fromCircle(center: Offset(w * 0.52, h * 0.54), radius: w * 0.28);
        canvas.drawArc(arc, -2.5, 4.4, false, paint);
        canvas.drawLine(Offset(w * 0.24, h * 0.38), Offset(w * 0.24, h * 0.54), paint);
        canvas.drawLine(Offset(w * 0.24, h * 0.54), Offset(w * 0.4, h * 0.54), paint);
        break;
      case WgIconKind.copy:
        canvas.drawRect(Rect.fromLTWH(w * 0.34, h * 0.34, w * 0.48, h * 0.48), paint);
        final back = Path()
          ..moveTo(w * 0.66, h * 0.34)
          ..lineTo(w * 0.66, h * 0.18)
          ..lineTo(w * 0.18, h * 0.18)
          ..lineTo(w * 0.18, h * 0.66)
          ..lineTo(w * 0.34, h * 0.66);
        canvas.drawPath(back, paint);
        break;
      case WgIconKind.lock:
      case WgIconKind.unlock:
        canvas.drawRect(Rect.fromLTWH(w * 0.24, h * 0.46, w * 0.52, h * 0.38), paint);
        final shackle = Rect.fromLTWH(w * 0.34, h * 0.2, w * 0.32, h * 0.34);
        if (kind == WgIconKind.lock) {
          canvas.drawArc(shackle, 3.14159, 3.14159, false, paint);
          canvas.drawLine(Offset(w * 0.34, h * 0.37), Offset(w * 0.34, h * 0.46), paint);
          canvas.drawLine(Offset(w * 0.66, h * 0.37), Offset(w * 0.66, h * 0.46), paint);
        } else {
          canvas.drawArc(shackle, 3.14159, 2.3, false, paint);
          canvas.drawLine(Offset(w * 0.34, h * 0.37), Offset(w * 0.34, h * 0.46), paint);
        }
        break;
      case WgIconKind.database:
        canvas.drawOval(Rect.fromLTWH(w * 0.2, h * 0.18, w * 0.6, h * 0.2), paint);
        canvas.drawLine(Offset(w * 0.2, h * 0.28), Offset(w * 0.2, h * 0.72), paint);
        canvas.drawLine(Offset(w * 0.8, h * 0.28), Offset(w * 0.8, h * 0.72), paint);
        canvas.drawArc(
          Rect.fromLTWH(w * 0.2, h * 0.4, w * 0.6, h * 0.2),
          0,
          3.14159,
          false,
          paint,
        );
        canvas.drawArc(
          Rect.fromLTWH(w * 0.2, h * 0.62, w * 0.6, h * 0.2),
          0,
          3.14159,
          false,
          paint,
        );
        break;
      case WgIconKind.tag:
        final tag = Path()
          ..moveTo(w * 0.18, h * 0.5)
          ..lineTo(w * 0.18, h * 0.18)
          ..lineTo(w * 0.5, h * 0.18)
          ..lineTo(w * 0.84, h * 0.52)
          ..lineTo(w * 0.52, h * 0.84)
          ..close();
        canvas.drawPath(tag, paint);
        canvas.drawCircle(Offset(w * 0.34, h * 0.34), w * 0.05, fillPaint);
        break;
      case WgIconKind.stash:
        final p1 = Path()
          ..moveTo(w * 0.5, h * 0.18)
          ..lineTo(w * 0.84, h * 0.36)
          ..lineTo(w * 0.5, h * 0.54)
          ..lineTo(w * 0.16, h * 0.36)
          ..close();
        canvas.drawPath(p1, paint);
        canvas.drawLine(Offset(w * 0.16, h * 0.52), Offset(w * 0.5, h * 0.7), paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.7), Offset(w * 0.84, h * 0.52), paint);
        canvas.drawLine(Offset(w * 0.16, h * 0.68), Offset(w * 0.5, h * 0.86), paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.86), Offset(w * 0.84, h * 0.68), paint);
        break;
      case WgIconKind.updateArrow:
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.36, paint);
        canvas.drawLine(Offset(w * 0.5, h * 0.66), Offset(w * 0.5, h * 0.32), paint);
        canvas.drawLine(Offset(w * 0.36, h * 0.46), Offset(w * 0.5, h * 0.32), paint);
        canvas.drawLine(Offset(w * 0.64, h * 0.46), Offset(w * 0.5, h * 0.32), paint);
        break;
      case WgIconKind.panelLeft:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.2, w * 0.72, h * 0.6),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.drawLine(Offset(w * 0.38, h * 0.2), Offset(w * 0.38, h * 0.8), paint);
        break;
      case WgIconKind.command:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.34, h * 0.34, w * 0.32, h * 0.32),
            const Radius.circular(1),
          ),
          paint,
        );
        canvas.drawCircle(Offset(w * 0.24, h * 0.24), w * 0.1, paint);
        canvas.drawCircle(Offset(w * 0.76, h * 0.24), w * 0.1, paint);
        canvas.drawCircle(Offset(w * 0.24, h * 0.76), w * 0.1, paint);
        canvas.drawCircle(Offset(w * 0.76, h * 0.76), w * 0.1, paint);
        break;
      case WgIconKind.terminal:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.2, w * 0.72, h * 0.6),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.drawLine(Offset(w * 0.28, h * 0.4), Offset(w * 0.42, h * 0.52), paint);
        canvas.drawLine(Offset(w * 0.42, h * 0.52), Offset(w * 0.28, h * 0.64), paint);
        canvas.drawLine(Offset(w * 0.48, h * 0.64), Offset(w * 0.68, h * 0.64), paint);
        break;
      case WgIconKind.minimize:
        canvas.drawLine(Offset(w * 0.22, h * 0.5), Offset(w * 0.78, h * 0.5), paint);
        break;
      case WgIconKind.maximize:
        canvas.drawRect(Rect.fromLTWH(w * 0.24, h * 0.24, w * 0.52, h * 0.52), paint);
        break;
      case WgIconKind.externalLink:
        canvas.drawLine(Offset(w * 0.56, h * 0.2), Offset(w * 0.8, h * 0.2), paint);
        canvas.drawLine(Offset(w * 0.8, h * 0.2), Offset(w * 0.8, h * 0.44), paint);
        canvas.drawLine(Offset(w * 0.46, h * 0.54), Offset(w * 0.8, h * 0.2), paint);
        final box = Path()
          ..moveTo(w * 0.44, h * 0.28)
          ..lineTo(w * 0.2, h * 0.28)
          ..lineTo(w * 0.2, h * 0.8)
          ..lineTo(w * 0.72, h * 0.8)
          ..lineTo(w * 0.72, h * 0.56);
        canvas.drawPath(box, paint);
        break;
      case WgIconKind.deepLink:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.36, w * 0.38, h * 0.28),
            Radius.circular(h * 0.14),
          ),
          paint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.48, h * 0.36, w * 0.38, h * 0.28),
            Radius.circular(h * 0.14),
          ),
          paint,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _WgIconPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
