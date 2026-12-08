import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/repositories/wineguard_repository.dart';

sealed class BranchingEvent extends Equatable {
  const BranchingEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class BranchingLoadRequested extends BranchingEvent {
  const BranchingLoadRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class BranchForkRequested extends BranchingEvent {
  const BranchForkRequested(this.repoPath, this.name, {this.fromRev});
  final String repoPath;
  final String name;
  final String? fromRev;
  @override
  List<Object?> get props => <Object?>[repoPath, name, fromRev];
}

final class BranchActionRequested extends BranchingEvent {
  const BranchActionRequested(
    this.repoPath,
    this.branchName,
    this.action, {
    this.newBranchName,
  });
  final String repoPath;
  final String branchName;
  final String action; // checkout | merge | merge-abort | merge-continue | delete | rename
  final String? newBranchName;
  @override
  List<Object?> get props => <Object?>[repoPath, branchName, action, newBranchName];
}

final class StashActionRequested extends BranchingEvent {
  const StashActionRequested(this.repoPath, this.action, {this.message}); // push | pop | drop
  final String repoPath;
  final String action;
  final String? message;
  @override
  List<Object?> get props => <Object?>[repoPath, action, message];
}

final class TagCreatedRequested extends BranchingEvent {
  const TagCreatedRequested(this.repoPath, this.name, {this.rev});
  final String repoPath;
  final String name;
  final String? rev;
  @override
  List<Object?> get props => <Object?>[repoPath, name, rev];
}

final class TagDeletedRequested extends BranchingEvent {
  const TagDeletedRequested(this.repoPath, this.name);
  final String repoPath;
  final String name;
  @override
  List<Object?> get props => <Object?>[repoPath, name];
}

final class CleanExecutedRequested extends BranchingEvent {
  const CleanExecutedRequested(this.repoPath, {required this.force, this.sinceRev});
  final String repoPath;
  final bool force;
  final String? sinceRev;
  @override
  List<Object?> get props => <Object?>[repoPath, force, sinceRev];
}

final class BisectArgsRequested extends BranchingEvent {
  const BisectArgsRequested(this.repoPath, this.args);
  final String repoPath;
  final List<String> args;
  @override
  List<Object?> get props => <Object?>[repoPath, args];
}

final class BisectStartSequenceRequested extends BranchingEvent {
  const BisectStartSequenceRequested(
    this.repoPath, {
    this.goodRev,
    this.badRev,
  });
  final String repoPath;
  final String? goodRev;
  final String? badRev;
  @override
  List<Object?> get props => <Object?>[repoPath, goodRev, badRev];
}

class BranchingState extends Equatable {
  const BranchingState({
    required this.branches,
    required this.stashes,
    required this.tags,
    this.bisectState,
    required this.cleanOutput,
    required this.bisectOutput,
    this.message,
    this.isError = false,
  });

  factory BranchingState.initial() => const BranchingState(
        branches: <BranchEntity>[],
        stashes: <StashEntity>[],
        tags: <String>[],
        cleanOutput: '',
        bisectOutput: '',
      );

  final List<BranchEntity> branches;
  final List<StashEntity> stashes;
  final List<String> tags;
  final BisectStateEntity? bisectState;
  final String cleanOutput;
  final String bisectOutput;
  final String? message;
  final bool isError;

  BranchingState copyWith({
    List<BranchEntity>? branches,
    List<StashEntity>? stashes,
    List<String>? tags,
    BisectStateEntity? bisectState,
    bool clearBisect = false,
    String? cleanOutput,
    String? bisectOutput,
    String? message,
    bool clearMessage = false,
    bool isError = false,
  }) {
    return BranchingState(
      branches: branches ?? this.branches,
      stashes: stashes ?? this.stashes,
      tags: tags ?? this.tags,
      bisectState: clearBisect ? null : (bisectState ?? this.bisectState),
      cleanOutput: cleanOutput ?? this.cleanOutput,
      bisectOutput: bisectOutput ?? this.bisectOutput,
      message: clearMessage ? null : (message ?? this.message),
      isError: isError,
    );
  }

  @override
  List<Object?> get props => <Object?>[
        branches,
        stashes,
        tags,
        bisectState,
        cleanOutput,
        bisectOutput,
        message,
        isError,
      ];
}

class BranchingBloc extends Bloc<BranchingEvent, BranchingState> {
  BranchingBloc(this._repo) : super(BranchingState.initial()) {
    on<BranchingLoadRequested>(_onLoad);
    on<BranchForkRequested>(_onFork);
    on<BranchActionRequested>(_onBranchAction);
    on<StashActionRequested>(_onStashAction);
    on<TagCreatedRequested>(_onTag);
    on<TagDeletedRequested>(_onTagDelete);
    on<CleanExecutedRequested>(_onClean);
    on<BisectArgsRequested>(_onBisect);
    on<BisectStartSequenceRequested>(_onBisectStartSequence);
  }

  final WineguardRepository _repo;

  Future<void> _onLoad(
    BranchingLoadRequested event,
    Emitter<BranchingState> emit,
  ) async {
    if (event.repoPath.isEmpty) return;
    final results = await Future.wait(<Future<dynamic>>[
      _repo.listBranches(event.repoPath),
      _repo.listStashes(event.repoPath),
      _repo.listTags(event.repoPath),
      _repo.readBisectState(event.repoPath),
    ]);
    final bisect = results[3] as BisectStateEntity?;
    emit(
      state.copyWith(
        branches: results[0] as List<BranchEntity>,
        stashes: results[1] as List<StashEntity>,
        tags: results[2] as List<String>,
        bisectState: bisect,
        clearBisect: bisect == null,
      ),
    );
  }

  Future<void> _onFork(
    BranchForkRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      await _repo.forkBranch(event.repoPath, event.name, fromRev: event.fromRev);
      emit(state.copyWith(message: 'Forked branch ${event.name}', isError: false));
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onBranchAction(
    BranchActionRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      switch (event.action) {
        case 'checkout':
          await _repo.checkoutBranch(event.repoPath, event.branchName);
          emit(state.copyWith(message: 'Checked out ${event.branchName}', isError: false));
          break;
        case 'merge':
          await _repo.mergeBranch(event.repoPath, event.branchName);
          emit(state.copyWith(message: 'Merged ${event.branchName}', isError: false));
          break;
        case 'merge-abort':
          await _repo.continueOrAbortConflict(event.repoPath, 'merge', abort: true);
          emit(state.copyWith(message: 'Aborted merge conflict', isError: false));
          break;
        case 'merge-continue':
          await _repo.continueOrAbortConflict(event.repoPath, 'merge', abort: false);
          emit(state.copyWith(message: 'Completed merge', isError: false));
          break;
        case 'delete':
          await _repo.deleteBranch(event.repoPath, event.branchName);
          emit(state.copyWith(message: 'Deleted ${event.branchName}', isError: false));
          break;
        case 'rename':
          final nextName = (event.newBranchName ?? '').trim();
          if (nextName.isEmpty) {
            emit(state.copyWith(message: 'New branch name required', isError: true));
            return;
          }
          await _repo.renameBranch(event.repoPath, event.branchName, nextName);
          emit(
            state.copyWith(
              message: 'Renamed ${event.branchName} -> $nextName',
              isError: false,
            ),
          );
          break;
      }
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onStashAction(
    StashActionRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      String out = '';
      switch (event.action) {
        case 'push':
          out = await _repo.stashPush(event.repoPath, message: event.message);
          break;
        case 'pop':
          out = await _repo.stashPop(event.repoPath);
          break;
        case 'drop':
          out = await _repo.stashDrop(event.repoPath);
          break;
      }
      if (out.trim().isNotEmpty) {
        emit(state.copyWith(message: out.trim(), isError: false));
      }
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onTag(
    TagCreatedRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      await _repo.createTag(event.repoPath, event.name, rev: event.rev);
      emit(state.copyWith(message: 'Created tag ${event.name}', isError: false));
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onTagDelete(
    TagDeletedRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      await _repo.deleteTag(event.repoPath, event.name);
      emit(state.copyWith(message: 'Deleted tag ${event.name}', isError: false));
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onClean(
    CleanExecutedRequested event,
    Emitter<BranchingState> emit,
  ) async {
    if (event.repoPath.isEmpty) return;
    try {
      final out = event.force
          ? await _repo.cleanForce(event.repoPath, sinceRev: event.sinceRev)
          : await _repo.cleanPreview(event.repoPath, sinceRev: event.sinceRev);
      emit(state.copyWith(cleanOutput: out));
      if (event.force) add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onBisect(
    BisectArgsRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      final out = await _repo.runBisectCommand(event.repoPath, event.args);
      emit(state.copyWith(bisectOutput: out));
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }

  Future<void> _onBisectStartSequence(
    BisectStartSequenceRequested event,
    Emitter<BranchingState> emit,
  ) async {
    try {
      final outputs = <String>[];
      outputs.add(await _repo.runBisectCommand(event.repoPath, const <String>['start']));
      final good = (event.goodRev ?? '').trim();
      if (good.isNotEmpty) {
        outputs.add(await _repo.runBisectCommand(event.repoPath, <String>['good', good]));
      }
      final bad = (event.badRev ?? '').trim();
      outputs.add(
        await _repo.runBisectCommand(
          event.repoPath,
          <String>['bad', bad.isNotEmpty ? bad : 'HEAD'],
        ),
      );
      emit(state.copyWith(bisectOutput: outputs.where((s) => s.trim().isNotEmpty).join('\n')));
      add(BranchingLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(message: '$e', isError: true));
    }
  }
}
