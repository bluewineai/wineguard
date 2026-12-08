import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../core/config/app_env.dart';
import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/repositories/provisioning_repository.dart';
import '../../../domain/repositories/wineguard_repository.dart';

enum WgSection {
  analytics('Analytics', 'analytics'),
  timeline('Timeline', 'timeline'),
  branching('Branching', 'branching'),
  policies('Policies', 'policies'),
  agents('Agents & MCP', 'agents');

  const WgSection(this.title, this.routeKey);
  final String title;
  final String routeKey;
}

class WgToast extends Equatable {
  const WgToast({
    required this.id,
    required this.message,
    this.isError = false,
  });

  final int id;
  final String message;
  final bool isError;

  @override
  List<Object?> get props => <Object?>[id, message, isError];
}

sealed class AppShellEvent extends Equatable {
  const AppShellEvent();

  @override
  List<Object?> get props => const <Object?>[];
}

final class AppShellStarted extends AppShellEvent {
  const AppShellStarted({this.startupArgs = const <String>[]});
  final List<String> startupArgs;

  @override
  List<Object?> get props => <Object?>[startupArgs];
}

final class SectionSelected extends AppShellEvent {
  const SectionSelected(this.section);
  final WgSection section;

  @override
  List<Object?> get props => <Object?>[section];
}

final class RailToggled extends AppShellEvent {
  const RailToggled();
}

final class ActiveRepoSelected extends AppShellEvent {
  const ActiveRepoSelected(this.repoPath);
  final String? repoPath;

  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class RuntimeModeChanged extends AppShellEvent {
  const RuntimeModeChanged(this.mode);
  final String mode;

  @override
  List<Object?> get props => <Object?>[mode];
}

final class DaemonStartRequested extends AppShellEvent {
  const DaemonStartRequested();
}

final class RefreshRequested extends AppShellEvent {
  const RefreshRequested();
}

final class RepoInitRequested extends AppShellEvent {
  const RepoInitRequested({
    required this.folderPath,
    this.offline = false,
  });

  final String folderPath;
  final bool offline;

  @override
  List<Object?> get props => <Object?>[folderPath, offline];
}

final class EscalationDecisionSubmitted extends AppShellEvent {
  const EscalationDecisionSubmitted(this.approved);
  final bool approved;

  @override
  List<Object?> get props => <Object?>[approved];
}

final class _EscalationPollTick extends AppShellEvent {
  const _EscalationPollTick();
}

final class DeepLinkReceived extends AppShellEvent {
  const DeepLinkReceived(this.rawUri);
  final String rawUri;

  @override
  List<Object?> get props => <Object?>[rawUri];
}

final class ToastShown extends AppShellEvent {
  const ToastShown(this.message, {this.isError = false});
  final String message;
  final bool isError;

  @override
  List<Object?> get props => <Object?>[message, isError];
}

final class ToastDismissed extends AppShellEvent {
  const ToastDismissed(this.id);
  final int id;

  @override
  List<Object?> get props => <Object?>[id];
}

class AppShellState extends Equatable {
  const AppShellState({
    required this.activeSection,
    required this.railCollapsed,
    required this.repos,
    required this.activeRepoPath,
    required this.repoStatus,
    required this.daemonAlive,
    required this.hasConflict,
    required this.inBisect,
    required this.refreshSequence,
    required this.toasts,
    this.pendingEscalation,
  });

  factory AppShellState.initial() => const AppShellState(
        activeSection: WgSection.timeline,
        railCollapsed: false,
        repos: <RepoEntryEntity>[],
        activeRepoPath: null,
        repoStatus: null,
        daemonAlive: false,
        hasConflict: false,
        inBisect: false,
        refreshSequence: 0,
        toasts: <WgToast>[],
        pendingEscalation: null,
      );

  final WgSection activeSection;
  final bool railCollapsed;
  final List<RepoEntryEntity> repos;
  final String? activeRepoPath;
  final RepoStatusEntity? repoStatus;
  final bool daemonAlive;
  final bool hasConflict;
  final bool inBisect;
  final int refreshSequence;
  final List<WgToast> toasts;
  final PendingEscalationEntity? pendingEscalation;

  AppShellState copyWith({
    WgSection? activeSection,
    bool? railCollapsed,
    List<RepoEntryEntity>? repos,
    String? activeRepoPath,
    bool clearActiveRepo = false,
    RepoStatusEntity? repoStatus,
    bool clearRepoStatus = false,
    bool? daemonAlive,
    bool? hasConflict,
    bool? inBisect,
    int? refreshSequence,
    List<WgToast>? toasts,
    PendingEscalationEntity? pendingEscalation,
    bool clearPendingEscalation = false,
  }) {
    return AppShellState(
      activeSection: activeSection ?? this.activeSection,
      railCollapsed: railCollapsed ?? this.railCollapsed,
      repos: repos ?? this.repos,
      activeRepoPath:
          clearActiveRepo ? null : (activeRepoPath ?? this.activeRepoPath),
      repoStatus: clearRepoStatus ? null : (repoStatus ?? this.repoStatus),
      daemonAlive: daemonAlive ?? this.daemonAlive,
      hasConflict: hasConflict ?? this.hasConflict,
      inBisect: inBisect ?? this.inBisect,
      refreshSequence: refreshSequence ?? this.refreshSequence,
      toasts: toasts ?? this.toasts,
      pendingEscalation: clearPendingEscalation
          ? null
          : (pendingEscalation ?? this.pendingEscalation),
    );
  }

