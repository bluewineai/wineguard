import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/app_shell/app_shell_bloc.dart';
import '../../core/theme/wg_tokens.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_panel.dart';

class WgSideRail extends StatelessWidget {
  const WgSideRail({super.key});

  static const List<({WgSection section, WgIconKind icon, String label})>
      _navItems = <({WgSection section, WgIconKind icon, String label})>[
    (
      section: WgSection.timeline,
      icon: WgIconKind.timeline,
      label: 'Timeline',
    ),
    (
      section: WgSection.branching,
      icon: WgIconKind.branch,
      label: 'Branches & Bisect',
    ),
    (
      section: WgSection.policies,
      icon: WgIconKind.policy,
      label: 'Policy Studio',
    ),
    (
      section: WgSection.agents,
      icon: WgIconKind.agents,
      label: 'Agents & MCP',
    ),
    (
      section: WgSection.analytics,
      icon: WgIconKind.analytics,
      label: 'Metrics',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;
    final active = shell.activeSection;
    final collapsed = shell.railCollapsed;
    final status = shell.repoStatus;
    final blockedCount = status?.blockedSteps ?? 0;

    return Container(
      width: collapsed ? 54 : 216,
      decoration: const BoxDecoration(
        color: WgColors.surface,
        border: Border(
          right: BorderSide(color: WgColors.border, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              children: _navItems.map((item) {
                final selected = active == item.section;
                String? pillText;
                WgTone pillTone = WgTone.neutral;
                if (item.section == WgSection.timeline && shell.hasConflict) {
                  pillText = 'CONFLICT';
                  pillTone = WgTone.red;
                } else if (item.section == WgSection.timeline && blockedCount > 0) {
                  pillText = '$blockedCount';
                  pillTone = WgTone.amber;
                } else if (item.section == WgSection.branching && shell.inBisect) {
                  pillText = 'BISECT';
                  pillTone = WgTone.cyan;
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: _RailItem(
                    icon: item.icon,
                    label: item.label,
                    selected: selected,
                    collapsed: collapsed,
                    pillText: pillText,
                    pillTone: pillTone,
                    onTap: () => context
                        .read<AppShellBloc>()
                        .add(SectionSelected(item.section)),
                  ),
                );
              }).toList(),
            ),
          ),
          const WgDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              mainAxisAlignment: collapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.spaceBetween,
              children: <Widget>[
                if (!collapsed)
                  Text(
                    status != null ? 'STEP #${status.latestStep}' : 'NO REPO',
                    style: WgText.codeMuted.copyWith(fontSize: 11),
                  ),
                WgIconButton(
                  icon: const WgIcon(
                    WgIconKind.panelLeft,
                    size: 14,
                    color: WgColors.textSecondary,
                  ),
                  onPressed: () =>
                      context.read<AppShellBloc>().add(const RailToggled()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.collapsed,
    required this.onTap,
    this.pillText,
    this.pillTone = WgTone.neutral,
  });

  final WgIconKind icon;
  final String label;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final String? pillText;
  final WgTone pillTone;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? WgColors.surfaceSelected
        : _hovered
            ? WgColors.surfaceHover
            : const Color(0x00000000);

    final fg = widget.selected
        ? WgColors.textPrimary
        : _hovered
            ? WgColors.textPrimary
            : WgColors.textSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.collapsed ? 0 : 10,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(WgRadius.sm),
            border: Border.all(
              color: widget.selected
                  ? WgColors.borderStrong
                  : const Color(0x00000000),
              width: 1,
            ),
          ),
          child: widget.collapsed
              ? Center(
                  child: WgIcon(
                    widget.icon,
                    size: 16,
                    color: widget.selected ? WgColors.brand : fg,
                  ),
                )
              : Row(
                  children: <Widget>[
                    WgIcon(
                      widget.icon,
                      size: 15,
                      color: widget.selected ? WgColors.brand : fg,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WgText.sans(
                          size: 12.5,
                          weight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: fg,
                        ),
                      ),
                    ),
                    if (widget.pillText != null)
                      WgBadge(label: widget.pillText!, tone: widget.pillTone),
                  ],
                ),
        ),
      ),
    );
  }
}
