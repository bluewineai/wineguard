import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wineguard/core/config/app_env.dart';
import 'package:wineguard/core/theme/wg_tokens.dart';
import 'package:wineguard/data/datasources/cli_process_datasource.dart';
import 'package:wineguard/data/datasources/provisioning_datasource.dart';
import 'package:wineguard/data/datasources/update_remote_datasource.dart';
import 'package:wineguard/data/repositories/provisioning_repository_impl.dart';
import 'package:wineguard/data/repositories/update_repository_impl.dart';
import 'package:wineguard/data/repositories/wineguard_repository_impl.dart';
import 'package:wineguard/domain/entities/wineguard_entities.dart';
import 'package:wineguard/domain/repositories/wineguard_repository.dart';
import 'package:wineguard/domain/usecases/wineguard_usecases.dart';
import 'package:wineguard/main.dart';
import 'package:wineguard/presentation/shell/wg_title_bar.dart';
import 'package:wineguard/presentation/widgets/wg_badge.dart';
import 'package:wineguard/presentation/widgets/wg_button.dart';
import 'package:wineguard/presentation/widgets/wg_diff_viewer.dart';
import 'package:wineguard/presentation/widgets/wg_panel.dart';

void main() {
  test('zero package:flutter/material.dart imports exist across lib/ and test/', () {
    final materialImport = RegExp(
      r'''^\s*import\s+['"]package:flutter/material\.dart['"]''',
      multiLine: true,
    );
    for (final dirName in const <String>['lib', 'test']) {
      final dir = Directory(dirName);
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File && p.extension(entity.path) == '.dart') {
          final content = entity.readAsStringSync();
          expect(
            materialImport.hasMatch(content),
            isFalse,
            reason: '${entity.path} must not import Material',
          );
        }
      }
    }
  });

  testWidgets('renders Obsidian UI primitives inside WidgetsApp with zero Material', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      WidgetsApp(
        color: WgColors.canvas,
        pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
          return PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (ctx, _, _) => builder(ctx),
          );
        },
        home: Container(
          color: WgColors.canvas,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              WgPanel(
                child: Row(
                  children: <Widget>[
                    WgBadge.decision('ALLOWED'),
                    const SizedBox(width: 8),
                    WgBadge.decision('BLOCKED'),
                    const SizedBox(width: 8),
                    WgButton(
                      label: 'Execute Action',
                      variant: WgButtonVariant.primary,
                      onPressed: () => tapped = true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const WgDiffViewer(
                rawDiff: '''
diff --git a/main.go b/main.go
--- a/main.go
+++ b/main.go
@@ -1,2 +1,2 @@
-oldLine()
+newLine()
''',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('ALLOWED'), findsOneWidget);
    expect(find.text('BLOCKED'), findsOneWidget);
    expect(find.text('main.go'), findsOneWidget);
    await tester.tap(find.text('Execute Action'));
    expect(tapped, isTrue);
  });

  testWidgets('WgUpdatePill displays Restart to Update (vX.Y.Z) with changelog modal', (tester) async {
    var applied = false;
    const readyState = UpdateStateEntity(
      stage: UpdateStage.readyToRestart,
      currentVersion: '2.0.0',
      stagedPayloadPath: '/tmp/wineguard-2.4.0.zip',
      availableRelease: ReleaseManifestEntity(
        version: '2.4.0',
        publishedAt: '2026-12-03',
        changelog: '- Added offline AST fallback',
        platforms: <String, ReleaseArtifactEntity>{},
      ),
    );

    await tester.pumpWidget(
      WidgetsApp(
        color: WgColors.canvas,
        pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
          return PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (ctx, _, _) => builder(ctx),
          );
        },
        home: Center(
          child: WgUpdatePill(
            state: readyState,
            onCheckNow: () {},
            onRestartToUpdate: () => applied = true,
          ),
        ),
      ),
    );

    expect(find.text('Restart to Update (v2.4.0)'), findsOneWidget);
    await tester.tap(find.text('Restart to Update (v2.4.0)'));
    await tester.pumpAndSettle();

    expect(find.text('Update Ready — v2.4.0'), findsOneWidget);
    await tester.tap(find.text('Restart & Install v2.4.0'));
    await tester.pumpAndSettle();
    expect(applied, isTrue);
  });

  testWidgets(
    'WineguardApp renders Obsidian shell and navigates across all views',
    timeout: const Timeout(Duration(seconds: 15)),
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const deepLinkChannel = MethodChannel('ai.bluwine.wineguard/deeplink');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(deepLinkChannel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(deepLinkChannel, null);
      });

      final tempHome = Directory.systemTemp.createTempSync('wg_widget_test_');
      addTearDown(() {
        if (tempHome.existsSync()) {
          tempHome.deleteSync(recursive: true);
        }
      });

    final appEnv = AppEnv.load(
      environmentOverride: <String, String>{'HOME': tempHome.path},
      enableUpdatePollingOverride: false,
    );
    final cliDs = CliProcessDataSource(
      binaryPath: '/tmp/wineguard',
      environment: <String, String>{'HOME': tempHome.path},
      processRunner: (exe, args, {workingDirectory, stdinInput, environment}) async =>
          const ExecCommandResult(
        exitCode: 0,
        stdout: '[]',
        stderr: '',
      ),
    );
    final wineguardRepo = WineguardRepositoryImpl(cliDs, appEnv: appEnv);
    final provisioningDs = ProvisioningDataSource(
      environment: <String, String>{'HOME': tempHome.path},
      commandRunner: (_, _) async => const ProvisionCommandResult(
        exitCode: 0,
        stdout: 'wineguard version 2.0.0\n',
        stderr: '',
      ),
    );
    final provisioningRepo = ProvisioningRepositoryImpl(provisioningDs);
    final updateDs = UpdateRemoteDataSource(
      currentVersion: '2.0.0',
      appEnv: appEnv,
      environment: <String, String>{'HOME': tempHome.path},
    );
    final updateRepo = UpdateRepositoryImpl(updateDs);
    final bootstrap = BootstrapProvisioningUseCase(provisioningRepo, wineguardRepo);

    await tester.pumpWidget(
      WineguardApp(
        appEnv: appEnv,
        wineguardRepository: wineguardRepo,
        provisioningRepository: provisioningRepo,
        updateRepository: updateRepo,
        bootstrapUseCase: bootstrap,
        initialProvision: const CliProvisionResultEntity(
          binaryPath: '/tmp/wineguard',
          sourcePath: '/tmp/wineguard',
          updated: false,
          usingDevelopmentFallback: true,
          pathConfigured: true,
          symlinkCreated: false,
          cliVersion: 'wineguard 2.0.0',
          warnings: <String>[],
        ),
        enableWindowManager: false,
        enableWatchers: false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Wineguard'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Branches & Bisect'), findsOneWidget);
    expect(find.text('Policy Studio'), findsOneWidget);
    expect(find.text('Agents & MCP'), findsOneWidget);
    expect(find.text('Diagnostics'), findsNothing);
    expect(find.text('OFFLINE'), findsNothing);
    expect(find.text('Metrics'), findsOneWidget);

    for (final navLabel in const <String>[
      'Branches & Bisect',
      'Policy Studio',
      'Agents & MCP',
      'Metrics',
    ]) {
      await tester.tap(find.text(navLabel));
      await tester.pump();
    }

    wineguardRepo.dispose();
    updateRepo.dispose();
  });

  testWidgets('WineguardShell displays live Guardrail Escalation modal and dispatches approve', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const deepLinkChannel = MethodChannel('ai.bluwine.wineguard/deeplink');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deepLinkChannel, (_) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(deepLinkChannel, null);
    });

    final tempHome = Directory.systemTemp.createTempSync('wg_esc_widget_');
    addTearDown(() {
      if (tempHome.existsSync()) {
        tempHome.deleteSync(recursive: true);
      }
    });

    final pendingFile = File(p.join(tempHome.path, '.wineguard', 'pending_escalation.json'));
    pendingFile.parent.createSync(recursive: true);
    pendingFile.writeAsStringSync('''
{
  "id": "esc-1",
  "repo_root": "/tmp/sample-repo",
  "agent": "codex",
  "tool": "write_file",
  "target": "deploy.sh",
  "rule_id": "confirm-deploy",
  "message": "Confirm deploy script edit",
  "timeout_sec": 45
}
''');

    final appEnv = AppEnv.load(
      environmentOverride: <String, String>{'HOME': tempHome.path},
      enableUpdatePollingOverride: false,
    );
    final recordedCalls = <List<String>>[];
    final escCliDs = CliProcessDataSource(
      binaryPath: '/tmp/wineguard',
      environment: <String, String>{'HOME': tempHome.path},
      processRunner: (exe, args, {workingDirectory, stdinInput, environment}) async {
        recordedCalls.add(args);
        return const ExecCommandResult(exitCode: 0, stdout: '[]', stderr: '');
      },
    );
    final escRepo = WineguardRepositoryImpl(escCliDs, appEnv: appEnv);
    final provisioningDs = ProvisioningDataSource(
      environment: <String, String>{'HOME': tempHome.path},
      commandRunner: (_, _) async => const ProvisionCommandResult(
        exitCode: 0,
        stdout: 'wineguard version 2.0.0\n',
        stderr: '',
      ),
    );
    final provisioningRepo = ProvisioningRepositoryImpl(provisioningDs);
    final updateDs = UpdateRemoteDataSource(
      currentVersion: '2.0.0',
      appEnv: appEnv,
      environment: <String, String>{'HOME': tempHome.path},
    );
    final updateRepo = UpdateRepositoryImpl(updateDs);

    await tester.pumpWidget(
      WineguardApp(
        appEnv: appEnv,
        wineguardRepository: escRepo,
        provisioningRepository: provisioningRepo,
        updateRepository: updateRepo,
        bootstrapUseCase: BootstrapProvisioningUseCase(provisioningRepo, escRepo),
        initialProvision: const CliProvisionResultEntity(
          binaryPath: '/tmp/wineguard',
          sourcePath: '/tmp/wineguard',
          updated: false,
          usingDevelopmentFallback: true,
          pathConfigured: true,
          symlinkCreated: false,
          cliVersion: 'wineguard 2.0.0',
          warnings: <String>[],
        ),
        enableWindowManager: false,
        enableWatchers: false,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pump();

    expect(find.text('Agent Action Held — Approval Required'), findsOneWidget);
    expect(find.text('Allow Once'), findsOneWidget);
    expect(find.text('Deny Action'), findsOneWidget);
    await tester.tap(find.text('Allow Once'));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pump();
    expect(recordedCalls.any((a) => a.contains('approve')), isTrue);
    await tester.pump(const Duration(seconds: 5));

    escRepo.dispose();
    updateRepo.dispose();
  });
}
