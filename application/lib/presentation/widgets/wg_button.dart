import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';

enum WgButtonVariant {
  secondary,
  primary,
  lightPill,
  danger,
  ghost,
}

/// Custom focusable pill/button matching Wineguard's landing-page copper CTAs
/// (`#C65D24`) and cool white action pills (`#EFF3FF`), zero Material ink.
class WgButton extends StatefulWidget {
  const WgButton({
    super.key,
    required this.label,
    this.leading,
    this.trailing,
    this.onPressed,
    this.variant = WgButtonVariant.secondary,
    this.compact = false,
    this.monoLabel = false,
    this.pill = false,
  });

  final String label;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final WgButtonVariant variant;
  final bool compact;
  final bool monoLabel;
  final bool pill;

  @override
  State<WgButton> createState() => _WgButtonState();
}

class _WgButtonState extends State<WgButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;

    Color bg;
    Color border;
    Color fg;

    switch (widget.variant) {
      case WgButtonVariant.primary:
        bg = _pressed
            ? const Color(0xFFA84C1B)
            : _hovered
                ? WgColors.brandHover
                : WgColors.brand;
        border = const Color(0xFFE07A42);
        fg = WgColors.textPrimary;
        break;
      case WgButtonVariant.lightPill:
        bg = _hovered ? const Color(0xFFFFFFFF) : WgColors.textPrimary;
        border = const Color(0xFFFFFFFF);
        fg = WgColors.canvas;
        break;
      case WgButtonVariant.danger:
        bg = _hovered ? const Color(0x33EF4444) : WgColors.redBg;
        border = WgColors.redBorder;
        fg = WgColors.red;
        break;
      case WgButtonVariant.ghost:
        bg = _hovered ? WgColors.surfaceHover : const Color(0x00000000);
        border = _focused ? WgColors.borderStrong : const Color(0x00000000);
        fg = _hovered ? WgColors.textPrimary : WgColors.textSecondary;
        break;
      case WgButtonVariant.secondary:
        bg = _pressed
            ? WgColors.surfaceSelected
            : _hovered
                ? WgColors.surfaceHover
                : WgColors.surface;
        border = _focused ? WgColors.brand : WgColors.border;
        fg = WgColors.textPrimary;
        break;
    }

    if (!enabled) {
      fg = WgColors.textMuted;
      if (widget.variant == WgButtonVariant.primary ||
          widget.variant == WgButtonVariant.lightPill) {
        bg = WgColors.surface;
        border = WgColors.border;
      }
    }

    final padding = widget.compact
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
        : const EdgeInsets.symmetric(horizontal: 14, vertical: 8);

    final textStyle = widget.monoLabel
        ? WgText.mono(
            size: widget.compact ? 11.5 : 12,
            weight: FontWeight.w500,
            color: fg,
          )
        : WgText.sans(
            size: widget.compact ? 12 : 12.5,
            weight: FontWeight.w500,
            color: fg,
          );

    return FocusableActionDetector(
      enabled: enabled,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      mouseCursor:
          enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onPressed : null,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(
              widget.pill ? WgRadius.pill : WgRadius.sm,
            ),
            border: Border.all(
              color: _focused ? WgColors.brand : border,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (widget.leading != null) ...<Widget>[
                widget.leading!,
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                ),
              ),
              if (widget.trailing != null) ...<Widget>[
                const SizedBox(width: 6),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class WgIconButton extends StatefulWidget {
  const WgIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = 28,
    this.dangerHover = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final double size;
  final bool dangerHover;

  @override
  State<WgIconButton> createState() => _WgIconButtonState();
}

class _WgIconButtonState extends State<WgIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = !_hovered
        ? const Color(0x00000000)
        : (widget.dangerHover ? WgColors.redBg : WgColors.surfaceHover);

    return MouseRegion(
      cursor: widget.onPressed != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: Container(
          width: widget.size,
          height: widget.size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(WgRadius.sm),
          ),
          child: widget.icon,
        ),
      ),
    );
  }
}
