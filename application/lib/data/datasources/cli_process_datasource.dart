import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/error/failures.dart';
import '../../domain/repositories/wineguard_repository.dart';
import 'vault_crypto.dart';

typedef CliProcessRunner = Future<ExecCommandResult> Function(
  String executable,
  List<String> args, {
  String? workingDirectory,
  String? stdinInput,
  Map<String, String>? environment,
});

Future<ExecCommandResult> _defaultCliProcessRunner(
  String executable,
  List<String> args, {
  String? workingDirectory,
  String? stdinInput,
  Map<String, String>? environment,
}) async {
  if (workingDirectory != null &&
      workingDirectory.isNotEmpty &&
      !Directory(workingDirectory).existsSync()) {
    return ExecCommandResult(
      exitCode: 1,
      stdout: '',
      stderr: 'Directory does not exist: $workingDirectory',
    );
  }
  final mergedEnv = <String, String>{
    ...Platform.environment,
    ...?environment,
    'NO_COLOR': '1',
  };
  try {
    if (stdinInput == null) {
      final res = await Process.run(
        executable,
        args,
        workingDirectory: workingDirectory,
        environment: mergedEnv,
      );
      return ExecCommandResult(
        exitCode: res.exitCode,
        stdout: '${res.stdout}',
        stderr: '${res.stderr}',
      );
    }

    final proc = await Process.start(
      executable,
      args,
      workingDirectory: workingDirectory,
      environment: mergedEnv,
    );
    proc.stdin.write(stdinInput);
    await proc.stdin.flush();
    await proc.stdin.close();
    final out = await proc.stdout.transform(utf8.decoder).join();
    final err = await proc.stderr.transform(utf8.decoder).join();
    final code = await proc.exitCode;
    return ExecCommandResult(exitCode: code, stdout: out, stderr: err);
  } on ProcessException catch (e) {
    return ExecCommandResult(
      exitCode: 1,
      stdout: '',
      stderr: e.message,
    );
  }
}

/// Low-level DataSource executing `wineguard` CLI processes, managing Unix
/// socket daemon child processes, reading non-encrypted files,
/// and emitting debounced file-system watch notifications.
class CliProcessDataSource {
  CliProcessDataSource({
    required this.binaryPath,
    Map<String, String>? environment,
    CliProcessRunner? processRunner,
  })  : _environment = environment ?? Platform.environment,
        _runner = processRunner ?? _defaultCliProcessRunner;

  String binaryPath;
  final Map<String, String> _environment;
  final CliProcessRunner _runner;

  Process? _daemonProcess;
  Process? _supervisedRunProcess;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  StreamSubscription<FileSystemEvent>? _homeSub;
  StreamSubscription<FileSystemEvent>? _repoSub;
  StreamSubscription<FileSystemEvent>? _repoRootSub;
  Timer? _debounceTimer;
  Timer? _heartbeatTimer;

  bool get isSupervisedRunActive => _supervisedRunProcess != null;

  String get userHomeDir =>
      _environment['HOME'] ??
      _environment['USERPROFILE'] ??
      Directory.current.path;

  Map<String, String> get processEnvironment => <String, String>{
        ..._environment,
        'NO_COLOR': '1',
      };

  String get wineguardHomeDir {
    final home = _environment['HOME'] ??
        _environment['USERPROFILE'] ??
        Directory.current.path;
    return p.join(home, '.wineguard');
  }

  String get daemonSocketPath => p.join(wineguardHomeDir, 'daemon.sock');

  VaultCredentials? readVaultCredentials() =>
      VaultCrypto.readAccountVault(wineguardHomeDir, environment: _environment);

  List<String> _buildCliArgs(
    List<String> subcommandArgs, {
    String? repoPath,
    required bool jsonOutput,
  }) {
    final args = <String>[
      if (repoPath != null && repoPath.isNotEmpty) ...<String>['--repo', repoPath],
    ];
    if (!jsonOutput || subcommandArgs.contains('--json')) {
      args.addAll(subcommandArgs);
      return args;
    }
    final dashIdx = subcommandArgs.indexOf('--');
    if (dashIdx >= 0) {
      args.addAll(subcommandArgs.sublist(0, dashIdx));
      args.add('--json');
      args.addAll(subcommandArgs.sublist(dashIdx));
    } else {
      args.addAll(subcommandArgs);
      args.add('--json');
    }
    return args;
  }

