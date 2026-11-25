import '../models/store_settings_model.dart';

/// Contract for store settings data access.
abstract class StoreSettingsRepository {
  Future<List<StoreSettingsModel>> getAllSettings();
  Future<StoreSettingsModel?> getSetting(String key);
  Future<StoreSettingsModel> upsertSetting(StoreSettingsModel setting);
}
