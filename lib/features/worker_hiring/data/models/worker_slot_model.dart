/// A worker availability slot from `public.worker_slots` or the safe
/// `public.worker_public_slots` view.
///
/// Instants are stored and compared in UTC; widgets format them in local time.
/// Parsing is defensive: missing optional fields never throw.
class WorkerSlotModel {
  const WorkerSlotModel({
    required this.id,
    required this.workerId,
    required this.startsAt,
    required this.endsAt,
    required this.active,
    this.reservationState = 'UNRESERVED',
    this.version = 1,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workerId;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool active;

  /// `UNRESERVED` or `RESERVED`; assigned by the booking system.
  final String reservationState;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isReserved => reservationState == 'RESERVED';

  /// Whether this slot is active, unreserved and still in the future.
  bool isBookableAt(DateTime now) =>
      active && !isReserved && startsAt.isAfter(now.toUtc());

  factory WorkerSlotModel.fromJson(Map<String, dynamic> json) {
    final String state = json['reservation_state'] as String? ?? 'UNRESERVED';
    return WorkerSlotModel(
      id: json['id'] as String? ?? '',
      workerId: json['worker_id'] as String? ?? '',
      startsAt: _parseDate(json['starts_at']),
      endsAt: _parseDate(json['ends_at']),
      active: json['active'] as bool? ?? false,
      reservationState: state == 'RESERVED' ? 'RESERVED' : 'UNRESERVED',
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'worker_id': workerId,
    'starts_at': startsAt.toIso8601String(),
    'ends_at': endsAt.toIso8601String(),
    'active': active,
    'reservation_state': reservationState,
    'version': version,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  WorkerSlotModel copyWith({
    bool? active,
    String? reservationState,
    int? version,
    DateTime? updatedAt,
  }) {
    return WorkerSlotModel(
      id: id,
      workerId: workerId,
      startsAt: startsAt,
      endsAt: endsAt,
      active: active ?? this.active,
      reservationState: reservationState ?? this.reservationState,
      version: version ?? this.version,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime _parseDate(Object? value) {
    if (value is! String || value.isEmpty) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return DateTime.tryParse(value)?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }
}
