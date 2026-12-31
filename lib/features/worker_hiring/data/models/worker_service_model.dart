/// A fixed-price service from `public.worker_services` or the safe
/// `public.worker_public_services` view.
///
/// Parsing is defensive: missing optional fields never throw.
class WorkerServiceModel {
  const WorkerServiceModel({
    required this.id,
    required this.workerId,
    this.categoryId,
    this.categoryName,
    required this.title,
    required this.scopeDescription,
    required this.pricePaise,
    required this.currency,
    required this.durationMinutes,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workerId;
  final String? categoryId;
  final String? categoryName;
  final String title;
  final String scopeDescription;

  /// Integer paise.
  final int pricePaise;
  final String currency;
  final int durationMinutes;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Parses a row from the safe `public.worker_public_services` view.
  ///
  /// The view only exposes active services and intentionally does not include
  /// the `active` column, so rows from it are always active.
  factory WorkerServiceModel.fromPublicRow(Map<String, dynamic> json) {
    return WorkerServiceModel.fromJson(<String, dynamic>{
      ...json,
      'active': true,
    });
  }

  factory WorkerServiceModel.fromJson(Map<String, dynamic> json) {
    return WorkerServiceModel(
      id: json['id'] as String? ?? '',
      workerId: json['worker_id'] as String? ?? '',
      categoryId: json['category_id'] as String?,
      categoryName: json['category_name'] as String?,
      title: json['title'] as String? ?? '',
      scopeDescription: json['scope_description'] as String? ?? '',
      pricePaise: (json['price_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 0,
      active: json['active'] as bool? ?? false,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'worker_id': workerId,
    'category_id': categoryId,
    'category_name': categoryName,
    'title': title,
    'scope_description': scopeDescription,
    'price_paise': pricePaise,
    'currency': currency,
    'duration_minutes': durationMinutes,
    'active': active,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  WorkerServiceModel copyWith({
    Object? categoryId = _unset,
    Object? categoryName = _unset,
    String? title,
    String? scopeDescription,
    int? pricePaise,
    int? durationMinutes,
    bool? active,
    DateTime? updatedAt,
  }) {
    return WorkerServiceModel(
      id: id,
      workerId: workerId,
      categoryId: identical(categoryId, _unset)
          ? this.categoryId
          : categoryId as String?,
      categoryName: identical(categoryName, _unset)
          ? this.categoryName
          : categoryName as String?,
      title: title ?? this.title,
      scopeDescription: scopeDescription ?? this.scopeDescription,
      pricePaise: pricePaise ?? this.pricePaise,
      currency: currency,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      active: active ?? this.active,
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
