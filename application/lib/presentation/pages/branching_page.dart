import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../blocs/app_shell/app_shell_bloc.dart';
import '../blocs/branching/branching_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_modal.dart';
import '../widgets/wg_panel.dart';
import '../widgets/wg_table.dart';
import 'no_repo_banner.dart';

class BranchingPage extends StatefulWidget {
  const BranchingPage({super.key});

  @override
  State<BranchingPage> createState() => _BranchingPageState();
}

class _BranchingPageState extends State<BranchingPage> {
  final TextEditingController _forkNameController = TextEditingController();
  final TextEditingController _forkFromController = TextEditingController();
  final TextEditingController _tagNameController = TextEditingController();
  final TextEditingController _tagRevController = TextEditingController();
  final TextEditingController _cleanSinceController = TextEditingController();
  final TextEditingController _bisectGoodController = TextEditingController();
  final TextEditingController _bisectBadController = TextEditingController();
  final TextEditingController _bisectCmdController = TextEditingController();
  String? _loadedRepo;
  int _lastSeq = -1;

  @override
  void dispose() {
    _forkNameController.dispose();
    _forkFromController.dispose();
    _tagNameController.dispose();
    _tagRevController.dispose();
    _cleanSinceController.dispose();
    _bisectGoodController.dispose();
    _bisectBadController.dispose();
    _bisectCmdController.dispose();
    super.dispose();
  }

