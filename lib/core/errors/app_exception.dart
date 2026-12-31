/// Base type for errors that are safe to surface to the user.
sealed class AppException implements Exception {
  const AppException(this.userMessage, {this.cause});

  /// Short, user-safe message. Never include raw server errors or secrets.
  final String userMessage;

  /// Original error for logging/diagnostics; not shown to the customer.
  final Object? cause;

  @override
  String toString() =>
      '$runtimeType: $userMessage${cause == null ? '' : ' (cause: $cause)'}';
}

final class NetworkException extends AppException {
  const NetworkException({super.cause})
    : super(
        'Could not reach Lee_shop. Check your internet connection and try again.',
      );
}

final class RequestTimeoutException extends AppException {
  const RequestTimeoutException({super.cause})
    : super('The request took too long. Please try again.');
}

final class AuthFailureException extends AppException {
  const AuthFailureException(super.userMessage, {super.cause});
}

final class PermissionDeniedException extends AppException {
  const PermissionDeniedException({String? message, super.cause})
    : super(message ?? 'You do not have permission to do that.');
}

final class NotFoundException extends AppException {
  const NotFoundException(super.userMessage, {super.cause});
}

final class ValidationFailureException extends AppException {
  const ValidationFailureException(super.userMessage, {super.cause});
}

/// The request conflicts with the server's current state (stale quote,
/// already-reserved slot, changed booking version, duplicate idempotency key
/// with a different payload, etc.). Refresh and re-read before retrying.
final class ConflictException extends AppException {
  const ConflictException(super.userMessage, {super.cause});
}

/// The caller exceeded a server-side rate limit. Wait briefly before retrying.
final class RateLimitedException extends AppException {
  const RateLimitedException({String? message, super.cause})
    : super(
        message ?? 'Too many requests. Please wait a moment and try again.',
      );
}

/// The payment backend/provider is unavailable or temporarily refuses to
/// proceed. Check status before retrying; never assume failure or capture.
final class PaymentUnavailableException extends AppException {
  const PaymentUnavailableException(super.userMessage, {super.cause});
}

final class UnexpectedException extends AppException {
  const UnexpectedException({super.cause})
    : super('Something went wrong. Please try again.');
}
