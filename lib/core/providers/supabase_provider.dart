import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provides the Supabase client instance.
///
/// Returns null if Supabase was not initialized (no env config).
final Provider<SupabaseClient?> supabaseClientProvider =
    Provider<SupabaseClient?>((ref) {
      try {
        return Supabase.instance.client;
      } catch (_) {
        return null;
      }
    });

/// Whether the app is running with a configured Supabase backend.
///
/// Providers that only need to know whether a real backend runtime exists
/// (for example the payment gateway selector) watch this instead of the
/// client itself, so tests can override it without constructing a client.
final Provider<bool> supabaseConfiguredProvider = Provider<bool>(
  (ref) => ref.watch(supabaseClientProvider) != null,
);
