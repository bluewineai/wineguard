import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/app_shell/app_shell_bloc.dart';
import '../../core/theme/wg_tokens.dart';
import '../../domain/repositories/wineguard_repository.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_modal.dart';
import 'wg_command_palette.dart';
import 'wg_side_rail.dart';
import 'wg_title_bar.dart';

/// Root Landing-Page-aligned Obsidian shell wiring titlebar, collapsible rail,
/// subtle burnt-copper ambient backdrop, deep links, Cmd+K, live guardrail escalation popup, and toast stack.
class WineguardShell extends StatelessWidget {
  const WineguardShell({
    super.key,
    required this.viewBuilder,
    this.enableWindowManager = true,
  });

  final Widget Function(WgSection section) viewBuilder;
  final bool enableWindowManager;

  static void openInitRepoModal(BuildContext context) {
    final pathController = TextEditingController();

    showWgModal<void>(
      context: context,
      title: 'Initialize Repository',
      subtitle: 'Run wineguard init on an existing project folder',
      width: 480,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('Repository Directory Path', style: WgText.label),
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: WgTextField(
                        controller: pathController,
                        mono: true,
                        placeholder: '/path/to/your/repository',
                      ),
                    ),
                    const SizedBox(width: 8),
                    WgButton(
                      compact: true,
                      label: 'Browse',
                      onPressed: () async {
                        final picked = await context
                            .read<WineguardRepository>()
                            .pickFolder();
                        if (picked != null && picked.isNotEmpty) {
                          pathController.text = picked;
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    WgButton(
                      label: 'Cancel',
                      pill: true,
                      variant: WgButtonVariant.ghost,
                      onPressed: () => Navigator.of(dialogContext).pop(),
                    ),
                    WgButton(
                      label: 'Initialize Repository',
                      pill: true,
                      variant: WgButtonVariant.primary,
                      onPressed: () {
                        final targetPath = pathController.text.trim();
                        if (targetPath.isEmpty) return;
                        Navigator.of(dialogContext).pop();
                        context.read<AppShellBloc>().add(
                              RepoInitRequested(
                                folderPath: targetPath,
                                offline: true,
                              ),
                            );
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            showWgCommandPalette(
              context,
              onOpenInitRepoModal: () => openInitRepoModal(context),
            ),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            showWgCommandPalette(
              context,
              onOpenInitRepoModal: () => openInitRepoModal(context),
            ),
      },
      child: Focus(
        autofocus: true,
        child: Container(
          color: WgColors.canvas,
          child: Stack(
            children: <Widget>[
              // Subtle ambient top-left copper glow matching website hero glow
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 240,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-0.85, -1.2),
                        radius: 1.4,
                        colors: <Color>[
                          Color(0x16FF823E),
                          Color(0x00000000),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  WgTitleBar(
                    enableWindowManager: enableWindowManager,
                    onOpenInitRepoModal: () => openInitRepoModal(context),
                    onOpenCommandPalette: () => showWgCommandPalette(
                      context,
                      onOpenInitRepoModal: () => openInitRepoModal(context),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        const WgSideRail(),
                        Expanded(
                          child: viewBuilder(shell.activeSection),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (shell.pendingEscalation != null)
                Positioned.fill(
                  child: Container(
                    color: const Color(0xAA000000),
                    alignment: Alignment.center,
                    child: Container(
                      width: 520,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: WgColors.surface,
                        borderRadius: BorderRadius.circular(WgRadius.lg),
                        border: Border.all(color: WgColors.amber, width: 1.5),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: Color(0xCC000000),
                            blurRadius: 32,
                            offset: Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              const WgIcon(
                                WgIconKind.warning,
                                size: 18,
                                color: WgColors.amber,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Agent Action Held — Approval Required',
                                  style: WgText.sectionTitle.copyWith(
                                    color: WgColors.amber,
                                  ),
                                ),
                              ),
                              WgBadge(
                                label: '${shell.pendingEscalation!.agent.toUpperCase()} · ${shell.pendingEscalation!.tool}',
                                tone: WgTone.amber,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            shell.pendingEscalation!.message.isNotEmpty
                                ? shell.pendingEscalation!.message
                                : 'A confirm policy guardrail requires explicit approval.',
                            style: WgText.sans(size: 13),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: WgColors.surfaceDeep,
                              borderRadius: BorderRadius.circular(WgRadius.md),
                              border: Border.all(color: WgColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'TARGET: ${shell.pendingEscalation!.target}',
                                  style: WgText.mono(
                                    size: 12,
                                    color: WgColors.cyan,
                                  ),
                                ),
                                if (shell.pendingEscalation!.ruleId.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 4),
                                  Text(
                                    'RULE:   ${shell.pendingEscalation!.ruleId}',
                                    style: WgText.codeMuted,
                                  ),
                                ],
                                if (shell.pendingEscalation!.repoRoot.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 4),
                                  Text(
                                    'REPO:   ${shell.pendingEscalation!.repoRoot}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: WgText.codeMuted,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              WgButton(
                                label: 'Deny Action',
                                variant: WgButtonVariant.danger,
                                onPressed: () => context
                                    .read<AppShellBloc>()
                                    .add(const EscalationDecisionSubmitted(false)),
                              ),
                              const SizedBox(width: 10),
                              WgButton(
                                label: 'Allow Once',
                                variant: WgButtonVariant.primary,
                                onPressed: () => context
                                    .read<AppShellBloc>()
                                    .add(const EscalationDecisionSubmitted(true)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (shell.toasts.isNotEmpty)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: shell.toasts.map((toast) {
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        constraints: const BoxConstraints(maxWidth: 380),
                        decoration: BoxDecoration(
                          color: WgColors.surface,
                          borderRadius: BorderRadius.circular(WgRadius.md),
                          border: Border.all(
                            color: toast.isError
                                ? WgColors.redBorder
                                : WgColors.borderStrong,
                            width: 1,
                          ),
                          boxShadow: const <BoxShadow>[
                            BoxShadow(
                              color: Color(0x99000000),
                              blurRadius: 16,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            WgIcon(
                              toast.isError
                                  ? WgIconKind.warning
                                  : WgIconKind.check,
                              size: 14,
                              color: toast.isError
                                  ? WgColors.red
                                  : WgColors.green,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                toast.message,
                                style: WgText.sans(size: 12),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
