import '../entities/wineguard_entities.dart';

/// Abstract Clean Architecture contract for automated update checks, SHA-256
/// staged verification, and atomic OS swap/relaunch.
abstract interface class UpdateRepository {
  UpdateStateEntity get currentState;
  Stream<UpdateStateEntity> watchState();
  void startPolling();
  void stopPolling();
  Future<UpdateStateEntity> checkForUpdates();
  Future<void> applyUpdateAndRestart();
  void dispose();
}
