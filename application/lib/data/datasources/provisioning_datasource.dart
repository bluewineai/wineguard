import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../domain/entities/wineguard_entities.dart';

class ProvisionCommandResult {
  const ProvisionCommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

typedef ProvisionCommandRunner = Future<ProvisionCommandResult> Function(
  String executable,
  List<String> arguments,
);

Future<ProvisionCommandResult> _defaultProvisionCommandRunner(
  String executable,
  List<String> arguments,
) async {
  final result = await Process.run(executable, arguments);
  return ProvisionCommandResult(
    exitCode: result.exitCode,
    stdout: '${result.stdout}',
    stderr: '${result.stderr}',
  );
}

/// First-launch CLI extractor, atomic version updater, codesigner, and PATH setup.
class ProvisioningDataSource {
  ProvisioningDataSource({
    String? resolvedExecutable,
    String? workingDirectory,
    Map<String, String>? environment,
    ProvisionCommandRunner? commandRunner,
    bool? isMacOS,
    bool? isWindows,
    bool? isLinux,
    String? macSymlinkPath,
  })  : _resolvedExecutable = resolvedExecutable ?? Platform.resolvedExecutable,
        _workingDirectory = workingDirectory ?? Directory.current.path,
        _environment = environment ?? Platform.environment,
        _commandRunner = commandRunner ?? _defaultProvisionCommandRunner,
        _isMacOS = isMacOS ?? Platform.isMacOS,
        _isWindows = isWindows ?? Platform.isWindows,
        _isLinux = isLinux ?? Platform.isLinux,
        _macSymlinkPath = macSymlinkPath ?? '/usr/local/bin/wineguard';

  static const String _shellStartMarker = '# >>> wineguard cli >>>';
  static const String _shellEndMarker = '# <<< wineguard cli <<<';

  final String _resolvedExecutable;
  final String _workingDirectory;
  final Map<String, String> _environment;
  final ProvisionCommandRunner _commandRunner;
  final bool _isMacOS;
  final bool _isWindows;
  final bool _isLinux;
  final String _macSymlinkPath;

  String get binaryFileName => _isWindows ? 'wineguard.exe' : 'wineguard';

  String get userHomeDirectory {
    if (_isWindows) {
      return _environment['USERPROFILE'] ??
          _environment['HOME'] ??
          Directory.current.path;
    }
    return _environment['HOME'] ?? Directory.current.path;
  }

  String get installBinaryPath {
    if (_isWindows) {
      final localAppData = _environment['LOCALAPPDATA'] ??
          p.join(userHomeDirectory, 'AppData', 'Local');
      return p.join(localAppData, 'Wineguard', 'bin', 'wineguard.exe');
    }
    return p.join(userHomeDirectory, '.wineguard', 'bin', 'wineguard');
  }

  List<String> candidateSourcePaths() {
    final exeDir = p.dirname(_resolvedExecutable);
    final candidates = <String>[];

    if (_isMacOS) {
      candidates.add(p.normalize(p.join(exeDir, '..', 'Helpers', 'wineguard')));
      candidates.add(p.join(exeDir, 'wineguard'));
      candidates.add(
        p.normalize(p.join(_workingDirectory, 'macos', 'Runner', 'wineguard')),
      );
    } else if (_isWindows) {
      candidates.add(p.join(exeDir, 'bin', 'wineguard.exe'));
      candidates.add(p.join(exeDir, 'wineguard.exe'));
      candidates.add(
        p.normalize(
          p.join(_workingDirectory, 'windows', 'runner', 'bin', 'wineguard.exe'),
        ),
      );
    } else {
      candidates.add(p.join(exeDir, 'bin', 'wineguard'));
      candidates.add(p.join(exeDir, 'wineguard'));
      candidates.add(
        p.normalize(p.join(_workingDirectory, 'linux', 'bin', 'wineguard')),
      );
    }

    candidates.addAll(<String>[
      p.normalize(p.join(_workingDirectory, '..', 'cli', binaryFileName)),
      p.normalize(p.join(_workingDirectory, 'cli', binaryFileName)),
      p.normalize(p.join(exeDir, '..', '..', '..', '..', '..', 'cli', binaryFileName)),
    ]);

    return candidates.toSet().toList(growable: false);
  }

  ({String? path, bool isDevFallback}) resolveBundledSource() {
    final exeDir = p.dirname(_resolvedExecutable);
    final bundlePreferred = <String>{
      if (_isMacOS) p.normalize(p.join(exeDir, '..', 'Helpers', 'wineguard')),
      if (_isWindows) p.join(exeDir, 'bin', 'wineguard.exe'),
      if (_isLinux) p.join(exeDir, 'bin', 'wineguard'),
    };

    for (final candidate in candidateSourcePaths()) {
      if (File(candidate).existsSync()) {
        return (
          path: candidate,
          isDevFallback: !bundlePreferred.contains(candidate),
        );
      }
    }
    return (path: null, isDevFallback: false);
  }

