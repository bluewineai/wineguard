import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';

/// Elevated Obsidian surface panel with hairline border and optional subtle top
/// copper glow echoing the Wineguard landing page aesthetic.
class WgPanel extends StatefulWidget {
  const WgPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(WgSpace.lg),
    this.backgroundColor = WgColors.surface,
    this.hoverColor,
    this.borderColor = WgColors.border,
    this.radius = WgRadius.md,
    this.glowAccent = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final Color? hoverColor;
  final Color borderColor;
  final double radius;
  final bool glowAccent;
  final VoidCallback? onTap;

  @override
  State<WgPanel> createState() => _WgPanelState();
}

class _WgPanelState extends State<WgPanel> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = _hovered && widget.onTap != null
        ? (widget.hoverColor ?? WgColors.surfaceHover)
        : widget.backgroundColor;

    final body = Container(
      padding: widget.padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(
          color: _hovered && widget.onTap != null
              ? WgColors.borderStrong
              : widget.glowAccent
                  ? WgColors.brandBorder
                  : widget.borderColor,
          width: 1,
        ),
        gradient: widget.glowAccent
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0x16C65D24),
                  Color(0x00000000),
                ],
              )
            : null,
      ),
      child: widget.child,
    );

    if (widget.onTap == null) return body;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: body,
      ),
    );
  }
}

class WgDivider extends StatelessWidget {
  const WgDivider({
    super.key,
    this.vertical = false,
    this.color = WgColors.border,
  });

  final bool vertical;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: vertical ? 1 : double.infinity,
      height: vertical ? double.infinity : 1,
      color: color,
    );
  }
}
