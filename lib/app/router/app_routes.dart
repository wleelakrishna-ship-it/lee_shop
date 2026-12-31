/// Named application routes.
abstract final class AppRoutes {
  static const String home = '/home';
  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';
  static const String authReset = '/auth-reset';
  static const String settings = '/settings';
  static const String admin = '/admin';
  static const String cart = '/cart';
  static const String orders = '/orders';
  static const String categories = '/categories';

  // Work Hire marketplace: landing and feature sections.
  static const String workHire = '/work-hire';
  static const String workHireFindWorkers = '/work-hire/find-workers';
  static const String workHireWorkerProfile = '/work-hire/worker/:id';
  static const String workHireHireWorker = '/work-hire/worker/:id/hire';
  static const String workHireBookingReview = '/work-hire/worker/:id/review';
  static const String workHireAdvanceCheckout = '/work-hire/bookings/:id/pay';
  static const String workHireBookingDetail = '/work-hire/bookings/:id';
  static const String workHireRegister = '/work-hire/register';
  static const String workHireServices = '/work-hire/services';
  static const String workHireAvailability = '/work-hire/availability';
  static const String workHireCategories = '/work-hire/categories';
  static const String workHireMyBookings = '/work-hire/my-bookings';
  static const String workHireMyWorkRequests = '/work-hire/my-work-requests';
  static const String workHirePayments = '/work-hire/payments';

  // Phase 5 Work Hire admin support routes (permission-gated server-side).
  static const String workHireAdminBookings = '/admin/work-hire/bookings';
  static const String workHireAdminBookingDetail =
      '/admin/work-hire/bookings/:id';
  static const String workHireAdminPayments = '/admin/work-hire/payments';
  static const String workHireAdminRefunds = '/admin/work-hire/refunds';
  static const String workHireAdminDisputes = '/admin/work-hire/disputes';
  static const String workHireAdminPayoutReadiness =
      '/admin/work-hire/payout-readiness';
  static const String workHireAdminAuditLog = '/admin/work-hire/audit-log';

  /// Builds the public worker profile path for [workerId].
  static String workHireWorkerProfilePath(String workerId) =>
      '/work-hire/worker/${Uri.encodeComponent(workerId)}';

  /// Builds the hire form path for [workerId].
  ///
  /// Optional service/slot ids are identifiers only; the hire form keeps its
  /// date/days fields until the booking-review phase links them server-side.
  static String workHireHireWorkerPath(
    String workerId, {
    String? serviceId,
    String? slotId,
    DateTime? slotStartsAt,
    DateTime? slotEndsAt,
  }) {
    final String base =
        '/work-hire/worker/${Uri.encodeComponent(workerId)}/hire';
    final Map<String, String> query = <String, String>{
      if (serviceId != null && serviceId.isNotEmpty) 'serviceId': serviceId,
      if (slotId != null && slotId.isNotEmpty) 'slotId': slotId,
      if (slotStartsAt != null)
        'slotStartsAt': slotStartsAt.toUtc().toIso8601String(),
      if (slotEndsAt != null)
        'slotEndsAt': slotEndsAt.toUtc().toIso8601String(),
    };
    if (query.isEmpty) return base;
    return Uri(path: base, queryParameters: query).toString();
  }

  /// Builds the booking review path for a worker/service/slot selection.
  ///
  /// Only opaque identifiers travel in the route; address, contact and notes
  /// stay out of route strings.
  static String workHireBookingReviewPath(
    String workerId, {
    required String serviceId,
    required String slotId,
  }) {
    final String encodedWorker = Uri.encodeComponent(workerId);
    return Uri(
      path: '/work-hire/worker/$encodedWorker/review',
      queryParameters: <String, String>{
        'serviceId': serviceId,
        'slotId': slotId,
      },
    ).toString();
  }

  /// Builds the advance/balance checkout path for [bookingId].
  static String workHireAdvanceCheckoutPath(
    String bookingId, {
    String purpose = 'advance',
  }) {
    final String encoded = Uri.encodeComponent(bookingId);
    final String normalized = purpose == 'balance' ? 'balance' : 'advance';
    return Uri(
      path: '/work-hire/bookings/$encoded/pay',
      queryParameters: <String, String>{'purpose': normalized},
    ).toString();
  }

  /// Builds the booking detail path for [bookingId].
  static String workHireBookingDetailPath(String bookingId) =>
      '/work-hire/bookings/${Uri.encodeComponent(bookingId)}';

  /// Builds the admin booking support detail path for [bookingId].
  static String workHireAdminBookingDetailPath(String bookingId) =>
      '/admin/work-hire/bookings/${Uri.encodeComponent(bookingId)}';
}
