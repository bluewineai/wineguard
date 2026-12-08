import '../../domain/entities/wineguard_entities.dart';
import '../../domain/repositories/update_repository.dart';
import '../datasources/update_remote_datasource.dart';

class UpdateRepositoryImpl implements UpdateRepository {
  UpdateRepositoryImpl(this._remote);

  final UpdateRemoteDataSource _remote;

  @override
  UpdateStateEntity get currentState => _remote.currentState;

  @override
  Stream<UpdateStateEntity> watchState() => _remote.watchState();

  @override
  void startPolling() => _remote.startPolling();

  @override
  void stopPolling() => _remote.stopPolling();

  @override
  Future<UpdateStateEntity> checkForUpdates() => _remote.checkForUpdates();

  @override
  Future<void> applyUpdateAndRestart() => _remote.applyUpdateAndRestart();

  @override
  void dispose() => _remote.dispose();
}
