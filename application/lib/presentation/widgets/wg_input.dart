import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import 'wg_icons.dart';

class WgTextField extends StatefulWidget {
  const WgTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.placeholder = '',
    this.leading,
    this.trailing,
    this.mono = false,
    this.maxLines = 1,
    this.minLines = 1,
    this.obscureText = false,
    this.readOnly = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String placeholder;
  final Widget? leading;
  final Widget? trailing;
  final bool mono;
  final int? maxLines;
  final int minLines;
  final bool obscureText;
  final bool readOnly;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<WgTextField> createState() => _WgTextFieldState();
}

class _WgTextFieldState extends State<WgTextField> {
  late FocusNode _focusNode;
  late bool _ownsFocusNode;

  @override
  void initState() {
    super.initState();
    _ownsFocusNode = widget.focusNode == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant WgTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _focusNode.removeListener(_onFocusChange);
      if (_ownsFocusNode) _focusNode.dispose();
      _ownsFocusNode = widget.focusNode == null;
      _focusNode = widget.focusNode ?? FocusNode();
      _focusNode.addListener(_onFocusChange);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  void _onFocusChange() => setState(() {});
  void _onTextChange() => setState(() {});

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    if (_ownsFocusNode) _focusNode.dispose();
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = widget.mono
        ? WgText.mono(size: 12.5, color: WgColors.textPrimary)
        : WgText.sans(size: 12.5, color: WgColors.textPrimary);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusNode.requestFocus(),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: (widget.maxLines ?? 1) > 1 ? 8 : 6,
        ),
        decoration: BoxDecoration(
          color: WgColors.surfaceDeep,
          borderRadius: BorderRadius.circular(WgRadius.sm),
          border: Border.all(
            color: _focusNode.hasFocus ? WgColors.brand : WgColors.border,
            width: 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: (widget.maxLines ?? 1) > 1
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: <Widget>[
            if (widget.leading != null) ...<Widget>[
              widget.leading!,
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  if (widget.controller.text.isEmpty &&
                      widget.placeholder.isNotEmpty)
                    IgnorePointer(
                      child: Text(
                        widget.placeholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle.copyWith(color: WgColors.textMuted),
                      ),
                    ),
                  EditableText(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    style: textStyle,
                    cursorColor: WgColors.brand,
                    backgroundCursorColor: WgColors.surfaceHover,
                    selectionColor: const Color(0x55C65D24),
                    maxLines: widget.maxLines,
                    minLines: widget.minLines,
                    obscureText: widget.obscureText,
                    readOnly: widget.readOnly,
                    onChanged: widget.onChanged,
                    onSubmitted: widget.onSubmitted,
                  ),
                ],
              ),
            ),
            if (widget.trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class WgSelectableText extends StatefulWidget {
  const WgSelectableText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  State<WgSelectableText> createState() => _WgSelectableTextState();
}

class _WgSelectableTextState extends State<WgSelectableText> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.text);
  }

  @override
  void didUpdateWidget(covariant WgSelectableText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EditableText(
      controller: _controller,
      focusNode: _focusNode,
      readOnly: true,
      maxLines: widget.maxLines,
      style: widget.style ?? WgText.mono(size: 12),
      cursorColor: WgColors.brand,
      backgroundCursorColor: WgColors.surfaceHover,
      selectionColor: const Color(0x55C65D24),
    );
  }
}

class WgCheckbox extends StatelessWidget {
  const WgCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 15,
              height: 15,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: value ? WgColors.brand : WgColors.surfaceDeep,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: value ? WgColors.brand : WgColors.borderStrong,
                  width: 1,
                ),
              ),
              child: value
                  ? const WgIcon(
                      WgIconKind.check,
                      size: 11,
                      color: WgColors.textPrimary,
                      strokeWidth: 2,
                    )
                  : null,
            ),
            if (label != null) ...<Widget>[
              const SizedBox(width: 7),
              Text(label!, style: WgText.label),
            ],
          ],
        ),
      ),
    );
  }
}

class WgSegmentedControl<T> extends StatelessWidget {
  const WgSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final List<({T value, String label, Color? accentColor})> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: WgColors.surfaceDeep,
        borderRadius: BorderRadius.circular(WgRadius.sm),
        border: Border.all(color: WgColors.border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final selected = opt.value == value;
          final fg = selected
              ? (opt.accentColor ?? WgColors.textPrimary)
              : WgColors.textMuted;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(opt.value),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 10,
                  vertical: compact ? 3 : 5,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? WgColors.surfaceSelected
                      : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(4),
                  border: selected && opt.accentColor != null
                      ? Border.all(
                          color: opt.accentColor!.withValues(alpha: 0.4),
                          width: 1,
                        )
                      : null,
                ),
                child: Text(
                  opt.label,
                  style: WgText.mono(
                    size: compact ? 10.5 : 11.5,
                    weight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
