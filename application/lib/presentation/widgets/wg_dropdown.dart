import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import 'wg_icons.dart';

class WgDropdownItem<T> {
  const WgDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
    this.isAction = false,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
  final bool isAction;
}

class WgDropdown<T> extends StatefulWidget {
  const WgDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.onSelected,
    this.selectedValue,
    this.leading,
    this.menuWidth = 260,
    this.compact = false,
    this.mono = false,
  });

  final String label;
  final List<WgDropdownItem<T>> items;
  final ValueChanged<T> onSelected;
  final T? selectedValue;
  final Widget? leading;
  final double menuWidth;
  final bool compact;
  final bool mono;

  @override
  State<WgDropdown<T>> createState() => _WgDropdownState<T>();
}

class _WgDropdownState<T> extends State<WgDropdown<T>> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  bool _hovered = false;

  void _toggle() {
    if (_portal.isShowing) {
      _portal.hide();
    } else {
      _portal.show();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (ctx) {
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  _portal.hide();
                  setState(() {});
                },
              ),
            ),
            CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomLeft,
              followerAnchor: Alignment.topLeft,
              offset: const Offset(0, 6),
              child: Container(
                width: widget.menuWidth,
                constraints: const BoxConstraints(maxHeight: 320),
                decoration: BoxDecoration(
                  color: WgColors.surface,
                  borderRadius: BorderRadius.circular(WgRadius.md),
                  border: Border.all(color: WgColors.borderStrong, width: 1),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0xAA000000),
                      blurRadius: 20,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(WgRadius.md),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: widget.items.map((item) {
                        final isSelected =
                            !item.isAction && item.value == widget.selectedValue;
                        return _DropdownRow<T>(
                          item: item,
                          isSelected: isSelected,
                          onTap: () {
                            _portal.hide();
                            setState(() {});
                            widget.onSelected(item.value);
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 8 : 10,
                vertical: widget.compact ? 4 : 6,
              ),
              decoration: BoxDecoration(
                color: _portal.isShowing
                    ? WgColors.surfaceSelected
                    : _hovered
                        ? WgColors.surfaceHover
                        : WgColors.surface,
                borderRadius: BorderRadius.circular(WgRadius.sm),
                border: Border.all(
                  color: _portal.isShowing ? WgColors.borderStrong : WgColors.border,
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
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: widget.mono
                          ? WgText.mono(
                              size: widget.compact ? 11.5 : 12,
                              weight: FontWeight.w500,
                            )
                          : WgText.sans(
                              size: widget.compact ? 12 : 12.5,
                              weight: FontWeight.w500,
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const WgIcon(
                    WgIconKind.chevronDown,
                    size: 12,
                    color: WgColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DropdownRow<T> extends StatefulWidget {
  const _DropdownRow({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final WgDropdownItem<T> item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_DropdownRow<T>> createState() => _DropdownRowState<T>();
}

class _DropdownRowState<T> extends State<_DropdownRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            color: _hovered
                ? WgColors.surfaceHover
                : widget.isSelected
                    ? WgColors.surfaceSelected
                    : const Color(0x00000000),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: <Widget>[
              if (widget.item.leading != null) ...<Widget>[
                widget.item.leading!,
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WgText.sans(
                        size: 12.5,
                        weight: widget.item.isAction || widget.isSelected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: widget.item.isAction
                            ? WgColors.brandSoftText
                            : WgColors.textPrimary,
                      ),
                    ),
                    if (widget.item.subtitle != null &&
                        widget.item.subtitle!.isNotEmpty)
                      Text(
                        widget.item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WgText.codeMuted,
                      ),
                  ],
                ),
              ),
              if (widget.isSelected)
                const WgIcon(
                  WgIconKind.check,
                  size: 13,
                  color: WgColors.cyan,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
