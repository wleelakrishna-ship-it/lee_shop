import 'dart:math';

/// Client input for `public.work_hire_create_booking` (atomic quote + reserve).
class WorkBookingReserveInput {
  const WorkBookingReserveInput({
    required this.workerId,
    required this.serviceId,
    required this.slotId,
    required this.expectedTotalPaise,
    required this.acceptedPolicyVersion,
    required this.locality,
    required this.serviceAddress,
    required this.contactNumber,
    required this.taskNotes,
    required this.requestKey,
  });

  final String workerId;
  final String serviceId;
  final String slotId;
  final int expectedTotalPaise;
  final String acceptedPolicyVersion;
  final String locality;
  final String serviceAddress;
  final String contactNumber;
  final String? taskNotes;
  final String requestKey;

  static final RegExp _mobilePattern = RegExp(r'^[6-9][0-9]{9}$');

  static String? validateLocality(String value) {
    final String trimmed = value.trim();
    if (trimmed.length < 2 || trimmed.length > 120) {
      return 'Enter a locality between 2 and 120 characters.';
    }
    return null;
  }

  static String? validateServiceAddress(String value) {
    final String trimmed = value.trim();
    if (trimmed.length < 5 || trimmed.length > 500) {
      return 'Enter the service address between 5 and 500 characters.';
    }
    return null;
  }

  static String? validateContactNumber(String value) {
    final String trimmed = value.trim();
    if (!_mobilePattern.hasMatch(trimmed)) {
      return 'Enter a valid 10-digit Indian mobile number.';
    }
    return null;
  }

  static String? validateTaskNotes(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.length > 1000) {
      return 'Task notes cannot exceed 1000 characters.';
    }
    return null;
  }

  static String? validateRequestKey(String value) {
    final String trimmed = value.trim();
    if (trimmed.length < 8 || trimmed.length > 128) {
      return 'A valid request key is required.';
    }
    return null;
  }

  Map<String, dynamic> toRpcParams() => <String, dynamic>{
    'p_worker_id': workerId,
    'p_service_id': serviceId,
    'p_slot_id': slotId,
    'p_expected_total_paise': expectedTotalPaise,
    'p_accepted_policy_version': acceptedPolicyVersion,
    'p_locality': locality.trim(),
    'p_service_address': serviceAddress.trim(),
    'p_contact_number': contactNumber.trim(),
    'p_task_notes': _emptyToNull(taskNotes),
    'p_request_key': requestKey.trim(),
  };

  /// Fingerprint of the payload covered by the server idempotency hash.
  String get payloadFingerprint => <String>[
    workerId,
    serviceId,
    slotId,
    expectedTotalPaise.toString(),
    acceptedPolicyVersion,
    locality.trim(),
    serviceAddress.trim(),
    contactNumber.trim(),
    _emptyToNull(taskNotes) ?? '',
  ].join('|');

  static String? _emptyToNull(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Generates an opaque client request key (8-128 chars) for idempotent RPCs.
String generateRequestKey() {
  final Random random = Random.secure();
  final StringBuffer buffer = StringBuffer('req_');
  for (int i = 0; i < 24; i++) {
    buffer.write(random.nextInt(16).toRadixString(16));
  }
  return buffer.toString();
}
