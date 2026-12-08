import 'package:equatable/equatable.dart';

class AccountInfoEntity extends Equatable {
  const AccountInfoEntity({
    required this.email,
    required this.org,
    required this.plan,
    required this.machines,
  });

  final String email;
  final String org;
  final String plan;
  final int machines;

  @override
  List<Object?> get props => <Object?>[email, org, plan, machines];
}

class RepoStatusEntity extends Equatable {
  const RepoStatusEntity({
    required this.repoRoot,
    required this.workspaceId,
    required this.workspaceSlug,
    required this.mode,
    required this.latestStep,
    required this.blockedSteps,
    required this.ruleCount,
    required this.watcher,
    required this.mcpWrapped,
    required this.hasConflict,
    required this.inBisect,
    required this.loggedIn,
    required this.licenseValid,
    required this.account,
  });

  final String repoRoot;
  final String workspaceId;
  final String workspaceSlug;
  final String mode;
  final int latestStep;
  final int blockedSteps;
  final int ruleCount;
  final String watcher;
  final int mcpWrapped;
  final bool hasConflict;
  final bool inBisect;
  final bool loggedIn;
  final bool licenseValid;
  final AccountInfoEntity account;

  bool get watcherActive => watcher.toUpperCase() == 'ACTIVE';

  @override
  List<Object?> get props => <Object?>[
        repoRoot,
        workspaceId,
        workspaceSlug,
        mode,
        latestStep,
        blockedSteps,
        ruleCount,
        watcher,
        mcpWrapped,
        hasConflict,
        inBisect,
        loggedIn,
        licenseValid,
        account,
      ];
}

class StepRecordEntity extends Equatable {
  const StepRecordEntity({
    required this.stepId,
    required this.prevHash,
    required this.entryHash,
    required this.timestamp,
    required this.snapshotHash,
    required this.branch,
    required this.agent,
    required this.tool,
    required this.target,
    required this.decision,
    required this.matchedRuleId,
    required this.reason,
    required this.linesAdded,
    required this.linesDeleted,
  });

  final int stepId;
  final String prevHash;
  final String entryHash;
  final DateTime? timestamp;
  final String snapshotHash;
  final String branch;
  final String agent;
  final String tool;
  final String target;
  final String decision;
  final String matchedRuleId;
  final String reason;
  final int linesAdded;
  final int linesDeleted;

  String get shortHash =>
      entryHash.length >= 10 ? entryHash.substring(0, 10) : entryHash;

  @override
  List<Object?> get props => <Object?>[
        stepId,
        prevHash,
        entryHash,
        timestamp,
        snapshotHash,
        branch,
        agent,
        tool,
        target,
        decision,
        matchedRuleId,
        reason,
        linesAdded,
        linesDeleted,
      ];
}

class SearchResultEntity extends Equatable {
  const SearchResultEntity({
    required this.stepId,
    required this.tool,
    required this.target,
    required this.excerpt,
  });

  final int stepId;
  final String tool;
  final String target;
  final String excerpt;

  @override
  List<Object?> get props => <Object?>[stepId, tool, target, excerpt];
}

class ConflictEntryEntity extends Equatable {
  const ConflictEntryEntity({
    required this.path,
    required this.oursBlob,
    required this.theirsBlob,
    required this.baseBlob,
    required this.isBinary,
  });

  final String path;
  final String oursBlob;
  final String theirsBlob;
  final String baseBlob;
  final bool isBinary;

  @override
  List<Object?> get props =>
      <Object?>[path, oursBlob, theirsBlob, baseBlob, isBinary];
}

class ConflictStateEntity extends Equatable {
  const ConflictStateEntity({
    required this.operation,
    required this.branch,
    required this.target,
    required this.conflicts,
  });

  final String operation;
  final String branch;
  final String target;
  final List<ConflictEntryEntity> conflicts;

  @override
  List<Object?> get props => <Object?>[operation, branch, target, conflicts];
}

class BisectStateEntity extends Equatable {
  const BisectStateEntity({
    required this.active,
    required this.originalBranch,
    required this.goodStepId,
    required this.badStepId,
    required this.candidates,
    required this.lowIdx,
    required this.highIdx,
    required this.currentIdx,
    required this.firstBad,
  });

  final bool active;
  final String originalBranch;
  final int goodStepId;
  final int badStepId;
  final List<int> candidates;
  final int lowIdx;
  final int highIdx;
  final int currentIdx;
  final int? firstBad;

  int? get currentStep =>
      currentIdx >= 0 && currentIdx < candidates.length
          ? candidates[currentIdx]
          : null;

  @override
  List<Object?> get props => <Object?>[
        active,
        originalBranch,
        goodStepId,
        badStepId,
        candidates,
        lowIdx,
        highIdx,
        currentIdx,
        firstBad,
      ];
}

class DoctorCheckEntity extends Equatable {
  const DoctorCheckEntity({
    required this.name,
    required this.status,
    required this.detail,
  });

  final String name;
  final String status;
  final String detail;

  @override
  List<Object?> get props => <Object?>[name, status, detail];
}

