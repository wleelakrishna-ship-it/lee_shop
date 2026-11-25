/// Data model for a store setting (key-value with JSONB value).
class StoreSettingsModel {
  const StoreSettingsModel({
    required this.id,
    required this.key,
    required this.value,
    this.description,
    required this.updatedAt,
  });

  final String id;
  final String key;
  final dynamic value;
  final String? description;
  final DateTime updatedAt;

  factory StoreSettingsModel.fromJson(Map<String, dynamic> json) {
    return StoreSettingsModel(
      id: json['id'] as String,
      key: json['key'] as String,
      value: json['value'],
      description: json['description'] as String?,
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'key': key,
    'value': value,
    'description': description,
    'updated_at': updatedAt.toIso8601String(),
  };
}
