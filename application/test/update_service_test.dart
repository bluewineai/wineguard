import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:wineguard/core/config/app_env.dart';
import 'package:wineguard/data/datasources/update_remote_datasource.dart';
import 'package:wineguard/domain/entities/wineguard_entities.dart';

void main() {
  late Directory tempHome;

  setUp(() async {
    tempHome = await Directory.systemTemp.createTemp('wg_updater_test_');
  });

  tearDown(() async {
    if (tempHome.existsSync()) {
      await tempHome.delete(recursive: true);
    }
  });

  test('Semver compares versions and pre-releases accurately', () {
    expect(Semver.isNewer('2.1.0', '2.0.0'), isTrue);
    expect(Semver.isNewer('v2.0.1', '2.0.0'), isTrue);
    expect(Semver.isNewer('2.0.0', '2.0.0-beta.1'), isTrue);
    expect(Semver.isNewer('2.0.0', '2.0.0'), isFalse);
    expect(Semver.isNewer('1.9.9', '2.0.0'), isFalse);
  });

  test('polls manifest API (notes & changelog), verifies SHA-256, and reaches readyToRestart', () async {
    final payloadBytes = utf8.encode('simulated-installer-payload');
    final validSha = sha256.convert(payloadBytes).toString();
    final states = <UpdateStateEntity>[];

    final mockClient = MockClient((request) async {
      if (request.url.path == '/v1/releases/latest') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'version': '2.1.0',
            'published_at': '2026-12-03T18:00:00Z',
            'notes': '- Hardened MCP lockfile verifier\n- Faster shadow-git recovery',
            'platforms': <String, dynamic>{
              'darwin-arm64': <String, dynamic>{
                'url': 'https://cdn.example.com/wineguard-2.1.0-darwin-arm64.bin',
                'sha256': validSha,
                'size_bytes': payloadBytes.length,
              },
            },
          }),
          200,
        );
      }
      if (request.url.path == '/wineguard-2.1.0-darwin-arm64.bin') {
        return http.Response.bytes(payloadBytes, 200);
      }
      return http.Response('not found', 404);
    });

    final env = AppEnv.load(
      environmentOverride: <String, String>{
        'HOME': tempHome.path,
        'WINEGUARD_API_URL': 'https://api.example.com',
      },
      enableUpdatePollingOverride: false,
    );

    final service = UpdateRemoteDataSource(
      currentVersion: '2.0.0',
      appEnv: env,
      httpClient: mockClient,
      environment: <String, String>{'HOME': tempHome.path},
      resolvedExecutable: '/Applications/Wineguard.app/Contents/MacOS/Wineguard',
      hostPlatform: 'darwin-arm64',
    );
    final sub = service.watchState().listen(states.add);

    final result = await service.checkForUpdates();
    expect(result.stage, UpdateStage.readyToRestart);
    expect(result.hasPendingUpdate, isTrue);
    expect(result.availableRelease?.version, '2.1.0');
    expect(result.availableRelease?.changelog, contains('Hardened MCP lockfile verifier'));
    expect(File(result.stagedPayloadPath!).existsSync(), isTrue);
    expect(states.any((s) => s.stage == UpdateStage.checking), isTrue);
    expect(states.any((s) => s.stage == UpdateStage.downloading), isTrue);
    await sub.cancel();
    service.dispose();
  });

  test('rejects tampered update payload when SHA-256 checksum mismatches', () async {
    final payloadBytes = utf8.encode('tampered-payload');
    final mockClient = MockClient((request) async {
      if (request.url.path == '/v1/releases/latest') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'version': '2.2.0',
            'published_at': '2026-12-03T18:00:00Z',
            'changelog': 'Security update',
            'platforms': <String, dynamic>{
              'linux-amd64': <String, dynamic>{
                'url': 'https://cdn.example.com/wineguard-linux-amd64.bin',
                'sha256': List<String>.filled(64, '0').join(),
              },
            },
          }),
          200,
        );
      }
      return http.Response.bytes(payloadBytes, 200);
    });

    final env = AppEnv.load(
      environmentOverride: <String, String>{
        'HOME': tempHome.path,
        'WINEGUARD_API_URL': 'https://api.example.com',
      },
      enableUpdatePollingOverride: false,
    );

    final service = UpdateRemoteDataSource(
      currentVersion: '2.0.0',
      appEnv: env,
      httpClient: mockClient,
      environment: <String, String>{'HOME': tempHome.path},
      hostPlatform: 'linux-amd64',
    );

    final result = await service.checkForUpdates();
    expect(result.stage, UpdateStage.error);
    expect(result.hasPendingUpdate, isFalse);
    expect(result.errorMessage, contains('SHA-256 verification failed'));
    service.dispose();
  });

  test('falls back to GitHub Releases with SHA256SUMS.txt verification', () async {
    final payloadBytes = utf8.encode('github-release-appimage');
    final validSha = sha256.convert(payloadBytes).toString();

    final mockClient = MockClient((request) async {
      if (request.url.path == '/v1/releases/latest') {
        return http.Response('upstream down', 503);
      }
      if (request.url.path == '/gh/latest') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tag_name': 'v2.3.0',
            'published_at': '2026-12-03T19:00:00Z',
            'body': 'Fallback release notes',
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'SHA256SUMS.txt',
                'browser_download_url': 'https://gh.example.com/SHA256SUMS.txt',
              },
              <String, dynamic>{
                'name': 'wineguard-linux-amd64.AppImage',
                'browser_download_url': 'https://gh.example.com/wineguard-linux-amd64.AppImage',
                'size': payloadBytes.length,
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path == '/SHA256SUMS.txt') {
        return http.Response('$validSha  wineguard-linux-amd64.AppImage\n', 200);
      }
      if (request.url.path == '/wineguard-linux-amd64.AppImage') {
        return http.Response.bytes(payloadBytes, 200);
      }
      return http.Response('not found', 404);
    });

    final env = AppEnv.load(
      environmentOverride: <String, String>{
        'HOME': tempHome.path,
        'WINEGUARD_API_URL': 'https://api.example.com',
        'WINEGUARD_GITHUB_RELEASES_URL': 'https://api.example.com/gh/latest',
      },
      enableUpdatePollingOverride: false,
    );

    final service = UpdateRemoteDataSource(
      currentVersion: '2.0.0',
      appEnv: env,
      httpClient: mockClient,
      environment: <String, String>{'HOME': tempHome.path},
      hostPlatform: 'linux-amd64',
    );

    final result = await service.checkForUpdates();
    expect(result.stage, UpdateStage.readyToRestart);
    expect(result.availableRelease?.version, '2.3.0');
    expect(
      p.basename(result.stagedPayloadPath!),
      'wineguard-linux-amd64.AppImage',
    );
    service.dispose();
  });

  test('generates OS-specific atomic swap and relaunch scripts', () {
    final macScript = UpdateRemoteDataSource.buildMacOsSwapScript(
      pid: 4242,
      currentAppBundle: '/Applications/Wineguard.app',
      stagedPayloadPath: '/tmp/updates/2.1.0/extracted',
      homeDir: '/Users/dev',
    );
    expect(macScript, contains('Contents/Helpers/wineguard'));
    expect(macScript, contains('open -n'));

    final winScript = UpdateRemoteDataSource.buildWindowsSwapScript(
      pid: 4242,
      currentExePath: r'C:\Program Files\Wineguard\wineguard.exe',
      stagedPayloadPath: r'C:\Users\dev\.wineguard\updates\2.1.0\extracted',
      localAppData: r'C:\Users\dev\AppData\Local',
    );
    expect(winScript, contains('robocopy'));
    expect(winScript, contains(r'\bin\wineguard.exe'));

    final linuxScript = UpdateRemoteDataSource.buildLinuxSwapScript(
      pid: 4242,
      currentExePath: '/opt/wineguard/wineguard',
      stagedPayloadPath: '/home/dev/.wineguard/updates/2.1.0/extracted',
      homeDir: '/home/dev',
    );
    expect(linuxScript, contains('nohup'));
    expect(linuxScript, contains('/home/dev/.wineguard/bin/wineguard'));
  });
}
