import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/repositories/wineguard_repository.dart';

sealed class PolicyEvent extends Equatable {
  const PolicyEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class PolicyLoadRequested extends PolicyEvent {
  const PolicyLoadRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class PolicySaveAndValidateRequested extends PolicyEvent {
  const PolicySaveAndValidateRequested(this.repoPath, this.rawYaml);
  final String repoPath;
  final String rawYaml;
  @override
  List<Object?> get props => <Object?>[repoPath, rawYaml];
}

final class PolicyTestSimulated extends PolicyEvent {
  const PolicyTestSimulated(
    this.repoPath, {
    required this.filePath,
    required this.tool,
    this.command = '',
  });
  final String repoPath;
  final String filePath;
  final String tool;
  final String command;
  @override
  List<Object?> get props => <Object?>[repoPath, filePath, tool, command];
}

final class PolicyTimeoutSaved extends PolicyEvent {
  const PolicyTimeoutSaved(this.repoPath, this.confirmTimeout, this.onTimeout);
  final String repoPath;
  final String confirmTimeout;
  final String onTimeout;
  @override
  List<Object?> get props => <Object?>[repoPath, confirmTimeout, onTimeout];
}

final class PolicyAliasAdded extends PolicyEvent {
  const PolicyAliasAdded(this.repoPath, this.name, this.expansion);
  final String repoPath;
  final String name;
  final String expansion;
  @override
  List<Object?> get props => <Object?>[repoPath, name, expansion];
}

final class PolicyAliasDeleted extends PolicyEvent {
  const PolicyAliasDeleted(this.repoPath, this.name);
  final String repoPath;
  final String name;
  @override
  List<Object?> get props => <Object?>[repoPath, name];
}

final class PolicyModeToggled extends PolicyEvent {
  const PolicyModeToggled(this.repoPath, this.mode);
  final String repoPath;
  final String mode;
  @override
  List<Object?> get props => <Object?>[repoPath, mode];
}

class PolicyState extends Equatable {
  const PolicyState({
    this.config,
    required this.validateOutput,
    required this.validateOk,
    required this.testOutput,
    required this.testOk,
    this.toastMessage,
    this.toastIsError = false,
  });

  factory PolicyState.initial() => const PolicyState(
        validateOutput: '',
        validateOk: true,
        testOutput: '',
        testOk: true,
      );

  final PolicyConfigEntity? config;
  final String validateOutput;
  final bool validateOk;
  final String testOutput;
  final bool testOk;
  final String? toastMessage;
  final bool toastIsError;

  PolicyState copyWith({
    PolicyConfigEntity? config,
    String? validateOutput,
    bool? validateOk,
    String? testOutput,
    bool? testOk,
    String? toastMessage,
    bool toastIsError = false,
    bool clearToast = false,
  }) {
    return PolicyState(
      config: config ?? this.config,
      validateOutput: validateOutput ?? this.validateOutput,
      validateOk: validateOk ?? this.validateOk,
      testOutput: testOutput ?? this.testOutput,
      testOk: testOk ?? this.testOk,
      toastMessage: clearToast ? null : (toastMessage ?? this.toastMessage),
      toastIsError: toastIsError,
    );
  }

  @override
  List<Object?> get props => <Object?>[
        config,
        validateOutput,
        validateOk,
        testOutput,
        testOk,
        toastMessage,
        toastIsError,
      ];
}

class PolicyBloc extends Bloc<PolicyEvent, PolicyState> {
  PolicyBloc(this._repo) : super(PolicyState.initial()) {
    on<PolicyLoadRequested>(_onLoad);
    on<PolicySaveAndValidateRequested>(_onSaveAndValidate);
    on<PolicyTestSimulated>(_onTest);
    on<PolicyTimeoutSaved>(_onTimeoutSaved);
    on<PolicyAliasAdded>(_onAliasAdded);
    on<PolicyAliasDeleted>(_onAliasDeleted);
    on<PolicyModeToggled>(_onModeToggled);
  }

  final WineguardRepository _repo;

  Future<void> _onLoad(
    PolicyLoadRequested event,
    Emitter<PolicyState> emit,
  ) async {
    if (event.repoPath.isEmpty) return;
    try {
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      final validateRes = await _repo.validatePolicy(event.repoPath);
      final validateOut = validateRes.stdout.trim().isNotEmpty
          ? validateRes.stdout.trim()
          : validateRes.stderr.trim();
      emit(
        state.copyWith(
          config: cfg,
          validateOk: validateRes.ok,
          validateOutput: validateOut,
          clearToast: true,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }

  Future<void> _onSaveAndValidate(
    PolicySaveAndValidateRequested event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      await _repo.saveRawPolicyYaml(event.repoPath, event.rawYaml);
      final res = await _repo.validatePolicy(event.repoPath);
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      final out = res.stdout.trim().isNotEmpty
          ? res.stdout.trim()
          : res.stderr.trim();
      emit(
        state.copyWith(
          config: cfg,
          validateOk: res.ok,
          validateOutput: out,
          toastMessage: res.ok
              ? 'Saved and validated wineguard.yaml'
              : 'Policy validation failed',
          toastIsError: !res.ok,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }

  Future<void> _onTest(
    PolicyTestSimulated event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      final res = await _repo.testPolicyRule(
        event.repoPath,
        filePath: event.filePath,
        tool: event.tool,
        command: event.command,
      );
      emit(
        state.copyWith(
          testOk: res.ok,
          testOutput: res.stdout.trim().isNotEmpty
              ? res.stdout.trim()
              : res.stderr.trim(),
          clearToast: true,
        ),
      );
    } catch (e) {
      emit(state.copyWith(testOk: false, testOutput: '$e', clearToast: true));
    }
  }

  Future<void> _onTimeoutSaved(
    PolicyTimeoutSaved event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      await _repo.setConfigValue(
        event.repoPath,
        'confirm_timeout',
        event.confirmTimeout,
      );
      await _repo.setConfigValue(event.repoPath, 'on_timeout', event.onTimeout);
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      emit(
        state.copyWith(
          config: cfg,
          toastMessage: 'Updated timeout policy',
          toastIsError: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }

  Future<void> _onAliasAdded(
    PolicyAliasAdded event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      await _repo.setAlias(event.repoPath, event.name, event.expansion);
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      emit(
        state.copyWith(
          config: cfg,
          toastMessage: 'Saved alias ${event.name}',
          toastIsError: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }

  Future<void> _onAliasDeleted(
    PolicyAliasDeleted event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      await _repo.deleteAlias(event.repoPath, event.name);
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      emit(
        state.copyWith(
          config: cfg,
          toastMessage: 'Removed alias ${event.name}',
          toastIsError: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }

  Future<void> _onModeToggled(
    PolicyModeToggled event,
    Emitter<PolicyState> emit,
  ) async {
    try {
      await _repo.setMode(event.repoPath, event.mode);
      final cfg = await _repo.loadPolicyConfig(event.repoPath);
      emit(
        state.copyWith(
          config: cfg,
          toastMessage: 'Mode set to ${event.mode.toUpperCase()}',
          toastIsError: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(toastMessage: '$e', toastIsError: true));
    }
  }
}
