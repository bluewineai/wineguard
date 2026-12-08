import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/repositories/wineguard_repository.dart';

sealed class IntegrationsEvent extends Equatable {
  const IntegrationsEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class IntegrationsLoadRequested extends IntegrationsEvent {
  const IntegrationsLoadRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class IntegrationsRepairHooksRequested extends IntegrationsEvent {
  const IntegrationsRepairHooksRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class McpVerifyRequested extends IntegrationsEvent {
  const McpVerifyRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class McpUnlockRequested extends IntegrationsEvent {
  const McpUnlockRequested(this.repoPath, {this.serverKey});
  final String repoPath;
  final String? serverKey;
  @override
  List<Object?> get props => <Object?>[repoPath, serverKey];
}

final class HookTestRequested extends IntegrationsEvent {
  const HookTestRequested(
    this.repoPath,
    this.agent, {
    this.stdinJson =
        '{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":".env"}}',
  });
  final String repoPath;
  final String agent;
  final String stdinJson;
  @override
  List<Object?> get props => <Object?>[repoPath, agent, stdinJson];
}

final class SupervisedRunStarted extends IntegrationsEvent {
  const SupervisedRunStarted(this.repoPath, this.command);
  final String repoPath;
  final String command;
  @override
  List<Object?> get props => <Object?>[repoPath, command];
}

final class SupervisedRunStopped extends IntegrationsEvent {
  const SupervisedRunStopped();
}

final class _SupervisedOutputReceived extends IntegrationsEvent {
  const _SupervisedOutputReceived(this.line);
  final String line;
  @override
  List<Object?> get props => <Object?>[line];
}

final class _SupervisedRunExited extends IntegrationsEvent {
  const _SupervisedRunExited(this.exitCode);
  final int exitCode;
  @override
  List<Object?> get props => <Object?>[exitCode];
}

class IntegrationsState extends Equatable {
  const IntegrationsState({
    required this.agentHooks,
    required this.mcpServers,
    required this.mcpVerifyOutput,
    this.hookOutput = '',
    this.hookExitCode,
    this.supervisedRunning = false,
    this.supervisedCommand = '',
    this.supervisedLogs = const <String>[],
    this.supervisedExitCode,
  });

  factory IntegrationsState.initial() => const IntegrationsState(
        agentHooks: <String, bool>{},
        mcpServers: <McpServerEntity>[],
        mcpVerifyOutput: '',
      );

  final Map<String, bool> agentHooks;
  final List<McpServerEntity> mcpServers;
  final String mcpVerifyOutput;
  final String hookOutput;
  final int? hookExitCode;
  final bool supervisedRunning;
  final String supervisedCommand;
  final List<String> supervisedLogs;
  final int? supervisedExitCode;

  IntegrationsState copyWith({
    Map<String, bool>? agentHooks,
    List<McpServerEntity>? mcpServers,
    String? mcpVerifyOutput,
    String? hookOutput,
    int? hookExitCode,
    bool? supervisedRunning,
    String? supervisedCommand,
    List<String>? supervisedLogs,
    int? supervisedExitCode,
    bool clearSupervisedExitCode = false,
  }) {
    return IntegrationsState(
      agentHooks: agentHooks ?? this.agentHooks,
      mcpServers: mcpServers ?? this.mcpServers,
      mcpVerifyOutput: mcpVerifyOutput ?? this.mcpVerifyOutput,
      hookOutput: hookOutput ?? this.hookOutput,
      hookExitCode: hookExitCode ?? this.hookExitCode,
      supervisedRunning: supervisedRunning ?? this.supervisedRunning,
      supervisedCommand: supervisedCommand ?? this.supervisedCommand,
      supervisedLogs: supervisedLogs ?? this.supervisedLogs,
      supervisedExitCode: clearSupervisedExitCode
          ? null
          : (supervisedExitCode ?? this.supervisedExitCode),
    );
  }

  @override
  List<Object?> get props => <Object?>[
        agentHooks,
        mcpServers,
        mcpVerifyOutput,
        hookOutput,
        hookExitCode,
        supervisedRunning,
        supervisedCommand,
        supervisedLogs,
        supervisedExitCode,
      ];
}

class IntegrationsBloc extends Bloc<IntegrationsEvent, IntegrationsState> {
  IntegrationsBloc(this._repo) : super(IntegrationsState.initial()) {
    on<IntegrationsLoadRequested>(_onLoad);
    on<IntegrationsRepairHooksRequested>(_onRepairHooks);
    on<HookTestRequested>(_onHookTest);
    on<McpVerifyRequested>(_onVerifyMcp);
    on<McpUnlockRequested>(_onUnlockMcp);
    on<SupervisedRunStarted>(_onSupervisedStart);
    on<SupervisedRunStopped>(_onSupervisedStop);
    on<_SupervisedOutputReceived>(
      (event, emit) {
        final next = <String>[...state.supervisedLogs, event.line];
        if (next.length > 250) {
          next.removeRange(0, next.length - 250);
        }
        emit(state.copyWith(supervisedLogs: next));
      },
    );
    on<_SupervisedRunExited>(
      (event, emit) => emit(
        state.copyWith(
          supervisedRunning: false,
          supervisedExitCode: event.exitCode,
        ),
      ),
    );
  }

  final WineguardRepository _repo;

  Future<void> _onLoad(
    IntegrationsLoadRequested event,
    Emitter<IntegrationsState> emit,
  ) async {
    if (event.repoPath.isEmpty) return;
    final list = await Future.wait(<Future<dynamic>>[
      _repo.detectAgentIntegrations(event.repoPath),
      _repo.listMcpServers(event.repoPath),
    ]);
    emit(
      state.copyWith(
        agentHooks: list[0] as Map<String, bool>,
        mcpServers: list[1] as List<McpServerEntity>,
        supervisedRunning: _repo.isSupervisedRunActive,
      ),
    );
  }

  Future<void> _onRepairHooks(
    IntegrationsRepairHooksRequested event,
    Emitter<IntegrationsState> emit,
  ) async {
    await _repo.runDoctor(event.repoPath, fix: true);
    add(IntegrationsLoadRequested(event.repoPath));
  }

  Future<void> _onHookTest(
    HookTestRequested event,
    Emitter<IntegrationsState> emit,
  ) async {
    try {
      final res = await _repo.runHook(
        event.repoPath,
        event.agent,
        stdinJson: event.stdinJson,
      );
      final out = res.stdout.trim().isNotEmpty
          ? res.stdout.trim()
          : (res.stderr.trim().isNotEmpty
              ? res.stderr.trim()
              : 'hook ${event.agent}: exit ${res.exitCode}');
      emit(state.copyWith(hookOutput: out, hookExitCode: res.exitCode));
      add(IntegrationsLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(hookOutput: 'hook error: $e', hookExitCode: 1));
    }
  }

  Future<void> _onVerifyMcp(
    McpVerifyRequested event,
    Emitter<IntegrationsState> emit,
  ) async {
    final res = await _repo.verifyMcp(event.repoPath);
    emit(
      state.copyWith(
        mcpVerifyOutput: res.stdout.trim().isNotEmpty
            ? res.stdout.trim()
            : res.stderr.trim(),
      ),
    );
    add(IntegrationsLoadRequested(event.repoPath));
  }

  Future<void> _onUnlockMcp(
    McpUnlockRequested event,
    Emitter<IntegrationsState> emit,
  ) async {
    await _repo.unlockMcp(event.repoPath, serverKey: event.serverKey);
    add(IntegrationsLoadRequested(event.repoPath));
  }

  Future<void> _onSupervisedStart(
    SupervisedRunStarted event,
    Emitter<IntegrationsState> emit,
  ) async {
    final cmd = event.command.trim();
    if (cmd.isEmpty) return;
    emit(
      state.copyWith(
        supervisedRunning: true,
        supervisedCommand: cmd,
        supervisedLogs: <String>['\$ wineguard run -- $cmd'],
        clearSupervisedExitCode: true,
      ),
    );
    try {
      await _repo.startSupervisedRun(
        repoPath: event.repoPath,
        command: cmd,
        onOutput: (line) {
          if (!isClosed) add(_SupervisedOutputReceived(line));
        },
        onExit: (code) {
          if (!isClosed) add(_SupervisedRunExited(code));
        },
      );
    } catch (e) {
      emit(
        state.copyWith(
          supervisedRunning: false,
          supervisedLogs: <String>[...state.supervisedLogs, 'error: $e'],
        ),
      );
    }
  }

  Future<void> _onSupervisedStop(
    SupervisedRunStopped event,
    Emitter<IntegrationsState> emit,
  ) async {
    await _repo.stopSupervisedRun();
    emit(
      state.copyWith(
        supervisedRunning: false,
        supervisedLogs: <String>[
          ...state.supervisedLogs,
          '[wineguard] sent SIGTERM to supervised process',
        ],
      ),
    );
  }
}