  @override
  List<Object?> get props => <Object?>[
        activeSection,
        railCollapsed,
        repos,
        activeRepoPath,
        repoStatus,
        daemonAlive,
        hasConflict,
        inBisect,
        refreshSequence,
        toasts,
        pendingEscalation,
      ];
}

/// Root shell BLoC coordinating workspace navigation, live watchers, CLI mode,
/// deep links (`wineguard://`), and user feedback toasts.
class AppShellBloc extends Bloc<AppShellEvent, AppShellState> {
  AppShellBloc({
    required WineguardRepository repository,
    required ProvisioningRepository provisioningRepository,
    required AppEnv appEnv,
    bool enableWatchers = true,
  })  : _repo = repository,
        _provisioningRepo = provisioningRepository,
        _enableWatchers = enableWatchers,
        super(AppShellState.initial()) {
    on<AppShellStarted>(_onStarted);
    on<SectionSelected>((e, emit) => emit(state.copyWith(activeSection: e.section)));
    on<RailToggled>(
      (e, emit) => emit(state.copyWith(railCollapsed: !state.railCollapsed)),
    );
    on<ActiveRepoSelected>(_onActiveRepoSelected);
    on<RuntimeModeChanged>(_onRuntimeModeChanged);
    on<DaemonStartRequested>(_onDaemonStartRequested);
    on<RefreshRequested>(_onRefreshRequested);
    on<RepoInitRequested>(_onRepoInitRequested);
    on<EscalationDecisionSubmitted>(_onEscalationDecision);
    on<_EscalationPollTick>(_onEscalationPollTick);
    on<DeepLinkReceived>(_onDeepLinkReceived);
    on<ToastShown>(_onToastShown);
    on<ToastDismissed>(_onToastDismissed);
  }

  final WineguardRepository _repo;
  final ProvisioningRepository _provisioningRepo;
  final bool _enableWatchers;

  StreamSubscription<void>? _fsWatchSub;
  StreamSubscription<String>? _deepLinkSub;
  Timer? _escalationPollTimer;
  int _toastCounter = 0;

  Future<void> _onStarted(
    AppShellStarted event,
    Emitter<AppShellState> emit,
  ) async {
    await _reloadContext(emit);

    if (_enableWatchers) {
      _fsWatchSub?.cancel();
      _fsWatchSub = _repo
          .watchStateChanges(activeRepoPath: state.activeRepoPath)
          .listen((_) {
        if (!isClosed) add(const RefreshRequested());
      });

      _deepLinkSub?.cancel();
      _deepLinkSub = _provisioningRepo.watchIncomingDeepLinks().listen((uri) {
        if (!isClosed) add(DeepLinkReceived(uri));
      });

      _escalationPollTimer?.cancel();
      _escalationPollTimer = Timer.periodic(
        const Duration(milliseconds: 350),
        (_) {
          if (!isClosed) add(const _EscalationPollTick());
        },
      );
    }

    final initialLink =
        await _provisioningRepo.consumeInitialDeepLink(event.startupArgs);
    if (initialLink != null && !isClosed) {
      add(DeepLinkReceived(initialLink));
    }
  }

  Future<void> _onActiveRepoSelected(
    ActiveRepoSelected event,
    Emitter<AppShellState> emit,
  ) async {
    _repo.updateWatchedRepo(event.repoPath);
    emit(state.copyWith(activeRepoPath: event.repoPath));
    await _reloadContext(emit, overrideRepo: event.repoPath);
  }

  Future<void> _onRuntimeModeChanged(
    RuntimeModeChanged event,
    Emitter<AppShellState> emit,
  ) async {
    final repo = state.activeRepoPath;
    if (repo == null || repo.isEmpty) {
      add(const ToastShown('Select or initialize a repository first', isError: true));
      return;
    }
    try {
      await _repo.setMode(repo, event.mode);
      await _reloadContext(emit);
      add(ToastShown('Mode updated to ${event.mode.toUpperCase()}'));
    } catch (e) {
      add(ToastShown('$e', isError: true));
    }
  }

  Future<void> _onDaemonStartRequested(
    DaemonStartRequested event,
    Emitter<AppShellState> emit,
  ) async {
    final repo = state.activeRepoPath;
    if (repo == null || repo.isEmpty) {
      add(const ToastShown('Select or initialize a repository first', isError: true));
      return;
    }
    try {
      await _repo.startDaemon(repo);
      await _reloadContext(emit);
      add(const ToastShown('Started Wineguard background daemon'));
    } catch (e) {
      add(ToastShown('$e', isError: true));
    }
  }

