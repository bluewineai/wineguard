import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/config/app_env.dart';
import '../../core/error/failures.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../../domain/repositories/wineguard_repository.dart';
import '../datasources/cli_process_datasource.dart';
import '../models/cli_mappers.dart';

class WineguardRepositoryImpl implements WineguardRepository {
  WineguardRepositoryImpl(
    this._cli, {
    AppEnv? appEnv,
  });

  final CliProcessDataSource _cli;

  @override
  String get binaryPath => _cli.binaryPath;

  @override
  void updateBinaryPath(String nextPath) {
    _cli.binaryPath = nextPath;
  }

  @override
  bool get isSupervisedRunActive => _cli.isSupervisedRunActive;

  @override
  Stream<void> watchStateChanges({String? activeRepoPath}) =>
      _cli.watchStateChanges(activeRepoPath: activeRepoPath);

  @override
  void updateWatchedRepo(String? repoPath) => _cli.updateWatchedRepo(repoPath);

  @override
  Future<String?> pickFolder() => _cli.pickFolderDialog();

  @override
  Future<List<RepoEntryEntity>> listRegisteredRepos() async {
    final raw = await _cli.readFileIfExists(p.join(_cli.wineguardHomeDir, 'repos.json'));
    if (raw == null) return const <RepoEntryEntity>[];
    try {
      final entries = CliMappers.reposFromRegistryJsonString(raw);
      return entries
          .where(
            (e) =>
                e.absPath.isNotEmpty &&
                Directory(e.absPath).existsSync() &&
                Directory(p.join(e.absPath, '.wineguard')).existsSync(),
          )
          .toList(growable: false);
    } catch (_) {
      return const <RepoEntryEntity>[];
    }
  }

  @override
  Future<void> initRepo(
    String folderPath, {
    bool offline = false,
  }) =>
      _cli.runCliChecked(
        <String>[
          'init',
          if (offline) '--offline',
        ],
        repoPath: folderPath,
      );

  @override
  Future<PendingEscalationEntity?> readPendingEscalation() async {
    final raw = await _cli.readFileIfExists(
      p.join(_cli.wineguardHomeDir, 'pending_escalation.json'),
    );
    final parsed = CliMappers.pendingEscalationFromJsonString(raw);
    if (parsed == null || parsed.isExpired) return null;
    return parsed;
  }

