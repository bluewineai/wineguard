import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../blocs/app_shell/app_shell_bloc.dart';
import '../blocs/update/update_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_dropdown.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart' show WgSegmentedControl, WgSelectableText;
import '../widgets/wg_modal.dart';

const String kInitRepoActionValue = '__wg_init_repo__';

/// Custom 40px frameless Obsidian + Charcoal title bar matching the landing page.
class WgTitleBar extends StatelessWidget {
  const WgTitleBar({
    super.key,
    required this.onOpenInitRepoModal,
    required this.onOpenCommandPalette,
    this.enableWindowManager = true,
  });

  final VoidCallback onOpenInitRepoModal;
  final VoidCallback onOpenCommandPalette;
  final bool enableWindowManager;

  @override
  Widget build(BuildContext context) {
    final shellState = context.watch<AppShellBloc>().state;
    final updateState = context.watch<UpdateBloc>().state;

    final repos = shellState.repos;
    final activeRepo = shellState.activeRepoPath;
    final currentRepo = repos.cast<RepoEntryEntity?>().firstWhere(
          (r) => r?.absPath == activeRepo,
          orElse: () => repos.isNotEmpty ? repos.first : null,
        );

    final status = shellState.repoStatus;
    final currentMode = status?.mode ?? 'enforce';

    final isMacOS = enableWindowManager && Platform.isMacOS;
    final showCustomWindowButtons = enableWindowManager && !Platform.isMacOS;

    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: WgColors.shellCanvas,
        border: Border(
          bottom: BorderSide(color: WgColors.border, width: 1),
        ),
      ),
      child: Row(
        children: <Widget>[
          if (isMacOS) const SizedBox(width: 74),
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.asset(
                    'assets/logo.png',
                    width: 18,
                    height: 18,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const WgIcon(
                      WgIconKind.shield,
                      size: 16,
                      color: WgColors.brand,
                      strokeWidth: 1.8,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  'Wineguard',
                  style: WgText.display(
                    size: 14.5,
                    weight: FontWeight.w600,
                    color: WgColors.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          WgDropdown<String>(
            compact: true,
            mono: true,
            menuWidth: 320,
            label: currentRepo != null
                ? (currentRepo.repoName.isNotEmpty
                    ? currentRepo.repoName
                    : p.basename(currentRepo.absPath))
                : (activeRepo != null ? p.basename(activeRepo) : 'Select repo'),
            selectedValue: activeRepo,
            leading: const WgIcon(
              WgIconKind.folder,
              size: 13,
              color: WgColors.cyan,
            ),
            items: <WgDropdownItem<String>>[
              ...repos.map(
                (repo) => WgDropdownItem<String>(
                  value: repo.absPath,
                  label: repo.repoName.isNotEmpty
                      ? repo.repoName
                      : p.basename(repo.absPath),
                  subtitle: repo.absPath,
                ),
              ),
              const WgDropdownItem<String>(
                value: kInitRepoActionValue,
                label: '+ Initialize Repository...',
                subtitle: 'Run wineguard init on a local folder',
                isAction: true,
                leading: WgIcon(
                  WgIconKind.folderPlus,
                  size: 14,
                  color: WgColors.brandSoftText,
                ),
              ),
            ],
            onSelected: (value) {
              if (value == kInitRepoActionValue) {
                onOpenInitRepoModal();
              } else {
                context.read<AppShellBloc>().add(ActiveRepoSelected(value));
              }
            },
          ),
          Expanded(
            child: enableWindowManager
                ? GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onDoubleTap: () {
                      final win = WindowManager.instance.getCurrent();
                      if (win == null) return;
                      if (win.isMaximized) {
                        win.unmaximize();
                      } else {
                        win.maximize();
                      }
                    },
                    child: DragToMoveArea(child: const SizedBox.expand()),
                  )
                : const SizedBox.expand(),
          ),
          WgButton(
            compact: true,
            monoLabel: true,
            variant: WgButtonVariant.ghost,
            label: Platform.isMacOS ? '⌘K' : 'Ctrl+K',
            leading: const WgIcon(
              WgIconKind.command,
              size: 12,
              color: WgColors.textMuted,
            ),
            onPressed: onOpenCommandPalette,
          ),
          const SizedBox(width: 8),
          WgSegmentedControl<String>(
            compact: true,
            value: currentMode,
            options: const <({String value, String label, Color? accentColor})>[
              (value: 'enforce', label: 'ENFORCE', accentColor: WgColors.green),
              (value: 'monitor', label: 'MONITOR', accentColor: WgColors.amber),
              (value: 'unrestricted', label: 'UNRESTRICTED', accentColor: WgColors.red),
            ],
            onChanged: (nextMode) =>
                context.read<AppShellBloc>().add(RuntimeModeChanged(nextMode)),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: WgColors.surfaceDeep,
              borderRadius: BorderRadius.circular(WgRadius.sm),
              border: Border.all(color: WgColors.border),
            ),
            child: Text(
              'v${updateState.currentVersion}',
              style: WgText.mono(size: 11, color: WgColors.textMuted),
            ),
          ),
          if (showCustomWindowButtons) ...<Widget>[
            const SizedBox(width: 8),
            WgIconButton(
              icon: const WgIcon(WgIconKind.minimize, size: 13),
              onPressed: () => WindowManager.instance.getCurrent()?.minimize(),
            ),
            WgIconButton(
              icon: const WgIcon(WgIconKind.maximize, size: 12),
              onPressed: () {
                final win = WindowManager.instance.getCurrent();
                if (win == null) return;
                if (win.isMaximized) {
                  win.unmaximize();
                } else {
                  win.maximize();
                }
              },
            ),
            WgIconButton(
              dangerHover: true,
              icon: const WgIcon(WgIconKind.close, size: 13),
              onPressed: () => WindowManager.instance.getCurrent()?.close(),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class WgUpdatePill extends StatelessWidget {
  const WgUpdatePill({
    super.key,
    required this.state,
    required this.onCheckNow,
    required this.onRestartToUpdate,
  });

  final UpdateStateEntity state;
  final VoidCallback onCheckNow;
  final VoidCallback onRestartToUpdate;

  @override
  Widget build(BuildContext context) {
    if (state.hasPendingUpdate && state.availableRelease != null) {
      final rel = state.availableRelease!;
      return WgButton(
        compact: true,
        pill: true,
        monoLabel: true,
        variant: WgButtonVariant.primary,
        leading: const WgIcon(
          WgIconKind.updateArrow,
          size: 13,
          color: WgColors.textPrimary,
        ),
        label: 'Restart to Update (v${rel.version})',
        onPressed: () {
          showWgModal<void>(
            context: context,
            title: 'Update Ready — v${rel.version}',
            subtitle: rel.publishedAt.isNotEmpty
                ? 'Published ${rel.publishedAt}'
                : 'Verified SHA-256 staging complete',
            width: 520,
            builder: (dialogContext) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('Release Notes', style: WgText.sectionTitle),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: WgColors.surfaceDeep,
                      borderRadius: BorderRadius.circular(WgRadius.md),
                      border: Border.all(color: WgColors.border),
                    ),
                    child: WgSelectableText(
                      rel.changelog.trim().isNotEmpty
                          ? rel.changelog.trim()
                          : 'Security hardening, CLI bundle updates, and engine fixes.',
                      style: WgText.mono(size: 12, color: WgColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      WgButton(
                        label: 'Later',
                        pill: true,
                        variant: WgButtonVariant.ghost,
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                      WgButton(
                        label: 'Restart & Install v${rel.version}',
                        pill: true,
                        variant: WgButtonVariant.primary,
                        leading: const WgIcon(
                          WgIconKind.updateArrow,
                          size: 14,
                          color: WgColors.textPrimary,
                        ),
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          onRestartToUpdate();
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

    if (state.stage == UpdateStage.downloading) {
      final pct = ((state.downloadProgress ?? 0) * 100).round();
      return WgBadge(label: 'UPDATING $pct%', tone: WgTone.cyan);
    }

    if (state.stage == UpdateStage.checking) {
      return const WgBadge(label: 'CHECKING', tone: WgTone.neutral);
    }

    return WgButton(
      compact: true,
      monoLabel: true,
      variant: WgButtonVariant.ghost,
      label: 'v${state.currentVersion}',
      onPressed: onCheckNow,
    );
  }
}
