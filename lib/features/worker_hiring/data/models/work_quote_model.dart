import '../../domain/worker_booking_status.dart';

/// A server-computed quote returned by `public.work_hire_preview_quote`.
///
/// All amounts are integer paise. The values are computed from the current
/// service price and policy by the database; the client only displays them and
/// sends the accepted total/policy version back when reserving.
class WorkQuoteModel {
  const WorkQuoteModel({
    required this.workerId,
    required this.workerName,
    required this.workerPrimarySkill,
    required this.serviceId,
    required this.serviceTitle,
    required this.serviceScope,
    required this.durationMinutes,
    required this.slotId,
    required this.startsAt,
    required this.endsAt,
    required this.locality,
    required this.totalPaise,
    required this.advancePaise,
    required this.balancePaise,
    required this.commissionBasisPoints,
    required this.commissionPaise,
    required this.currency,
    required this.policyVersion,
    required this.cancellationTerms,
    required this.holdMinutes,
    required this.acceptanceMinutes,
    required this.minLeadMinutes,
    required this.quotedAt,
  });

  final String workerId;
  final String workerName;
  final String workerPrimarySkill;
  final String serviceId;
  final String serviceTitle;
  final String serviceScope;
  final int durationMinutes;
  final String slotId;
  final DateTime startsAt;
  final DateTime endsAt;
  final String locality;
  final int totalPaise;
  final int advancePaise;
  final int balancePaise;
  final int commissionBasisPoints;
  final int commissionPaise;
  final String currency;
  final String policyVersion;
  final String cancellationTerms;
  final int holdMinutes;
  final int acceptanceMinutes;
  final int minLeadMinutes;
  final DateTime quotedAt;

  factory WorkQuoteModel.fromJson(Map<String, dynamic> json) {
    return WorkQuoteModel(
      workerId: json['worker_id'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
      serviceId: json['service_id'] as String? ?? '',
      serviceTitle: json['service_title'] as String? ?? '',
      serviceScope: json['service_scope'] as String? ?? '',
      durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 0,
      slotId: json['slot_id'] as String? ?? '',
      startsAt: _parseTimestamp(json['starts_at']) ?? _epoch,
      endsAt: _parseTimestamp(json['ends_at']) ?? _epoch,
      locality: json['locality'] as String? ?? '',
      totalPaise: (json['total_paise'] as num?)?.toInt() ?? 0,
      advancePaise: (json['advance_paise'] as num?)?.toInt() ?? 0,
      balancePaise: (json['balance_paise'] as num?)?.toInt() ?? 0,
      commissionBasisPoints:
          (json['commission_basis_points'] as num?)?.toInt() ?? 0,
      commissionPaise: (json['commission_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      policyVersion: json['policy_version'] as String? ?? '',
      cancellationTerms: json['cancellation_terms'] as String? ?? '',
      holdMinutes: (json['hold_minutes'] as num?)?.toInt() ?? 0,
      acceptanceMinutes: (json['acceptance_minutes'] as num?)?.toInt() ?? 0,
      minLeadMinutes: (json['min_lead_minutes'] as num?)?.toInt() ?? 0,
      quotedAt: _parseTimestamp(json['quoted_at']) ?? _epoch,
    );
  }

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(
    0,
    isUtc: true,
  );

  static DateTime? _parseTimestamp(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }
}

/// Copy of the immutable quote embedded in a Phase 3 booking projection.
///
/// The booking JSON repeats the accepted snapshot fields at the top level; this
/// helper builds a [WorkQuoteModel]-shaped view for review screens and tests.
WorkQuoteModel quoteFromBookingJson(Map<String, dynamic> json) {
  return WorkQuoteModel(
    workerId: json['worker_profile_id'] as String? ?? '',
    workerName: json['worker_name'] as String? ?? '',
    workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
    serviceId: json['service_id'] as String? ?? '',
    serviceTitle: json['service_title'] as String? ?? '',
    serviceScope: json['service_scope'] as String? ?? '',
    durationMinutes: (json['duration_minutes'] as num?)?.toInt() ?? 0,
    slotId: json['slot_id'] as String? ?? '',
    startsAt:
        WorkQuoteModel._parseTimestamp(json['starts_at']) ??
        WorkQuoteModel._epoch,
    endsAt:
        WorkQuoteModel._parseTimestamp(json['ends_at']) ??
        WorkQuoteModel._epoch,
    locality: json['locality'] as String? ?? '',
    totalPaise: (json['total_paise'] as num?)?.toInt() ?? 0,
    advancePaise: (json['advance_paise'] as num?)?.toInt() ?? 0,
    balancePaise: (json['balance_paise'] as num?)?.toInt() ?? 0,
    commissionBasisPoints:
        (json['commission_basis_points'] as num?)?.toInt() ?? 0,
    commissionPaise: (json['commission_paise'] as num?)?.toInt() ?? 0,
    currency: json['currency'] as String? ?? 'INR',
    policyVersion: json['policy_version'] as String? ?? '',
    cancellationTerms: json['cancellation_terms'] as String? ?? '',
    holdMinutes: 15,
    acceptanceMinutes: 30,
    minLeadMinutes: 60,
    quotedAt:
        WorkQuoteModel._parseTimestamp(json['created_at']) ??
        WorkQuoteModel._epoch,
  );
}

/// Convenience for status labels inside quote-related widgets.
String bookingStatusLabel(String? dbStatus) =>
    WorkerBookingStatus.fromDb(dbStatus).label;
