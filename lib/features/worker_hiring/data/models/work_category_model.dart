/// A Work Hire service category from `public.work_categories`.
///
/// Parsing is defensive: missing optional fields never throw.
class WorkCategoryModel {
  const WorkCategoryModel({
    required this.id,
    required this.slug,
    required this.displayName,
    this.description,
    required this.active,
    required this.ordering,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String slug;
  final String displayName;
  final String? description;
  final bool active;
  final int ordering;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory WorkCategoryModel.fromJson(Map<String, dynamic> json) {
    return WorkCategoryModel(
      id: json['id'] as String? ?? '',
      slug: json['slug'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      description: json['description'] as String?,
      active: json['active'] as bool? ?? false,
      ordering: (json['ordering'] as num?)?.toInt() ?? 0,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'slug': slug,
    'display_name': displayName,
    'description': description,
    'active': active,
    'ordering': ordering,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  WorkCategoryModel copyWith({
    String? slug,
    String? displayName,
    Object? description = _unset,
    bool? active,
    int? ordering,
    DateTime? updatedAt,
  }) {
    return WorkCategoryModel(
      id: id,
      slug: slug ?? this.slug,
      displayName: displayName ?? this.displayName,
      description: identical(description, _unset)
          ? this.description
          : description as String?,
      active: active ?? this.active,
      ordering: ordering ?? this.ordering,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static const Object _unset = Object();

  static DateTime _parseDate(Object? value) {
    if (value is! String || value.isEmpty) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return DateTime.tryParse(value)?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }
}
