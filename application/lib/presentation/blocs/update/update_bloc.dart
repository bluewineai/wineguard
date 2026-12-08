import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/usecases/wineguard_usecases.dart';

sealed class UpdateEvent extends Equatable {
  const UpdateEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class UpdatePollingStarted extends UpdateEvent {
  const UpdatePollingStarted();
}

final class UpdateCheckRequested extends UpdateEvent {
  const UpdateCheckRequested();
}

final class UpdateRestartAndApplyRequested extends UpdateEvent {
  const UpdateRestartAndApplyRequested();
}

final class _UpdateStateObserved extends UpdateEvent {
  const _UpdateStateObserved(this.state);
  final UpdateStateEntity state;
  @override
  List<Object?> get props => <Object?>[state];
}

class UpdateBloc extends Bloc<UpdateEvent, UpdateStateEntity> {
  UpdateBloc(this._manageUpdates) : super(_manageUpdates.currentState) {
    on<UpdatePollingStarted>((_, _) => _manageUpdates.startPolling());
    on<UpdateCheckRequested>((_, emit) async {
      final next = await _manageUpdates.checkNow();
      emit(next);
    });
    on<UpdateRestartAndApplyRequested>((_, _) async {
      await _manageUpdates.applyAndRestart();
    });
    on<_UpdateStateObserved>((event, emit) => emit(event.state));

    _sub = _manageUpdates.watchState().listen((next) {
      if (!isClosed) add(_UpdateStateObserved(next));
    });
  }

  final ManageUpdatesUseCase _manageUpdates;
  StreamSubscription<UpdateStateEntity>? _sub;

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _manageUpdates.stopPolling();
    return super.close();
  }
}
