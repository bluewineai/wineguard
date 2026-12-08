import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../domain/usecases/wineguard_usecases.dart';

sealed class AnalyticsEvent extends Equatable {
  const AnalyticsEvent();
  @override
  List<Object?> get props => const <Object?>[];
}

final class AnalyticsLoadRequested extends AnalyticsEvent {
  const AnalyticsLoadRequested(this.repoPath, {this.ruleCountFallback = 0});
  final String repoPath;
  final int ruleCountFallback;
  @override
  List<Object?> get props => <Object?>[repoPath, ruleCountFallback];
}

sealed class AnalyticsState extends Equatable {
  const AnalyticsState();
  @override
  List<Object?> get props => const <Object?>[];
}

final class AnalyticsInitial extends AnalyticsState {
  const AnalyticsInitial();
}

final class AnalyticsLoading extends AnalyticsState {
  const AnalyticsLoading();
}

final class AnalyticsLoaded extends AnalyticsState {
  const AnalyticsLoaded(this.bundle);
  final RepoAnalyticsBundle bundle;
  @override
  List<Object?> get props => <Object?>[
        bundle.summary,
        bundle.steps.length,
        bundle.agentHooks,
        bundle.mcpServers.length,
      ];
}

final class AnalyticsError extends AnalyticsState {
  const AnalyticsError(this.message);
  final String message;
  @override
  List<Object?> get props => <Object?>[message];
}

class AnalyticsBloc extends Bloc<AnalyticsEvent, AnalyticsState> {
  AnalyticsBloc(this._loadAnalytics) : super(const AnalyticsInitial()) {
    on<AnalyticsLoadRequested>((event, emit) async {
      if (event.repoPath.isEmpty) return;
      emit(const AnalyticsLoading());
      try {
        final bundle = await _loadAnalytics(
          event.repoPath,
          ruleCountFallback: event.ruleCountFallback,
        );
        emit(AnalyticsLoaded(bundle));
      } catch (e) {
        emit(AnalyticsError('$e'));
      }
    });
  }

  final LoadRepoAnalyticsUseCase _loadAnalytics;
}