class PendingEscalationEntity extends Equatable {
  const PendingEscalationEntity({
    required this.id,
    required this.repoRoot,
    required this.agent,
    required this.tool,
    required this.target,
    required this.ruleId,
    required this.message,
    required this.timeoutSec,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String repoRoot;
  final String agent;
  final String tool;
  final String target;
  final String ruleId;
  final String message;
  final int timeoutSec;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  bool get isExpired =>
      expiresAt != null && DateTime.now().toUtc().isAfter(expiresAt!);

  @override
  List<Object?> get props => <Object?>[
        id,
        repoRoot,
        agent,
        tool,
        target,
        ruleId,
        message,
        timeoutSec,
        createdAt,
        expiresAt,
      ];
}

class RepoEntryEntity extends Equatable {
  const RepoEntryEntity({
    required this.repoHash,
    required this.absPath,
    required this.repoName,
    required this.workspaceId,
    required this.workspaceSlug,
    required this.lastActive,
  });

  final String repoHash;
  final String absPath;
  final String repoName;
  final String workspaceId;
  final String workspaceSlug;
  final DateTime? lastActive;

  @override
  List<Object?> get props => <Object?>[
        repoHash,
        absPath,
        repoName,
        workspaceId,
        workspaceSlug,
        lastActive,
      ];
}

class BranchEntity extends Equatable {
  const BranchEntity({
    required this.name,
    required this.isCurrent,
    required this.headStep,
  });

  final String name;
  final bool isCurrent;
  final String headStep;

  @override
  List<Object?> get props => <Object?>[name, isCurrent, headStep];
}

class StashEntity extends Equatable {
  const StashEntity({required this.ref, required this.summary});

  final String ref;
  final String summary;

  @override
  List<Object?> get props => <Object?>[ref, summary];
}

class ReflogEntity extends Equatable {
  const ReflogEntity({
    required this.hash,
    required this.selector,
    required this.action,
  });

  final String hash;
  final String selector;
  final String action;

  @override
  List<Object?> get props => <Object?>[hash, selector, action];
}

class McpServerEntity extends Equatable {
  const McpServerEntity({
    required this.serverKey,
    required this.status,
    required this.hash,
    required this.toolsCount,
  });

  final String serverKey;
  final String status;
  final String hash;
  final int toolsCount;

  @override
  List<Object?> get props => <Object?>[serverKey, status, hash, toolsCount];
}

class LogLineEntity extends Equatable {
  const LogLineEntity({
    required this.timestamp,
    required this.level,
    required this.component,
    required this.message,
    required this.raw,
  });

  final String timestamp;
  final String level;
  final String component;
  final String message;
  final String raw;

  @override
  List<Object?> get props => <Object?>[timestamp, level, component, message, raw];
}

class PolicyRuleEntity extends Equatable {
  const PolicyRuleEntity({
    required this.id,
    required this.effect,
    required this.when,
    required this.message,
  });

  final String id;
  final String effect;
  final String when;
  final String message;

  @override
  List<Object?> get props => <Object?>[id, effect, when, message];
}

class PolicyConfigEntity extends Equatable {
  const PolicyConfigEntity({
    required this.mode,
    required this.confirmTimeout,
    required this.onTimeout,
    required this.ignorePatterns,
    required this.rules,
    required this.aliases,
    required this.rawYaml,
  });

  final String mode;
  final String confirmTimeout;
  final String onTimeout;
  final List<String> ignorePatterns;
  final List<PolicyRuleEntity> rules;
  final Map<String, String> aliases;
  final String rawYaml;

  @override
  List<Object?> get props => <Object?>[
        mode,
        confirmTimeout,
        onTimeout,
        ignorePatterns,
        rules,
        aliases,
        rawYaml,
      ];
}

class WorkingStatusFileEntity extends Equatable {
  const WorkingStatusFileEntity({required this.code, required this.path});

  final String code;
  final String path;

  @override
  List<Object?> get props => <Object?>[code, path];
}

class CliProvisionResultEntity extends Equatable {
  const CliProvisionResultEntity({
    required this.binaryPath,
    required this.sourcePath,
    required this.updated,
    required this.usingDevelopmentFallback,
    required this.pathConfigured,
    required this.symlinkCreated,
    this.sha256Digest,
    this.cliVersion,
    this.warnings = const <String>[],
  });

  final String binaryPath;
  final String? sourcePath;
  final bool updated;
  final bool usingDevelopmentFallback;
  final bool pathConfigured;
  final bool symlinkCreated;
  final String? sha256Digest;
  final String? cliVersion;
  final List<String> warnings;

  bool get isReady => binaryPath.isNotEmpty;

  @override
  List<Object?> get props => <Object?>[
        binaryPath,
        sourcePath,
        updated,
        usingDevelopmentFallback,
        pathConfigured,
        symlinkCreated,
        sha256Digest,
        cliVersion,
        warnings,
      ];
}

class ReleaseArtifactEntity extends Equatable {
  const ReleaseArtifactEntity({
    required this.platform,
    required this.url,
    required this.sha256,
    this.sizeBytes,
  });

  final String platform;
  final String url;
  final String sha256;
  final int? sizeBytes;

  @override
  List<Object?> get props => <Object?>[platform, url, sha256, sizeBytes];
}

class ReleaseManifestEntity extends Equatable {
  const ReleaseManifestEntity({
    required this.version,
    required this.publishedAt,
    required this.changelog,
    required this.platforms,
  });

  final String version;
  final String publishedAt;
  final String changelog;
  final Map<String, ReleaseArtifactEntity> platforms;

  @override
  List<Object?> get props => <Object?>[version, publishedAt, changelog, platforms];
}

enum UpdateStage {
  idle,
  checking,
  upToDate,
  downloading,
  readyToRestart,
  applying,
  error,
}

class UpdateStateEntity extends Equatable {
  const UpdateStateEntity({
    required this.stage,
    required this.currentVersion,
    this.availableRelease,
    this.stagedPayloadPath,
    this.downloadProgress,
    this.lastCheckedAt,
    this.errorMessage,
  });

  factory UpdateStateEntity.initial(String currentVersion) => UpdateStateEntity(
        stage: UpdateStage.idle,
        currentVersion: currentVersion,
      );

  final UpdateStage stage;
  final String currentVersion;
  final ReleaseManifestEntity? availableRelease;
  final String? stagedPayloadPath;
  final double? downloadProgress;
  final DateTime? lastCheckedAt;
  final String? errorMessage;

  bool get hasPendingUpdate =>
      stage == UpdateStage.readyToRestart && availableRelease != null;

  UpdateStateEntity copyWith({
    UpdateStage? stage,
    String? currentVersion,
    ReleaseManifestEntity? availableRelease,
    String? stagedPayloadPath,
    double? downloadProgress,
    DateTime? lastCheckedAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UpdateStateEntity(
      stage: stage ?? this.stage,
      currentVersion: currentVersion ?? this.currentVersion,
      availableRelease: availableRelease ?? this.availableRelease,
      stagedPayloadPath: stagedPayloadPath ?? this.stagedPayloadPath,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => <Object?>[
        stage,
        currentVersion,
        availableRelease,
        stagedPayloadPath,
        downloadProgress,
        lastCheckedAt,
        errorMessage,
      ];
}

/// Time-bucket telemetry point rendered by custom Canvas bar charts.
class StepTimeBucketEntity extends Equatable {
  const StepTimeBucketEntity({
    required this.label,
    required this.allowedCount,
    required this.warnedCount,
    required this.blockedCount,
  });

  final String label;
  final int allowedCount;
  final int warnedCount;
  final int blockedCount;

  int get total => allowedCount + warnedCount + blockedCount;

  @override
  List<Object?> get props =>
      <Object?>[label, allowedCount, warnedCount, blockedCount];
}

class RankedMetricCount extends Equatable {
  const RankedMetricCount({
    required this.name,
    required this.count,
    this.blockedCount = 0,
  });

  final String name;
  final int count;
  final int blockedCount;

  @override
  List<Object?> get props => <Object?>[name, count, blockedCount];
}

/// Computed repository security & engineering analytics derived from CLI step
/// history and MCP pins.
class RepoMetricsSummaryEntity extends Equatable {
  const RepoMetricsSummaryEntity({
    required this.totalSteps,
    required this.allowedSteps,
    required this.warnedSteps,
    required this.blockedSteps,
    required this.rewoundSteps,
    this.undoCount = 0,
    this.rewindCount = 0,
    required this.totalLinesAdded,
    required this.totalLinesDeleted,
    required this.pinnedMcpCount,
    required this.poisonedMcpCount,
    required this.activeRuleCount,
    required this.timeBuckets,
    required this.topAgents,
    required this.topTools,
    required this.topTriggeredRules,
    required this.topTargetedFiles,
  });

  final int totalSteps;
  final int allowedSteps;
  final int warnedSteps;
  final int blockedSteps;
  final int rewoundSteps;
  final int undoCount;
  final int rewindCount;
  final int totalLinesAdded;
  final int totalLinesDeleted;
  final int pinnedMcpCount;
  final int poisonedMcpCount;
  final int activeRuleCount;
  final List<StepTimeBucketEntity> timeBuckets;
  final List<RankedMetricCount> topAgents;
  final List<RankedMetricCount> topTools;
  final List<RankedMetricCount> topTriggeredRules;
  final List<RankedMetricCount> topTargetedFiles;

  double get blockRatePercent =>
      totalSteps == 0 ? 0.0 : (blockedSteps / totalSteps) * 100.0;

  double get safetyInterventionPercent => totalSteps == 0
      ? 0.0
      : ((blockedSteps + warnedSteps + rewoundSteps + undoCount + rewindCount) /
              totalSteps) *
          100.0;

  @override
  List<Object?> get props => <Object?>[
        totalSteps,
        allowedSteps,
        warnedSteps,
        blockedSteps,
        rewoundSteps,
        undoCount,
        rewindCount,
        totalLinesAdded,
        totalLinesDeleted,
        pinnedMcpCount,
        poisonedMcpCount,
        activeRuleCount,
        timeBuckets,
        topAgents,
        topTools,
        topTriggeredRules,
        topTargetedFiles,
      ];
}
