import 'dart:async';
import 'dart:convert';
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
  if (error is FunctionException) {
    return _mapFunctionException(error);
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
      // Work Hire Phase 3/4 RPC error codes.
      case 'WH409':
        return ConflictException(
          message.isEmpty ? 'This changed. Refresh and try again.' : message,
          cause: error,
        );
      case 'WH429':
        return RateLimitedException(
          message: message.isEmpty ? null : message,
          cause: error,
        );
      case 'WH422':
        return ValidationFailureException(
          message.isEmpty ? 'Please check the details and try again.' : message,
          cause: error,
        );
      case 'WH404':
        return NotFoundException(
          message.isEmpty ? 'That record could not be found.' : message,
          cause: error,
        );
      case 'WH403':
        return PermissionDeniedException(
          message: message.isEmpty ? null : message,
          cause: error,
        );
    }
  }
  return UnexpectedException(cause: error);
}

/// Maps Edge Function errors (`{ "error": { "code", "message" } }`) without
/// exposing raw provider/SQL details. Provider secrets never appear here.
AppException _mapFunctionException(FunctionException error) {
  if (error.status == 0 || error is FunctionsFetchException) {
    return NetworkException(cause: error);
  }
  if (error is FunctionsRelayException) {
    return PaymentUnavailableException(
      'The payment service is temporarily unavailable. Check status before '
      'retrying.',
      cause: error,
    );
  }
  String? code;
  String? message;
  final Object? parsed = _decodeFunctionDetails(error.details);
  if (parsed is Map) {
    final Object? nested = parsed['error'];
    final Map<Object?, Object?> source = nested is Map ? nested : parsed;
    final Object? rawCode = source['code'];
    final Object? rawMessage = source['message'];
    if (rawCode is String && rawCode.trim().isNotEmpty) {
      code = rawCode.trim();
    }
    if (rawMessage is String && rawMessage.trim().isNotEmpty) {
      message = rawMessage.trim();
    }
  }
  final String? safeMessage = message;
  switch (code) {
    case 'UNAUTHENTICATED':
      return AuthFailureException(
        safeMessage ?? 'Sign in again and try once more.',
        cause: error,
      );
    case 'FORBIDDEN':
      return PermissionDeniedException(message: safeMessage, cause: error);
    case 'NOT_FOUND':
      return NotFoundException(
        safeMessage ?? 'That record could not be found.',
        cause: error,
      );
    case 'VALIDATION_FAILED':
      return ValidationFailureException(
        safeMessage ?? 'Please check the details and try again.',
        cause: error,
      );
    case 'CONFLICT':
    case 'ORDER_NOT_READY':
    case 'RECONCILIATION_PENDING':
    case 'PAYMENT_SIGNATURE_INVALID':
    case 'PROVIDER_REJECTED':
      return ConflictException(
        safeMessage ?? 'This payment changed. Check status and try again.',
        cause: error,
      );
    case 'RATE_LIMITED':
      return RateLimitedException(message: safeMessage, cause: error);
    case 'PROVIDER_AMBIGUOUS':
    case 'PROVIDER_UNAVAILABLE':
    case 'PAYMENTS_DISABLED':
    case 'BACKEND_NOT_CONFIGURED':
    case 'SERVICE_UNAVAILABLE':
    case 'BAD_GATEWAY':
    case 'INTERNAL_ERROR':
      return PaymentUnavailableException(
        safeMessage ??
            'The payment service is temporarily unavailable. Check status '
                'before retrying.',
        cause: error,
      );
  }
  switch (error.status) {
    case 400:
    case 422:
      return ValidationFailureException(
        safeMessage ?? 'Please check the details and try again.',
        cause: error,
      );
    case 401:
      return AuthFailureException(
        safeMessage ?? 'Sign in again and try once more.',
        cause: error,
      );
    case 403:
      return PermissionDeniedException(message: safeMessage, cause: error);
    case 404:
      return NotFoundException(
        safeMessage ?? 'That record could not be found.',
        cause: error,
      );
    case 409:
      return ConflictException(
        safeMessage ?? 'This changed. Refresh and try again.',
        cause: error,
      );
    case 429:
      return RateLimitedException(message: safeMessage, cause: error);
    case 408:
      return RequestTimeoutException(cause: error);
  }
  if (error.status >= 500) {
    return PaymentUnavailableException(
      safeMessage ??
          'The payment service is temporarily unavailable. Check status '
              'before retrying.',
      cause: error,
    );
  }
  return UnexpectedException(cause: error);
}

Object? _decodeFunctionDetails(Object? details) {
  if (details is Map) return details;
  if (details is String && details.trim().isNotEmpty) {
    try {
      return jsonDecode(details);
    } catch (_) {
      return null;
    }
  }
  return null;
}