  @override
  Future<RepoStatusEntity?> getStatus(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['status'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (res.stdout.trim().isEmpty) return null;
    try {
      return CliMappers.statusFromJson(
        jsonDecode(res.stdout) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<WorkingStatusFileEntity>> getShortStatus(String repoPath) async {
    final res = await _cli.runCli(const <String>['status', '-s'], repoPath: repoPath);
    if (!res.ok) return const <WorkingStatusFileEntity>[];
    return CliMappers.workingStatusFromOutput(res.stdout);
  }

  @override
  Future<void> setMode(String repoPath, String mode) =>
      _cli.runCliChecked(<String>['mode', mode], repoPath: repoPath);

  @override
  Future<List<StepRecordEntity>> getSteps(
    String repoPath, {
    int limit = 250,
  }) async {
    final res = await _cli.runCli(
      <String>['log', '$limit'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <StepRecordEntity>[];
    try {
      return CliMappers.stepsFromJsonString(res.stdout);
    } catch (_) {
      return const <StepRecordEntity>[];
    }
  }

  @override
  Future<String> showStep(
    String repoPath,
    String rev, {
    List<String> pathspecs = const <String>[],
  }) async {
    final res = await _cli.runCli(
      <String>['show', rev, if (pathspecs.isNotEmpty) ...<String>['--', ...pathspecs]],
      repoPath: repoPath,
      jsonOutput: true,
    );
    final raw = res.stdout.isNotEmpty ? res.stdout : res.stderr;
    return CliMappers.showOrDiffFromOutput(raw);
  }

  @override
  Future<String> diffRev(
    String repoPath, {
    String? revRange,
    List<String> pathspecs = const <String>[],
  }) async {
    final res = await _cli.runCli(
      <String>[
        'diff',
        if (revRange != null && revRange.isNotEmpty) revRange,
        if (pathspecs.isNotEmpty) ...<String>['--', ...pathspecs],
      ],
      repoPath: repoPath,
      jsonOutput: true,
    );
    final raw = res.stdout.isNotEmpty ? res.stdout : res.stderr;
    return CliMappers.showOrDiffFromOutput(raw);
  }

  @override
  Future<List<SearchResultEntity>> searchSteps(
    String repoPath,
    String query, {
    bool diffPickaxe = false,
    int limit = 50,
  }) async {
    final res = await _cli.runCli(
      <String>[
        'search',
        query,
        if (diffPickaxe) '-S',
        '--limit',
        '$limit',
      ],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <SearchResultEntity>[];
    try {
      return CliMappers.searchResultsFromJsonString(res.stdout);
    } catch (_) {
      return const <SearchResultEntity>[];
    }
  }

  @override
  Future<String> undoStep(
    String repoPath,
    String rev, {
    List<String> skipFiles = const <String>[],
    List<String> pathspecs = const <String>[],
  }) =>
      _cli.runCliChecked(
        <String>[
          'undo',
          rev,
          if (skipFiles.isNotEmpty) ...<String>['--skip-files', skipFiles.join(',')],
          if (pathspecs.isNotEmpty) ...<String>['--', ...pathspecs],
        ],
        repoPath: repoPath,
      );

  @override
  Future<String> undoPatchHunks(
    String repoPath,
    String rev, {
    required List<bool> acceptHunkSequence,
    List<String> skipFiles = const <String>[],
  }) {
    final answers = acceptHunkSequence.map((y) => y ? 'y\n' : 'n\n').join();
    return _cli.runCliChecked(
      <String>[
        'undo',
        rev,
        '-p',
        if (skipFiles.isNotEmpty) ...<String>['--skip-files', skipFiles.join(',')],
      ],
      repoPath: repoPath,
      // Trailing `d` commits selected hunks for any remaining file and `q`
      // terminates safely instead of spinning forever on EOF in `goto ask`.
      stdinInput: '${answers}d\nq\n',
    );
  }

  @override
  Future<String> rewindTo(
    String repoPath,
    String rev, {
    bool includeSelf = false,
    List<int> skipSteps = const <int>[],
    List<String> skipFiles = const <String>[],
  }) =>
      _cli.runCliChecked(
        <String>[
          'rewind',
          rev,
          if (includeSelf) '--include-self',
          if (skipSteps.isNotEmpty) ...<String>['--skip', skipSteps.join(',')],
          if (skipFiles.isNotEmpty) ...<String>['--skip-files', skipFiles.join(',')],
        ],
        repoPath: repoPath,
      );

  @override
  Future<String> cherryPick(String repoPath, String rev) =>
      _cli.runCliChecked(<String>['cherry-pick', rev], repoPath: repoPath);

  @override
  Future<String> continueOrAbortConflict(
    String repoPath,
    String operation, {
    required bool abort,
  }) {
    final cmd = switch (operation) {
      'cherry-pick' => 'cherry-pick',
      'merge' => 'merge',
      _ => 'undo',
    };
    return _cli.runCliChecked(
      <String>[cmd, abort ? '--abort' : '--continue'],
      repoPath: repoPath,
    );
  }

  @override
  Future<void> resolveConflictFile(
    String repoPath,
    String filePath, {
    required bool ours,
  }) =>
      _cli.runCliChecked(
        <String>['resolve', filePath, ours ? '--ours' : '--theirs'],
        repoPath: repoPath,
      );

  @override
  Future<String> approvePendingConfirmation(String repoPath) =>
      _cli.runCliChecked(const <String>['approve'], repoPath: repoPath);

  @override
  Future<String> denyPendingConfirmation(String repoPath) =>
      _cli.runCliChecked(const <String>['deny'], repoPath: repoPath);

  @override
  Future<List<ReflogEntity>> getReflog(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['reflog'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <ReflogEntity>[];
    return CliMappers.reflogFromOutput(res.stdout);
  }

  @override
  Future<ConflictStateEntity?> readConflictState(String repoPath) async {
    final raw = await _cli.readFileIfExists(
      p.join(repoPath, '.wineguard', 'CONFLICT_STATE.json'),
    );
    if (raw == null) return null;
    try {
      return CliMappers.conflictFromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  List<String> listRepoSourceFiles(String repoPath, {int maxFiles = 250}) =>
      _cli.listRepoSourceFiles(repoPath, maxFiles: maxFiles);

  @override
  Future<List<BranchEntity>> listBranches(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['branch', '-l'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <BranchEntity>[];
    return CliMappers.branchesFromOutput(res.stdout);
  }

  @override
  Future<void> forkBranch(String repoPath, String name, {String? fromRev}) =>
      _cli.runCliChecked(
        <String>[
          'fork',
          name,
          if (fromRev != null && fromRev.isNotEmpty) ...<String>['--from', fromRev],
        ],
        repoPath: repoPath,
      );

  @override
  Future<void> checkoutBranch(String repoPath, String name) =>
      _cli.runCliChecked(<String>['checkout', name], repoPath: repoPath);

  @override
  Future<void> deleteBranch(String repoPath, String name) =>
      _cli.runCliChecked(<String>['branch', '-d', name], repoPath: repoPath);

  @override
  Future<void> renameBranch(String repoPath, String oldName, String newName) =>
      _cli.runCliChecked(<String>['branch', '-m', oldName, newName], repoPath: repoPath);

  @override
  Future<String> mergeBranch(String repoPath, String sourceBranch) =>
      _cli.runCliChecked(<String>['merge', sourceBranch], repoPath: repoPath);

  @override
  Future<List<StashEntity>> listStashes(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['stash', 'list'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <StashEntity>[];
    return CliMappers.stashesFromOutput(res.stdout);
  }

  @override
  Future<String> stashPush(String repoPath, {String? message}) =>
      _cli.runCliChecked(
        <String>[
          'stash',
          'push',
          if (message != null && message.trim().isNotEmpty) ...<String>[
            '-m',
            message.trim(),
          ],
        ],
        repoPath: repoPath,
      );

  @override
  Future<String> stashPop(String repoPath) =>
      _cli.runCliChecked(const <String>['stash', 'pop'], repoPath: repoPath);

  @override
  Future<String> stashDrop(String repoPath) =>
      _cli.runCliChecked(const <String>['stash', 'drop'], repoPath: repoPath);

  @override
  Future<List<String>> listTags(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['tag'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (!res.ok) return const <String>[];
    return CliMappers.tagsFromOutput(res.stdout);
  }

  @override
  Future<void> createTag(String repoPath, String name, {String? rev}) =>
      _cli.runCliChecked(
        <String>['tag', name, if (rev != null && rev.isNotEmpty) rev],
        repoPath: repoPath,
      );

  @override
  Future<void> deleteTag(String repoPath, String name) async {
    final clean = name.trim();
    if (clean.isEmpty ||
        clean.contains('/') ||
        clean.contains(r'\') ||
        clean == '.' ||
        clean == '..') {
      throw const CliFailure('Invalid tag name');
    }
    final res = await _cli.runCli(
      <String>['tag', '-d', clean],
      repoPath: repoPath,
    );
    if (res.ok) return;
    final tagFile = File(p.join(repoPath, '.wineguard', 'refs', 'tags', clean));
    if (tagFile.existsSync()) {
      await tagFile.delete();
      return;
    }
    throw CliFailure(
      res.stderr.trim().isNotEmpty ? res.stderr.trim() : 'Tag "$clean" not found',
      exitCode: res.exitCode,
    );
  }

  @override
  Future<String> cleanPreview(String repoPath, {String? sinceRev}) async {
    final res = await _cli.runCli(
      <String>[
        'clean',
        '-n',
        if (sinceRev != null && sinceRev.isNotEmpty) ...<String>['--since', sinceRev],
      ],
      repoPath: repoPath,
      jsonOutput: true,
    );
    return res.stdout.isNotEmpty ? res.stdout : res.stderr;
  }

  @override
  Future<String> cleanForce(String repoPath, {String? sinceRev}) =>
      _cli.runCliChecked(
        <String>[
          'clean',
          '-f',
          if (sinceRev != null && sinceRev.isNotEmpty) ...<String>['--since', sinceRev],
        ],
        repoPath: repoPath,
      );

  @override
  Future<BisectStateEntity?> readBisectState(String repoPath) async {
    final raw = await _cli.readFileIfExists(
      p.join(repoPath, '.wineguard', 'BISECT_STATE.json'),
    );
    if (raw == null) return null;
    try {
      return CliMappers.bisectFromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> runBisectCommand(
    String repoPath,
    List<String> bisectArgs,
  ) async {
    final res = await _cli.runCli(<String>['bisect', ...bisectArgs], repoPath: repoPath);
    return res.stdout.isNotEmpty ? res.stdout : res.stderr;
  }

  @override
  Future<PolicyConfigEntity> loadPolicyConfig(String repoPath) async {
    final rootRaw = await _cli.readFileIfExists(p.join(repoPath, 'wineguard.yaml'));
    if (rootRaw != null && rootRaw.trim().isNotEmpty) {
      return CliMappers.policyFromYamlString(rootRaw);
    }
    final hiddenRaw = await _cli.readFileIfExists(
      p.join(repoPath, '.wineguard', 'wineguard.yaml'),
    );
    if (hiddenRaw != null && hiddenRaw.trim().isNotEmpty) {
      return CliMappers.policyFromYamlString(hiddenRaw);
    }
    final res = await _cli.runCli(const <String>['config', 'list'], repoPath: repoPath);
    return CliMappers.policyFromYamlString(res.stdout);
  }

  @override
  Future<void> saveRawPolicyYaml(String repoPath, String yamlText) async {
    await _cli.writeFile(p.join(repoPath, 'wineguard.yaml'), yamlText);
    await _cli.writeFile(
      p.join(repoPath, '.wineguard', 'wineguard.yaml'),
      yamlText,
    );
  }

  @override
  Future<ExecCommandResult> validatePolicy(String repoPath) =>
      _cli.runCli(
        const <String>['config', 'validate'],
        repoPath: repoPath,
        jsonOutput: true,
      );

  @override
  Future<ExecCommandResult> testPolicyRule(
    String repoPath, {
    required String filePath,
    required String tool,
    String command = '',
  }) =>
      _cli.runCli(
        <String>[
          'policy',
          'test',
          '--file',
          filePath,
          '--tool',
          tool,
          if (command.isNotEmpty) ...<String>['--cmd', command],
        ],
        repoPath: repoPath,
      );

  @override
  Future<void> setConfigValue(String repoPath, String key, String value) async {
    await _cli.runCliChecked(<String>['config', 'set', key, value], repoPath: repoPath);
    final updated = await _cli.readFileIfExists(p.join(repoPath, 'wineguard.yaml'));
    if (updated != null) {
      await _cli.writeFile(p.join(repoPath, '.wineguard', 'wineguard.yaml'), updated);
    }
  }

  @override
  Future<Map<String, String>> listAliases(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['alias'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (res.ok && res.stdout.trim().isNotEmpty) {
      final map = <String, String>{};
      for (final raw in res.stdout.split(RegExp(r'\r?\n'))) {
        final line = raw.trim();
        final idx = line.indexOf('->');
        if (idx > 0) {
          final k = line.substring(0, idx).trim();
          final v = line.substring(idx + 2).trim();
          if (k.isNotEmpty) map[k] = v;
        }
      }
      if (map.isNotEmpty) return map;
    }
    final cfg = await loadPolicyConfig(repoPath);
    return cfg.aliases;
  }

  @override
  Future<void> setAlias(String repoPath, String name, String expansion) async {
    await _cli.runCliChecked(<String>['alias', name, expansion], repoPath: repoPath);
    final updated = await _cli.readFileIfExists(p.join(repoPath, 'wineguard.yaml'));
    if (updated != null) {
      await _cli.writeFile(p.join(repoPath, '.wineguard', 'wineguard.yaml'), updated);
    }
  }

  @override
  Future<void> deleteAlias(String repoPath, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final cfg = await loadPolicyConfig(repoPath);
    final raw = cfg.rawYaml;
    if (raw.isEmpty) return;

    final lines = raw.split('\n');
    final out = <String>[];
    var inAliases = false;
    var removed = false;
    final escaped = RegExp.escape(clean);
    final keyRe = RegExp("^\\s+['\"]?$escaped['\"]?\\s*:");

    for (final line in lines) {
      final trimmed = line.trim();
      if (!inAliases) {
        out.add(line);
        if (trimmed == 'aliases:' || trimmed.startsWith('aliases:')) {
          inAliases = true;
        }
        continue;
      }
      if (trimmed.isNotEmpty && !line.startsWith(' ') && !line.startsWith('\t')) {
        inAliases = false;
        out.add(line);
        continue;
      }
      if (keyRe.hasMatch(line)) {
        removed = true;
        continue;
      }
      out.add(line);
    }

    if (removed) {
      await saveRawPolicyYaml(repoPath, out.join('\n'));
    }
  }

  @override
  Future<Map<String, bool>> detectAgentIntegrations(String repoPath) async {
    bool containsWineguard(String path) {
      final f = File(path);
      if (!f.existsSync()) return false;
      try {
        return f.readAsStringSync().contains('wineguard');
      } catch (_) {
        return false;
      }
    }

    return <String, bool>{
      'Claude Code': containsWineguard(p.join(repoPath, '.claude', 'settings.json')),
      'Cursor': containsWineguard(p.join(repoPath, '.cursor', 'hooks.json')),
      'Windsurf': containsWineguard(p.join(repoPath, '.windsurf', 'hooks.json')),
      'Gemini CLI': containsWineguard(p.join(repoPath, '.gemini', 'settings.json')),
    };
  }

  @override
  Future<ExecCommandResult> runHook(
    String repoPath,
    String agent, {
    String stdinJson = '{}',
  }) =>
      _cli.runCli(
        <String>['hook', agent],
        repoPath: repoPath,
        stdinInput: stdinJson,
      );

  @override
  Future<List<McpServerEntity>> listMcpServers(String repoPath) async {
    final res = await _cli.runCli(
      const <String>['mcp', 'list'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    return CliMappers.mcpServersFromOutput('${res.stdout}\n${res.stderr}');
  }

  @override
  Future<ExecCommandResult> verifyMcp(String repoPath) =>
      _cli.runCli(const <String>['mcp', 'verify'], repoPath: repoPath);

  @override
  Future<String> unlockMcp(String repoPath, {String? serverKey}) =>
      _cli.runCliChecked(
        <String>[
          'mcp',
          'unlock',
          if (serverKey != null && serverKey.isNotEmpty) serverKey,
        ],
        repoPath: repoPath,
      );

  @override
  Future<void> startSupervisedRun({
    required String repoPath,
    required String command,
    required void Function(String line) onOutput,
    required void Function(int exitCode) onExit,
  }) =>
      _cli.startSupervisedRun(
        repoPath: repoPath,
        command: command,
        onOutput: onOutput,
        onExit: onExit,
      );

  @override
  Future<void> stopSupervisedRun() => _cli.stopSupervisedRun();

  @override
  Future<List<DoctorCheckEntity>> runDoctor(
    String repoPath, {
    bool fix = false,
  }) async {
    final res = await _cli.runCli(
      <String>['doctor', if (fix) '--fix'],
      repoPath: repoPath,
      jsonOutput: true,
    );
    if (res.stdout.trim().isEmpty) return const <DoctorCheckEntity>[];
    try {
      return CliMappers.doctorChecksFromJsonString(res.stdout);
    } catch (_) {
      return const <DoctorCheckEntity>[];
    }
  }

  @override
  Future<String> runFsck(String repoPath) async {
    final res = await _cli.runCli(const <String>['fsck'], repoPath: repoPath);
    return res.stdout.isNotEmpty ? res.stdout : res.stderr;
  }

  @override
  Future<String> runGc(String repoPath, {int? keepLast}) async {
    final res = await _cli.runCli(
      <String>['gc', if (keepLast != null) ...<String>['--keep-last', '$keepLast']],
      repoPath: repoPath,
    );
    return res.stdout.isNotEmpty ? res.stdout : res.stderr;
  }

  @override
  Future<String> installShellCompletions(String shellName) async {
    final normalized = shellName.trim().toLowerCase();
    const supported = <String>{'zsh', 'bash', 'fish', 'powershell'};
    if (!supported.contains(normalized)) {
      throw CliFailure('Unsupported shell "$shellName"');
    }
    final script = await _cli.runCliChecked(<String>['completion', normalized]);
    final home = _cli.userHomeDir;
    final targetPath = switch (normalized) {
      'zsh' => p.join(home, '.zsh', 'completions', '_wineguard'),
      'bash' => p.join(
          home,
          '.local',
          'share',
          'bash-completion',
          'completions',
          'wineguard',
        ),
      'fish' => p.join(home, '.config', 'fish', 'completions', 'wineguard.fish'),
      _ => p.join(home, 'Documents', 'PowerShell', 'WineguardCompletion.ps1'),
    };
    await _cli.writeFile(targetPath, script);
    final hint = switch (normalized) {
      'zsh' => 'Ensure fpath=(~/.zsh/completions \$fpath) and autoload -Uz compinit && compinit are in ~/.zshrc',
      'bash' => 'Restart bash or source $targetPath',
      'fish' => 'Fish autoloads $targetPath on next shell start',
      _ => 'Add ". $targetPath" to your PowerShell \$PROFILE',
    };
    return 'Installed $normalized completions to $targetPath\n$hint';
  }

  @override
  Future<String> uninstallRepo(String repoPath) =>
      _cli.runCliChecked(const <String>['uninstall'], repoPath: repoPath);

  @override
  Future<List<LogLineEntity>> readLogs({int tail = 200}) async {
    final logFile = File(p.join(_cli.wineguardHomeDir, 'logs', 'master.log'));
    if (logFile.existsSync()) {
      final lines = await logFile.readAsLines();
      final slice =
          lines.length > tail ? lines.sublist(lines.length - tail) : lines;
      return CliMappers.logLinesFromOutput(slice.join('\n'));
    }
    final res = await _cli.runCli(<String>['logs', '--tail', '$tail']);
    return CliMappers.logLinesFromOutput(res.stdout);
  }

  @override
  Future<bool> isDaemonSocketAlive() => _cli.isDaemonSocketAlive();

  @override
  Future<void> startDaemon(String repoPath) => _cli.startDaemon(repoPath);

  @override
  Future<void> stopDaemon() => _cli.stopDaemon();

  @override
  Future<void> restartDaemon(String repoPath) async {
    await _cli.stopDaemon();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _cli.startDaemon(repoPath);
  }

  @override
  void dispose() {
    _cli.dispose();
  }
}
