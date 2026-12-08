import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/entities/wineguard_entities.dart';
import '../../../domain/usecases/wineguard_usecases.dart';

sealed class ProvisionEvent extends Equatable {
  const ProvisionEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class ProvisionRequested extends ProvisionEvent {
  const ProvisionRequested();
}

sealed class ProvisionState extends Equatable {
  const ProvisionState();
  @override
  List<Object?> get props => const <Object?>[];
}

final class ProvisionInitial extends ProvisionState {
  const ProvisionInitial();
}

final class ProvisionInProgress extends ProvisionState {
  const ProvisionInProgress();
}

final class ProvisionReady extends ProvisionState {
  const ProvisionReady(this.result);
  final CliProvisionResultEntity result;
  @override
  List<Object?> get props => <Object?>[result];
}

final class ProvisionFailureState extends ProvisionState {
  const ProvisionFailureState(this.message);
  final String message;
  @override
  List<Object?> get props => <Object?>[message];
}

class ProvisionBloc extends Bloc<ProvisionEvent, ProvisionState> {
  ProvisionBloc(
    this._bootstrapUseCase, {
    CliProvisionResultEntity? initialResult,
  }) : super(
          initialResult != null
              ? ProvisionReady(initialResult)
              : const ProvisionInitial(),
        ) {
    on<ProvisionRequested>((event, emit) async {
      emit(const ProvisionInProgress());
      try {
        final result = await _bootstrapUseCase();
        emit(ProvisionReady(result));
      } catch (e) {
        emit(ProvisionFailureState('$e'));
      }
    });
  }

  final BootstrapProvisioningUseCase _bootstrapUseCase;
}
