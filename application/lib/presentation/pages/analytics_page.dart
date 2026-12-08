import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/app_shell/app_shell_bloc.dart';
import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../blocs/analytics/analytics_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_charts.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_panel.dart';
import 'no_repo_banner.dart';

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({super.key});

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  String? _loadedRepo;
  int _lastSeq = -1;

  void _syncLoad(BuildContext context, AppShellState shell) {
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) return;
    if (_loadedRepo == repo && _lastSeq == shell.refreshSequence) return;
    _loadedRepo = repo;
    _lastSeq = shell.refreshSequence;
    context.read<AnalyticsBloc>().add(
          AnalyticsLoadRequested(
            repo,
            ruleCountFallback: shell.repoStatus?.ruleCount ?? 0,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) {
      return const WgNoRepoBanner(featureTitle: 'Metrics & Security Analytics');
    }

    _syncLoad(context, shell);
    final analyticsState = context.watch<AnalyticsBloc>().state;
    final status = shell.repoStatus;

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
                    Text('Metrics & Guardrail Analytics', style: WgText.pageTitle),
                    Text(
                      'Local cryptographic telemetry, CEL intervention ratios, MCP posture & code delta across $repo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WgText.muted,
                    ),
                  ],
                ),
              ),
              WgButton(
                compact: true,
                pill: true,
                label: 'Inspect Steps',
                variant: WgButtonVariant.lightPill,
                onPressed: () => context
                    .read<AppShellBloc>()
                    .add(const SectionSelected(WgSection.timeline)),
              ),
              const SizedBox(width: 8),
              WgButton(
                compact: true,
                label: 'Refresh',
                leading: const WgIcon(WgIconKind.refresh, size: 13),
                onPressed: () {
                  _lastSeq = -1;
                  _syncLoad(context, shell);
                },
              ),
            ],
          ),
          const SizedBox(height: WgSpace.md),
          Expanded(
            child: switch (analyticsState) {
              AnalyticsInitial() || AnalyticsLoading() => Center(
                  child: Text('Computing repository metrics...', style: WgText.muted),
                ),
              AnalyticsError(:final message) => Center(
                  child: Text('Failed to compute metrics: $message', style: WgText.muted),
                ),
              AnalyticsLoaded(:final bundle) => _AnalyticsBody(
                  bundleSummary: bundle.summary,
                  agentHooks: bundle.agentHooks,
                  latestStep: status?.latestStep ?? bundle.steps.length,
                ),
            },
          ),
        ],
      ),
    );
  }
}

class _AnalyticsBody extends StatelessWidget {
  const _AnalyticsBody({
    required this.bundleSummary,
    required this.agentHooks,
    required this.latestStep,
  });

  final RepoMetricsSummaryEntity bundleSummary;
  final Map<String, bool> agentHooks;
  final int latestStep;

  @override
  Widget build(BuildContext context) {
    final s = bundleSummary;
    final hookCount = agentHooks.values.where((v) => v).length;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Top 5 KPI Tiles
          Row(
            children: <Widget>[
              Expanded(
                child: WgMetricKpiCard(
                  glowAccent: true,
                  label: 'Recorded Steps',
                  value: '${s.totalSteps}',
                  caption: 'HEAD #$latestStep · ${s.allowedSteps} allowed · ${s.activeRuleCount} CEL rules',
                  tone: WgTone.brand,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgMetricKpiCard(
                  label: 'Blocked Commands',
                  value: '${s.blockedSteps}',
                  caption:
                      '${s.blockRatePercent.toStringAsFixed(1)}% block rate',
                  tone: s.blockedSteps > 0 ? WgTone.red : WgTone.green,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgMetricKpiCard(
                  label: 'Warnings & Rollbacks',
                  value: '${s.warnedSteps + s.undoCount + s.rewindCount}',
                  caption: '${s.warnedSteps} warned · ${s.undoCount} undo · ${s.rewindCount} rewind',
                  tone: WgTone.amber,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgMetricKpiCard(
                  label: 'Code Delta',
                  value: '+${s.totalLinesAdded} / -${s.totalLinesDeleted}',
                  caption: '${s.undoCount} undo · ${s.rewindCount} rewind',
                  tone: WgTone.cyan,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgMetricKpiCard(
                  label: 'Guard Posture',
                  value: '$hookCount/${agentHooks.length} IDEs',
                  caption:
                      '${s.pinnedMcpCount} MCP pinned · ${s.poisonedMcpCount} poisoned',
                  tone: s.poisonedMcpCount > 0 ? WgTone.red : WgTone.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: WgSpace.md),

          // Step Velocity Chart + Environment & IDE Matrix
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 14,
                child: WgPanel(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text('Step Activity & Decisions', style: WgText.sectionTitle),
                          const Spacer(),
                          WgBadge(
                            label: '${s.safetyInterventionPercent.toStringAsFixed(1)}% INTERVENTION',
                            tone: WgTone.brand,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      WgStepActivityChart(buckets: s.timeBuckets),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                flex: 10,
                child: WgPanel(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('Environment & Hook Matrix', style: WgText.sectionTitle),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: agentHooks.entries.map((entry) {
                          return WgBadge(
                            label: '${entry.key}: ${entry.value ? "HOOKED" : "OFF"}',
                            tone: entry.value ? WgTone.green : WgTone.neutral,
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: WgSpace.md),

          // 2x2 Ranked Breakdown Cards
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: WgRankedBreakdownCard(
                  title: 'Top Triggered CEL Rules',
                  items: s.topTriggeredRules,
                  emptyMessage: 'No policy rules triggered yet.',
                  barColor: WgColors.red,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgRankedBreakdownCard(
                  title: 'Top Invoked Tools',
                  items: s.topTools,
                  barColor: WgColors.cyan,
                ),
              ),
            ],
          ),
          const SizedBox(height: WgSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: WgRankedBreakdownCard(
                  title: 'Coding Agents Breakdown',
                  items: s.topAgents,
                  barColor: WgColors.brand,
                ),
              ),
              const SizedBox(width: WgSpace.md),
              Expanded(
                child: WgRankedBreakdownCard(
                  title: 'Most Targeted Files',
                  items: s.topTargetedFiles,
                  barColor: WgColors.green,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
