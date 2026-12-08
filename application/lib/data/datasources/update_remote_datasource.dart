import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/config/app_env.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../models/cli_mappers.dart';

class Semver implements Comparable<Semver> {
  const Semver({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = '',
  });

  final int major;
  final int minor;
  final int patch;
  final String preRelease;

  static Semver parse(String input) {
    final cleaned = CliMappers.normalizeVersion(input).split('+').first;
    final dashIdx = cleaned.indexOf('-');
    final core = dashIdx == -1 ? cleaned : cleaned.substring(0, dashIdx);
    final pre = dashIdx == -1 ? '' : cleaned.substring(dashIdx + 1);
    final parts = core.split('.');
    if (parts.length < 3) {
      throw FormatException('Invalid semver: $input');
    }
    return Semver(
      major: int.parse(parts[0]),
      minor: int.parse(parts[1]),
      patch: int.parse(parts[2]),
      preRelease: pre,
    );
  }

  static bool isNewer(String candidate, String current) {
    try {
      return parse(candidate).compareTo(parse(current)) > 0;
    } catch (_) {
      return false;
    }
  }

  @override
  int compareTo(Semver other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (preRelease.isEmpty && other.preRelease.isNotEmpty) return 1;
    if (preRelease.isNotEmpty && other.preRelease.isEmpty) return -1;
    return preRelease.compareTo(other.preRelease);
  }
}

class UpdatePlatformDelegate {
  const UpdatePlatformDelegate({
    required this.runCommand,
    required this.startDetached,
    required this.exitProcess,
  });

  final Future<ProcessResult> Function(String exe, List<String> args) runCommand;
  final Future<void> Function(String exe, List<String> args) startDetached;
  final void Function(int code) exitProcess;

  static final UpdatePlatformDelegate live = UpdatePlatformDelegate(
    runCommand: (exe, args) => Process.run(exe, args),
    startDetached: (exe, args) =>
        Process.start(exe, args, mode: ProcessStartMode.detached),
    exitProcess: exit,
  );
}

/// Remote release checker, SHA-256 staging verifier, and cross-platform atomic swapper.
class UpdateRemoteDataSource {
  UpdateRemoteDataSource({
    required String currentVersion,
    required AppEnv appEnv,
    http.Client? httpClient,
    Map<String, String>? environment,
    String? resolvedExecutable,
    this.hostPlatform,
    UpdatePlatformDelegate? platformDelegate,
    int? currentPid,
  })  : _currentVersion = CliMappers.normalizeVersion(currentVersion),
        _appEnv = appEnv,
        _httpClient = httpClient ?? http.Client(),
        _environment = environment ?? Platform.environment,
        _resolvedExecutable = resolvedExecutable ?? Platform.resolvedExecutable,
        _delegate = platformDelegate ?? UpdatePlatformDelegate.live,
        _currentPid = currentPid ?? pid {
    _state = UpdateStateEntity.initial(_currentVersion);
  }

  final String _currentVersion;
  final AppEnv _appEnv;
  final http.Client _httpClient;
  final Map<String, String> _environment;
  final String _resolvedExecutable;
  final String? hostPlatform;
  final UpdatePlatformDelegate _delegate;
  final int _currentPid;

  final StreamController<UpdateStateEntity> _stateController =
      StreamController<UpdateStateEntity>.broadcast();
  Timer? _initialTimer;
  Timer? _pollTimer;
  late UpdateStateEntity _state;

  UpdateStateEntity get currentState => _state;
  Stream<UpdateStateEntity> watchState() => _stateController.stream;

  String get updatesRootDirectory {
    final home = _environment['HOME'] ??
        _environment['USERPROFILE'] ??
        Directory.current.path;
    return p.join(home, '.wineguard', 'updates');
  }