  void _openRenameBranchModal(
    BuildContext context,
    String repoPath,
    String currentName,
  ) {
    final renameController = TextEditingController(text: currentName);
    showWgModal<void>(
      context: context,
      title: 'Rename Shadow Branch',
      subtitle: 'Run wineguard branch -m $currentName <new-name>',
      width: 420,
      builder: (dialogCtx) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('New Branch Name', style: WgText.label),
            const SizedBox(height: 6),
            WgTextField(
              controller: renameController,
              mono: true,
              placeholder: 'new-branch-name',
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: <Widget>[
                WgButton(
                  label: 'Cancel',
                  variant: WgButtonVariant.ghost,
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                ),
                WgButton(
                  label: 'Rename Branch',
                  variant: WgButtonVariant.primary,
                  onPressed: () {
                    final next = renameController.text.trim();
                    Navigator.of(dialogCtx).pop();
                    if (next.isNotEmpty && next != currentName) {
                      context.read<BranchingBloc>().add(
                            BranchActionRequested(
                              repoPath,
                              currentName,
                              'rename',
                              newBranchName: next,
                            ),
                          );
                    }
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  void _syncLoad(BuildContext context, AppShellState shell) {
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) return;
    if (_loadedRepo == repo && _lastSeq == shell.refreshSequence) return;
    _loadedRepo = repo;
    _lastSeq = shell.refreshSequence;
    context.read<BranchingBloc>().add(BranchingLoadRequested(repo));
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;
    final repoPath = shell.activeRepoPath;
    if (repoPath == null || repoPath.isEmpty) {
      return const WgNoRepoBanner(featureTitle: 'Branches, Stashes, Tags & Bisect');
    }

    _syncLoad(context, shell);

    return BlocConsumer<BranchingBloc, BranchingState>(
      listenWhen: (prev, curr) =>
          curr.message != null && curr.message != prev.message,
      listener: (context, state) {
        if (state.message != null) {
          context.read<AppShellBloc>().add(
                ToastShown(state.message!, isError: state.isError),
              );
          context.read<AppShellBloc>().add(const RefreshRequested());
        }
      },
      builder: (context, state) {
        final bisect = state.bisectState;

        return Padding(
          padding: const EdgeInsets.all(WgSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Branches, Stashes, Tags & Bisect', style: WgText.pageTitle),
                        Text(
                          '${state.branches.length} branches · ${state.stashes.length} stashes · ${state.tags.length} tags',
                          style: WgText.muted,
                        ),
                      ],
                    ),
                  ),
                  WgButton(
                    compact: true,
                    label: 'Refresh',
                    leading: const WgIcon(WgIconKind.refresh, size: 13),
                    onPressed: () => context
                        .read<BranchingBloc>()
                        .add(BranchingLoadRequested(repoPath)),
                  ),
                ],
              ),
              const SizedBox(height: WgSpace.md),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Branches + Stash Stack
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            flex: 3,
                            child: WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          'Shadow Branches',
                                          style: WgText.sectionTitle,
                                        ),
                                      ),
                                      if (shell.hasConflict) ...<Widget>[
                                        WgButton(
                                          compact: true,
                                          label: 'Merge --continue',
                                          variant: WgButtonVariant.primary,
                                          onPressed: () => context
                                              .read<BranchingBloc>()
                                              .add(
                                                BranchActionRequested(
                                                  repoPath,
                                                  '',
                                                  'merge-continue',
                                                ),
                                              ),
                                        ),
                                        const SizedBox(width: 6),
                                        WgButton(
                                          compact: true,
                                          label: 'Merge --abort',
                                          variant: WgButtonVariant.danger,
                                          onPressed: () => context
                                              .read<BranchingBloc>()
                                              .add(
                                                BranchActionRequested(
                                                  repoPath,
                                                  '',
                                                  'merge-abort',
                                                ),
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: WgTextField(
                                          controller: _forkNameController,
                                          mono: true,
                                          placeholder: 'New branch name',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      SizedBox(
                                        width: 90,
                                        child: WgTextField(
                                          controller: _forkFromController,
                                          mono: true,
                                          placeholder: '--from #',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      WgButton(
                                        compact: true,
                                        label: 'Fork',
                                        variant: WgButtonVariant.primary,
                                        onPressed: () {
                                          final name = _forkNameController.text.trim();
                                          if (name.isEmpty) return;
                                          context.read<BranchingBloc>().add(
                                                BranchForkRequested(
                                                  repoPath,
                                                  name,
                                                  fromRev: _forkFromController.text.trim(),
                                                ),
                                              );
                                          _forkNameController.clear();
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: WgTable<BranchEntity>(
                                      rows: state.branches,
                                      emptyMessage: 'No shadow branches found.',
                                      columns: <WgColumn<BranchEntity>>[
                                        WgColumn<BranchEntity>(
                                          header: 'Branch',
                                          flex: 2,
                                          cellBuilder: (b) => Row(
                                            children: <Widget>[
                                              if (b.isCurrent) ...<Widget>[
                                                const WgBadge(
                                                  label: 'HEAD',
                                                  tone: WgTone.cyan,
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  b.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: WgText.mono(
                                                    size: 12,
                                                    color: b.isCurrent
                                                        ? WgColors.cyan
                                                        : WgColors.textPrimary,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        WgColumn<BranchEntity>(
                                          header: 'Actions',
                                          fixedWidth: 265,
                                          alignment: Alignment.centerRight,
                                          cellBuilder: (b) => Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: <Widget>[
                                              WgButton(
                                                compact: true,
                                                label: 'Rename',
                                                onPressed: () => _openRenameBranchModal(
                                                  context,
                                                  repoPath,
                                                  b.name,
                                                ),
                                              ),
                                              if (!b.isCurrent) ...<Widget>[
                                                const SizedBox(width: 4),
                                                WgButton(
                                                  compact: true,
                                                  label: 'Checkout',
                                                  onPressed: () => context
                                                      .read<BranchingBloc>()
                                                      .add(
                                                        BranchActionRequested(
                                                          repoPath,
                                                          b.name,
                                                          'checkout',
                                                        ),
                                                      ),
                                                ),
                                                const SizedBox(width: 4),
                                                WgButton(
                                                  compact: true,
                                                  label: 'Merge',
                                                  onPressed: () => context
                                                      .read<BranchingBloc>()
                                                      .add(
                                                        BranchActionRequested(
                                                          repoPath,
                                                          b.name,
                                                          'merge',
                                                        ),
                                                      ),
                                                ),
                                                const SizedBox(width: 4),
                                                WgButton(
                                                  compact: true,
                                                  label: 'Del',
                                                  variant: WgButtonVariant.danger,
                                                  onPressed: () => context
                                                      .read<BranchingBloc>()
                                                      .add(
                                                        BranchActionRequested(
                                                          repoPath,
                                                          b.name,
                                                          'delete',
                                                        ),
                                                      ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: WgSpace.md),
                          Expanded(
                            flex: 2,
                            child: WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          'Stash Stack',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: WgText.sectionTitle,
                                        ),
                                      ),
                                      Wrap(
                                        spacing: 6,
                                        children: <Widget>[
                                          WgButton(
                                            compact: true,
                                            label: 'Push',
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  StashActionRequested(
                                                    repoPath,
                                                    'push',
                                                  ),
                                                ),
                                          ),
                                          WgButton(
                                            compact: true,
                                            label: 'Pop',
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  StashActionRequested(
                                                    repoPath,
                                                    'pop',
                                                  ),
                                                ),
                                          ),
                                          WgButton(
                                            compact: true,
                                            label: 'Drop',
                                            variant: WgButtonVariant.danger,
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  StashActionRequested(
                                                    repoPath,
                                                    'drop',
                                                  ),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: WgTable<StashEntity>(
                                      rows: state.stashes,
                                      emptyMessage: 'Stash stack is empty.',
                                      columns: <WgColumn<StashEntity>>[
                                        WgColumn<StashEntity>(
                                          header: 'Ref',
                                          fixedWidth: 100,
                                          cellBuilder: (s) => Text(
                                            s.ref,
                                            style: WgText.mono(
                                              size: 12,
                                              color: WgColors.cyan,
                                            ),
                                          ),
                                        ),
                                        WgColumn<StashEntity>(
                                          header: 'Summary',
                                          flex: 3,
                                          cellBuilder: (s) => Text(
                                            s.summary,
                                            style: WgText.codeMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: WgSpace.md),

                    // Regression Bisect + Tags & Clean
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            flex: 3,
                            child: WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Text('Regression Bisect', style: WgText.sectionTitle),
                                        const SizedBox(width: 8),
                                        if (bisect?.active == true)
                                          const WgBadge(
                                            label: 'ACTIVE BISECT',
                                            tone: WgTone.cyan,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    if (bisect?.active == true) ...<Widget>[
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: WgColors.surfaceDeep,
                                          borderRadius:
                                              BorderRadius.circular(WgRadius.md),
                                          border: Border.all(color: WgColors.cyanBorder),
                                        ),
                                        child: Text(
                                          'Origin: ${bisect!.originalBranch} · '
                                          'Good: #${bisect.goodStepId} · '
                                          'Bad: #${bisect.badStepId}\n'
                                          'Testing Step: #${bisect.currentStep ?? "-"} · '
                                          'Remaining: ${(bisect.highIdx - bisect.lowIdx + 1).clamp(0, bisect.candidates.length)}'
                                          '${bisect.firstBad != null ? "\nFIRST BAD STEP: #${bisect.firstBad}" : ""}',
                                          style: WgText.mono(
                                            size: 12,
                                            color: WgColors.cyan,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: <Widget>[
                                          WgButton(
                                            compact: true,
                                            label: 'Mark Good',
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  BisectArgsRequested(
                                                    repoPath,
                                                    const <String>['good'],
                                                  ),
                                                ),
                                          ),
                                          WgButton(
                                            compact: true,
                                            label: 'Mark Bad',
                                            variant: WgButtonVariant.danger,
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  BisectArgsRequested(
                                                    repoPath,
                                                    const <String>['bad'],
                                                  ),
                                                ),
                                          ),
                                          WgButton(
                                            compact: true,
                                            label: 'Reset',
                                            variant: WgButtonVariant.ghost,
                                            onPressed: () => context
                                                .read<BranchingBloc>()
                                                .add(
                                                  BisectArgsRequested(
                                                    repoPath,
                                                    const <String>['reset'],
                                                  ),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ] else ...<Widget>[
                                      Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: WgTextField(
                                              controller: _bisectGoodController,
                                              mono: true,
                                              placeholder: 'Good step (e.g. #10)',
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: WgTextField(
                                              controller: _bisectBadController,
                                              mono: true,
                                              placeholder: 'Bad step (e.g. HEAD)',
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          WgButton(
                                            compact: true,
                                            label: 'Start Bisect',
                                            variant: WgButtonVariant.primary,
                                            onPressed: () {
                                              context.read<BranchingBloc>().add(
                                                    BisectStartSequenceRequested(
                                                      repoPath,
                                                      goodRev: _bisectGoodController.text,
                                                      badRev: _bisectBadController.text,
                                                    ),
                                                  );
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: WgTextField(
                                            controller: _bisectCmdController,
                                            mono: true,
                                            placeholder: 'Automated test cmd (e.g. go test ./...)',
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        WgButton(
                                          compact: true,
                                          label: 'Bisect Run',
                                          onPressed: () {
                                            final rawCmd =
                                                _bisectCmdController.text.trim();
                                            if (rawCmd.isEmpty) return;
                                            context.read<BranchingBloc>().add(
                                                  BisectArgsRequested(
                                                    repoPath,
                                                    <String>['run', rawCmd],
                                                  ),
                                                );
                                          },
                                        ),
                                      ],
                                    ),
                                    if (state.bisectOutput.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: WgColors.surfaceDeep,
                                          borderRadius:
                                              BorderRadius.circular(WgRadius.sm),
                                          border: Border.all(color: WgColors.border),
                                        ),
                                        child: WgSelectableText(
                                          state.bisectOutput,
                                          style: WgText.codeMuted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: WgSpace.md),
                          Expanded(
                            flex: 2,
                            child: WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Text('Tags & Untracked Clean', style: WgText.sectionTitle),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: WgTextField(
                                            controller: _tagNameController,
                                            mono: true,
                                            placeholder: 'Tag name',
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        SizedBox(
                                          width: 90,
                                          child: WgTextField(
                                            controller: _tagRevController,
                                            mono: true,
                                            placeholder: 'Rev (#)',
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        WgButton(
                                          compact: true,
                                          label: 'Create Tag',
                                          onPressed: () {
                                            final tag = _tagNameController.text.trim();
                                            if (tag.isEmpty) return;
                                            context.read<BranchingBloc>().add(
                                                  TagCreatedRequested(
                                                    repoPath,
                                                    tag,
                                                    rev: _tagRevController.text.trim(),
                                                  ),
                                                );
                                            _tagNameController.clear();
                                          },
                                        ),
                                      ],
                                    ),
                                    if (state.tags.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: state.tags
                                            .map(
                                              (t) => WgButton(
                                                compact: true,
                                                monoLabel: true,
                                                label: '$t ×',
                                                onPressed: () => context
                                                    .read<BranchingBloc>()
                                                    .add(
                                                      TagDeletedRequested(
                                                        repoPath,
                                                        t,
                                                      ),
                                                    ),
                                              ),
                                            )
                                            .toList(),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    const WgDivider(),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: WgTextField(
                                            controller: _cleanSinceController,
                                            mono: true,
                                            placeholder: '--since rev (optional)',
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        WgButton(
                                          compact: true,
                                          label: 'Dry Run (-n)',
                                          onPressed: () => context
                                              .read<BranchingBloc>()
                                              .add(
                                                CleanExecutedRequested(
                                                  repoPath,
                                                  force: false,
                                                  sinceRev: _cleanSinceController.text.trim(),
                                                ),
                                              ),
                                        ),
                                        const SizedBox(width: 6),
                                        WgButton(
                                          compact: true,
                                          label: 'Clean (-f)',
                                          variant: WgButtonVariant.danger,
                                          onPressed: () => context
                                              .read<BranchingBloc>()
                                              .add(
                                                CleanExecutedRequested(
                                                  repoPath,
                                                  force: true,
                                                  sinceRev: _cleanSinceController.text.trim(),
                                                ),
                                              ),
                                        ),
                                      ],
                                    ),
                                    if (state.cleanOutput.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 8),
                                      WgSelectableText(
                                        state.cleanOutput,
                                        style: WgText.codeMuted,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
