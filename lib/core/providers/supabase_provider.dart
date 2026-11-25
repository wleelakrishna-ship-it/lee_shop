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
