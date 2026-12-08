import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Structured environment configuration loaded cleanly across:
/// 1. Runtime OS / injected environment variables (`Platform.environment`)
/// 2. Optional `.env` / `.env.local` adjacent to the executable or working dir
/// 3. Compile-time `--dart-define` / `--dart-define-from-file` constants
/// 4. Safe release/debug defaults (`kReleaseMode` vs dev)
class AppEnv extends Equatable {
  const AppEnv({
    required this.environmentName,
    required this.apiBaseUrl,
    required this.portalBaseUrl,
    required this.githubReleasesUrl,
    required this.updateChannel,
    required this.updatePollInterval,
    required this.logLevel,
    required this.enableTelemetryMetrics,
    required this.enableUpdatePolling,
    required this.deepLinkScheme,
    required this.loadedDotEnvPath,
  });

  static const String _defineEnv = String.fromEnvironment('WINEGUARD_ENV');
  static const String _defineApiUrl =
      String.fromEnvironment('WINEGUARD_API_URL');
  static const String _definePortalUrl =
      String.fromEnvironment('WINEGUARD_PORTAL_URL');
  static const String _defineGithubUrl =
      String.fromEnvironment('WINEGUARD_GITHUB_RELEASES_URL');
  static const String _defineChannel =
      String.fromEnvironment('WINEGUARD_UPDATE_CHANNEL');
  static const String _definePollMinutes =
      String.fromEnvironment('WINEGUARD_UPDATE_INTERVAL_MINUTES');
  static const String _defineLogLevel =
      String.fromEnvironment('WINEGUARD_LOG_LEVEL');
  static const String _defineTelemetry =
      String.fromEnvironment('WINEGUARD_TELEMETRY_ENABLED');
  static const String _defineScheme =
      String.fromEnvironment('WINEGUARD_DEEPLINK_SCHEME');

  final String environmentName;
  final String apiBaseUrl;
  final String portalBaseUrl;
  final String githubReleasesUrl;
  final String updateChannel;
  final Duration updatePollInterval;
  final String logLevel;
  final bool enableTelemetryMetrics;
  final bool enableUpdatePolling;
  final String deepLinkScheme;
  final String? loadedDotEnvPath;

  bool get isProduction => environmentName.toLowerCase() == 'production';

  /// Safe, non-secret diagnostic pairs displayed inside Diagnostics -> Environment.
  Map<String, String> toRedactedDiagnosticsMap() {
    return <String, String>{
      'WINEGUARD_ENV': environmentName,
      'WINEGUARD_API_URL': apiBaseUrl,
      'WINEGUARD_PORTAL_URL': portalBaseUrl,
      'WINEGUARD_UPDATE_CHANNEL': updateChannel,
      'WINEGUARD_UPDATE_INTERVAL_MINUTES': '${updatePollInterval.inMinutes}',
      'WINEGUARD_LOG_LEVEL': logLevel,
      'WINEGUARD_TELEMETRY_ENABLED': '$enableTelemetryMetrics',
      'WINEGUARD_DEEPLINK_SCHEME': deepLinkScheme,
      'BUILD_MODE': kReleaseMode
          ? 'release (obfuscation-ready)'
          : kProfileMode
              ? 'profile'
              : 'debug',
      'DOTENV_SOURCE': ?loadedDotEnvPath,
    };
  }

