import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/repositories/wineguard_repository.dart';

sealed class TimelineEvent extends Equatable {
  const TimelineEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class TimelineLoadRequested extends TimelineEvent {
  const TimelineLoadRequested(this.repoPath, {this.focusStepId});
  final String repoPath;
  final int? focusStepId;
  @override
  List<Object?> get props => <Object?>[repoPath, focusStepId];
}

final class TimelineStepSelected extends TimelineEvent {
  const TimelineStepSelected(this.repoPath, this.stepId);
  final String repoPath;
  final int stepId;
  @override
  List<Object?> get props => <Object?>[repoPath, stepId];
}

final class TimelineSearchRequested extends TimelineEvent {
  const TimelineSearchRequested(this.repoPath, this.query, {this.diffPickaxe = false});
  final String repoPath;
  final String query;
  final bool diffPickaxe;
  @override
  List<Object?> get props => <Object?>[repoPath, query, diffPickaxe];
}

final class TimelineSearchCleared extends TimelineEvent {
  const TimelineSearchCleared();
}

final class TimelineHunkToggled extends TimelineEvent {
  const TimelineHunkToggled(this.hunkIndex, this.selected);
  final int hunkIndex;
  final bool selected;
  @override
  List<Object?> get props => <Object?>[hunkIndex, selected];
}

final class TimelineSkipFileToggled extends TimelineEvent {
  const TimelineSkipFileToggled(this.filePath, this.skipped);
  final String filePath;
  final bool skipped;
  @override
  List<Object?> get props => <Object?>[filePath, skipped];
}

final class TimelineUndoRequested extends TimelineEvent {
  const TimelineUndoRequested(this.repoPath, this.stepId, this.totalHunks);
  final String repoPath;
  final int stepId;
  final List<int> totalHunks;
  @override
  List<Object?> get props => <Object?>[repoPath, stepId, totalHunks];
}

final class TimelineRewindRequested extends TimelineEvent {
  const TimelineRewindRequested({
    required this.repoPath,
    required this.stepId,
    required this.includeSelf,
    required this.skipSteps,
  });
  final String repoPath;
  final int stepId;
  final bool includeSelf;
  final List<int> skipSteps;
  @override
  List<Object?> get props => <Object?>[repoPath, stepId, includeSelf, skipSteps];
}

final class TimelineCherryPickRequested extends TimelineEvent {
  const TimelineCherryPickRequested(this.repoPath, this.stepId);
  final String repoPath;
  final int stepId;
  @override
  List<Object?> get props => <Object?>[repoPath, stepId];
}

final class TimelineConflictResolveRequested extends TimelineEvent {
  const TimelineConflictResolveRequested(this.repoPath, this.filePath, {required this.ours});
  final String repoPath;
  final String filePath;
  final bool ours;
  @override
  List<Object?> get props => <Object?>[repoPath, filePath, ours];
}

final class TimelineConflictFinalizeRequested extends TimelineEvent {
  const TimelineConflictFinalizeRequested(this.repoPath, this.operation, {required this.abort});
  final String repoPath;
  final String operation;
  final bool abort;
  @override
  List<Object?> get props => <Object?>[repoPath, operation, abort];
}

final class TimelineDiffRangeRequested extends TimelineEvent {
  const TimelineDiffRangeRequested(this.repoPath, this.revRange);
  final String repoPath;
  final String revRange;
  @override
  List<Object?> get props => <Object?>[repoPath, revRange];
}

final class TimelineLiveFollowToggled extends TimelineEvent {
  const TimelineLiveFollowToggled(this.repoPath, this.enabled);
  final String repoPath;
  final bool enabled;
  @override
  List<Object?> get props => <Object?>[repoPath, enabled];
}

final class TimelineApproveRequested extends TimelineEvent {
  const TimelineApproveRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

final class TimelineDenyRequested extends TimelineEvent {
  const TimelineDenyRequested(this.repoPath);
  final String repoPath;
  @override
  List<Object?> get props => <Object?>[repoPath];
}

class TimelineState extends Equatable {
  const TimelineState({
    required this.loading,
    required this.loadingDiff,
    required this.steps,
    required this.reflog,
    required this.shortStatus,
    required this.conflictState,
    this.selectedStepId,
    required this.selectedDiff,
    required this.selectedHunkIndexes,
    required this.skippedFiles,
    this.searchResults,
    this.liveFollow = false,
    this.actionMessage,
    this.actionIsError = false,
  });

