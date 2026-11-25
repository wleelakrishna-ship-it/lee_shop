import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/providers/supabase_provider.dart';
import '../../data/repositories/store_settings_repository.dart';
import '../../data/repositories/supabase_store_settings_repository.dart';

final Provider<StoreSettingsRepository?> storeSettingsRepositoryProvider =
    Provider<StoreSettingsRepository?>((ref) {
      final SupabaseClient? client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseStoreSettingsRepository(client: client);
    });

/// The store's UPI ID, if an admin has configured one.
final FutureProvider<String?> upiIdProvider = FutureProvider<String?>((
  ref,
) async {
  final repo = ref.watch(storeSettingsRepositoryProvider);
  if (repo == null) return null;
  final setting = await repo.getSetting('upi_id');
  final dynamic value = setting?.value;
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
});
