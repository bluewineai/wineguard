import '../entities/wineguard_entities.dart';

/// Pure Domain use case aggregating security & productivity telemetry from
/// Wineguard CLI step records, MCP lockfile state, and CEL policy config.
class ComputeRepoMetricsUseCase {
  const ComputeRepoMetricsUseCase();

  RepoMetricsSummaryEntity call({
    required List<StepRecordEntity> steps,
    List<McpServerEntity> mcpServers = const <McpServerEntity>[],
    int activeRuleCount = 0,
  }) {
    var allowed = 0;
    var warned = 0;
    var blocked = 0;
    var rewound = 0;
    var undoCount = 0;
    var rewindCount = 0;
    var linesAdded = 0;
    var linesDeleted = 0;

    final agentStats = <String, _MutableCount>{};
    final toolStats = <String, _MutableCount>{};
    final ruleStats = <String, _MutableCount>{};
    final fileStats = <String, _MutableCount>{};

    for (final step in steps) {
      final decision = step.decision.toUpperCase();
      final toolLower = step.tool.trim().toLowerCase();
      final isBlocked = decision == 'BLOCKED';
      switch (decision) {
        case 'ALLOWED':
          allowed++;
          break;
        case 'WARNED':
        case 'ESCALATED':
          warned++;
          break;
        case 'BLOCKED':
          blocked++;
          break;
        case 'REWOUND':
          rewound++;
          break;
        default:
          allowed++;
      }

      if (toolLower == 'undo' || step.target.toLowerCase().startsWith('undo ')) {
        undoCount++;
      }
      if (decision == 'REWOUND' ||
          toolLower == 'rewind' ||
          step.target.toLowerCase().startsWith('rewound')) {
        rewindCount++;
      }

      linesAdded += step.linesAdded;
      linesDeleted += step.linesDeleted;

      final agentName = step.agent.trim().isEmpty ? 'unknown' : step.agent.trim();
      agentStats.putIfAbsent(agentName, _MutableCount.new).add(blocked: isBlocked);

      final toolName = step.tool.trim().isEmpty ? 'shell' : step.tool.trim();
      toolStats.putIfAbsent(toolName, _MutableCount.new).add(blocked: isBlocked);

      if (step.matchedRuleId.trim().isNotEmpty) {
        ruleStats
            .putIfAbsent(step.matchedRuleId.trim(), _MutableCount.new)
            .add(blocked: isBlocked);
      }

      if (step.target.trim().isNotEmpty) {
        fileStats
            .putIfAbsent(step.target.trim(), _MutableCount.new)
            .add(blocked: isBlocked);
      }
    }

    final timeBuckets = _buildTimeBuckets(steps);
    final pinnedMcp = mcpServers.where((m) => m.status.toUpperCase() == 'PINNED').length;
    final poisonedMcp = mcpServers.where((m) => m.status.toUpperCase() == 'POISONED').length;

    return RepoMetricsSummaryEntity(
      totalSteps: steps.length,
      allowedSteps: allowed,
      warnedSteps: warned,
      blockedSteps: blocked,
      rewoundSteps: rewound,
      undoCount: undoCount,
      rewindCount: rewindCount,
      totalLinesAdded: linesAdded,
      totalLinesDeleted: linesDeleted,
      pinnedMcpCount: pinnedMcp,
      poisonedMcpCount: poisonedMcp,
      activeRuleCount: activeRuleCount,
      timeBuckets: timeBuckets,
      topAgents: _rankTop(agentStats, limit: 5),
      topTools: _rankTop(toolStats, limit: 6),
      topTriggeredRules: _rankTop(ruleStats, limit: 5),
      topTargetedFiles: _rankTop(fileStats, limit: 5),
    );
  }

  List<StepTimeBucketEntity> _buildTimeBuckets(List<StepRecordEntity> steps) {
    if (steps.isEmpty) return const <StepTimeBucketEntity>[];
    // Order oldest -> newest so bar chart sweeps naturally left -> right.
    final ordered = steps.reversed.take(96).toList(growable: false);
    const maxBars = 12;
    final chunkSize = (ordered.length / maxBars).ceil().clamp(1, ordered.length);
    final buckets = <StepTimeBucketEntity>[];

    for (var i = 0; i < ordered.length; i += chunkSize) {
      final slice = ordered.sublist(
        i,
        (i + chunkSize) > ordered.length ? ordered.length : (i + chunkSize),
      );
      var a = 0;
      var w = 0;
      var b = 0;
      for (final s in slice) {
        switch (s.decision.toUpperCase()) {
          case 'BLOCKED':
            b++;
            break;
          case 'WARNED':
          case 'ESCALATED':
            w++;
            break;
          default:
            a++;
        }
      }
      final firstId = slice.first.stepId;
      final lastId = slice.last.stepId;
      buckets.add(
        StepTimeBucketEntity(
          label: firstId == lastId ? '#$firstId' : '#$firstId-$lastId',
          allowedCount: a,
          warnedCount: w,
          blockedCount: b,
        ),
      );
    }
    return buckets;
  }

  List<RankedMetricCount> _rankTop(
    Map<String, _MutableCount> stats, {
    int limit = 5,
  }) {
    final entries = stats.entries
        .map(
          (e) => RankedMetricCount(
            name: e.key,
            count: e.value.count,
            blockedCount: e.value.blockedCount,
          ),
        )
        .toList();
    entries.sort((a, b) => b.count.compareTo(a.count));
    return entries.take(limit).toList(growable: false);
  }
}

class _MutableCount {
  int count = 0;
  int blockedCount = 0;

  void add({required bool blocked}) {
    count++;
    if (blocked) blockedCount++;
  }
}