  void _emit(UpdateStateEntity next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void startPolling({Duration initialDelay = const Duration(seconds: 3)}) {
    stopPolling();
    if (!_appEnv.enableUpdatePolling) return;
    if (initialDelay == Duration.zero) {
      unawaited(checkForUpdates());
    } else {
      _initialTimer = Timer(initialDelay, () {
        if (_pollTimer != null) unawaited(checkForUpdates());
      });
    }
    _pollTimer = Timer.periodic(_appEnv.updatePollInterval, (_) {
      unawaited(checkForUpdates());
    });
  }

  void stopPolling() {
    _initialTimer?.cancel();
    _initialTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<String> resolvePlatformKey() async {
    if (hostPlatform != null) return hostPlatform!;

    if (Platform.isMacOS) {
      final arch = await _unameMachine();
      return arch == 'x86_64' || arch == 'amd64'
          ? 'darwin-amd64'
          : 'darwin-arm64';
    }
    if (Platform.isWindows) {
      final procArch =
          (_environment['PROCESSOR_ARCHITECTURE'] ?? '').toUpperCase();
      return procArch == 'ARM64' ? 'windows-arm64' : 'windows-amd64';
    }
    final arch = await _unameMachine();
    return arch == 'aarch64' || arch == 'arm64' ? 'linux-arm64' : 'linux-amd64';
  }

  Future<String> _unameMachine() async {
    try {
      final res = await _delegate.runCommand('uname', const <String>['-m']);
      if (res.exitCode == 0) return '${res.stdout}'.trim().toLowerCase();
    } catch (_) {}
    return 'arm64';
  }

  Future<UpdateStateEntity> checkForUpdates() async {
    if (_state.stage == UpdateStage.checking ||
        _state.stage == UpdateStage.downloading ||
        _state.stage == UpdateStage.applying) {
      return _state;
    }

    _emit(_state.copyWith(stage: UpdateStage.checking, clearError: true));

    try {
      final manifest = await fetchLatestManifest();
      final checkedAt = DateTime.now().toUtc();

      if (!Semver.isNewer(manifest.version, _currentVersion)) {
        final next = _state.copyWith(
          stage: UpdateStage.upToDate,
          lastCheckedAt: checkedAt,
          clearError: true,
        );
        _emit(next);
        return next;
      }

      final platformKey = await resolvePlatformKey();
      final artifact = manifest.platforms[platformKey];
      if (artifact == null || artifact.url.isEmpty || artifact.sha256.isEmpty) {
        throw StateError(
          'Release ${manifest.version} has no signed artifact for $platformKey',
        );
      }

      final stagedPayload = await _downloadVerifyAndStage(manifest, artifact);
      final next = _state.copyWith(
        stage: UpdateStage.readyToRestart,
        availableRelease: manifest,
        stagedPayloadPath: stagedPayload,
        downloadProgress: 1.0,
        lastCheckedAt: checkedAt,
        clearError: true,
      );
      _emit(next);
      return next;
    } catch (e) {
      final next = _state.copyWith(
        stage: UpdateStage.error,
        lastCheckedAt: DateTime.now().toUtc(),
        errorMessage: '$e',
      );
      _emit(next);
      return next;
    }
  }

  Future<ReleaseManifestEntity> fetchLatestManifest() async {
    final primaryUri = Uri.parse(
      '${_appEnv.apiBaseUrl}/v1/releases/latest?channel=${Uri.encodeComponent(_appEnv.updateChannel)}',
    );
    try {
      final response = await _httpClient
          .get(
            primaryUri,
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final manifest = CliMappers.releaseManifestFromJson(body);
        if (manifest.version.isNotEmpty) return manifest;
      }
    } catch (_) {}

    final ghUri = Uri.parse(_appEnv.githubReleasesUrl);
    final ghResponse = await _httpClient
        .get(ghUri, headers: const <String, String>{
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Wineguard-Desktop-Updater',
        })
        .timeout(const Duration(seconds: 15));
    if (ghResponse.statusCode != 200) {
      throw HttpException(
        'Update manifest request failed (${ghResponse.statusCode})',
        uri: ghUri,
      );
    }

    return parseGithubReleaseJson(
      jsonDecode(ghResponse.body) as Map<String, dynamic>,
    );
  }

  Future<ReleaseManifestEntity> parseGithubReleaseJson(
    Map<String, dynamic> releaseJson,
  ) async {
    final version =
        CliMappers.normalizeVersion(releaseJson['tag_name'] as String? ?? '');
    final publishedAt = releaseJson['published_at'] as String? ?? '';
    final changelog = releaseJson['body'] as String? ?? '';
    final assets = (releaseJson['assets'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final checksumsByAsset = <String, String>{};
    final checksumAsset = assets.cast<Map<String, dynamic>?>().firstWhere(
          (a) {
            final name = (a?['name'] as String? ?? '').toLowerCase();
            return name == 'sha256sums.txt' || name == 'checksums.txt';
          },
          orElse: () => null,
        );
    if (checksumAsset != null) {
      final url = checksumAsset['browser_download_url'] as String? ?? '';
      if (url.isNotEmpty) {
        final sumResp = await _httpClient
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 15));
        if (sumResp.statusCode == 200) {
          for (final line in sumResp.body.split(RegExp(r'\r?\n'))) {
            final match =
                RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$').firstMatch(line.trim());
            if (match != null) {
              checksumsByAsset[match.group(2)!.trim()] =
                  match.group(1)!.toLowerCase();
            }
          }
        }
      }
    }

    final platforms = <String, ReleaseArtifactEntity>{};
    for (final asset in assets) {
      final name = asset['name'] as String? ?? '';
      final url = asset['browser_download_url'] as String? ?? '';
      final platform = _inferPlatformFromAssetName(name);
      if (platform == null || url.isEmpty) continue;

      var digest = checksumsByAsset[name] ?? '';
      if (digest.isEmpty) {
        final rawDigest = asset['digest'] as String? ?? '';
        if (rawDigest.startsWith('sha256:')) {
          digest = rawDigest.substring('sha256:'.length).toLowerCase();
        }
      }
      if (digest.isNotEmpty) {
        platforms[platform] = ReleaseArtifactEntity(
          platform: platform,
          url: url,
          sha256: digest,
          sizeBytes: (asset['size'] as num?)?.toInt(),
        );
      }
    }

    return ReleaseManifestEntity(
      version: version,
      publishedAt: publishedAt,
      changelog: changelog,
      platforms: platforms,
    );
  }

  String? _inferPlatformFromAssetName(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.sha256') || lower.endsWith('.txt')) return null;
    if (lower.contains('darwin') || lower.contains('macos')) {
      if (lower.contains('amd64') || lower.contains('x86_64') || lower.contains('x64')) {
        return 'darwin-amd64';
      }
      if (lower.contains('arm64') || lower.contains('aarch64')) {
        return 'darwin-arm64';
      }
    }
    if (lower.contains('windows') || lower.endsWith('.exe') || lower.endsWith('.msi')) {
      if (lower.contains('arm64')) return 'windows-arm64';
      if (lower.contains('amd64') || lower.contains('x64') || lower.contains('x86_64')) {
        return 'windows-amd64';
      }
    }
    if (lower.contains('linux') || lower.endsWith('.appimage') || lower.endsWith('.tar.gz')) {
      if (lower.contains('arm64') || lower.contains('aarch64')) return 'linux-arm64';
      if (lower.contains('amd64') || lower.contains('x86_64') || lower.contains('x64')) {
        return 'linux-amd64';
      }
    }
    return null;
  }

  Future<String> _downloadVerifyAndStage(
    ReleaseManifestEntity manifest,
    ReleaseArtifactEntity artifact,
  ) async {
    _emit(
      _state.copyWith(
        stage: UpdateStage.downloading,
        availableRelease: manifest,
        downloadProgress: 0.0,
        clearError: true,
      ),
    );

    final versionDir = Directory(p.join(updatesRootDirectory, manifest.version));
    await versionDir.create(recursive: true);

    final uri = Uri.parse(artifact.url);
    final archiveName = p.basename(uri.path).isEmpty
        ? 'wineguard-${manifest.version}.bin'
        : p.basename(uri.path);
    final downloadFile = File(p.join(versionDir.path, archiveName));

    final streamed = await _httpClient
        .send(http.Request('GET', uri))
        .timeout(const Duration(minutes: 2));
    if (streamed.statusCode != 200) {
      throw HttpException(
        'Artifact download failed (${streamed.statusCode})',
        uri: uri,
      );
    }

    final totalBytes = streamed.contentLength ?? artifact.sizeBytes ?? 0;
    var received = 0;
    final tmpFile = File('${downloadFile.path}.part');
    final sink = tmpFile.openWrite();
    final bytesBuffer = <int>[];

    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        bytesBuffer.addAll(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          _emit(
            _state.copyWith(
              downloadProgress: (received / totalBytes).clamp(0.0, 0.99),
            ),
          );
        }
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      await sink.close();
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      rethrow;
    }

    final actualSha = sha256.convert(bytesBuffer).toString().toLowerCase();
    final expectedSha = artifact.sha256.toLowerCase();
    if (actualSha != expectedSha) {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      throw StateError(
        'SHA-256 verification failed for ${manifest.version}: expected $expectedSha, got $actualSha',
      );
    }

    await tmpFile.rename(downloadFile.path);

    final extractedDir = Directory(p.join(versionDir.path, 'extracted'));
    if (extractedDir.existsSync()) {
      extractedDir.deleteSync(recursive: true);
    }
    await extractedDir.create(recursive: true);

    final lowerName = archiveName.toLowerCase();
    if (lowerName.endsWith('.tar.gz') || lowerName.endsWith('.tgz')) {
      final res = await _delegate.runCommand('tar', <String>[
        '-xzf',
        downloadFile.path,
        '-C',
        extractedDir.path,
      ]);
      if (res.exitCode != 0) {
        throw StateError('Failed to extract update archive: ${res.stderr}');
      }
      return extractedDir.path;
    }
    if (lowerName.endsWith('.zip')) {
      if (Platform.isMacOS) {
        final res = await _delegate.runCommand('ditto', <String>[
          '-xk',
          downloadFile.path,
          extractedDir.path,
        ]);
        if (res.exitCode != 0) {
          throw StateError('Failed to unpack macOS zip: ${res.stderr}');
        }
      } else if (Platform.isWindows) {
        final res = await _delegate.runCommand('powershell', <String>[
          '-NoProfile',
          '-Command',
          "Expand-Archive -LiteralPath '${downloadFile.path}' -DestinationPath '${extractedDir.path}' -Force",
        ]);
        if (res.exitCode != 0) {
          throw StateError('Failed to unpack zip: ${res.stderr}');
        }
      } else {
        final res = await _delegate.runCommand('unzip', <String>[
          '-o',
          downloadFile.path,
          '-d',
          extractedDir.path,
        ]);
        if (res.exitCode != 0) {
          throw StateError('Failed to unpack zip: ${res.stderr}');
        }
      }
      return extractedDir.path;
    }

    return downloadFile.path;
  }

  Future<void> applyUpdateAndRestart() async {
    final staged = _state.stagedPayloadPath;
    if (staged == null || _state.availableRelease == null) {
      throw StateError('No verified update has been staged.');
    }

    _emit(_state.copyWith(stage: UpdateStage.applying, clearError: true));

    if (Platform.isMacOS) {
      final script = buildMacOsSwapScript(
        pid: _currentPid,
        currentAppBundle: _resolveCurrentMacAppBundle(),
        stagedPayloadPath: staged,
        homeDir: _environment['HOME'] ?? Directory.current.path,
      );
      await _delegate.startDetached('/bin/sh', <String>['-c', script]);
    } else if (Platform.isWindows) {
      final script = buildWindowsSwapScript(
        pid: _currentPid,
        currentExePath: _resolvedExecutable,
        stagedPayloadPath: staged,
        localAppData: _environment['LOCALAPPDATA'] ??
            p.join(
              _environment['USERPROFILE'] ?? Directory.current.path,
              'AppData',
              'Local',
            ),
      );
      final scriptFile = File(p.join(updatesRootDirectory, 'apply_update.cmd'));
      await scriptFile.parent.create(recursive: true);
      await scriptFile.writeAsString(script);
      await _delegate.startDetached('cmd.exe', <String>['/C', scriptFile.path]);
    } else {
      final script = buildLinuxSwapScript(
        pid: _currentPid,
        currentExePath: _resolvedExecutable,
        stagedPayloadPath: staged,
        homeDir: _environment['HOME'] ?? Directory.current.path,
      );
      await _delegate.startDetached('/bin/sh', <String>['-c', script]);
    }

    _delegate.exitProcess(0);
  }

  String _resolveCurrentMacAppBundle() {
    var cursor = File(_resolvedExecutable).parent;
    while (cursor.path != cursor.parent.path) {
      if (cursor.path.endsWith('.app')) return cursor.path;
      cursor = cursor.parent;
    }
    return File(_resolvedExecutable).parent.parent.parent.path;
  }

  static String buildMacOsSwapScript({
    required int pid,
    required String currentAppBundle,
    required String stagedPayloadPath,
    required String homeDir,
  }) {
    final q = _shellQuote;
    final backup = '$currentAppBundle.bak';
    final binDir = p.join(homeDir, '.wineguard', 'bin');
    final installedCli = p.join(binDir, 'wineguard');
    return '''
set -eu
while kill -0 $pid 2>/dev/null; do sleep 0.2; done
SRC_APP=\$(find ${q(stagedPayloadPath)} -maxdepth 3 -name "*.app" -print -quit 2>/dev/null || true)
if [ -z "\$SRC_APP" ] && [ -d ${q(stagedPayloadPath)} ] && [ "${stagedPayloadPath.endsWith('.app') ? '1' : '0'}" = "1" ]; then
  SRC_APP=${q(stagedPayloadPath)}
fi
if [ -n "\$SRC_APP" ] && [ -d "\$SRC_APP" ]; then
  rm -rf ${q(backup)}
  if [ -d ${q(currentAppBundle)} ]; then
    mv ${q(currentAppBundle)} ${q(backup)}
  fi
  if ! mv "\$SRC_APP" ${q(currentAppBundle)}; then
    [ -d ${q(backup)} ] && mv ${q(backup)} ${q(currentAppBundle)}
    exit 1
  fi
  rm -rf ${q(backup)}
  if [ -f ${q(p.join(currentAppBundle, 'Contents', 'Helpers', 'wineguard'))} ]; then
    mkdir -p ${q(binDir)}
    cp -f ${q(p.join(currentAppBundle, 'Contents', 'Helpers', 'wineguard'))} ${q('$installedCli.tmp')}
    chmod 0755 ${q('$installedCli.tmp')}
    mv ${q('$installedCli.tmp')} ${q(installedCli)}
  fi
fi
open -n ${q(currentAppBundle)}
''';
  }

  static String buildWindowsSwapScript({
    required int pid,
    required String currentExePath,
    required String stagedPayloadPath,
    required String localAppData,
  }) {
    final bundleDir = p.dirname(currentExePath);
    final cliBinDir = p.join(localAppData, 'Wineguard', 'bin');
    final installedCli = p.join(cliBinDir, 'wineguard.exe');
    return '''
@echo off
setlocal enabledelayedexpansion
:waitloop
tasklist /FI "PID eq $pid" 2>NUL | find /I "$pid" >NUL
if not errorlevel 1 (
  timeout /t 1 /nobreak >NUL
  goto waitloop
)
if exist "$stagedPayloadPath\\*" (
  robocopy "$stagedPayloadPath" "$bundleDir" /E /IS /IT >NUL
) else if exist "$stagedPayloadPath" (
  copy /Y "$stagedPayloadPath" "$currentExePath.new" >NUL
  move /Y "$currentExePath.new" "$currentExePath" >NUL
)
if exist "$bundleDir\\bin\\wineguard.exe" (
  if not exist "$cliBinDir" mkdir "$cliBinDir"
  copy /Y "$bundleDir\\bin\\wineguard.exe" "$installedCli.tmp" >NUL
  move /Y "$installedCli.tmp" "$installedCli" >NUL
)
start "" "$currentExePath"
''';
  }

  static String buildLinuxSwapScript({
    required int pid,
    required String currentExePath,
    required String stagedPayloadPath,
    required String homeDir,
  }) {
    final q = _shellQuote;
    final bundleDir = p.dirname(currentExePath);
    final cliDir = p.join(homeDir, '.wineguard', 'bin');
    final installedCli = p.join(cliDir, 'wineguard');
    return '''
set -eu
while kill -0 $pid 2>/dev/null; do sleep 0.2; done
if [ -d ${q(stagedPayloadPath)} ]; then
  cp -a ${q('$stagedPayloadPath/.')} ${q(bundleDir)}
elif [ -f ${q(stagedPayloadPath)} ]; then
  cp -f ${q(stagedPayloadPath)} ${q('$currentExePath.tmp')}
  chmod 0755 ${q('$currentExePath.tmp')}
  mv ${q('$currentExePath.tmp')} ${q(currentExePath)}
fi
if [ -f ${q(p.join(bundleDir, 'bin', 'wineguard'))} ]; then
  mkdir -p ${q(cliDir)}
  cp -f ${q(p.join(bundleDir, 'bin', 'wineguard'))} ${q('$installedCli.tmp')}
  chmod 0755 ${q('$installedCli.tmp')}
  mv ${q('$installedCli.tmp')} ${q(installedCli)}
fi
nohup ${q(currentExePath)} >/dev/null 2>&1 &
''';
  }

  static String _shellQuote(String value) {
    return "'${value.replaceAll("'", "'\\''")}'";
  }

  void dispose() {
    stopPolling();
    _stateController.close();
    _httpClient.close();
  }
}