  factory TimelineState.initial() => const TimelineState(
        loading: false,
        loadingDiff: false,
        steps: <StepRecordEntity>[],
        reflog: <ReflogEntity>[],
        shortStatus: <WorkingStatusFileEntity>[],
        conflictState: null,
        selectedDiff: '',
        selectedHunkIndexes: <int>{},
        skippedFiles: <String>{},
        liveFollow: false,
      );

  final bool loading;
  final bool loadingDiff;
  final List<StepRecordEntity> steps;
  final List<ReflogEntity> reflog;
  final List<WorkingStatusFileEntity> shortStatus;
  final ConflictStateEntity? conflictState;
  final int? selectedStepId;
  final String selectedDiff;
  final Set<int> selectedHunkIndexes;
  final Set<String> skippedFiles;
  final List<SearchResultEntity>? searchResults;
  final bool liveFollow;
  final String? actionMessage;
  final bool actionIsError;

  TimelineState copyWith({
    bool? loading,
    bool? loadingDiff,
    List<StepRecordEntity>? steps,
    List<ReflogEntity>? reflog,
    List<WorkingStatusFileEntity>? shortStatus,
    ConflictStateEntity? conflictState,
    bool clearConflict = false,
    int? selectedStepId,
    bool clearSelectedStep = false,
    String? selectedDiff,
    Set<int>? selectedHunkIndexes,
    Set<String>? skippedFiles,
    List<SearchResultEntity>? searchResults,
    bool clearSearch = false,
    bool? liveFollow,
    String? actionMessage,
    bool actionIsError = false,
    bool clearActionMessage = false,
  }) {
    return TimelineState(
      loading: loading ?? this.loading,
      loadingDiff: loadingDiff ?? this.loadingDiff,
      steps: steps ?? this.steps,
      reflog: reflog ?? this.reflog,
      shortStatus: shortStatus ?? this.shortStatus,
      conflictState:
          clearConflict ? null : (conflictState ?? this.conflictState),
      selectedStepId:
          clearSelectedStep ? null : (selectedStepId ?? this.selectedStepId),
      selectedDiff: selectedDiff ?? this.selectedDiff,
      selectedHunkIndexes: selectedHunkIndexes ?? this.selectedHunkIndexes,
      skippedFiles: skippedFiles ?? this.skippedFiles,
      searchResults:
          clearSearch ? null : (searchResults ?? this.searchResults),
      liveFollow: liveFollow ?? this.liveFollow,
      actionMessage:
          clearActionMessage ? null : (actionMessage ?? this.actionMessage),
      actionIsError: actionIsError,
    );
  }

  @override
  List<Object?> get props => <Object?>[
        loading,
        loadingDiff,
        steps,
        reflog,
        shortStatus,
        conflictState,
        selectedStepId,
        selectedDiff,
        selectedHunkIndexes,
        skippedFiles,
        searchResults,
        liveFollow,
        actionMessage,
        actionIsError,
      ];
}

class TimelineBloc extends Bloc<TimelineEvent, TimelineState> {
  TimelineBloc(this._repo) : super(TimelineState.initial()) {
    on<TimelineLoadRequested>(_onLoad);
    on<TimelineStepSelected>(_onSelectStep);
    on<TimelineSearchRequested>(_onSearch);
    on<TimelineSearchCleared>((_, emit) => emit(state.copyWith(clearSearch: true)));
    on<TimelineHunkToggled>(_onToggleHunk);
    on<TimelineSkipFileToggled>(_onToggleSkipFile);
    on<TimelineUndoRequested>(_onUndo);
    on<TimelineRewindRequested>(_onRewind);
    on<TimelineCherryPickRequested>(_onCherryPick);
    on<TimelineConflictResolveRequested>(_onResolveConflict);
    on<TimelineConflictFinalizeRequested>(_onFinalizeConflict);
    on<TimelineDiffRangeRequested>(_onDiffRange);
    on<TimelineLiveFollowToggled>(_onLiveFollowToggled);
    on<TimelineApproveRequested>(_onApprove);
    on<TimelineDenyRequested>(_onDeny);
  }