  Future<ExecCommandResult> runCli(
    List<String> subcommandArgs, {
    String? repoPath,
    bool jsonOutput = false,
    String? stdinInput,
  }) async {
    final exe = File(binaryPath).existsSync() ? binaryPath : 'wineguard';
    final args = _buildCliArgs(
      subcommandArgs,
      repoPath: repoPath,
      jsonOutput: jsonOutput,
    );
    return _runner(
      exe,
      args,
      workingDirectory: repoPath != null && repoPath.isNotEmpty ? repoPath : null,
      stdinInput: stdinInput,
      environment: processEnvironment,
    );
  }

  Future<String> runCliChecked(
    List<String> subcommandArgs, {
    String? repoPath,
    String? stdinInput,
  }) async {
    final res = await runCli(
      subcommandArgs,
      repoPath: repoPath,
      stdinInput: stdinInput,
    );
    if (!res.ok) {
      final msg = res.stderr.trim().isNotEmpty
          ? res.stderr.trim()
          : res.stdout.trim();
      throw CliFailure(
        msg.isNotEmpty ? msg : 'wineguard ${subcommandArgs.first} failed (${res.exitCode})',
        exitCode: res.exitCode,
      );
    }
    return res.stdout;
  }

  Future<String?> readFileIfExists(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.readAsString();
  }

  Future<void> writeFile(String path, String content) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  List<String> listRepoSourceFiles(String repoPath, {int maxFiles = 250}) {
    final root = Directory(repoPath);
    if (!root.existsSync()) return const <String>[];
    final files = <String>[];
    const skippedDirs = <String>{
      '.git',
      '.wineguard',
      'node_modules',
      '.dart_tool',
      'build',
      'target',
      '.next',
      '__pycache__',
    };

    void walk(Directory dir) {
      if (files.length >= maxFiles) return;
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } catch (_) {
        return;
      }
      entries.sort((a, b) => a.path.compareTo(b.path));
      for (final entity in entries) {
        if (files.length >= maxFiles) return;
        final name = p.basename(entity.path);
        if (entity is Directory) {
          if (!skippedDirs.contains(name)) walk(entity);
        } else if (entity is File) {
          files.add(p.relative(entity.path, from: repoPath));
        }
      }
    }