  Future<CliProvisionResultEntity> ensureProvisioned() async {
    final warnings = <String>[];
    final targetPath = installBinaryPath;
    final targetFile = File(targetPath);
    await targetFile.parent.create(recursive: true);

    final resolved = resolveBundledSource();
    var updated = false;
    String? sourceDigest;

    if (resolved.path != null) {
      final sourceFile = File(resolved.path!);
      sourceDigest = await _sha256File(sourceFile);
      final targetDigest =
          targetFile.existsSync() ? await _sha256File(targetFile) : null;

      if (targetDigest != sourceDigest) {
        await _atomicInstall(sourceFile, targetFile);
        updated = true;

        if (!_isWindows) {
          final chmod = await _commandRunner('chmod', <String>['0755', targetPath]);
          if (chmod.exitCode != 0) {
            warnings.add('chmod 0755 failed: ${chmod.stderr.trim()}');
          }
        }
        if (_isMacOS) {
          final sign = await _commandRunner('codesign', <String>[
            '--force',
            '--sign',
            '-',
            '--timestamp=none',
            targetPath,
          ]);
          if (sign.exitCode != 0) {
            warnings.add('ad-hoc codesign skipped: ${sign.stderr.trim()}');
          }
        }
      }
    } else if (!targetFile.existsSync()) {
      warnings.add(
        'No embedded or local CLI binary found; run scripts/bundle_cli.',
      );
    }

    var pathConfigured = false;
    try {
      pathConfigured = await _ensurePathConfigured(p.dirname(targetPath));
    } catch (e) {
      warnings.add('PATH configuration skipped: $e');
    }

    var symlinkCreated = false;
    if (!_isWindows && targetFile.existsSync()) {
      symlinkCreated = await _ensureConvenienceSymlink(targetPath);
    }

    String? version;
    if (targetFile.existsSync()) {
      try {
        final ver = await _commandRunner(targetPath, const <String>['--version']);
        if (ver.exitCode == 0 && ver.stdout.trim().isNotEmpty) {
          version = ver.stdout.trim().split('\n').first.trim();
        }
      } catch (e) {
        warnings.add('Version check skipped: $e');
      }
    }

    return CliProvisionResultEntity(
      binaryPath: targetPath,
      sourcePath: resolved.path,
      updated: updated,
      usingDevelopmentFallback: resolved.isDevFallback,
      pathConfigured: pathConfigured,
      symlinkCreated: symlinkCreated,
      sha256Digest: sourceDigest,
      cliVersion: version,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  Future<void> _atomicInstall(File source, File destination) async {
    final tmpPath =
        '${destination.path}.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}';
    final tmpFile = File(tmpPath);
    try {
      await source.copy(tmpFile.path);
      await tmpFile.rename(destination.path);
    } catch (_) {
      if (tmpFile.existsSync()) {
        try {
          tmpFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<String> _sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<bool> _ensurePathConfigured(String binDir) async {
    if (_isWindows) {
      return _ensureWindowsPathConfigured(binDir);
    }
    return _ensurePosixShellPathConfigured(binDir);
  }

  Future<bool> _ensurePosixShellPathConfigured(String binDir) async {
    final home = userHomeDirectory;
    final candidates = <File>[
      File(p.join(home, '.zshrc')),
      File(p.join(home, '.bashrc')),
    ];

    if (!candidates.any((f) => f.existsSync())) {
      final defaultRc = _isMacOS ? candidates.first : candidates.last;
      await defaultRc.create(recursive: true);
    }

    var configuredAny = false;
    final exportSnippet = '\n$_shellStartMarker\n'
        'export PATH="$binDir:\$PATH"\n'
        '$_shellEndMarker\n';

    for (final rcFile in candidates) {
      if (!rcFile.existsSync()) continue;
      final existing = await rcFile.readAsString();
      if (existing.contains(_shellStartMarker) || existing.contains(binDir)) {
        configuredAny = true;
        continue;
      }
      final needsLeadingNewline = existing.isNotEmpty && !existing.endsWith('\n');
      final prefix = needsLeadingNewline ? '\n' : '';
      await rcFile.writeAsString('$existing$prefix$exportSnippet');
      configuredAny = true;
    }
    return configuredAny;
  }

  Future<bool> _ensureWindowsPathConfigured(String binDir) async {
    final query = await _commandRunner('reg', const <String>[
      'query',
      r'HKCU\Environment',
      '/v',
      'Path',
    ]);

    var currentPath = '';
    if (query.exitCode == 0) {
      for (final rawLine in query.stdout.split(RegExp(r'\r?\n'))) {
        final line = rawLine.trim();
        if (line.toLowerCase().startsWith('path')) {
          final match = RegExp(
            r'^Path\s+REG_(?:EXPAND_)?SZ\s+(.*)$',
            caseSensitive: false,
          ).firstMatch(line);
          if (match != null) {
            currentPath = match.group(1)!.trim();
            break;
          }
        }
      }
    }

    final normalizedTarget = binDir.toLowerCase().replaceAll(RegExp(r'[\\/]+$'), '');
    final segments = currentPath
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final alreadyPresent = segments.any(
      (s) => s.toLowerCase().replaceAll(RegExp(r'[\\/]+$'), '') == normalizedTarget,
    );
    if (alreadyPresent) return true;

    final updatedPath = segments.isEmpty ? binDir : '${segments.join(';')};$binDir';
    final add = await _commandRunner('reg', <String>[
      'add',
      r'HKCU\Environment',
      '/v',
      'Path',
      '/t',
      'REG_EXPAND_SZ',
      '/d',
      updatedPath,
      '/f',
    ]);
    return add.exitCode == 0;
  }

  Future<bool> _ensureConvenienceSymlink(String targetPath) async {
    final linkFile = Link(_macSymlinkPath);
    if (!Directory(p.dirname(_macSymlinkPath)).existsSync()) {
      return false;
    }

    try {
      final entityType = FileSystemEntity.typeSync(_macSymlinkPath, followLinks: false);
      if (entityType == FileSystemEntityType.link) {
        if (linkFile.targetSync() == targetPath) return true;
        linkFile.deleteSync();
      } else if (entityType != FileSystemEntityType.notFound) {
        return false;
      }

      linkFile.createSync(targetPath);
      return true;
    } catch (_) {
      return false;
    }
  }
}