  /// Resolves [AppEnv] deterministically for tests and live desktop launches.
  factory AppEnv.load({
    Map<String, String>? environmentOverride,
    String? workingDirectory,
    String? resolvedExecutable,
    bool? enableUpdatePollingOverride,
  }) {
    final osEnv = environmentOverride ?? Platform.environment;
    final cwd = workingDirectory ?? Directory.current.path;
    final exeDir = p.dirname(resolvedExecutable ?? Platform.resolvedExecutable);

    String? dotEnvPath;
    final dotEnv = <String, String>{};
    for (final candidate in <String>[
      p.join(cwd, '.env.local'),
      p.join(cwd, '.env'),
      p.join(exeDir, '.env'),
      p.join(osEnv['HOME'] ?? osEnv['USERPROFILE'] ?? cwd, '.wineguard', '.env'),
    ]) {
      final f = File(candidate);
      if (f.existsSync()) {
        try {
          dotEnv.addAll(parseDotEnv(f.readAsStringSync()));
          dotEnvPath = candidate;
          break;
        } catch (_) {}
      }
    }

    String pick(String key, String compileTimeVal, String fallback) {
      final runtime = (osEnv[key] ?? '').trim();
      if (runtime.isNotEmpty) return runtime;
      final fileVal = (dotEnv[key] ?? '').trim();
      if (fileVal.isNotEmpty) return fileVal;
      final defined = compileTimeVal.trim();
      if (defined.isNotEmpty) return defined;
      return fallback;
    }

    final defaultEnvName = kReleaseMode ? 'production' : 'development';
    final envName = pick('WINEGUARD_ENV', _defineEnv, defaultEnvName);
    final rawApi = pick(
      'WINEGUARD_API_URL',
      _defineApiUrl,
      envName == 'development'
          ? 'http://127.0.0.1:8080'
          : 'https://api.wineguard.dev',
    );
    final rawPortal = pick(
      'WINEGUARD_PORTAL_URL',
      _definePortalUrl,
      envName == 'development'
          ? 'http://127.0.0.1:3000'
          : 'https://wineguard.dev',
    );
    final rawGh = pick(
      'WINEGUARD_GITHUB_RELEASES_URL',
      _defineGithubUrl,
      'https://api.github.com/repos/BluwineIntelligence/wineguard/releases/latest',
    );
    final channel = pick('WINEGUARD_UPDATE_CHANNEL', _defineChannel, 'stable');
    final minsRaw = pick('WINEGUARD_UPDATE_INTERVAL_MINUTES', _definePollMinutes, '240');
    final mins = (int.tryParse(minsRaw) ?? 240).clamp(5, 1440);
    final logLvl = pick(
      'WINEGUARD_LOG_LEVEL',
      _defineLogLevel,
      kReleaseMode ? 'warn' : 'info',
    );
    final telemetryRaw = pick('WINEGUARD_TELEMETRY_ENABLED', _defineTelemetry, 'true');
    final scheme = pick('WINEGUARD_DEEPLINK_SCHEME', _defineScheme, 'wineguard');

    return AppEnv(
      environmentName: envName,
      apiBaseUrl: rawApi.replaceAll(RegExp(r'/+$'), ''),
      portalBaseUrl: rawPortal.replaceAll(RegExp(r'/+$'), ''),
      githubReleasesUrl: rawGh,
      updateChannel: channel,
      updatePollInterval: Duration(minutes: mins),
      logLevel: logLvl,
      enableTelemetryMetrics: telemetryRaw.toLowerCase() != 'false',
      enableUpdatePolling: enableUpdatePollingOverride ?? false,
      deepLinkScheme: scheme,
      loadedDotEnvPath: dotEnvPath,
    );
  }

  /// Parses `.env` KEY=VALUE files ignoring comments and optional quotes.
  static Map<String, String> parseDotEnv(String raw) {
    final result = <String, String>{};
    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eqIdx = line.indexOf('=');
      if (eqIdx <= 0) continue;
      final key = line.substring(0, eqIdx).trim();
      var value = line.substring(eqIdx + 1).trim();
      if ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"))) {
        if (value.length >= 2) {
          value = value.substring(1, value.length - 1);
        }
      }
      if (key.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  @override
  List<Object?> get props => <Object?>[
        environmentName,
        apiBaseUrl,
        portalBaseUrl,
        githubReleasesUrl,
        updateChannel,
        updatePollInterval,
        logLevel,
        enableTelemetryMetrics,
        enableUpdatePolling,
        deepLinkScheme,
        loadedDotEnvPath,
      ];
}