    walk(root);
    return files;
  }

  static const MethodChannel _pickerChannel =
      MethodChannel('ai.bluwine.wineguard/picker');

  Future<String?> pickFolderDialog() async {
    try {
      if (Platform.isMacOS) {
        try {
          final picked =
              await _pickerChannel.invokeMethod<String>('pickDirectory');
          if (picked != null && picked.trim().isNotEmpty) {
            return picked.trim();
          }
          return null;
        } on MissingPluginException {
          if (Platform.resolvedExecutable.contains('.app/Contents/MacOS/')) {
            return null;
          }
        }
        final res = await Process.run(
          'osascript',
          const <String>[
            '-e',
            'POSIX path of (choose folder with prompt "Select Repository Folder for Wineguard")',
          ],
          environment: processEnvironment,
        );
        if (res.exitCode == 0) {
          final path = '${res.stdout}'.trim();
          return path.isNotEmpty ? path : null;
        }
        return null;
      }
      if (Platform.isLinux) {
        final zenity = await Process.run(
          'zenity',
          const <String>['--file-selection', '--directory', '--title=Select Repository Folder'],
          environment: processEnvironment,
        );
        if (zenity.exitCode == 0) {
          final path = '${zenity.stdout}'.trim();
          if (path.isNotEmpty) return path;
        }
        final kdialog = await Process.run(
          'kdialog',
          const <String>['--getexistingdirectory', '.'],
          environment: processEnvironment,
        );
        if (kdialog.exitCode == 0) {
          final path = '${kdialog.stdout}'.trim();
          return path.isNotEmpty ? path : null;
        }
        return null;
      }
      if (Platform.isWindows) {
        final ps = await Process.run(
          'powershell',
          const <String>[
            '-NoProfile',
            '-Command',
            r"Add-Type -AssemblyName System.Windows.Forms; $f = New-Object System.Windows.Forms.FolderBrowserDialog; if ($f.ShowDialog() -eq 'OK') { Write-Output $f.SelectedPath }",
          ],
          environment: processEnvironment,
        );
        if (ps.exitCode == 0) {
          final path = '${ps.stdout}'.trim();
          return path.isNotEmpty ? path : null;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  List<String> splitCommandLine(String command) {
    final args = <String>[];
    final current = StringBuffer();
    var inSingle = false;
    var inDouble = false;
    var escaped = false;
    for (var i = 0; i < command.length; i++) {
      final ch = command[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\' && !inSingle) {
        escaped = true;
        continue;
      }
      if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
        continue;
      }
      if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
        continue;
      }
      if (!inSingle && !inDouble && ch.trim().isEmpty) {
        if (current.isNotEmpty) {
          args.add(current.toString());
          current.clear();
        }
        continue;
      }
      current.write(ch);
    }
    if (current.isNotEmpty) {
      args.add(current.toString());
    }
    return args;
  }

  Future<void> startSupervisedRun({
    required String repoPath,
    required String command,
    required void Function(String line) onOutput,
    required void Function(int exitCode) onExit,
  }) async {
    await stopSupervisedRun();
    final cmdArgs = splitCommandLine(command.trim());
    if (cmdArgs.isEmpty) {
      throw const CliFailure('Enter a command to supervise (e.g. npm run dev)');
    }
    final exe = File(binaryPath).existsSync() ? binaryPath : 'wineguard';
    final proc = await Process.start(
      exe,
      <String>['--repo', repoPath, 'run', '--', ...cmdArgs],
      workingDirectory: repoPath,
      environment: processEnvironment,
    );
    _supervisedRunProcess = proc;
    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onOutput);
    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => onOutput('[stderr] $line'));
    unawaited(proc.exitCode.then((code) {
      if (_supervisedRunProcess == proc) _supervisedRunProcess = null;
      onExit(code);
    }));
  }

  Future<void> stopSupervisedRun() async {
    final proc = _supervisedRunProcess;
    _supervisedRunProcess = null;
    proc?.kill(ProcessSignal.sigterm);
  }

  Future<bool> isDaemonSocketAlive() async {
    if (Platform.isWindows) return false;
    final sockFile = File(daemonSocketPath);
    if (!sockFile.existsSync()) return false;
    try {
      final socket = await Socket.connect(
        InternetAddress(daemonSocketPath, type: InternetAddressType.unix),
        0,
        timeout: const Duration(milliseconds: 500),
      );
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> startDaemon(String repoPath) async {
    final exe = File(binaryPath).existsSync() ? binaryPath : 'wineguard';
    _daemonProcess = await Process.start(
      exe,
      <String>['--repo', repoPath, 'daemon'],
      workingDirectory: repoPath,
      environment: processEnvironment,
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> stopDaemon() async {
    _daemonProcess?.kill(ProcessSignal.sigterm);
    _daemonProcess = null;
    if (!Platform.isWindows) {
      await _runner(
        'pkill',
        const <String>['-f', 'wineguard.*daemon'],
        environment: processEnvironment,
      );
    } else {
      await _runner(
        'powershell',
        const <String>[
          '-NoProfile',
          '-Command',
          "Get-CimInstance Win32_Process | Where-Object { \$_.CommandLine -match 'wineguard.*daemon' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }",
        ],
        environment: processEnvironment,
      );
    }
  }

  Stream<void> watchStateChanges({String? activeRepoPath}) {
    _homeSub?.cancel();
    final homeDir = Directory(wineguardHomeDir);
    if (homeDir.existsSync()) {
      _homeSub = homeDir.watch(recursive: true).listen((_) => _scheduleNotify());
    }
    updateWatchedRepo(activeRepoPath);

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!_changes.isClosed) _changes.add(null);
    });
    return _changes.stream;
  }

  void updateWatchedRepo(String? repoPath) {
    _repoSub?.cancel();
    _repoRootSub?.cancel();
    if (repoPath == null || repoPath.isEmpty) return;
    final wgDir = Directory(p.join(repoPath, '.wineguard'));
    if (wgDir.existsSync()) {
      _repoSub = wgDir.watch(recursive: true).listen((_) => _scheduleNotify());
    }
    final rootDir = Directory(repoPath);
    if (rootDir.existsSync()) {
      _repoRootSub = rootDir.watch(recursive: false).listen((event) {
        if (p.basename(event.path) == 'wineguard.yaml') {
          _scheduleNotify();
        }
      });
    }
  }

  void _scheduleNotify() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 120), () {
      if (!_changes.isClosed) _changes.add(null);
    });
  }

  void dispose() {
    _debounceTimer?.cancel();
    _heartbeatTimer?.cancel();
    _homeSub?.cancel();
    _repoSub?.cancel();
    _repoRootSub?.cancel();
    unawaited(stopSupervisedRun());
    _changes.close();
  }
}
