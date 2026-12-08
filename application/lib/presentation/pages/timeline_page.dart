import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../blocs/app_shell/app_shell_bloc.dart';
import '../blocs/timeline/timeline_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_diff_viewer.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_modal.dart';
import '../widgets/wg_panel.dart';
import '../widgets/wg_table.dart';
import 'no_repo_banner.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  final TextEditingController _searchController = TextEditingController();
  bool _diffPickaxe = false;
  bool _showReflog = false;
  bool _sideBySide = false;
  String? _loadedRepo;
  int _lastSeq = -1;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _syncLoad(BuildContext context, AppShellState shell) {
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) return;
    if (_loadedRepo == repo && _lastSeq == shell.refreshSequence) {
      return;
    }
    _loadedRepo = repo;
    _lastSeq = shell.refreshSequence;
    context.read<TimelineBloc>().add(
          TimelineLoadRequested(repo),
        );
  }

  void _openDiffRangeModal(BuildContext context, String repoPath) {
    final rangeController = TextEditingController(text: 'HEAD~1..HEAD');
    showWgModal<void>(
      context: context,
      title: 'Inspect Step Range Diff',
      subtitle: 'Run wineguard diff <revA>..<revB>',
      width: 440,
      builder: (dialogCtx) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('Revision Range', style: WgText.label),
            const SizedBox(height: 6),
            WgTextField(
              controller: rangeController,
              mono: true,
              placeholder: 'e.g. #1..#5 or HEAD~2..HEAD',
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
                  label: 'Load Diff',
                  variant: WgButtonVariant.primary,
                  onPressed: () {
                    final range = rangeController.text.trim();
                    Navigator.of(dialogCtx).pop();
                    if (range.isNotEmpty) {
                      context
                          .read<TimelineBloc>()
                          .add(TimelineDiffRangeRequested(repoPath, range));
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

  void _openRewindModal(
    BuildContext context,
    String repoPath,
    StepRecordEntity step,
  ) {
    var includeSelf = false;
    final skipController = TextEditingController();

    showWgModal<void>(
      context: context,
      title: 'Time-Travel Rewind to #${step.stepId}',
      subtitle: 'Restore tracked workspace files to step #${step.stepId}',
      width: 480,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                WgCheckbox(
                  value: includeSelf,
                  label: 'Also undo target step #${step.stepId} (--include-self)',
                  onChanged: (v) => setModal(() => includeSelf = v),
                ),
                const SizedBox(height: 12),
                Text('Skip step IDs (comma separated)', style: WgText.label),
                const SizedBox(height: 6),
                WgTextField(
                  controller: skipController,
                  mono: true,
                  placeholder: 'e.g. 4,7',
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
                      label: 'Execute Rewind',
                      variant: WgButtonVariant.danger,
                      onPressed: () {
                        final skipIds = skipController.text
                            .split(',')
                            .map((s) => int.tryParse(s.trim()))
                            .whereType<int>()
                            .toList(growable: false);
                        Navigator.of(dialogCtx).pop();
                        context.read<TimelineBloc>().add(
                              TimelineRewindRequested(
                                repoPath: repoPath,
                                stepId: step.stepId,
                                includeSelf: includeSelf,
                                skipSteps: skipIds,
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
    final repoPath = shell.activeRepoPath;
    if (repoPath == null || repoPath.isEmpty) {
      return const WgNoRepoBanner(featureTitle: 'Timeline & Time-Travel Inspector');
    }

    _syncLoad(context, shell);

    return BlocConsumer<TimelineBloc, TimelineState>(
      listenWhen: (prev, curr) =>
          curr.actionMessage != null && curr.actionMessage != prev.actionMessage,
      listener: (context, state) {
        if (state.actionMessage != null) {
          context.read<AppShellBloc>().add(
                ToastShown(state.actionMessage!, isError: state.actionIsError),
              );
          context.read<AppShellBloc>().add(const RefreshRequested());
        }
      },
      builder: (context, state) {
        final steps = state.steps;
        final status = shell.repoStatus;
        final conflict = state.conflictState;

        final selectedStep = steps.cast<StepRecordEntity?>().firstWhere(
              (s) => s?.stepId == state.selectedStepId,
              orElse: () => steps.isNotEmpty ? steps.first : null,
            );
        final StepRecordEntity? latestStep = steps.isNotEmpty
            ? steps.reduce((a, b) => a.stepId >= b.stepId ? a : b)
            : null;
        final latestDecisionUpper = latestStep?.decision.toUpperCase() ?? '';
        final awaitingConfirm = latestDecisionUpper == 'CONFIRM' ||
            latestDecisionUpper == 'ESCALATED' ||
            latestDecisionUpper == 'ASK';
        final showLiveAlertBanner = latestStep != null &&
            (awaitingConfirm ||
                (state.liveFollow && latestDecisionUpper == 'BLOCKED'));

        final totalAdds = steps.fold<int>(0, (sum, s) => sum + s.linesAdded);
        final totalDels = steps.fold<int>(0, (sum, s) => sum + s.linesDeleted);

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
                        Text('Timeline & Time-Travel Inspector', style: WgText.pageTitle),
                        Text(
                          '${steps.length} steps · ${status?.blockedSteps ?? 0} blocked · +$totalAdds / -$totalDels lines',
                          style: WgText.muted,
                        ),
                      ],
                    ),
                  ),
                  WgSegmentedControl<bool>(
                    value: _showReflog,
                    options: const <({bool value, String label, Color? accentColor})>[
                      (value: false, label: 'STEP JOURNAL', accentColor: null),
                      (value: true, label: 'REFLOG', accentColor: WgColors.cyan),
                    ],
                    onChanged: (val) => setState(() => _showReflog = val),
                  ),
                  const SizedBox(width: 8),
                  WgButton(
                    compact: true,
                    label: state.liveFollow ? 'TAIL: ON' : 'Live Follow',
                    variant: state.liveFollow
                        ? WgButtonVariant.primary
                        : WgButtonVariant.ghost,
                    leading: WgBadge(
                      label: state.liveFollow ? 'TAIL' : 'OFF',
                      tone: state.liveFollow ? WgTone.green : WgTone.neutral,
                      dot: state.liveFollow,
                    ),
                    onPressed: () => context.read<TimelineBloc>().add(
                          TimelineLiveFollowToggled(
                            repoPath,
                            !state.liveFollow,
                          ),
                        ),
                  ),
                  const SizedBox(width: 8),
                  WgButton(
                    compact: true,
                    label: 'Diff Range',
                    onPressed: () => _openDiffRangeModal(context, repoPath),
                  ),
                  const SizedBox(width: 8),
                  WgButton(
                    compact: true,
                    label: 'Refresh',
                    leading: const WgIcon(WgIconKind.refresh, size: 13),
                    onPressed: () => context
                        .read<TimelineBloc>()
                        .add(TimelineLoadRequested(repoPath)),
                  ),
                ],
              ),
              const SizedBox(height: WgSpace.md),

              if (showLiveAlertBanner) ...<Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: awaitingConfirm
                        ? WgColors.amber.withValues(alpha: 0.12)
                        : WgColors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(WgRadius.md),
                    border: Border.all(
                      color: awaitingConfirm ? WgColors.amber : WgColors.red,
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      WgBadge.decision(latestStep.decision),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              awaitingConfirm
                                  ? 'Step #${latestStep.stepId} awaiting confirmation (${latestStep.tool})'
                                  : 'Live Tail Alert: Step #${latestStep.stepId} blocked (${latestStep.tool})',
                              style: WgText.sans(
                                size: 12.5,
                                weight: FontWeight.w600,
                              ),
                            ),
                            if (latestStep.target.isNotEmpty ||
                                latestStep.reason.isNotEmpty)
                              Text(
                                '${latestStep.target}${latestStep.target.isNotEmpty && latestStep.reason.isNotEmpty ? " · " : ""}${latestStep.reason}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: WgText.codeMuted,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      WgButton(
                        compact: true,
                        label: 'Inspect #${latestStep.stepId}',
                        onPressed: () => context.read<TimelineBloc>().add(
                              TimelineStepSelected(repoPath, latestStep.stepId),
                            ),
                      ),
                      if (awaitingConfirm) ...<Widget>[
                        const SizedBox(width: 6),
                        WgButton(
                          compact: true,
                          label: 'Approve',
                          variant: WgButtonVariant.primary,
                          onPressed: () => context
                              .read<TimelineBloc>()
                              .add(TimelineApproveRequested(repoPath)),
                        ),
                        const SizedBox(width: 6),
                        WgButton(
                          compact: true,
                          label: 'Deny',
                          variant: WgButtonVariant.danger,
                          onPressed: () => context
                              .read<TimelineBloc>()
                              .add(TimelineDenyRequested(repoPath)),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: WgSpace.md),
              ],

              if (conflict != null) ...<Widget>[
                _ConflictResolverPanel(repoPath: repoPath, conflict: conflict),
                const SizedBox(height: WgSpace.md),
              ],

              Row(
                children: <Widget>[
                  Expanded(
                    child: WgTextField(
                      controller: _searchController,
                      mono: true,
                      placeholder:
                          'Search steps by agent, file path, rule ID, or code token...',
                      leading: const WgIcon(
                        WgIconKind.search,
                        size: 14,
                        color: WgColors.textMuted,
                      ),
                      onSubmitted: (q) => context.read<TimelineBloc>().add(
                            TimelineSearchRequested(
                              repoPath,
                              q,
                              diffPickaxe: _diffPickaxe,
                            ),
                          ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  WgCheckbox(
                    value: _diffPickaxe,
                    label: 'Pickaxe (-S)',
                    onChanged: (v) => setState(() => _diffPickaxe = v),
                  ),
                  const SizedBox(width: 10),
                  WgButton(
                    compact: true,
                    label: 'Search',
                    variant: WgButtonVariant.primary,
                    onPressed: () => context.read<TimelineBloc>().add(
                          TimelineSearchRequested(
                            repoPath,
                            _searchController.text,
                            diffPickaxe: _diffPickaxe,
                          ),
                        ),
                  ),
                  if (state.searchResults != null) ...<Widget>[
                    const SizedBox(width: 6),
                    WgButton(
                      compact: true,
                      label: 'Clear',
                      variant: WgButtonVariant.ghost,
                      onPressed: () {
                        _searchController.clear();
                        context
                            .read<TimelineBloc>()
                            .add(const TimelineSearchCleared());
                      },
                    ),
                  ],
                ],
              ),
              const SizedBox(height: WgSpace.md),

              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      flex: 11,
                      child: _showReflog
                          ? _ReflogPanel(
                              reflog: state.reflog,
                              shortStatus: state.shortStatus,
                            )
                          : (state.searchResults != null
                              ? _SearchHitsTable(
                                  hits: state.searchResults!,
                                  onSelectStep: (stepId) => context
                                      .read<TimelineBloc>()
                                      .add(TimelineStepSelected(repoPath, stepId)),
                                )
                              : WgTable<StepRecordEntity>(
                                  rows: steps,
                                  emptyMessage:
                                      'No Wineguard steps logged in this repository yet.',
                                  isSelected: (r) => r.stepId == selectedStep?.stepId,
                                  onRowTap: (r) => context
                                      .read<TimelineBloc>()
                                      .add(TimelineStepSelected(repoPath, r.stepId)),
                                  columns: <WgColumn<StepRecordEntity>>[
                                    WgColumn<StepRecordEntity>(
                                      header: 'Step',
                                      fixedWidth: 68,
                                      cellBuilder: (r) => Text(
                                        '#${r.stepId}',
                                        style: WgText.mono(
                                          size: 12,
                                          weight: FontWeight.w600,
                                          color: WgColors.cyan,
                                        ),
                                      ),
                                    ),
                                    WgColumn<StepRecordEntity>(
                                      header: 'Decision',
                                      fixedWidth: 96,
                                      cellBuilder: (r) => WgBadge.decision(r.decision),
                                    ),
                                    WgColumn<StepRecordEntity>(
                                      header: 'Target / Tool',
                                      flex: 3,
                                      cellBuilder: (r) => Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            r.target.isNotEmpty ? r.target : r.tool,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: WgText.mono(size: 12),
                                          ),
                                          Text(
                                            '${r.agent.isNotEmpty ? r.agent : 'agent'} · ${r.tool}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: WgText.muted,
                                          ),
                                        ],
                                      ),
                                    ),
                                    WgColumn<StepRecordEntity>(
                                      header: 'Delta',
                                      fixedWidth: 86,
                                      alignment: Alignment.centerRight,
                                      cellBuilder: (r) => Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: <Widget>[
                                          Text(
                                            '+${r.linesAdded}',
                                            style: WgText.mono(
                                              size: 11.5,
                                              color: WgColors.green,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '-${r.linesDeleted}',
                                            style: WgText.mono(
                                              size: 11.5,
                                              color: WgColors.red,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                )),
                    ),
                    const SizedBox(width: WgSpace.md),
                    Expanded(
                      flex: 10,
                      child: selectedStep == null
                          ? const WgPanel(
                              child: Center(
                                child: Text(
                                  'Select a step to inspect hash-chained diff.',
                                ),
                              ),
                            )
                          : WgPanel(
                              padding: const EdgeInsets.all(WgSpace.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Text(
                                        'STEP #${selectedStep.stepId}',
                                        style: WgText.mono(
                                          size: 13.5,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      WgBadge(
                                        label: selectedStep.branch,
                                        tone: WgTone.cyan,
                                      ),
                                      const SizedBox(width: 6),
                                      WgBadge.decision(selectedStep.decision),
                                      const Spacer(),
                                      Text(
                                        selectedStep.shortHash,
                                        style: WgText.codeMuted,
                                      ),
                                    ],
                                  ),
                                  if (selectedStep.reason.isNotEmpty ||
                                      selectedStep.matchedRuleId.isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: WgColors.surfaceDeep,
                                        borderRadius: BorderRadius.circular(WgRadius.sm),
                                        border: Border.all(color: WgColors.border),
                                      ),
                                      child: Text(
                                        '${selectedStep.matchedRuleId.isNotEmpty ? '[${selectedStep.matchedRuleId}] ' : ''}${selectedStep.reason}',
                                        style: WgText.codeMuted,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: <Widget>[
                                      WgButton(
                                        compact: true,
                                        label: 'Undo Step',
                                        leading: const WgIcon(WgIconKind.undo, size: 13),
                                        onPressed: () {
                                          final allHunks =
                                              parseUnifiedDiff(state.selectedDiff)
                                                  .expand((f) => f.hunks)
                                                  .map((h) => h.index)
                                                  .toList(growable: false);
                                          context.read<TimelineBloc>().add(
                                                TimelineUndoRequested(
                                                  repoPath,
                                                  selectedStep.stepId,
                                                  allHunks,
                                                ),
                                              );
                                        },
                                      ),
                                      WgButton(
                                        compact: true,
                                        label: 'Rewind Here',
                                        variant: WgButtonVariant.danger,
                                        leading: const WgIcon(
                                          WgIconKind.rewind,
                                          size: 13,
                                          color: WgColors.red,
                                        ),
                                        onPressed: () => _openRewindModal(
                                          context,
                                          repoPath,
                                          selectedStep,
                                        ),
                                      ),
                                      WgButton(
                                        compact: true,
                                        label: 'Cherry-Pick',
                                        onPressed: () =>
                                            context.read<TimelineBloc>().add(
                                                  TimelineCherryPickRequested(
                                                    repoPath,
                                                    selectedStep.stepId,
                                                  ),
                                                ),
                                      ),
                                      WgSegmentedControl<bool>(
                                        compact: true,
                                        value: _sideBySide,
                                        options: const <({
                                          bool value,
                                          String label,
                                          Color? accentColor
                                        })>[
                                          (
                                            value: false,
                                            label: 'UNIFIED',
                                            accentColor: null
                                          ),
                                          (
                                            value: true,
                                            label: 'SPLIT',
                                            accentColor: null
                                          ),
                                        ],
                                        onChanged: (v) =>
                                            setState(() => _sideBySide = v),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  const WgDivider(),
                                  const SizedBox(height: 10),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: <Widget>[
                                          if (state.loadingDiff)
                                            Text(
                                              'Loading step diff...',
                                              style: WgText.muted,
                                            )
                                          else
                                            WgDiffViewer(
                                              rawDiff: state.selectedDiff,
                                              sideBySide: _sideBySide,
                                              selectableHunks: true,
                                              selectedHunkIndexes:
                                                  state.selectedHunkIndexes,
                                              onToggleHunk: (idx, sel) => context
                                                  .read<TimelineBloc>()
                                                  .add(TimelineHunkToggled(idx, sel)),
                                              skippedFiles: state.skippedFiles,
                                              onToggleSkipFile: (p, sk) => context
                                                  .read<TimelineBloc>()
                                                  .add(TimelineSkipFileToggled(p, sk)),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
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

class _ConflictResolverPanel extends StatelessWidget {
  const _ConflictResolverPanel({
    required this.repoPath,
    required this.conflict,
  });

  final String repoPath;
  final ConflictStateEntity conflict;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WgColors.redBg,
        borderRadius: BorderRadius.circular(WgRadius.md),
        border: Border.all(color: WgColors.redBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const WgIcon(WgIconKind.warning, size: 16, color: WgColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Unresolved ${conflict.operation.toUpperCase()} Conflict (${conflict.conflicts.length} files on ${conflict.branch})',
                  style: WgText.sectionTitle.copyWith(color: WgColors.red),
                ),
              ),
              WgButton(
                compact: true,
                label: 'Abort',
                variant: WgButtonVariant.danger,
                onPressed: () => context.read<TimelineBloc>().add(
                      TimelineConflictFinalizeRequested(
                        repoPath,
                        conflict.operation,
                        abort: true,
                      ),
                    ),
              ),
              const SizedBox(width: 8),
              WgButton(
                compact: true,
                label: 'Continue',
                variant: WgButtonVariant.primary,
                onPressed: () => context.read<TimelineBloc>().add(
                      TimelineConflictFinalizeRequested(
                        repoPath,
                        conflict.operation,
                        abort: false,
                      ),
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...conflict.conflicts.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: <Widget>[
                  const WgBadge(label: 'UU', tone: WgTone.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(entry.path, style: WgText.mono(size: 12)),
                  ),
                  WgButton(
                    compact: true,
                    label: 'Use Ours',
                    onPressed: () => context.read<TimelineBloc>().add(
                          TimelineConflictResolveRequested(
                            repoPath,
                            entry.path,
                            ours: true,
                          ),
                        ),
                  ),
                  const SizedBox(width: 6),
                  WgButton(
                    compact: true,
                    label: 'Use Theirs',
                    onPressed: () => context.read<TimelineBloc>().add(
                          TimelineConflictResolveRequested(
                            repoPath,
                            entry.path,
                            ours: false,
                          ),
                        ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _SearchHitsTable extends StatelessWidget {
  const _SearchHitsTable({required this.hits, required this.onSelectStep});

  final List<SearchResultEntity> hits;
  final ValueChanged<int> onSelectStep;

  @override
  Widget build(BuildContext context) {
    return WgTable<SearchResultEntity>(
      rows: hits,
      emptyMessage: 'No search matches across step diffs or targets.',
      onRowTap: (h) => onSelectStep(h.stepId),
      columns: <WgColumn<SearchResultEntity>>[
        WgColumn<SearchResultEntity>(
          header: 'Step',
          fixedWidth: 70,
          cellBuilder: (h) => Text(
            '#${h.stepId}',
            style: WgText.mono(size: 12, color: WgColors.cyan),
          ),
        ),
        WgColumn<SearchResultEntity>(
          header: 'Target',
          flex: 2,
          cellBuilder: (h) => Text(h.target, style: WgText.mono(size: 12)),
        ),
        WgColumn<SearchResultEntity>(
          header: 'Match Excerpt',
          flex: 3,
          cellBuilder: (h) => Text(
            h.excerpt,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: WgText.codeMuted,
          ),
        ),
      ],
    );
  }
}

class _ReflogPanel extends StatelessWidget {
  const _ReflogPanel({required this.reflog, required this.shortStatus});

  final List<ReflogEntity> reflog;
  final List<WorkingStatusFileEntity> shortStatus;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (shortStatus.isNotEmpty) ...<Widget>[
          WgPanel(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Working Tree Diff Summary (status -s)', style: WgText.label),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: shortStatus
                      .map((f) => WgBadge(label: '${f.code} ${f.path}'))
                      .toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Expanded(
          child: WgTable<ReflogEntity>(
            rows: reflog,
            emptyMessage: 'No reflog entries yet.',
            columns: <WgColumn<ReflogEntity>>[
              WgColumn<ReflogEntity>(
                header: 'Ref',
                fixedWidth: 94,
                cellBuilder: (e) => Text(
                  e.selector,
                  style: WgText.mono(size: 12, color: WgColors.cyan),
                ),
              ),
              WgColumn<ReflogEntity>(
                header: 'Hash',
                fixedWidth: 96,
                cellBuilder: (e) => Text(
                  e.hash.length > 8 ? e.hash.substring(0, 8) : e.hash,
                  style: WgText.codeMuted,
                ),
              ),
              WgColumn<ReflogEntity>(
                header: 'Action',
                flex: 3,
                cellBuilder: (e) => Text(e.action, style: WgText.mono(size: 12)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
