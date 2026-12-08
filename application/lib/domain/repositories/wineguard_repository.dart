import '../entities/wineguard_entities.dart';

class ExecCommandResult {
  const ExecCommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get ok => exitCode == 0;
}

/// Abstract Clean Architecture repository contract encapsulating all Wineguard
/// CLI, local repository state, daemon lifecycle, and workspace operations.
abstract interface class WineguardRepository {
  void updateBinaryPath(String binaryPath);
  String get binaryPath;
  bool get isSupervisedRunActive;

  Stream<void> watchStateChanges({String? activeRepoPath});
  void updateWatchedRepo(String? repoPath);
  Future<String?> pickFolder();

  Future<List<RepoEntryEntity>> listRegisteredRepos();
  Future<void> initRepo(String folderPath, {bool offline = false});
  Future<PendingEscalationEntity?> readPendingEscalation();

  Future<RepoStatusEntity?> getStatus(String repoPath);
  Future<List<WorkingStatusFileEntity>> getShortStatus(String repoPath);
  Future<void> setMode(String repoPath, String mode);

  Future<List<StepRecordEntity>> getSteps(String repoPath, {int limit = 250});
  Future<String> showStep(String repoPath, String rev, {List<String> pathspecs = const <String>[]});
  Future<String> diffRev(String repoPath, {String? revRange, List<String> pathspecs = const <String>[]});
  Future<List<SearchResultEntity>> searchSteps(String repoPath, String query, {bool diffPickaxe = false, int limit = 50});
  Future<String> undoStep(String repoPath, String rev, {List<String> skipFiles = const <String>[], List<String> pathspecs = const <String>[]});
  Future<String> undoPatchHunks(String repoPath, String rev, {required List<bool> acceptHunkSequence, List<String> skipFiles = const <String>[]});
  Future<String> rewindTo(String repoPath, String rev, {bool includeSelf = false, List<int> skipSteps = const <int>[], List<String> skipFiles = const <String>[]});
  Future<String> cherryPick(String repoPath, String rev);
  Future<String> continueOrAbortConflict(String repoPath, String operation, {required bool abort});
  Future<void> resolveConflictFile(String repoPath, String filePath, {required bool ours});
  Future<String> approvePendingConfirmation(String repoPath);
  Future<String> denyPendingConfirmation(String repoPath);
  Future<List<ReflogEntity>> getReflog(String repoPath);
  Future<ConflictStateEntity?> readConflictState(String repoPath);

  List<String> listRepoSourceFiles(String repoPath, {int maxFiles = 250});

  Future<List<BranchEntity>> listBranches(String repoPath);
  Future<void> forkBranch(String repoPath, String name, {String? fromRev});
  Future<void> checkoutBranch(String repoPath, String name);
  Future<void> deleteBranch(String repoPath, String name);
  Future<void> renameBranch(String repoPath, String oldName, String newName);
  Future<String> mergeBranch(String repoPath, String sourceBranch);
  Future<List<StashEntity>> listStashes(String repoPath);
  Future<String> stashPush(String repoPath, {String? message});
  Future<String> stashPop(String repoPath);
  Future<String> stashDrop(String repoPath);
  Future<List<String>> listTags(String repoPath);
  Future<void> createTag(String repoPath, String name, {String? rev});
  Future<void> deleteTag(String repoPath, String name);
  Future<String> cleanPreview(String repoPath, {String? sinceRev});
  Future<String> cleanForce(String repoPath, {String? sinceRev});
  Future<BisectStateEntity?> readBisectState(String repoPath);
  Future<String> runBisectCommand(String repoPath, List<String> bisectArgs);

  Future<PolicyConfigEntity> loadPolicyConfig(String repoPath);
  Future<void> saveRawPolicyYaml(String repoPath, String yamlText);
  Future<ExecCommandResult> validatePolicy(String repoPath);
  Future<ExecCommandResult> testPolicyRule(String repoPath, {required String filePath, required String tool, String command = ''});
  Future<void> setConfigValue(String repoPath, String key, String value);
  Future<Map<String, String>> listAliases(String repoPath);
  Future<void> setAlias(String repoPath, String name, String expansion);
  Future<void> deleteAlias(String repoPath, String name);

  Future<Map<String, bool>> detectAgentIntegrations(String repoPath);
  Future<ExecCommandResult> runHook(String repoPath, String agent, {String stdinJson = '{}'});
  Future<List<McpServerEntity>> listMcpServers(String repoPath);
  Future<ExecCommandResult> verifyMcp(String repoPath);
  Future<String> unlockMcp(String repoPath, {String? serverKey});
  Future<void> startSupervisedRun({
    required String repoPath,
    required String command,
    required void Function(String line) onOutput,
    required void Function(int exitCode) onExit,
  });
  Future<void> stopSupervisedRun();

  Future<List<DoctorCheckEntity>> runDoctor(String repoPath, {bool fix = false});
  Future<String> runFsck(String repoPath);
  Future<String> runGc(String repoPath, {int? keepLast});
  Future<String> installShellCompletions(String shellName);
  Future<String> uninstallRepo(String repoPath);
  Future<List<LogLineEntity>> readLogs({int tail = 200});
  Future<bool> isDaemonSocketAlive();
  Future<void> startDaemon(String repoPath);
  Future<void> stopDaemon();
  Future<void> restartDaemon(String repoPath);

  void dispose();
}
