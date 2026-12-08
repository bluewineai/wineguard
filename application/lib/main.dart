import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:window_manager/window_manager.dart';

import 'core/config/app_env.dart';
import 'core/theme/wg_tokens.dart';
import 'data/datasources/cli_process_datasource.dart';
import 'data/datasources/provisioning_datasource.dart';
import 'data/datasources/update_remote_datasource.dart';
import 'data/repositories/provisioning_repository_impl.dart';
import 'data/repositories/update_repository_impl.dart';
import 'data/repositories/wineguard_repository_impl.dart';
import 'domain/entities/wineguard_entities.dart';
import 'domain/repositories/provisioning_repository.dart';
import 'domain/repositories/update_repository.dart';
import 'domain/repositories/wineguard_repository.dart';
import 'domain/usecases/compute_metrics_usecase.dart';
import 'domain/usecases/wineguard_usecases.dart';
import 'presentation/blocs/analytics/analytics_bloc.dart';
import 'presentation/blocs/app_shell/app_shell_bloc.dart';
import 'presentation/blocs/branching/branching_bloc.dart';
import 'presentation/blocs/integrations/integrations_bloc.dart';
import 'presentation/blocs/policy/policy_bloc.dart';
import 'presentation/blocs/provision/provision_bloc.dart';
import 'presentation/blocs/timeline/timeline_bloc.dart';
import 'presentation/blocs/update/update_bloc.dart';
import 'presentation/pages/analytics_page.dart';
import 'presentation/pages/branching_page.dart';
import 'presentation/pages/integrations_page.dart';
import 'presentation/pages/policies_page.dart';
import 'presentation/pages/timeline_page.dart';
import 'presentation/shell/wg_shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final appEnv = AppEnv.load();
  var appVersion = '2.0.0';
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.trim().isNotEmpty) {
      appVersion = info.version.trim();
    }
  } catch (_) {}

  final provisioningDs = ProvisioningDataSource();
  final cliDs = CliProcessDataSource(binaryPath: provisioningDs.installBinaryPath);
  final updateRemoteDs = UpdateRemoteDataSource(
    currentVersion: appVersion,
    appEnv: appEnv,
  );

  final WineguardRepository wineguardRepo =
      WineguardRepositoryImpl(cliDs, appEnv: appEnv);
  final ProvisioningRepository provisioningRepo =
      ProvisioningRepositoryImpl(provisioningDs);
  final UpdateRepository updateRepo = UpdateRepositoryImpl(updateRemoteDs);

  final bootstrapUseCase =
      BootstrapProvisioningUseCase(provisioningRepo, wineguardRepo);

  CliProvisionResultEntity? initialProvision;
  try {
    initialProvision = await bootstrapUseCase();
  } catch (_) {}

  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    void configureWindow() {
      try {
        final currentWindow = WindowManager.instance.getCurrent();
        if (currentWindow != null) {
          currentWindow.title = 'Wineguard';
          currentWindow.contentSize = const Size(1400, 880).toNative();
          currentWindow.minimumSize = const Size(1040, 680).toNative();
          currentWindow.backgroundColor = WgColors.canvas.toNative();
          currentWindow.titleBarStyle = TitleBarStyle.hidden;
          currentWindow.setContentUnderTitleBar(true);
          currentWindow.center();
          currentWindow.show();
          currentWindow.focus();
        }
      } catch (_) {}
    }

    configureWindow();
    WidgetsBinding.instance.addPostFrameCallback((_) => configureWindow());
  }

  runApp(
    WineguardApp(
      appEnv: appEnv,
      wineguardRepository: wineguardRepo,
      provisioningRepository: provisioningRepo,
      updateRepository: updateRepo,
      bootstrapUseCase: bootstrapUseCase,
      initialProvision: initialProvision,
      startupArgs: args,
      enableWindowManager: true,
    ),
  );
}

class WineguardApp extends StatelessWidget {
  const WineguardApp({
    super.key,
    required this.appEnv,
    required this.wineguardRepository,
    required this.provisioningRepository,
    required this.updateRepository,
    required this.bootstrapUseCase,
    this.initialProvision,
    this.startupArgs = const <String>[],
    this.enableWindowManager = true,
    this.enableWatchers = true,
  });

  final AppEnv appEnv;
  final WineguardRepository wineguardRepository;
  final ProvisioningRepository provisioningRepository;
  final UpdateRepository updateRepository;
  final BootstrapProvisioningUseCase bootstrapUseCase;
  final CliProvisionResultEntity? initialProvision;
  final List<String> startupArgs;
  final bool enableWindowManager;
  final bool enableWatchers;

  Widget _buildView(WgSection section) {
    return switch (section) {
      WgSection.analytics => const AnalyticsPage(),
      WgSection.timeline => const TimelinePage(),
      WgSection.branching => const BranchingPage(),
      WgSection.policies => const PoliciesPage(),
      WgSection.agents => const IntegrationsPage(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final manageUpdates = ManageUpdatesUseCase(updateRepository);
    final loadAnalytics = LoadRepoAnalyticsUseCase(
      wineguardRepository,
      const ComputeRepoMetricsUseCase(),
    );

    return MultiRepositoryProvider(
      providers: <RepositoryProvider<dynamic>>[
        RepositoryProvider<AppEnv>.value(value: appEnv),
        RepositoryProvider<WineguardRepository>.value(value: wineguardRepository),
        RepositoryProvider<ProvisioningRepository>.value(
          value: provisioningRepository,
        ),
        RepositoryProvider<UpdateRepository>.value(value: updateRepository),
      ],
      child: MultiBlocProvider(
        providers: <BlocProvider<dynamic>>[
          BlocProvider<ProvisionBloc>(
            create: (_) {
              final bloc = ProvisionBloc(
                bootstrapUseCase,
                initialResult: initialProvision,
              );
              if (initialProvision == null) {
                bloc.add(const ProvisionRequested());
              }
              return bloc;
            },
          ),
          BlocProvider<UpdateBloc>(
            create: (_) {
              final bloc = UpdateBloc(manageUpdates);
              if (appEnv.enableUpdatePolling) {
                bloc.add(const UpdatePollingStarted());
              }
              return bloc;
            },
          ),
          BlocProvider<AppShellBloc>(
            create: (_) => AppShellBloc(
              repository: wineguardRepository,
              provisioningRepository: provisioningRepository,
              appEnv: appEnv,
              enableWatchers: enableWatchers,
            )..add(AppShellStarted(startupArgs: startupArgs)),
          ),
          BlocProvider<AnalyticsBloc>(
            create: (_) => AnalyticsBloc(loadAnalytics),
          ),
          BlocProvider<TimelineBloc>(
            create: (_) => TimelineBloc(wineguardRepository),
          ),
          BlocProvider<BranchingBloc>(
            create: (_) => BranchingBloc(wineguardRepository),
          ),
          BlocProvider<PolicyBloc>(
            create: (_) => PolicyBloc(wineguardRepository),
          ),
          BlocProvider<IntegrationsBloc>(
            create: (_) => IntegrationsBloc(wineguardRepository),
          ),
        ],
        child: WidgetsApp(
          title: 'Wineguard',
          debugShowCheckedModeBanner: false,
          color: WgColors.canvas,
          textStyle: WgText.sans(),
          pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
            return PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (ctx, _, _) => builder(ctx),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
            );
          },
          builder: (context, child) {
            return DefaultTextStyle(
              style: WgText.sans(),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: WineguardShell(
            enableWindowManager: enableWindowManager,
            viewBuilder: _buildView,
          ),
        ),
      ),
    );
  }
}
