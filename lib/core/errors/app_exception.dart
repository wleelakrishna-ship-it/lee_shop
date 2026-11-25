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
  const PermissionDeniedException({super.cause})
    : super('You do not have permission to do that.');
}

final class NotFoundException extends AppException {
  const NotFoundException(super.userMessage, {super.cause});
}

final class ValidationFailureException extends AppException {
  const ValidationFailureException(super.userMessage, {super.cause});
}

final class UnexpectedException extends AppException {
  const UnexpectedException({super.cause})
    : super('Something went wrong. Please try again.');
}