  Future<void> _onRefreshRequested(
    RefreshRequested event,
    Emitter<AppShellState> emit,
  ) async {
    await _reloadContext(emit);
  }

  Future<void> _onRepoInitRequested(
    RepoInitRequested event,
    Emitter<AppShellState> emit,
  ) async {
    try {
      await _repo.initRepo(
        event.folderPath,
        offline: event.offline,
      );
      _repo.updateWatchedRepo(event.folderPath);
      await _reloadContext(emit, overrideRepo: event.folderPath);
      add(ToastShown('Initialized ${event.folderPath}'));
    } catch (e) {
      add(ToastShown('$e', isError: true));
    }
  }

  Future<void> _onEscalationPollTick(
    _EscalationPollTick event,
    Emitter<AppShellState> emit,
  ) async {
    final pending = await _repo.readPendingEscalation();
    if (pending != state.pendingEscalation) {
      emit(
        state.copyWith(
          pendingEscalation: pending,
          clearPendingEscalation: pending == null,
        ),
      );
    }
  }

  Future<void> _onEscalationDecision(
    EscalationDecisionSubmitted event,
    Emitter<AppShellState> emit,
  ) async {
    final repo = state.pendingEscalation?.repoRoot.isNotEmpty == true
        ? state.pendingEscalation!.repoRoot
        : (state.activeRepoPath ?? '');
    try {
      if (event.approved) {
        await _repo.approvePendingConfirmation(repo);
        add(const ToastShown('Approved guarded agent action'));
      } else {
        await _repo.denyPendingConfirmation(repo);
        add(const ToastShown('Denied guarded agent action'));
      }
    } catch (e) {
      add(ToastShown('$e', isError: true));
    } finally {
      emit(state.copyWith(clearPendingEscalation: true));
      await _reloadContext(emit);
    }
  }

  Future<void> _onDeepLinkReceived(
    DeepLinkReceived event,
    Emitter<AppShellState> emit,
  ) async {}

  void _onToastShown(ToastShown event, Emitter<AppShellState> emit) {
    final id = ++_toastCounter;
    emit(
      state.copyWith(
        toasts: <WgToast>[
          ...state.toasts,
          WgToast(id: id, message: event.message, isError: event.isError),
        ],
      ),
    );
    Timer(const Duration(seconds: 4), () {
      if (!isClosed) add(ToastDismissed(id));
    });
  }

  void _onToastDismissed(ToastDismissed event, Emitter<AppShellState> emit) {
    emit(
      state.copyWith(
        toasts: state.toasts
            .where((t) => t.id != event.id)
            .toList(growable: false),
      ),
    );
  }

  Future<void> _reloadContext(
    Emitter<AppShellState> emit, {
    String? overrideRepo,
  }) async {
    final repos = await _repo.listRegisteredRepos();
    final pending = await _repo.readPendingEscalation();

    var selectedRepo = overrideRepo ?? state.activeRepoPath;
    final hasValidSelection = selectedRepo != null &&
        selectedRepo.isNotEmpty &&
        repos.any((r) => r.absPath == selectedRepo);
    if (!hasValidSelection) {
      selectedRepo = repos.isNotEmpty ? repos.first.absPath : null;
      _repo.updateWatchedRepo(selectedRepo);
    }

    RepoStatusEntity? status;
    ConflictStateEntity? conflict;
    BisectStateEntity? bisect;
    if (selectedRepo != null && selectedRepo.isNotEmpty) {
      try {
        final list = await Future.wait(<Future<dynamic>>[
          _repo.getStatus(selectedRepo),
          _repo.readConflictState(selectedRepo),
          _repo.readBisectState(selectedRepo),
        ]);
        status = list[0] as RepoStatusEntity?;
        conflict = list[1] as ConflictStateEntity?;
        bisect = list[2] as BisectStateEntity?;
      } catch (_) {
        // Keep UI responsive even if an individual repo status check fails.
      }
    }

    var daemonAlive = status?.watcherActive ?? false;
    if (!daemonAlive) {
      try {
        daemonAlive = await _repo.isDaemonSocketAlive();
      } catch (_) {}
    }

    emit(
      state.copyWith(
        repos: repos,
        activeRepoPath: selectedRepo,
        clearActiveRepo: selectedRepo == null,
        repoStatus: status,
        clearRepoStatus: status == null,
        daemonAlive: daemonAlive,
        hasConflict: (status?.hasConflict ?? false) || conflict != null,
        inBisect: (status?.inBisect ?? false) || (bisect?.active ?? false),
        pendingEscalation: pending,
        clearPendingEscalation: pending == null,
        refreshSequence: state.refreshSequence + 1,
      ),
    );
  }

  @override
  Future<void> close() async {
    _escalationPollTimer?.cancel();
    await _fsWatchSub?.cancel();
    await _deepLinkSub?.cancel();
    return super.close();
  }
}
