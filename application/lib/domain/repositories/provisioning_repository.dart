import '../entities/wineguard_entities.dart';

/// Abstract Clean Architecture contract for bundled CLI extraction, PATH
/// configuration, and OS URL scheme registration / deep-link streams.
abstract interface class ProvisioningRepository {
  String get installBinaryPath;
  Future<CliProvisionResultEntity> ensureProvisioned();
  Future<void> registerDeepLinkScheme();
  Future<String?> consumeInitialDeepLink(List<String> startupArgs);
  Stream<String> watchIncomingDeepLinks();
}
