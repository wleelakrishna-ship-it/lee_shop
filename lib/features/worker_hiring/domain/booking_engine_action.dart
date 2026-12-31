/// Server-authoritative booking-engine actions (Phase 3).
///
/// Each value maps to the `p_action` argument of
/// `public.work_hire_booking_action`. Payment order/verification and admin
/// dispute resolution have their own dedicated RPCs.
enum BookingEngineAction {
  accept('ACCEPT', 'Accept request'),
  reject('REJECT', 'Reject request'),
  cancel('CANCEL', 'Cancel booking'),
  start('START', 'Start work'),
  markWorkDone('MARK_WORK_DONE', 'Mark work done'),
  confirmWork('CONFIRM_WORK', 'Confirm work'),
  openDispute('OPEN_DISPUTE', 'Open dispute');

  const BookingEngineAction(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static BookingEngineAction? fromWire(String? value) {
    if (value == null) return null;
    for (final BookingEngineAction action in values) {
      if (action.wireValue == value) return action;
    }
    return null;
  }

  bool get requiresReason =>
      this == BookingEngineAction.reject || this == BookingEngineAction.cancel;
}

/// Values the server may return in `next_actions` for the signed-in actor.
///
/// `PAY_ADVANCE` and `PAY_BALANCE` open checkout rather than calling the
/// lifecycle action RPC directly.
enum BookingNextAction {
  payAdvance('PAY_ADVANCE', 'Pay advance'),
  payBalance('PAY_BALANCE', 'Pay balance'),
  accept('ACCEPT', 'Accept request'),
  reject('REJECT', 'Reject request'),
  cancel('CANCEL', 'Cancel booking'),
  start('START', 'Start work'),
  markWorkDone('MARK_WORK_DONE', 'Mark work done'),
  confirmWork('CONFIRM_WORK', 'Confirm work'),
  openDispute('OPEN_DISPUTE', 'Open dispute');

  const BookingNextAction(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static BookingNextAction? fromWire(String? value) {
    if (value == null) return null;
    for (final BookingNextAction action in values) {
      if (action.wireValue == value) return action;
    }
    return null;
  }

  /// The lifecycle RPC action, or null for payment actions.
  BookingEngineAction? get engineAction => switch (this) {
    BookingNextAction.accept => BookingEngineAction.accept,
    BookingNextAction.reject => BookingEngineAction.reject,
    BookingNextAction.cancel => BookingEngineAction.cancel,
    BookingNextAction.start => BookingEngineAction.start,
    BookingNextAction.markWorkDone => BookingEngineAction.markWorkDone,
    BookingNextAction.confirmWork => BookingEngineAction.confirmWork,
    BookingNextAction.openDispute => BookingEngineAction.openDispute,
    BookingNextAction.payAdvance || BookingNextAction.payBalance => null,
  };
}

/// Dispute categories accepted by the Phase 3 dispute placeholder.
enum DisputeCategory {
  noShow('NO_SHOW', 'Worker did not show up'),
  quality('QUALITY', 'Quality of work'),
  payment('PAYMENT', 'Payment issue'),
  cancellation('CANCELLATION', 'Cancellation issue'),
  safety('SAFETY', 'Safety concern'),
  other('OTHER', 'Other');

  const DisputeCategory(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static DisputeCategory fromWire(String? value) {
    if (value == null) return DisputeCategory.other;
    for (final DisputeCategory category in values) {
      if (category.wireValue == value) return category;
    }
    return DisputeCategory.other;
  }
}

/// Payment purpose for advance or balance obligations.
enum PaymentPurpose {
  advance('ADVANCE', 'Advance', 'Pay advance'),
  balance('BALANCE', 'Balance', 'Pay balance');

  const PaymentPurpose(this.wireValue, this.label, this.actionLabel);

  final String wireValue;
  final String label;
  final String actionLabel;

  static PaymentPurpose? fromWire(String? value) {
    if (value == null) return null;
    for (final PaymentPurpose purpose in values) {
      if (purpose.wireValue == value) return purpose;
    }
    return null;
  }
}

/// Outcomes supported by the admin dispute resolution placeholder RPC.
enum DisputeResolutionOutcome {
  cancel('CANCEL', 'Cancel booking'),
  complete('COMPLETE', 'Complete booking');

  const DisputeResolutionOutcome(this.wireValue, this.label);

  final String wireValue;
  final String label;
}

/// Outcomes supported by the Phase 3 TEST-ONLY fake gateway verification RPC.
enum FakePaymentOutcome {
  success('SUCCESS'),
  pending('PENDING'),
  failure('FAILURE');

  const FakePaymentOutcome(this.wireValue);

  final String wireValue;
}
