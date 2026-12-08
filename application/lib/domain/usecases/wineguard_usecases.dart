import '../entities/wineguard_entities.dart';
import '../repositories/provisioning_repository.dart';
import '../repositories/update_repository.dart';
import '../repositories/wineguard_repository.dart';
import 'compute_metrics_usecase.dart';

/// Bundle returned when loading a repository's combined analytics snapshot.
class RepoAnalyticsBundle {
  const RepoAnalyticsBundle({
    required this.summary,
    required this.steps,
    required this.mcpServers,
    required this.agentHooks,
  });

  final RepoMetricsSummaryEntity summary;
  final List<StepRecordEntity> steps;
  final List<McpServerEntity> mcpServers;
  final Map<String, bool> agentHooks;
}

/// Coordinates initial provisioning.
class BootstrapProvisioningUseCase {
  const BootstrapProvisioningUseCase(
    this._provisioningRepository,
    this._wineguardRepository,
  );

  final ProvisioningRepository _provisioningRepository;
  final WineguardRepository _wineguardRepository;

  Future<CliProvisionResultEntity> call() async {
    final result = await _provisioningRepository.ensureProvisioned();
    _wineguardRepository.updateBinaryPath(result.binaryPath);
    return result;
  }
}

/// Loads full repository analytics metrics for the Analytics view and badges.
class LoadRepoAnalyticsUseCase {
  const LoadRepoAnalyticsUseCase(
    this._repository,
    this._computeMetrics,
  );

  final WineguardRepository _repository;
  final ComputeRepoMetricsUseCase _computeMetrics;

  Future<RepoAnalyticsBundle> call(
    String repoPath, {
    int ruleCountFallback = 0,
  }) async {
    final results = await Future.wait(<Future<dynamic>>[
      _repository.getSteps(repoPath, limit: 250),
      _repository.listMcpServers(repoPath),
      _repository.detectAgentIntegrations(repoPath),
      _repository.getStatus(repoPath),
    ]);

    final steps = results[0] as List<StepRecordEntity>;
    final mcpServers = results[1] as List<McpServerEntity>;
    final hooks = results[2] as Map<String, bool>;
    final status = results[3] as RepoStatusEntity?;

    final summary = _computeMetrics(
      steps: steps,
      mcpServers: mcpServers,
      activeRuleCount: status?.ruleCount ?? ruleCountFallback,
    );

    return RepoAnalyticsBundle(
      summary: summary,
      steps: steps,
      mcpServers: mcpServers,
      agentHooks: hooks,
    );
  }
}

/// Checks & stages release updates or triggers restart-and-swap.
class ManageUpdatesUseCase {
  const ManageUpdatesUseCase(this._updateRepository);

  final UpdateRepository _updateRepository;

  Stream<UpdateStateEntity> watchState() => _updateRepository.watchState();
  UpdateStateEntity get currentState => _updateRepository.currentState;
  void startPolling() => _updateRepository.startPolling();
  void stopPolling() => _updateRepository.stopPolling();
  Future<UpdateStateEntity> checkNow() => _updateRepository.checkForUpdates();
  Future<void> applyAndRestart() => _updateRepository.applyUpdateAndRestart();
}
