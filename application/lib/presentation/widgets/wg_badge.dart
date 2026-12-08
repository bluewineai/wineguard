import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';

enum WgTone { neutral, green, amber, red, cyan, brand }

class WgBadge extends StatelessWidget {
  const WgBadge({
    super.key,
    required this.label,
    this.tone = WgTone.neutral,
    this.dot = false,
    this.mono = true,
  });

  final String label;
  final WgTone tone;
  final bool dot;
  final bool mono;

  factory WgBadge.decision(String decision) {
    final upper = decision.toUpperCase();
    return switch (upper) {
      'ALLOWED' || 'PASS' || 'ACTIVE' || 'PINNED' || 'ENFORCE' => WgBadge(
          label: upper,
          tone: WgTone.green,
          dot: upper == 'ACTIVE',
        ),
      'WARNED' || 'MONITOR' || 'WARN' || 'ESCALATED' => WgBadge(
          label: upper,
          tone: WgTone.amber,
        ),
      'BLOCKED' || 'FAIL' || 'POISONED' || 'OFFLINE' || 'REWOUND' => WgBadge(
          label: upper,
          tone: WgTone.red,
          dot: upper == 'OFFLINE',
        ),
      'HEAD' || 'ORIG_HEAD' => WgBadge(
          label: upper,
          tone: WgTone.cyan,
        ),
      _ => WgBadge(label: upper, tone: WgTone.neutral),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ({Color bg, Color border, Color fg}) colors = switch (tone) {
      WgTone.green => (
          bg: WgColors.greenBg,
          border: WgColors.greenBorder,
          fg: WgColors.green,
        ),
      WgTone.amber => (
          bg: WgColors.amberBg,
          border: WgColors.amberBorder,
          fg: WgColors.amber,
        ),
      WgTone.red => (
          bg: WgColors.redBg,
          border: WgColors.redBorder,
          fg: WgColors.red,
        ),
      WgTone.cyan => (
          bg: WgColors.cyanBg,
          border: WgColors.cyanBorder,
          fg: WgColors.cyan,
        ),
      WgTone.brand => (
          bg: WgColors.brandSubtle,
          border: WgColors.brandBorder,
          fg: WgColors.brandSoftText,
        ),
      WgTone.neutral => (
          bg: WgColors.surfaceDeep,
          border: WgColors.border,
          fg: WgColors.textSecondary,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: colors.bg,
        borderRadius: BorderRadius.circular(WgRadius.sm),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dot) ...<Widget>[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: colors.fg,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: mono
                ? WgText.mono(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: colors.fg,
                    height: 1.2,
                  )
                : WgText.sans(
                    size: 11,
                    weight: FontWeight.w600,
                    color: colors.fg,
                    height: 1.2,
                  ),
          ),
        ],
      ),
    );
  }
}
