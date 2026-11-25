// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/store_settings_model.dart';
import 'store_settings_repository.dart';

class SupabaseStoreSettingsRepository implements StoreSettingsRepository {
  SupabaseStoreSettingsRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<StoreSettingsModel>> getAllSettings() async {
    final List<dynamic> data = await _client
        .from('store_settings')
        .select()
        .order('key');
    return data
        .map((e) => StoreSettingsModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<StoreSettingsModel?> getSetting(String key) async {
    final Map<String, dynamic>? data = await _client
        .from('store_settings')
        .select()
        .eq('key', key)
        .maybeSingle();
    if (data == null) return null;
    return StoreSettingsModel.fromJson(data);
  }

  @override
  Future<StoreSettingsModel> upsertSetting(StoreSettingsModel setting) async {
    final Map<String, dynamic> payload = setting.toJson()
      ..remove('id')
      ..remove('updated_at');
    final Map<String, dynamic> data = await _client
        .from('store_settings')
        .upsert(payload, onConflict: 'key')
        .select()
        .single();
    return StoreSettingsModel.fromJson(data);
  }
}
