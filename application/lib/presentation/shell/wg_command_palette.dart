import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/app_shell/app_shell_bloc.dart';
import '../../core/theme/wg_tokens.dart';
import '../../domain/repositories/wineguard_repository.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_panel.dart';

class _PaletteAction {
  const _PaletteAction({
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.execute,
  });

  final String title;
  final String subtitle;
  final String tag;
  final Future<void> Function() execute;
}

Future<void> showWgCommandPalette(
  BuildContext rootContext, {
  required VoidCallback onOpenInitRepoModal,
}) {
  return showGeneralDialog<void>(
    context: rootContext,
    barrierDismissible: true,
    barrierLabel: 'Command Palette',
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 90),
    pageBuilder: (dialogContext, _, _) {
      return _CommandPaletteModal(
        rootContext: rootContext,
        onClose: () => Navigator.of(dialogContext).pop(),
        onOpenInitRepoModal: onOpenInitRepoModal,
      );
    },
  );
}

class _CommandPaletteModal extends StatefulWidget {
  const _CommandPaletteModal({
    required this.rootContext,
    required this.onClose,
    required this.onOpenInitRepoModal,
  });

  final BuildContext rootContext;
  final VoidCallback onClose;
  final VoidCallback onOpenInitRepoModal;

  @override
  State<_CommandPaletteModal> createState() => _CommandPaletteModalState();
}

class _CommandPaletteModalState extends State<_CommandPaletteModal> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() => _focusNode.requestFocus());
  }

  @override
  void dispose() {
    _queryController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<_PaletteAction> _buildActions() {
    final shellBloc = widget.rootContext.read<AppShellBloc>();
    final repoImpl = widget.rootContext.read<WineguardRepository>();
    final shell = shellBloc.state;
    final repo = shell.activeRepoPath;
    final raw = _queryController.text.trim();

    final actions = <_PaletteAction>[
      if (raw.startsWith('wineguard://'))
        _PaletteAction(
          title: 'Open Deep Link: $raw',
          subtitle: 'Route via wineguard:// scheme parser',
          tag: 'URI',
          execute: () async => shellBloc.add(DeepLinkReceived(raw)),
        ),
      for (final section in WgSection.values)
        _PaletteAction(
          title: 'View: ${section.title}',
          subtitle: 'Navigate via wineguard://open?view=${section.routeKey}',
          tag: 'VIEW',
          execute: () async => shellBloc.add(SectionSelected(section)),
        ),
      for (final mode in const <String>['enforce', 'monitor', 'unrestricted'])
        _PaletteAction(
          title: 'Mode: Switch to ${mode.toUpperCase()}',
          subtitle: 'Run wineguard mode $mode',
          tag: 'MODE',
          execute: () async => shellBloc.add(RuntimeModeChanged(mode)),
        ),
      _PaletteAction(
        title: 'Repository: Initialize New Repository...',
        subtitle: 'Run wineguard init on a local folder',
        tag: 'INIT',
        execute: () async => widget.onOpenInitRepoModal(),
      ),
      for (final r in shell.repos)
        _PaletteAction(
          title: 'Repo: ${r.repoName.isNotEmpty ? r.repoName : r.absPath}',
          subtitle: r.absPath,
          tag: 'REPO',
          execute: () async => shellBloc.add(ActiveRepoSelected(r.absPath)),
        ),
      _PaletteAction(
        title: 'Security: Verify MCP Lockfile Hashes',
        subtitle: 'Run wineguard mcp verify',
        tag: 'MCP',
        execute: () async {
          if (repo == null) return;
          final res = await repoImpl.verifyMcp(repo);
          shellBloc.add(const RefreshRequested());
          shellBloc.add(
            ToastShown(
              res.ok ? 'All MCP servers verified clean' : res.stdout,
              isError: !res.ok,
            ),
          );
        },
      ),
      _PaletteAction(
        title: 'Timeline: Undo Last Step (HEAD)',
        subtitle: 'Revert most recent AI or working step',
        tag: 'UNDO',
        execute: () async {
          if (repo == null) return;
          await repoImpl.undoStep(repo, 'HEAD');
          shellBloc.add(const RefreshRequested());
          shellBloc.add(const ToastShown('Reverted HEAD step'));
        },
      ),
    ];

    final q = raw.toLowerCase();
    if (q.isEmpty || raw.startsWith('wineguard://')) return actions;
    return actions
        .where(
          (a) =>
              a.title.toLowerCase().contains(q) ||
              a.subtitle.toLowerCase().contains(q) ||
              a.tag.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final actions = _buildActions();
    return Align(
      alignment: const Alignment(0, -0.35),
      child: Container(
        width: 580,
        constraints: const BoxConstraints(maxHeight: 440),
        decoration: BoxDecoration(
          color: WgColors.surface,
          borderRadius: BorderRadius.circular(WgRadius.lg),
          border: Border.all(color: WgColors.borderStrong, width: 1),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0xCC000000),
              blurRadius: 36,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(10),
              child: WgTextField(
                controller: _queryController,
                focusNode: _focusNode,
                placeholder:
                    'Jump to view, paste wineguard:// URI, or run wineguard action...',
                leading: const WgIcon(
                  WgIconKind.search,
                  size: 14,
                  color: WgColors.textMuted,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) async {
                  if (actions.isNotEmpty) {
                    final action = actions.first;
                    widget.onClose();
                    await action.execute();
                  }
                },
              ),
            ),
            const WgDivider(),
            Flexible(
              child: actions.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No matching actions', style: WgText.muted),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(6),
                      itemCount: actions.length,
                      itemBuilder: (context, idx) {
                        final action = actions[idx];
                        return _PaletteRow(
                          action: action,
                          onTap: () async {
                            widget.onClose();
                            try {
                              await action.execute();
                            } catch (e) {
                              if (widget.rootContext.mounted) {
                                widget.rootContext
                                    .read<AppShellBloc>()
                                    .add(ToastShown('$e', isError: true));
                              }
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaletteRow extends StatefulWidget {
  const _PaletteRow({required this.action, required this.onTap});

  final _PaletteAction action;
  final VoidCallback onTap;

  @override
  State<_PaletteRow> createState() => _PaletteRowState();
}

class _PaletteRowState extends State<_PaletteRow> {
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hovered ? WgColors.surfaceHover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: <Widget>[
              WgBadge(label: widget.action.tag, tone: WgTone.neutral),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.action.title,
                      style: WgText.sans(size: 12.5, weight: FontWeight.w500),
                    ),
                    Text(
                      widget.action.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WgText.muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
