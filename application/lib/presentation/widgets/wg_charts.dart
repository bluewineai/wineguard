import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import 'wg_badge.dart';
import 'wg_panel.dart';

/// High-density telemetry KPI card aligning with the Landing Page typography.
class WgMetricKpiCard extends StatelessWidget {
  const WgMetricKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.tone = WgTone.neutral,
    this.glowAccent = false,
  });

  final String label;
  final String value;
  final String? caption;
  final WgTone tone;
  final bool glowAccent;

  @override
  Widget build(BuildContext context) {
    final Color accentColor = switch (tone) {
      WgTone.green => WgColors.green,
      WgTone.amber => WgColors.amber,
      WgTone.red => WgColors.red,
      WgTone.cyan => WgColors.cyan,
      WgTone.brand => WgColors.brandSoftText,
      WgTone.neutral => WgColors.textPrimary,
    };

    return WgPanel(
      glowAccent: glowAccent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WgText.mono(
              size: 10.5,
              weight: FontWeight.w600,
              color: WgColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WgText.kpiValue.copyWith(color: accentColor),
          ),
          if (caption != null && caption!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WgText.muted,
            ),
          ],
        ],
      ),
    );
  }
}

/// Pure CustomPaint stacked step activity bar chart (zero Material dependencies).
class WgStepActivityChart extends StatelessWidget {
  const WgStepActivityChart({
    super.key,
    required this.buckets,
    this.height = 176,
  });

  final List<StepTimeBucketEntity> buckets;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (buckets.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Run coding agent sessions to populate step telemetry.',
            style: WgText.muted,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _StepBarChartPainter(buckets),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: const <Widget>[
                  _ChartLegendDot(label: 'Allowed', color: WgColors.green),
                  _ChartLegendDot(label: 'Warned / Escalated', color: WgColors.amber),
                  _ChartLegendDot(label: 'Blocked', color: WgColors.red),
                ],
              ),
            ),
            if (buckets.isNotEmpty)
              Text(
                '${buckets.first.label} -> ${buckets.last.label}',
                style: WgText.codeMuted.copyWith(fontSize: 10.5),
              ),
          ],
        ),
      ],
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: WgText.muted),
      ],
    );
  }
}

class _StepBarChartPainter extends CustomPainter {
  const _StepBarChartPainter(this.buckets);

  final List<StepTimeBucketEntity> buckets;

  @override
  void paint(Canvas canvas, Size size) {
    final maxTotal = buckets.fold<int>(
      1,
      (prev, b) => b.total > prev ? b.total : prev,
    );

    final gridPaint = Paint()
      ..color = WgColors.border
      ..strokeWidth = 1;
    for (final frac in const <double>[0.25, 0.5, 0.75, 1.0]) {
      final y = size.height * (1.0 - frac);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / buckets.length;
    final barWidth = (slotWidth * 0.58).clamp(8.0, 36.0);

    final allowedPaint = Paint()..color = WgColors.green;
    final warnedPaint = Paint()..color = WgColors.amber;
    final blockedPaint = Paint()..color = WgColors.red;

    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      if (b.total == 0) continue;

      final x = i * slotWidth + (slotWidth - barWidth) / 2;
      var cursorBottom = size.height;

      void drawSegment(int count, Paint paint) {
        if (count <= 0) return;
        final segHeight = (count / maxTotal) * (size.height - 6);
        final rect = Rect.fromLTWH(x, cursorBottom - segHeight, barWidth, segHeight);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2)),
          paint,
        );
        cursorBottom -= segHeight + 1;
      }

      drawSegment(b.allowedCount, allowedPaint);
      drawSegment(b.warnedCount, warnedPaint);
      drawSegment(b.blockedCount, blockedPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _StepBarChartPainter oldDelegate) =>
      oldDelegate.buckets != buckets;
}

/// Ranked horizontal frequency bars for CEL rules, tools, agents, and files.
class WgRankedBreakdownCard extends StatelessWidget {
  const WgRankedBreakdownCard({
    super.key,
    required this.title,
    required this.items,
    this.emptyMessage = 'No activity recorded yet.',
    this.barColor = WgColors.brand,
  });

  final String title;
  final List<RankedMetricCount> items;
  final String emptyMessage;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    final maxCount = items.fold<int>(1, (m, i) => i.count > m ? i.count : m);

    return WgPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(title, style: WgText.sectionTitle),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Text(emptyMessage, style: WgText.muted)
          else
            ...items.map((item) {
              final ratio = (item.count / maxCount).clamp(0.05, 1.0);
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WgText.mono(size: 11.5),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (item.blockedCount > 0) ...<Widget>[
                          Text(
                            '${item.blockedCount} blocked · ',
                            style: WgText.mono(size: 10.5, color: WgColors.red),
                          ),
                        ],
                        Text(
                          '${item.count}',
                          style: WgText.mono(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: WgColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 5,
                      decoration: BoxDecoration(
                        color: WgColors.surfaceDeep,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(
                            decoration: BoxDecoration(
                              color: item.blockedCount > 0 && item.blockedCount == item.count
                                  ? WgColors.red
                                  : barColor,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