  final WineguardRepository _repo;
  Timer? _liveFollowTimer;

  @override
  Future<void> close() {
    _liveFollowTimer?.cancel();
    return super.close();
  }

  Future<void> _onLiveFollowToggled(
    TimelineLiveFollowToggled event,
    Emitter<TimelineState> emit,
  ) async {
    _liveFollowTimer?.cancel();
    _liveFollowTimer = null;
    emit(state.copyWith(liveFollow: event.enabled));
    if (event.enabled && event.repoPath.isNotEmpty) {
      add(TimelineLoadRequested(event.repoPath));
      _liveFollowTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!isClosed && state.liveFollow) {
          add(TimelineLoadRequested(event.repoPath));
        }
      });
    }
  }

  Future<void> _onApprove(
    TimelineApproveRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      final out = await _repo.approvePendingConfirmation(event.repoPath);
      emit(state.copyWith(
        actionMessage:
            out.trim().isNotEmpty ? out.trim() : 'Approved pending action',
        actionIsError: false,
      ));
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onDeny(
    TimelineDenyRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      final out = await _repo.denyPendingConfirmation(event.repoPath);
      emit(state.copyWith(
        actionMessage:
            out.trim().isNotEmpty ? out.trim() : 'Denied pending action',
        actionIsError: false,
      ));
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onLoad(
    TimelineLoadRequested event,
    Emitter<TimelineState> emit,
  ) async {
    if (event.repoPath.isEmpty) return;
    if (!state.liveFollow) {
      emit(state.copyWith(loading: true, clearActionMessage: true));
    }
    final list = await Future.wait(<Future<dynamic>>[
      _repo.getSteps(event.repoPath),
      _repo.readConflictState(event.repoPath),
      _repo.getReflog(event.repoPath),
      _repo.getShortStatus(event.repoPath),
    ]);

    final steps = list[0] as List<StepRecordEntity>;
    final conflict = list[1] as ConflictStateEntity?;
    final reflog = list[2] as List<ReflogEntity>;
    final shortStatus = list[3] as List<WorkingStatusFileEntity>;

    int? newestStepId;
    if (steps.isNotEmpty) {
      newestStepId = steps
          .reduce((a, b) => a.stepId >= b.stepId ? a : b)
          .stepId;
    }

    final int? chosenStep = event.focusStepId ??
        (state.liveFollow && newestStepId != null
            ? newestStepId
            : (state.selectedStepId ?? newestStepId));
    final selectionChanged =
        chosenStep != null && chosenStep != state.selectedStepId;

    emit(
      state.copyWith(
        loading: false,
        steps: steps,
        conflictState: conflict,
        clearConflict: conflict == null,
        reflog: reflog,
        shortStatus: shortStatus,
        selectedStepId: chosenStep,
      ),
    );

    if (chosenStep != null &&
        (!state.liveFollow || selectionChanged || state.selectedDiff.isEmpty)) {
      add(TimelineStepSelected(event.repoPath, chosenStep));
    }
  }

  Future<void> _onSelectStep(
    TimelineStepSelected event,
    Emitter<TimelineState> emit,
  ) async {
    emit(
      state.copyWith(
        selectedStepId: event.stepId,
        loadingDiff: true,
        skippedFiles: <String>{},
        clearActionMessage: true,
      ),
    );
    final diffText = await _repo.showStep(event.repoPath, '#${event.stepId}');
    final hunkIndexes = _extractHunkIndexes(diffText);
    emit(
      state.copyWith(
        loadingDiff: false,
        selectedDiff: diffText,
        selectedHunkIndexes: hunkIndexes,
      ),
    );
  }

  Set<int> _extractHunkIndexes(String rawDiff) {
    final re = RegExp(r'^@@ .* @@', multiLine: true);
    final count = re.allMatches(rawDiff).length;
    return <int>{for (var i = 0; i < count; i++) i};
  }

  Future<void> _onSearch(
    TimelineSearchRequested event,
    Emitter<TimelineState> emit,
  ) async {
    final q = event.query.trim();
    if (q.isEmpty) {
      emit(state.copyWith(clearSearch: true));
      return;
    }
    final hits = await _repo.searchSteps(
      event.repoPath,
      q,
      diffPickaxe: event.diffPickaxe,
    );
    emit(state.copyWith(searchResults: hits));
  }

  void _onToggleHunk(TimelineHunkToggled event, Emitter<TimelineState> emit) {
    final next = Set<int>.from(state.selectedHunkIndexes);
    if (event.selected) {
      next.add(event.hunkIndex);
    } else {
      next.remove(event.hunkIndex);
    }
    emit(state.copyWith(selectedHunkIndexes: next));
  }

  void _onToggleSkipFile(
    TimelineSkipFileToggled event,
    Emitter<TimelineState> emit,
  ) {
    final next = Set<String>.from(state.skippedFiles);
    if (event.skipped) {
      next.add(event.filePath);
    } else {
      next.remove(event.filePath);
    }
    emit(state.copyWith(skippedFiles: next));
  }

  Future<void> _onUndo(
    TimelineUndoRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      final partial = event.totalHunks.isNotEmpty &&
          state.selectedHunkIndexes.length < event.totalHunks.length;
      final out = partial
          ? await _repo.undoPatchHunks(
              event.repoPath,
              '#${event.stepId}',
              acceptHunkSequence: event.totalHunks
                  .map((h) => state.selectedHunkIndexes.contains(h))
                  .toList(growable: false),
              skipFiles: state.skippedFiles.toList(growable: false),
            )
          : await _repo.undoStep(
              event.repoPath,
              '#${event.stepId}',
              skipFiles: state.skippedFiles.toList(growable: false),
            );
      emit(
        state.copyWith(
          actionMessage:
              out.trim().isNotEmpty ? out.trim() : 'Undid step #${event.stepId}',
          actionIsError: false,
        ),
      );
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onRewind(
    TimelineRewindRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      await _repo.rewindTo(
        event.repoPath,
        '#${event.stepId}',
        includeSelf: event.includeSelf,
        skipSteps: event.skipSteps,
        skipFiles: state.skippedFiles.toList(growable: false),
      );
      emit(
        state.copyWith(
          actionMessage: 'Rewound workspace to #${event.stepId}',
          actionIsError: false,
        ),
      );
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onCherryPick(
    TimelineCherryPickRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      await _repo.cherryPick(event.repoPath, '#${event.stepId}');
      emit(
        state.copyWith(
          actionMessage: 'Cherry-picked step #${event.stepId}',
          actionIsError: false,
        ),
      );
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onResolveConflict(
    TimelineConflictResolveRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      await _repo.resolveConflictFile(
        event.repoPath,
        event.filePath,
        ours: event.ours,
      );
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onFinalizeConflict(
    TimelineConflictFinalizeRequested event,
    Emitter<TimelineState> emit,
  ) async {
    try {
      await _repo.continueOrAbortConflict(
        event.repoPath,
        event.operation,
        abort: event.abort,
      );
      emit(
        state.copyWith(
          actionMessage:
              event.abort ? 'Aborted ${event.operation}' : 'Completed ${event.operation}',
          actionIsError: false,
        ),
      );
      add(TimelineLoadRequested(event.repoPath));
    } catch (e) {
      emit(state.copyWith(actionMessage: '$e', actionIsError: true));
    }
  }

  Future<void> _onDiffRange(
    TimelineDiffRangeRequested event,
    Emitter<TimelineState> emit,
  ) async {
    final range = event.revRange.trim();
    if (range.isEmpty) return;
    emit(state.copyWith(loadingDiff: true, clearActionMessage: true));
    try {
      final diffText = await _repo.diffRev(event.repoPath, revRange: range);
      final hunkIndexes = _extractHunkIndexes(diffText);
      emit(
        state.copyWith(
          loadingDiff: false,
          selectedDiff: diffText,
          selectedHunkIndexes: hunkIndexes,
          actionMessage: 'Loaded diff for $range',
          actionIsError: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(loadingDiff: false, actionMessage: '$e', actionIsError: true));
    }
  }
}
