import 'dart:async';
import 'dart:io';

import 'app_exception.dart';

/// Converts arbitrary errors into a user-safe [AppException].
///
/// Phase 2 extends this with `AuthException` and `PostgrestException` from
/// `supabase_flutter`; keep SDK-specific mapping here rather than in widgets.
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
  return UnexpectedException(cause: error);
}
