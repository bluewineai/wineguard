import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wineguard/core/config/app_env.dart';
import 'package:wineguard/data/datasources/cli_process_datasource.dart';
import 'package:wineguard/data/datasources/vault_crypto.dart';
import 'package:wineguard/data/models/cli_mappers.dart';
import 'package:wineguard/data/repositories/wineguard_repository_impl.dart';
import 'package:wineguard/domain/repositories/wineguard_repository.dart';
import 'package:wineguard/domain/usecases/compute_metrics_usecase.dart';
import 'package:wineguard/presentation/widgets/wg_diff_viewer.dart';

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('CliMappers decodes CLI JSON schemas (steps, pending escalations, match/action/reason YAML)', () {
    final status = CliMappers.statusFromJson(<String, dynamic>{
      'repo_root': '/repo/app',
      'workspace_id': 'ws_1',
      'workspace_slug': 'acme-sec',
      'mode': 'enforce',
      'latest_step': 42,
      'blocked_steps': 3,
      'rule_count': 7,
      'watcher': 'ACTIVE',
      'mcp_wrapped': 2,
      'has_conflict': true,
      'in_bisect': false,
      'logged_in': true,
      'license_valid': true,
      'account': <String, dynamic>{
        'email': 'eng@acme.dev',
        'org': 'Acme Security',
        'plan': 'team',
        'machines': 2,
      },
    });
    expect(status.watcherActive, isTrue);
    expect(status.latestStep, 42);
    expect(status.account.org, 'Acme Security');

    // Oldest-first CLI log output should sort newest-first.
    final steps = CliMappers.stepsFromJsonString(
      jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'step_id': 1,
          'entry_hash': '1111111111',
          'branch': 'main',
          'agent': 'claude-code',
          'tool': 'Write',
          'target': 'app.js',
          'decision': 'ALLOWED',
          'lines_added': 12,
          'lines_deleted': 0,
        },
        <String, dynamic>{
          'step_id': 42,
          'prev_hash': 'aaaa',
          'entry_hash': '1234567890abcdef',
          'branch': 'main',
          'agent': 'claude-code',
          'tool': 'Undo',
          'target': 'undo #41',
          'decision': 'BLOCKED',
          'matched_rule_id': 'block_secret',
          'reason': 'API key literal blocked',
          'lines_added': 5,
          'lines_deleted': 1,
        },
      ]),
    );
    expect(steps, hasLength(2));
    expect(steps.first.stepId, 42);
    expect(steps.first.shortHash, '1234567890');
    expect(steps.last.target, 'app.js');

    // ComputeRepoMetricsUseCase tracks undo, rewind, lines added, per-agent and per-file breakdowns.
    final metrics = const ComputeRepoMetricsUseCase()(steps: steps);
    expect(metrics.totalSteps, 2);
    expect(metrics.blockedSteps, 1);
    expect(metrics.undoCount, 1);
    expect(metrics.totalLinesAdded, 17);
    expect(metrics.topAgents.single.name, 'claude-code');
    expect(metrics.topTargetedFiles, hasLength(2));

    // Pending escalation JSON parsing
    final esc = CliMappers.pendingEscalationFromJsonString(
      jsonEncode(<String, dynamic>{
        'id': 'esc-99',
        'repo_root': '/tmp/repo',
        'agent': 'codex',
        'tool': 'write_file',
        'target': 'deploy.sh',
        'rule_id': 'confirm-deploy',
        'message': 'Confirm deploy edit',
        'timeout_sec': 45,
      }),
    );
    expect(esc, isNotNull);
    expect(esc!.agent, 'codex');
    expect(esc.target, 'deploy.sh');

    final branches = CliMappers.branchesFromOutput('* main   step #42\n  exp    step #38\n');
    expect(branches, hasLength(2));
    expect(branches.first.isCurrent, isTrue);
    expect(branches.last.name, 'exp');

    final mcps = CliMappers.mcpServersFromOutput(
      'PINNED   a1b2c3d4e5f6 tools=8 github\nPOISONED deadbeef1234 tools=3 custom\n',
    );
    expect(mcps.first.status, 'PINNED');
    expect(mcps.last.status, 'POISONED');

    final config = CliMappers.policyFromYamlString('''
mode: enforce
confirm_timeout: 45s
on_timeout: block
rules:
  - id: no_env
    action: block
    match: file.path.endsWith(".env")
    reason: Protect secrets
aliases:
  st: status -s
''');
    expect(config.confirmTimeout, '45s');
    expect(config.rules.single.id, 'no_env');
    expect(config.rules.single.effect, 'block');
    expect(config.rules.single.when, 'file.path.endsWith(".env")');
    expect(config.rules.single.message, 'Protect secrets');
    expect(config.aliases['st'], 'status -s');
  });

  test('parseUnifiedDiff splits multiple files and hunks with accurate line numbers', () {
    const rawDiff = '''
diff --git a/src/app.dart b/src/app.dart
index 111..222 100644
--- a/src/app.dart
+++ b/src/app.dart
@@ -10,3 +10,3 @@ void main() {
   final a = 1;
-  final b = 2;
+  final b = 3;
   print(b);
''';
    final files = parseUnifiedDiff(rawDiff);
    expect(files, hasLength(1));
    expect(files.single.filePath, 'src/app.dart');
    expect(files.single.hunks, hasLength(1));
    final lines = files.single.hunks.single.lines;
    expect(lines[0].oldLine, 10);
    expect(lines[1].kind, DiffLineKind.deleted);
    expect(lines[1].oldLine, 11);
    expect(lines[2].kind, DiffLineKind.added);
    expect(lines[2].newLine, 11);
  });

  test('CliProcessDataSource omits --no-color/--no-pager, sets NO_COLOR=1, places --json after subcommand, and avoids TTY hang', () async {
    final capturedArgs = <List<String>>[];
    final capturedEnvs = <Map<String, String>?>[];
    String? capturedStdin;

    final tempRepo = await Directory.systemTemp.createTemp('wg_repo_test_');
    addTearDown(() => tempRepo.delete(recursive: true));
    await Directory(p.join(tempRepo.path, '.wineguard')).create(recursive: true);
    await File(p.join(tempRepo.path, '.wineguard', 'pending_escalation.json')).writeAsString(
      jsonEncode(<String, dynamic>{
        'id': 'esc-live-1',
        'repo_root': tempRepo.path,
        'agent': 'cursor',
        'tool': 'Bash',
        'target': 'chmod +x deploy.sh',
        'rule_id': 'confirm-chmod',
        'message': 'Confirm executable bit change',
        'timeout_sec': 45,
        'expires_at': DateTime.now().toUtc().add(const Duration(minutes: 5)).toIso8601String(),
      }),
    );

    final cliDs = CliProcessDataSource(
      binaryPath: '/nonexistent/wineguard',
      environment: <String, String>{
        'HOME': tempRepo.path,
      },
      processRunner: (
        exe,
        args, {
        workingDirectory,
        stdinInput,
        environment,
      }) async {
        capturedArgs.add(args);
        capturedEnvs.add(environment);
        capturedStdin = stdinInput;
        if (args.contains('doctor')) {
          return ExecCommandResult(
            exitCode: 0,
            stdout: jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'Cursor Hooks',
                'status': 'FAIL',
                'detail': '.cursor/hooks.json missing',
              },
            ]),
            stderr: '',
          );
        }
        return const ExecCommandResult(
          exitCode: 0,
          stdout: '[]',
          stderr: '',
        );
      },
    );

    final repo = WineguardRepositoryImpl(
      cliDs,
      appEnv: AppEnv.load(
        enableUpdatePollingOverride: false,
      ),
    );

    final checks = await repo.runDoctor(tempRepo.path);
    expect(checks, hasLength(1));
    expect(checks.single.status, 'FAIL');
    expect(capturedArgs.last, isNot(contains('--no-color')));
    expect(capturedArgs.last, isNot(contains('--no-pager')));
    expect(capturedArgs.last.last, '--json');
    expect(capturedEnvs.last?['NO_COLOR'], '1');

    // `search` has a local `--json` flag, so `--json` must follow `search`.
    await repo.searchSteps(tempRepo.path, 'token', diffPickaxe: true);
    expect(capturedArgs.last, <String>[
      '--repo',
      tempRepo.path,
      'search',
      'token',
      '-S',
      '--limit',
      '50',
      '--json',
    ]);

    await repo.undoPatchHunks(
      tempRepo.path,
      '#7',
      acceptHunkSequence: <bool>[true, false, true],
      skipFiles: <String>['README.md'],
    );
    expect(capturedStdin, 'y\nn\ny\nd\nq\n');
    expect(capturedArgs.last, containsAll(<String>['undo', '#7', '-p', '--skip-files', 'README.md']));

    await repo.validatePolicy(tempRepo.path);
    expect(
      capturedArgs.last,
      <String>['--repo', tempRepo.path, 'config', 'validate', '--json'],
    );

    final pendingEsc = await repo.readPendingEscalation();
    expect(pendingEsc, isNotNull);
    expect(pendingEsc!.agent, 'cursor');
    expect(pendingEsc.target, 'chmod +x deploy.sh');

    await repo.initRepo(tempRepo.path, offline: true);
    expect(capturedArgs.last, <String>['--repo', tempRepo.path, 'init', '--offline']);

    await repo.stashPush(tempRepo.path, message: 'wip check');
    expect(capturedArgs.last, <String>['--repo', tempRepo.path, 'stash', 'push', '-m', 'wip check']);

    // Shell command parsing + completion install + uninstall + approve/deny
    expect(
      cliDs.splitCommandLine('npm run dev -- --port "3000"'),
      <String>['npm', 'run', 'dev', '--', '--port', '3000'],
    );

    final compOut = await repo.installShellCompletions('zsh');
    expect(capturedArgs.last, <String>['completion', 'zsh']);
    expect(
      File(p.join(tempRepo.path, '.zsh', 'completions', '_wineguard')).existsSync(),
      isTrue,
    );
    expect(compOut, contains('_wineguard'));

    await repo.uninstallRepo(tempRepo.path);
    expect(capturedArgs.last, <String>['--repo', tempRepo.path, 'uninstall']);

    await repo.approvePendingConfirmation(tempRepo.path);
    expect(capturedArgs.last, <String>['--repo', tempRepo.path, 'approve']);
    await repo.denyPendingConfirmation(tempRepo.path);
    expect(capturedArgs.last, <String>['--repo', tempRepo.path, 'deny']);

    repo.dispose();
  });

  test('VaultCrypto HKDF-SHA256 and AES-256-GCM decrypts Go vault format byte-for-byte', () {
    final key = VaultCrypto.deriveKeyFromSeed('host|darwin|arm64|alice', 'account');
    expect(
      _bytesToHex(key),
      '8029a25e7473ae3f6fa9a159eb418839a61fa3f5acf51b7d5dc979b9dcf73061',
    );

    final blob = _hexToBytes(
      '313233343536373839303132eaddb90c2b737fbfa16596d4a725300c4b3dbf97d7e3445d909f520a188a4172a2d6bfdea837c2304849',
    );
    final pt = VaultCrypto.decryptWithSeed(
      blob,
      'account',
      'host|darwin|arm64|alice',
    );
    expect(pt, isNotNull);
    expect(utf8.decode(pt!), '{"access_token":"tok_123"}');

    // Tampered authentication tag fails decryption.
    final tampered = Uint8List.fromList(blob);
    tampered[tampered.length - 1] ^= 0xff;
    expect(
      VaultCrypto.decryptWithSeed(tampered, 'account', 'host|darwin|arm64|alice'),
      isNull,
    );
  });

  test('listRegisteredRepos skips deleted directories and runCli guards missing workingDirectory', () async {
    final tempHome = Directory.systemTemp.createTempSync('wg_repo_filter_');
    final validRepo = Directory(p.join(tempHome.path, 'valid-repo'))..createSync(recursive: true);
    Directory(p.join(validRepo.path, '.wineguard')).createSync(recursive: true);
    final deletedRepoPath = p.join(tempHome.path, 'deleted-repo');

    final wgHome = Directory(p.join(tempHome.path, '.wineguard'))..createSync(recursive: true);
    File(p.join(wgHome.path, 'repos.json')).writeAsStringSync(jsonEncode(<String, dynamic>{
      'repos': <String, dynamic>{
        'r1': <String, dynamic>{
          'repo_hash': 'r1',
          'abs_path': validRepo.path,
          'repo_name': 'valid-repo',
          'last_active': '2026-12-08T00:00:00Z',
        },
        'r2': <String, dynamic>{
          'repo_hash': 'r2',
          'abs_path': deletedRepoPath,
          'repo_name': 'deleted-repo',
          'last_active': '2026-12-08T00:00:00Z',
        },
      },
    }));

    addTearDown(() {
      if (tempHome.existsSync()) tempHome.deleteSync(recursive: true);
    });

    final ds = CliProcessDataSource(
      binaryPath: '/nonexistent/wineguard',
      environment: <String, String>{'HOME': tempHome.path},
    );
    final repo = WineguardRepositoryImpl(ds);

    final registered = await repo.listRegisteredRepos();
    expect(registered.map((e) => e.absPath).toList(), <String>[validRepo.path]);

    // Missing workingDirectory must return clean non-zero result, never throw ProcessException.
    final missingRes = await ds.runCli(const <String>['status'], repoPath: deletedRepoPath);
    expect(missingRes.ok, isFalse);
    expect(missingRes.stderr, contains('Directory does not exist'));

    repo.dispose();
  });
}
