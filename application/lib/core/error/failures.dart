import 'package:equatable/equatable.dart';

/// Base Clean Architecture domain failure.
sealed class WgFailure extends Equatable implements Exception {
  const WgFailure(this.message, {this.code = 'UNKNOWN'});

  final String message;
  final String code;

  @override
  List<Object?> get props => <Object?>[message, code];

  @override
  String toString() => message;
}

final class CliFailure extends WgFailure {
  const CliFailure(super.message, {super.code = 'CLI_ERROR', this.exitCode = 1});

  final int exitCode;

  @override
  List<Object?> get props => <Object?>[message, code, exitCode];
}

final class NetworkFailure extends WgFailure {
  const NetworkFailure(super.message, {super.code = 'NETWORK_ERROR', this.statusCode});

  final int? statusCode;

  @override
  List<Object?> get props => <Object?>[message, code, statusCode];
}

final class VerificationFailure extends WgFailure {
  const VerificationFailure(super.message, {super.code = 'SHA256_MISMATCH'});
}

final class ValidationFailure extends WgFailure {
  const ValidationFailure(super.message, {super.code = 'VALIDATION_ERROR'});
}

final class DeepLinkFailure extends WgFailure {
  const DeepLinkFailure(super.message, {super.code = 'INVALID_DEEP_LINK'});
}
