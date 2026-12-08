import '../../domain/entities/wineguard_entities.dart';
import '../../domain/repositories/provisioning_repository.dart';
import '../datasources/provisioning_datasource.dart';

class ProvisioningRepositoryImpl implements ProvisioningRepository {
  ProvisioningRepositoryImpl(this._provisioningDataSource);

  final ProvisioningDataSource _provisioningDataSource;

  @override
  String get installBinaryPath => _provisioningDataSource.installBinaryPath;

  @override
  Future<CliProvisionResultEntity> ensureProvisioned() =>
      _provisioningDataSource.ensureProvisioned();

  @override
  Future<void> registerDeepLinkScheme() async {}

  @override
  Future<String?> consumeInitialDeepLink(List<String> startupArgs) async => null;

  @override
  Stream<String> watchIncomingDeepLinks() => const Stream<String>.empty();
}
