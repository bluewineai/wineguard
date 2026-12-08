import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';

class WgColumn<T> {
  const WgColumn({
    required this.header,
    required this.cellBuilder,
    this.flex = 1,
    this.fixedWidth,
    this.alignment = Alignment.centerLeft,
  });

  final String header;
  final Widget Function(T row) cellBuilder;
  final int flex;
  final double? fixedWidth;
  final Alignment alignment;
}

class WgTable<T> extends StatelessWidget {
  const WgTable({
    super.key,
    required this.columns,
    required this.rows,
    this.onRowTap,
    this.isSelected,
    this.emptyMessage = 'No records available.',
  });

  final List<WgColumn<T>> columns;
  final List<T> rows;
  final ValueChanged<T>? onRowTap;
  final bool Function(T row)? isSelected;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: WgColors.surface,
        borderRadius: BorderRadius.circular(WgRadius.md),
        border: Border.all(color: WgColors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: WgColors.surfaceDeep,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(WgRadius.md),
              ),
              border: Border(
                bottom: BorderSide(color: WgColors.border, width: 1),
              ),
            ),
            child: Row(
              children: columns.map((col) {
                final headerText = Align(
                  alignment: col.alignment,
                  child: Text(
                    col.header.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WgText.mono(
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: WgColors.textMuted,
                    ),
                  ),
                );
                if (col.fixedWidth != null) {
                  return SizedBox(width: col.fixedWidth, child: headerText);
                }
                return Expanded(flex: col.flex, child: headerText);
              }).toList(),
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              child: Center(child: Text(emptyMessage, style: WgText.muted)),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return _WgTableRow<T>(
                    columns: columns,
                    row: row,
                    selected: isSelected?.call(row) ?? false,
                    onTap: onRowTap != null ? () => onRowTap!(row) : null,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _WgTableRow<T> extends StatefulWidget {
  const _WgTableRow({
    required this.columns,
    required this.row,
    required this.selected,
    this.onTap,
  });

  final List<WgColumn<T>> columns;
  final T row;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_WgTableRow<T>> createState() => _WgTableRowState<T>();
}

class _WgTableRowState<T> extends State<_WgTableRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? WgColors.surfaceSelected
        : _hovered
            ? WgColors.surfaceHover
            : const Color(0x00000000);

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              left: BorderSide(
                color: widget.selected ? WgColors.brand : const Color(0x00000000),
                width: 2,
              ),
              bottom: const BorderSide(color: WgColors.border, width: 1),
            ),
          ),
          child: Row(
            children: widget.columns.map((col) {
              final cell = Align(
                alignment: col.alignment,
                child: col.cellBuilder(widget.row),
              );
              if (col.fixedWidth != null) {
                return SizedBox(width: col.fixedWidth, child: cell);
              }
              return Expanded(flex: col.flex, child: cell);
            }).toList(),
          ),
        ),
      ),
    );
  }
}
