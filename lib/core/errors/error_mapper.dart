import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_exception.dart';

/// Converts arbitrary errors into a user-safe [AppException].
///
/// Keep SDK-specific mapping here rather than in widgets. Server messages are
/// only surfaced when they come from our own validation/business rules; raw
/// provider and transport errors are replaced with generic copy.
AppException mapError(Object error, {StackTrace? stackTrace}) {
  if (error is AppException) {
    return error;
  }
  if (error is SocketException || error is HttpException) {
    return NetworkException(cause: error);
  }
  if (error is TimeoutException) {
    return RequestTimeoutException(cause: error);
  }
  if (error is AuthException) {
    return AuthFailureException(
      error.message.isEmpty
          ? 'Sign in again and try once more.'
          : error.message,
      cause: error,
    );
  }
  if (error is PostgrestException) {
    final String message = error.message.trim();
    switch (error.code) {
      case '42501':
        return PermissionDeniedException(cause: error);
      case 'P0002':
      case 'PGRST116':
        return NotFoundException(
          message.isEmpty ? 'That record could not be found.' : message,
          cause: error,
        );
      case '22023':
      case '23503':
      case '23505':
      case '23514':
      case '22P02':
      case '55000':
        return ValidationFailureException(
          message.isEmpty ? 'Please check the details and try again.' : message,
          cause: error,
        );
    }
  }
  return UnexpectedException(cause: error);
}
