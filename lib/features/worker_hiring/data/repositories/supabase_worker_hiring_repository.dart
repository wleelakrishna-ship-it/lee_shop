// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/app_exception.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/work_booking_engine_input.dart';
import '../../domain/work_booking_input.dart';
import '../../domain/worker_booking_status.dart';
import '../../domain/work_category_input.dart';
import '../../domain/worker_booking_action.dart';
import '../../domain/worker_profile_input.dart';
import '../../domain/worker_service_input.dart';
import '../../domain/worker_skills.dart';
import '../../domain/worker_slot_input.dart';
import '../../domain/worker_verification_status.dart';
import '../models/public_worker_profile_model.dart';
import '../models/public_worker_search_result.dart';
import '../models/work_admin_models.dart';
import '../models/work_booking_list_item.dart';
import '../models/work_booking_model.dart';
import '../models/work_category_model.dart';
import '../models/work_payment_engine_models.dart';
import '../models/work_payment_model.dart';
import '../models/work_quote_model.dart';
import '../models/worker_profile_model.dart';
import '../models/worker_service_model.dart';
import '../models/worker_slot_model.dart';
import 'worker_hiring_repository.dart';

/// Supabase implementation of [WorkerHiringRepository].
///
/// Talks directly to `public.worker_profiles` (RLS-protected) and the
/// `work-hire-photos` bucket created by `supabase/manual/work_hire_setup.sql`.
/// Verification status, ownership, price snapshots and review metadata are
/// enforced by database triggers, not by this client.
class SupabaseWorkerHiringRepository implements WorkerHiringRepository {
  SupabaseWorkerHiringRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  static const String _profilesTable = 'worker_profiles';
  static const String _publicProfilesView = 'worker_public_profiles';
  static const String _bookingsTable = 'work_bookings';
  static const String _paymentsTable = 'work_payments';
  static const String _categoriesTable = 'work_categories';
  static const String _servicesTable = 'worker_services';
  static const String _slotsTable = 'worker_slots';
  static const String _publicServicesView = 'worker_public_services';
  static const String _publicSlotsView = 'worker_public_slots';
  static const String _photoBucket = 'work-hire-photos';
  static const String _serviceColumns =
      'id, worker_id, category_id, title, scope_description, price_paise, '
      'currency, duration_minutes, active, created_at, updated_at';
  // The safe view only exposes active services, so it has no `active` column.
  static const String _publicServiceColumns =
      'id, worker_id, category_id, category_name, title, scope_description, '
      'price_paise, currency, duration_minutes, created_at, updated_at';
  static const String _slotColumns =
      'id, worker_id, starts_at, ends_at, active, reservation_state, version, '
      'created_at, updated_at';
  static const String _publicSlotColumns = 'id, worker_id, starts_at, ends_at';
  static const String _publicColumns =
      'id, full_name, primary_skill, additional_skills, description, '
      'expected_daily_salary_paise, work_location, profile_photo_path, '
      'years_experience, is_available, verification_status, created_at, '
      'updated_at';
  static const String _bookingColumns =
      'id, customer_id, customer_name, worker_profile_id, worker_user_id, '
      'worker_name, worker_primary_skill, work_description, work_location, '
      'work_date, number_of_days, contact_number, additional_instructions, '
      'payment_method, daily_salary_paise, estimated_total_paise, status, '
      'status_reason, created_at, updated_at';
  // Additive Phase 3 columns (present only after work_hire_phase3_setup.sql is
  // applied). Reads try these first and fall back to [_bookingColumns] when
  // PostgREST reports an undefined column (SQLSTATE 42703).
  static const String _bookingColumnsPhase3 =
      '$_bookingColumns, engine_version, service_id, slot_id, starts_at, '
      'ends_at, total_paise, advance_paise, balance_paise, '
      'commission_basis_points, commission_paise, policy_version, quote_id, '
      'hold_expires_at, acceptance_expires_at, completed_at, version';
  static const String _paymentColumns =
      'id, booking_id, customer_id, worker_user_id, amount_paise, '
      'payment_method, status, received_at, received_by, '
      'confirmation_details, created_at, updated_at';
  static final RegExp _mobilePattern = RegExp(r'^[6-9][0-9]{9}$');

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  Future<WorkerProfileModel?> getMyWorkerProfile() async {
    final String? userId = currentUserId;
    if (userId == null) return null;
    final Map<String, dynamic>? row = await _client
        .from(_profilesTable)
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    if (row == null) return null;
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<WorkerProfileModel> saveProfile(WorkerProfileInput input) async {
    final String userId = _requireUserId();
    final Map<String, dynamic>? existing = await _client
        .from(_profilesTable)
        .select('id')
        .eq('user_id', userId)
        .maybeSingle();
    final Map<String, dynamic> row;
    if (existing == null) {
      row = await _client
          .from(_profilesTable)
          .insert(input.toRow())
          .select()
          .single();
    } else {
      row = await _client
          .from(_profilesTable)
          .update(input.toRow())
          .eq('id', existing['id'] as String)
          .select()
          .single();
    }
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<WorkerProfileModel> setAvailability({
    required bool isAvailable,
  }) async {
    final String userId = _requireUserId();
    final Map<String, dynamic> row = await _client
        .from(_profilesTable)
        .update(<String, dynamic>{'is_available': isAvailable})
        .eq('user_id', userId)
        .select()
        .single();
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<List<WorkerProfileModel>> listProfiles({
    Set<WorkerVerificationStatus>? statuses,
  }) async {
    final Set<WorkerVerificationStatus> filter =
        statuses ??
        <WorkerVerificationStatus>{
          WorkerVerificationStatus.pending,
          WorkerVerificationStatus.approved,
        };
    var query = _client.from(_profilesTable).select();
    if (filter.isNotEmpty) {
      query = query.inFilter(
        'verification_status',
        filter.map((s) => s.dbValue).toList(growable: false),
      );
    }
    final List<dynamic> rows = await query.order('created_at', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkerProfileModel.fromJson)
        .toList(growable: false);
  }

  @override
  Future<WorkerProfileModel> setWorkerStatus({
    required String workerId,
    required WorkerAdminAction action,
    String? reason,
  }) async {
    _requireUserId('Sign in as an administrator to review workers.');
    final String id = workerId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Worker profile not found.');
    }
    final String actionWire = switch (action) {
      WorkerAdminAction.approve => 'approve',
      WorkerAdminAction.reject => 'reject',
      WorkerAdminAction.suspend => 'suspend',
    };
    final dynamic response = await _client.rpc(
      'work_hire_admin_set_worker_status',
      params: <String, dynamic>{
        'p_worker_id': id,
        'p_action': actionWire,
        'p_reason': reason?.trim().isEmpty ?? true ? null : reason?.trim(),
      },
    );
    return WorkerProfileModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<PublicWorkerSearchResult> searchPublicWorkers({
    String? skill,
    String? locationQuery,
    int? minSalaryPaise,
    int? maxSalaryPaise,
    int page = 0,
    int pageSize = 10,
  }) async {
    if (page < 0) {
      throw const ValidationFailureException('Invalid search page.');
    }
    if (pageSize < 1 || pageSize > 50) {
      throw const ValidationFailureException('Invalid search page size.');
    }
    if (minSalaryPaise != null && minSalaryPaise < 0) {
      throw const ValidationFailureException('Invalid minimum daily salary.');
    }
    if (maxSalaryPaise != null && maxSalaryPaise < 0) {
      throw const ValidationFailureException('Invalid maximum daily salary.');
    }
    if (minSalaryPaise != null &&
        maxSalaryPaise != null &&
        minSalaryPaise > maxSalaryPaise) {
      throw const ValidationFailureException(
        'Minimum salary cannot be more than maximum salary.',
      );
    }

    var query = _client.from(_publicProfilesView).select(_publicColumns);

    final String trimmedSkill = skill?.trim() ?? '';
    if (trimmedSkill.isNotEmpty) {
      if (!kWorkerPrimarySkills.contains(trimmedSkill)) {
        throw const ValidationFailureException('Choose a valid skill.');
      }
      // Skills are from the fixed allow-list above (letters/spaces only), so
      // they are safe to embed in the PostgREST logical filter expression.
      query = query.or(
        'primary_skill.eq.$trimmedSkill,'
        'additional_skills.cs.{$trimmedSkill}',
      );
    }

    final String trimmedLocation = locationQuery?.trim() ?? '';
    if (trimmedLocation.isNotEmpty) {
      query = query.ilike('work_location', '%$trimmedLocation%');
    }
    if (minSalaryPaise != null) {
      query = query.gte('expected_daily_salary_paise', minSalaryPaise);
    }
    if (maxSalaryPaise != null) {
      query = query.lte('expected_daily_salary_paise', maxSalaryPaise);
    }

    final int from = page * pageSize;
    // Request one extra row to detect a next page without a count query.
    final int to = from + pageSize;
    final List<dynamic> rows = await query
        .order('updated_at', ascending: false)
        .order('id', ascending: true)
        .range(from, to);

    final bool hasMore = rows.length > pageSize;
    final Iterable<dynamic> pageRows = hasMore ? rows.take(pageSize) : rows;
    final List<PublicWorkerProfileModel> workers = pageRows
        .cast<Map<String, dynamic>>()
        .map(PublicWorkerProfileModel.fromJson)
        .toList(growable: false);
    return PublicWorkerSearchResult(workers: workers, hasMore: hasMore);
  }

  @override
  Future<PublicWorkerProfileModel?> getPublicWorker(String id) async {
    final String workerId = id.trim();
    if (workerId.isEmpty) return null;
    final Map<String, dynamic>? row = await _client
        .from(_publicProfilesView)
        .select(_publicColumns)
        .eq('id', workerId)
        .maybeSingle();
    if (row == null) return null;
    return PublicWorkerProfileModel.fromJson(row);
  }

  @override
  Future<List<WorkCategoryModel>> listWorkCategories({
    bool activeOnly = true,
  }) async {
    var query = _client.from(_categoriesTable).select();
    if (activeOnly) {
      query = query.eq('active', true);
    }
    final List<dynamic> rows = await query
        .order('ordering', ascending: true)
        .order('display_name', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkCategoryModel.fromJson)
        .toList(growable: false);
  }

  @override
  Future<WorkCategoryModel> createWorkCategory(WorkCategoryInput input) async {
    _requireUserId('Sign in as an administrator to manage categories.');
    _validateCategory(input);
    final dynamic response = await _client.rpc(
      'work_hire_admin_upsert_work_category',
      params: <String, dynamic>{
        'p_category_id': null,
        'p_slug': input.slug.trim().toLowerCase(),
        'p_display_name': input.displayName.trim(),
        'p_description': _emptyToNull(input.description),
        'p_ordering': input.ordering,
        'p_active': input.active,
      },
    );
    return WorkCategoryModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<WorkCategoryModel> updateWorkCategory(
    String categoryId,
    WorkCategoryInput input,
  ) async {
    _requireUserId('Sign in as an administrator to manage categories.');
    final String id = categoryId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Category not found.');
    }
    _validateCategory(input);
    final dynamic response = await _client.rpc(
      'work_hire_admin_upsert_work_category',
      params: <String, dynamic>{
        'p_category_id': id,
        'p_slug': input.slug.trim().toLowerCase(),
        'p_display_name': input.displayName.trim(),
        'p_description': _emptyToNull(input.description),
        'p_ordering': input.ordering,
        'p_active': input.active,
      },
    );
    return WorkCategoryModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<List<WorkerServiceModel>> listMyWorkerServices() async {
    final String workerId = await _requireMyWorkerId();
    final List<dynamic> rows = await _client
        .from(_servicesTable)
        .select(_serviceColumns)
        .eq('worker_id', workerId)
        .order('created_at', ascending: false);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkerServiceModel.fromJson)
        .toList(growable: false);
  }

  @override
  Future<WorkerServiceModel> createMyWorkerService(
    WorkerServiceInput input,
  ) async {
    final String workerId = await _requireMyWorkerId();
    _validateService(input);
    try {
      final Map<String, dynamic> row = await _client
          .from(_servicesTable)
          .insert(<String, dynamic>{...input.toRow(), 'worker_id': workerId})
          .select(_serviceColumns)
          .single();
      return WorkerServiceModel.fromJson(row);
    } on PostgrestException catch (error) {
      if (error.code == '23503') {
        throw const ValidationFailureException(
          'Choose an active service category.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<WorkerServiceModel> updateMyWorkerService(
    String serviceId,
    WorkerServiceInput input,
  ) async {
    final String workerId = await _requireMyWorkerId();
    final String id = serviceId.trim();
    if (id.isEmpty) {
      throw const ValidationFailureException('Service not found.');
    }
    _validateService(input);
    try {
      final Map<String, dynamic> row = await _client
          .from(_servicesTable)
          .update(input.toRow())
          .eq('id', id)
          .eq('worker_id', workerId)
          .select(_serviceColumns)
          .single();
      return WorkerServiceModel.fromJson(row);
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST116') {
        throw const NotFoundException('That service could not be found.');
      }
      rethrow;
    }
  }

  @override
  Future<List<WorkerSlotModel>> listMyWorkerSlots() async {
    final String workerId = await _requireMyWorkerId();
    final List<dynamic> rows = await _client
        .from(_slotsTable)
        .select(_slotColumns)
        .eq('worker_id', workerId)
        .order('starts_at', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkerSlotModel.fromJson)
        .toList(growable: false);
  }

  @override
  Future<WorkerSlotModel> createMyWorkerSlot(WorkerSlotInput input) async {
    final String workerId = await _requireMyWorkerId();
    _validateSlot(input);
    final Map<String, dynamic> row = await _client
        .from(_slotsTable)
        .insert(input.toRow(workerId))
        .select(_slotColumns)
        .single();
    return WorkerSlotModel.fromJson(row);
  }

  @override
  Future<WorkerSlotModel> deactivateMyWorkerSlot(String slotId) async {
    final String workerId = await _requireMyWorkerId();
    final String id = slotId.trim();
    if (id.isEmpty) {
      throw const ValidationFailureException('Slot not found.');
    }
    try {
      final Map<String, dynamic> row = await _client
          .from(_slotsTable)
          .update(<String, dynamic>{'active': false})
          .eq('id', id)
          .eq('worker_id', workerId)
          .select(_slotColumns)
          .single();
      return WorkerSlotModel.fromJson(row);
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST116') {
        throw const NotFoundException('That slot could not be found.');
      }
      rethrow;
    }
  }

  @override
  Future<List<WorkerServiceModel>> listPublicWorkerServices(
    String workerId,
  ) async {
    final String id = workerId.trim();
    if (id.isEmpty) return const <WorkerServiceModel>[];
    final List<dynamic> rows = await _client
        .from(_publicServicesView)
        .select(_publicServiceColumns)
        .eq('worker_id', id)
        .order('created_at', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkerServiceModel.fromPublicRow)
        .toList(growable: false);
  }

  @override
  Future<List<WorkerSlotModel>> listPublicWorkerSlots(String workerId) async {
    final String id = workerId.trim();
    if (id.isEmpty) return const <WorkerSlotModel>[];
    final String nowUtc = DateTime.now().toUtc().toIso8601String();
    final List<dynamic> rows = await _client
        .from(_publicSlotsView)
        .select(_publicSlotColumns)
        .eq('worker_id', id)
        .gt('starts_at', nowUtc)
        .order('starts_at', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map((Map<String, dynamic> row) {
          // The safe view only exposes available, future, unreserved slots.
          return WorkerSlotModel.fromJson(<String, dynamic>{
            ...row,
            'active': true,
            'reservation_state': 'UNRESERVED',
          });
        })
        .toList(growable: false);
  }

  void _validateCategory(WorkCategoryInput input) {
    _throwIfInvalid(WorkCategoryInput.validateSlug(input.slug));
    _throwIfInvalid(WorkCategoryInput.validateDisplayName(input.displayName));
    _throwIfInvalid(WorkCategoryInput.validateDescription(input.description));
    _throwIfInvalid(WorkCategoryInput.validateOrdering(input.ordering));
  }

  void _validateService(WorkerServiceInput input) {
    _throwIfInvalid(WorkerServiceInput.validateTitle(input.title));
    _throwIfInvalid(WorkerServiceInput.validateScope(input.scopeDescription));
    _throwIfInvalid(WorkerServiceInput.validatePricePaise(input.pricePaise));
    _throwIfInvalid(
      WorkerServiceInput.validateDurationMinutes(input.durationMinutes),
    );
  }

  void _validateSlot(WorkerSlotInput input) {
    _throwIfInvalid(WorkerSlotInput.validateFuture(input.startsAt));
    _throwIfInvalid(
      WorkerSlotInput.validateRange(input.startsAt, input.endsAt),
    );
  }

  void _throwIfInvalid(String? message) {
    if (message != null) {
      throw ValidationFailureException(message);
    }
  }

  Future<String> _requireMyWorkerId() async {
    final String userId = _requireUserId(
      'Sign in again to manage your worker services.',
    );
    final Map<String, dynamic>? row = await _client
        .from(_profilesTable)
        .select('id')
        .eq('user_id', userId)
        .maybeSingle();
    final String? workerId = row?['id'] as String?;
    if (row == null || workerId == null) {
      throw const ValidationFailureException(
        'Create your worker profile before adding services or availability.',
      );
    }
    return workerId;
  }

  @override
  Future<WorkBookingModel> createBooking(WorkBookingInput input) async {
    _requireUserId();
    final String description = input.workDescription.trim();
    if (description.length < 5 || description.length > 1000) {
      throw const ValidationFailureException(
        'Describe the work in 5 to 1000 characters.',
      );
    }
    final String location = input.workLocation.trim();
    if (location.length < 2 || location.length > 200) {
      throw const ValidationFailureException(
        'Enter a work location between 2 and 200 characters.',
      );
    }
    if (input.numberOfDays < 1 || input.numberOfDays > 30) {
      throw const ValidationFailureException(
        'Number of days must be between 1 and 30.',
      );
    }
    if (!_mobilePattern.hasMatch(input.contactNumber)) {
      throw const ValidationFailureException(
        'Enter a valid 10-digit mobile number.',
      );
    }
    final String instructions = input.additionalInstructions?.trim() ?? '';
    if (instructions.length > 1000) {
      throw const ValidationFailureException(
        'Use 1000 characters or fewer for additional instructions.',
      );
    }
    if (!input.paymentMethod.isSelectable) {
      throw const ValidationFailureException('Choose Cash or UPI.');
    }
    if (input.workerProfileId.trim().isEmpty) {
      throw const ValidationFailureException('Worker not found.');
    }

    try {
      final Map<String, dynamic> row = await _client
          .from(_bookingsTable)
          .insert(input.toRow())
          .select(_bookingColumns)
          .single();
      return WorkBookingModel.fromJson(row);
    } on PostgrestException catch (error) {
      // Unique index prevents duplicate active bookings for the same customer
      // + worker + work date. Replace the raw constraint text with clear copy.
      if (error.code == '23505') {
        throw const ValidationFailureException(
          'You already have an active booking for this worker on that date.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<WorkBookingModel?> getBooking(String id) async {
    if (currentUserId == null) return null;
    final String bookingId = id.trim();
    if (bookingId.isEmpty) return null;
    // Phase 3: the role-safe projection RPC hides exact address/contact from
    // workers until acceptance and includes timeline/obligations/next_actions.
    // Before the Phase 3 SQL is applied the function does not exist; fall back
    // to the legacy table read so existing deployments keep working.
    try {
      final dynamic response = await _client.rpc(
        'work_hire_get_booking',
        params: <String, dynamic>{'p_booking_id': bookingId},
      );
      if (response == null) return null;
      return WorkBookingModel.fromJson(_asJsonMap(response));
    } on PostgrestException catch (error) {
      if (!shouldFallbackForBookingDetail(error)) rethrow;
    }
    final Map<String, dynamic>? row = await _fetchBookingRow(bookingId);
    if (row == null) return null;
    final WorkBookingModel booking = WorkBookingModel.fromJson(row);
    // Keep the RPC's privacy rule for workers before they accept a Phase 3
    // booking. Legacy rows keep their original participant visibility.
    return bookingForViewer(
      booking,
      workerView: booking.isWorker(currentUserId),
    );
  }

  Future<Map<String, dynamic>?> _fetchBookingRow(String bookingId) async {
    try {
      return await _client
          .from(_bookingsTable)
          .select(_bookingColumnsPhase3)
          .eq('id', bookingId)
          .maybeSingle();
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      return await _client
          .from(_bookingsTable)
          .select(_bookingColumns)
          .eq('id', bookingId)
          .maybeSingle();
    }
  }

  @override
  Future<List<WorkBookingListItem>> listMyBookings() =>
      _listBookingsFor('customer_id');

  @override
  Future<List<WorkBookingListItem>> listMyWorkRequests() =>
      _listBookingsFor('worker_user_id');

  Future<List<WorkBookingListItem>> _listBookingsFor(String roleColumn) async {
    final String? userId = currentUserId;
    if (userId == null) return const <WorkBookingListItem>[];

    List<dynamic> rows;
    try {
      rows = await _client
          .from(_bookingsTable)
          .select(_bookingColumnsPhase3)
          .eq(roleColumn, userId)
          .order('created_at', ascending: false)
          .order('id', ascending: true);
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      rows = await _client
          .from(_bookingsTable)
          .select(_bookingColumns)
          .eq(roleColumn, userId)
          .order('created_at', ascending: false)
          .order('id', ascending: true);
    }
    final List<WorkBookingModel> bookings = rows
        .cast<Map<String, dynamic>>()
        .map(WorkBookingModel.fromJson)
        .map(
          (WorkBookingModel booking) => bookingForViewer(
            booking,
            workerView: roleColumn == 'worker_user_id',
          ),
        )
        .toList(growable: false);
    if (bookings.isEmpty) return const <WorkBookingListItem>[];

    final List<String> bookingIds = bookings
        .map((WorkBookingModel booking) => booking.id)
        .where((String id) => id.isNotEmpty)
        .toList(growable: false);
    Map<String, WorkPaymentModel> paymentsByBookingId =
        const <String, WorkPaymentModel>{};
    if (bookingIds.isNotEmpty) {
      final List<dynamic> paymentRows = await _client
          .from(_paymentsTable)
          .select(_paymentColumns)
          .inFilter('booking_id', bookingIds);
      final Map<String, WorkPaymentModel> loaded = <String, WorkPaymentModel>{};
      for (final Map<String, dynamic> row
          in paymentRows.cast<Map<String, dynamic>>()) {
        final WorkPaymentModel payment = WorkPaymentModel.fromJson(row);
        if (payment.bookingId.isNotEmpty) {
          loaded[payment.bookingId] = payment;
        }
      }
      paymentsByBookingId = loaded;
    }

    return bookings
        .map(
          (WorkBookingModel booking) => WorkBookingListItem(
            booking: booking,
            payment: paymentsByBookingId[booking.id],
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<WorkBookingModel> updateBookingStatus({
    required String bookingId,
    required WorkerBookingAction action,
    String? reason,
  }) async {
    _requireUserId();
    final String id = bookingId.trim();
    if (id.isEmpty) {
      throw const ValidationFailureException('Booking not found.');
    }

    String? statusReason;
    if (action.requiresReason) {
      final String trimmedReason = reason?.trim() ?? '';
      if (trimmedReason.isEmpty) {
        throw const ValidationFailureException(
          'Enter a reason for rejecting this request.',
        );
      }
      if (trimmedReason.length > 500) {
        throw const ValidationFailureException(
          'Use 500 characters or fewer for the reason.',
        );
      }
      statusReason = trimmedReason;
    }

    final Map<String, dynamic> row = await _client
        .from(_bookingsTable)
        .update(<String, dynamic>{
          'status': action.targetStatusValue,
          'status_reason': statusReason,
        })
        .eq('id', id)
        .select(_bookingColumns)
        .single();
    return WorkBookingModel.fromJson(row);
  }

  @override
  Future<WorkPaymentModel?> getPayment(String bookingId) async {
    if (currentUserId == null) return null;
    final String id = bookingId.trim();
    if (id.isEmpty) return null;
    final Map<String, dynamic>? row = await _client
        .from(_paymentsTable)
        .select(_paymentColumns)
        .eq('booking_id', id)
        .maybeSingle();
    if (row == null) return null;
    return WorkPaymentModel.fromJson(row);
  }

  @override
  Future<WorkPaymentModel> markPaymentReceived({
    required String bookingId,
    String? confirmationDetails,
  }) async {
    _requireUserId('Sign in again before updating this payment.');
    final String id = bookingId.trim();
    if (id.isEmpty) {
      throw const ValidationFailureException('Payment record not found.');
    }
    final String details = confirmationDetails?.trim() ?? '';
    if (details.length > 500) {
      throw const ValidationFailureException(
        'Use 500 characters or fewer for the payment note.',
      );
    }

    try {
      final Map<String, dynamic> row = await _client
          .from(_paymentsTable)
          .update(<String, dynamic>{
            'status': 'RECEIVED',
            'confirmation_details': details.isEmpty ? null : details,
          })
          .eq('booking_id', id)
          .select(_paymentColumns)
          .single();
      return WorkPaymentModel.fromJson(row);
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST116') {
        throw const NotFoundException(
          'Payment record could not be found or cannot be updated.',
        );
      }
      rethrow;
    }
  }

  @override
  Future<String> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final String userId = _requireUserId();
    final String ext = fileName.contains('.')
        ? fileName.substring(fileName.lastIndexOf('.')).toLowerCase()
        : '.jpg';
    final String path = '$userId/${DateTime.now().millisecondsSinceEpoch}$ext';
    final String contentType = switch (ext) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    await _client.storage
        .from(_photoBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(upsert: true, contentType: contentType),
        );
    return path;
  }

  @override
  String getPublicPhotoUrl(String storagePath) {
    return _client.storage.from(_photoBucket).getPublicUrl(storagePath);
  }

  // ---------------------------------------------------------------------------
  // Phase 3 booking engine RPCs (see supabase/manual/work_hire_phase3_setup.sql)
  // ---------------------------------------------------------------------------

  @override
  Future<WorkQuoteModel> previewWorkQuote({
    required String workerId,
    required String serviceId,
    required String slotId,
  }) async {
    _requireUserId('Sign in again to review this booking.');
    if (workerId.trim().isEmpty ||
        serviceId.trim().isEmpty ||
        slotId.trim().isEmpty) {
      throw const ValidationFailureException(
        'Choose a worker, service and time slot.',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_preview_quote',
      params: <String, dynamic>{
        'p_worker_id': workerId,
        'p_service_id': serviceId,
        'p_slot_id': slotId,
      },
    );
    return WorkQuoteModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<WorkBookingModel> createPhase3Booking(
    WorkBookingReserveInput input,
  ) async {
    _requireUserId('Sign in again before reserving a booking.');
    _validateReserveInput(input);
    final dynamic response = await _client.rpc(
      'work_hire_create_booking',
      params: input.toRpcParams(),
    );
    return WorkBookingModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<WorkBookingModel> performPhase3BookingAction({
    required String bookingId,
    required BookingEngineAction action,
    String? reason,
    String? requestKey,
    int? expectedVersion,
    DisputeCategory? disputeCategory,
  }) async {
    _requireUserId('Sign in again before updating this booking.');
    if (bookingId.trim().isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    final String trimmedReason = reason?.trim() ?? '';
    if (action == BookingEngineAction.reject && trimmedReason.isEmpty) {
      throw const ValidationFailureException(
        'Enter a reason for rejecting this request.',
      );
    }
    if (action == BookingEngineAction.cancel && trimmedReason.length > 500) {
      throw const ValidationFailureException(
        'Use 500 characters or fewer for the reason.',
      );
    }
    if (action == BookingEngineAction.openDispute && trimmedReason.length < 5) {
      throw const ValidationFailureException(
        'Describe the issue in at least 5 characters.',
      );
    }
    final String key = (requestKey ?? '').trim().isEmpty
        ? generateRequestKey()
        : requestKey!.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_booking_action',
      params: <String, dynamic>{
        'p_booking_id': bookingId.trim(),
        'p_action': action.wireValue,
        'p_reason': trimmedReason.isEmpty ? null : trimmedReason,
        'p_request_key': key,
        'p_expected_version': expectedVersion,
        'p_dispute_category': action == BookingEngineAction.openDispute
            ? (disputeCategory ?? DisputeCategory.other).wireValue
            : null,
      },
    );
    return WorkBookingModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<PaymentOrderModel> createPaymentOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    _requireUserId('Sign in again before paying for this booking.');
    if (bookingId.trim().isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    final String key = requestKey.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_create_payment_order',
      params: <String, dynamic>{
        'p_booking_id': bookingId.trim(),
        'p_purpose': purpose.wireValue,
        'p_request_key': key,
      },
    );
    return PaymentOrderModel.fromJson(_asJsonMap(response));
  }

  @override
  Future<PaymentConfirmationResult> confirmFakePayment({
    required String bookingId,
    required String attemptId,
    required FakePaymentOutcome outcome,
    required String requestKey,
  }) async {
    _requireUserId('Sign in again before verifying this payment.');
    if (bookingId.trim().isEmpty || attemptId.trim().isEmpty) {
      throw const NotFoundException('Payment attempt not found.');
    }
    final String key = requestKey.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_confirm_fake_payment',
      params: <String, dynamic>{
        'p_booking_id': bookingId.trim(),
        'p_attempt_id': attemptId.trim(),
        'p_outcome': outcome.wireValue,
        'p_request_key': key,
      },
    );
    return PaymentConfirmationResult.fromJson(_asJsonMap(response));
  }

  // --------------------------------------------------------------------------
  // Phase 4 payment gateway Edge Function (`work-hire-payments`).
  // Only test-mode provider checkout is enabled; create/verify/reconcile are
  // authenticated, while sweeps and refund controls are admin/service-only.
  // --------------------------------------------------------------------------

  Future<Map<String, dynamic>> _invokePaymentFunction(
    Map<String, dynamic> body,
  ) async {
    final FunctionResponse response = await _client.functions.invoke(
      'work-hire-payments',
      body: body,
    );
    return _asJsonMap(response.data);
  }

  static String _requireDeviceKey(String requestKey) {
    final String key = requestKey.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    return key;
  }

  @override
  Future<PaymentOrderModel> createGatewayOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    _requireUserId('Sign in again before paying for this booking.');
    if (bookingId.trim().isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'create_order',
        'booking_id': bookingId.trim(),
        'purpose': purpose.wireValue,
        'request_key': _requireDeviceKey(requestKey),
      },
    );
    final Object? order = json['order'] ?? json['payment_order'];
    return PaymentOrderModel.fromJson(
      order is Map ? Map<String, dynamic>.from(order) : json,
    );
  }

  @override
  Future<PaymentConfirmationResult> verifyGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    required String requestKey,
  }) async {
    _requireUserId('Sign in again before verifying this payment.');
    if (bookingId.trim().isEmpty || attemptId.trim().isEmpty) {
      throw const NotFoundException('Payment attempt not found.');
    }
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'verify',
        'booking_id': bookingId.trim(),
        'attempt_id': attemptId.trim(),
        'razorpay_order_id': razorpayOrderId.trim(),
        'razorpay_payment_id': razorpayPaymentId.trim(),
        'razorpay_signature': razorpaySignature.trim(),
        'request_key': _requireDeviceKey(requestKey),
      },
    );
    return PaymentConfirmationResult.fromJson(json);
  }

  @override
  Future<PaymentConfirmationResult> reconcileGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String requestKey,
  }) async {
    _requireUserId('Sign in again before checking this payment.');
    if (bookingId.trim().isEmpty || attemptId.trim().isEmpty) {
      throw const NotFoundException('Payment attempt not found.');
    }
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'reconcile',
        'booking_id': bookingId.trim(),
        'attempt_id': attemptId.trim(),
        'request_key': _requireDeviceKey(requestKey),
      },
    );
    return PaymentConfirmationResult.fromJson(json);
  }

  @override
  Future<RefundRequestResult> requestAdminRefund({
    required String bookingId,
    required int amountPaise,
    required String reason,
    required String requestKey,
  }) async {
    _requireUserId('Sign in as an administrator to request refunds.');
    if (bookingId.trim().isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    if (amountPaise <= 0) {
      throw const ValidationFailureException('Refund amount must be positive.');
    }
    final String trimmedReason = reason.trim();
    if (trimmedReason.length < 5) {
      throw const ValidationFailureException(
        'Enter a reason for this refund (at least 5 characters).',
      );
    }
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'admin_refund',
        'booking_id': bookingId.trim(),
        'amount_paise': amountPaise,
        'reason': trimmedReason,
        'request_key': _requireDeviceKey(requestKey),
      },
    );
    return RefundRequestResult.fromJson(json);
  }

  @override
  Future<GatewayBatchSummary> reconcileDueGatewayPayments({
    int limit = 20,
  }) async {
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'reconcile_due',
        'limit': limit.clamp(1, 100),
      },
    );
    return GatewayBatchSummary.fromJson(json, countKey: 'processed');
  }

  @override
  Future<GatewayBatchSummary> processDueGatewayRefunds({int limit = 20}) async {
    _requireUserId('Sign in as an administrator to process refunds.');
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'process_refunds',
        'limit': limit.clamp(1, 100),
      },
    );
    return GatewayBatchSummary.fromJson(json, countKey: 'claimed');
  }

  @override
  Future<GatewayBatchSummary> reconcileDueGatewayRefunds({
    int limit = 20,
  }) async {
    _requireUserId('Sign in as an administrator to reconcile refunds.');
    final Map<String, dynamic> json = await _invokePaymentFunction(
      <String, dynamic>{
        'action': 'reconcile_refunds',
        'limit': limit.clamp(1, 100),
      },
    );
    return GatewayBatchSummary.fromJson(json, countKey: 'checked');
  }

  @override
  Future<int> expireDueBookings() async {
    _requireUserId('Sign in again to refresh bookings.');
    final dynamic response = await _client.rpc('work_hire_expire_due_bookings');
    if (response is Map) {
      final Object? count = Map<String, dynamic>.from(
        response,
      )['expired_count'];
      if (count is num) return count.toInt();
    }
    return 0;
  }

  @override
  Future<WorkBookingModel> resolveDispute({
    required String disputeId,
    required DisputeResolutionOutcome outcome,
    required String resolution,
  }) async {
    _requireUserId('Sign in as an administrator to resolve disputes.');
    if (disputeId.trim().isEmpty) {
      throw const NotFoundException('Dispute not found.');
    }
    final String note = resolution.trim();
    if (note.length < 5) {
      throw const ValidationFailureException(
        'Enter a resolution note (at least 5 characters).',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_resolve_dispute',
      params: <String, dynamic>{
        'p_dispute_id': disputeId.trim(),
        'p_outcome': outcome.wireValue,
        'p_resolution': note,
      },
    );
    return WorkBookingModel.fromJson(_asJsonMap(response));
  }

  // ---------------------------------------------------------------------------
  // Phase 5 permission-gated admin RPCs
  // ---------------------------------------------------------------------------

  @override
  Future<AdminContext> getAdminContext() async {
    if (currentUserId == null) return AdminContext.signedOut;
    final dynamic response = await _client.rpc('work_hire_admin_context');
    return AdminContext.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminBookingListResult> adminListBookings({
    String? status,
    String? query,
    DateTime? from,
    DateTime? to,
    int limit = 50,
    int offset = 0,
  }) async {
    _requireUserId('Sign in as an administrator to view bookings.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_bookings',
      params: <String, dynamic>{
        'p_status': _emptyToNull(status)?.toUpperCase(),
        'p_query': _emptyToNull(query),
        'p_from': from?.toUtc().toIso8601String(),
        'p_to': to?.toUtc().toIso8601String(),
        'p_limit': limit.clamp(1, 100),
        'p_offset': offset.clamp(0, 5000),
      },
    );
    return AdminBookingListResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminBookingDetail> adminGetBookingDetail(String bookingId) async {
    _requireUserId(
      'Sign in as an administrator to view booking support details.',
    );
    final String id = bookingId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    final dynamic response = await _client.rpc(
      'work_hire_admin_get_booking_detail',
      params: <String, dynamic>{'p_booking_id': id},
    );
    return AdminBookingDetail.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminPaymentListResult> adminListPayments({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    _requireUserId('Sign in as an administrator to view payments.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_payments',
      params: <String, dynamic>{
        'p_status': _emptyToNull(status)?.toUpperCase(),
        'p_limit': limit.clamp(1, 100),
        'p_offset': offset.clamp(0, 5000),
      },
    );
    return AdminPaymentListResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminReconciliationCaseListResult> adminListReconciliationCases({
    String status = 'OPEN',
    int limit = 50,
  }) async {
    _requireUserId('Sign in as an administrator to view reconciliation.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_reconciliation_cases',
      params: <String, dynamic>{
        'p_status': status.trim().isEmpty
            ? 'OPEN'
            : status.trim().toUpperCase(),
        'p_limit': limit.clamp(1, 100),
      },
    );
    return AdminReconciliationCaseListResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminReconciliationCase> adminResolveReconciliationCase({
    required String caseId,
    required String note,
    String? correlationId,
  }) async {
    _requireUserId('Sign in as an administrator to resolve cases.');
    final String id = caseId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Reconciliation case not found.');
    }
    final String trimmedNote = note.trim();
    if (trimmedNote.length < 3) {
      throw const ValidationFailureException(
        'Enter a note explaining how this case was checked (at least 3 characters).',
      );
    }
    final dynamic response = await _client.rpc(
      'work_hire_admin_resolve_reconciliation_case',
      params: <String, dynamic>{
        'p_case_id': id,
        'p_note': trimmedNote,
        'p_correlation_id': _emptyToNull(correlationId),
      },
    );
    return AdminReconciliationCase.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminRefundListResult> adminListRefunds({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    _requireUserId('Sign in as an administrator to view refunds.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_refunds',
      params: <String, dynamic>{
        'p_status': _emptyToNull(status)?.toUpperCase(),
        'p_limit': limit.clamp(1, 100),
        'p_offset': offset.clamp(0, 5000),
      },
    );
    return AdminRefundListResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminRefundApprovalResult> adminApproveRefund({
    required String refundId,
    String? note,
    String? correlationId,
  }) async {
    _requireUserId('Sign in as an administrator to approve refunds.');
    final String id = refundId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Refund not found.');
    }
    final dynamic response = await _client.rpc(
      'work_hire_admin_approve_refund',
      params: <String, dynamic>{
        'p_refund_id': id,
        'p_note': _emptyToNull(note),
        'p_correlation_id': _emptyToNull(correlationId),
      },
    );
    return AdminRefundApprovalResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminDisputeListResult> adminListDisputes({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    _requireUserId('Sign in as an administrator to view disputes.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_disputes',
      params: <String, dynamic>{
        'p_status': _emptyToNull(status)?.toUpperCase(),
        'p_limit': limit.clamp(1, 100),
        'p_offset': offset.clamp(0, 5000),
      },
    );
    return AdminDisputeListResult.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminDisputeItem> adminAssignDispute({
    required String disputeId,
    String? assigneeId,
    String? correlationId,
  }) async {
    _requireUserId('Sign in as an administrator to assign disputes.');
    final String id = disputeId.trim();
    if (id.isEmpty) {
      throw const NotFoundException('Dispute not found.');
    }
    final dynamic response = await _client.rpc(
      'work_hire_admin_assign_dispute',
      params: <String, dynamic>{
        'p_dispute_id': id,
        'p_assignee_id': _emptyToNull(assigneeId),
        'p_correlation_id': _emptyToNull(correlationId),
      },
    );
    return AdminDisputeItem.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminPayoutReadiness> adminListPayoutReadiness({
    int limit = 50,
    int offset = 0,
  }) async {
    _requireUserId('Sign in as an administrator to view payout readiness.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_payout_readiness',
      params: <String, dynamic>{
        'p_limit': limit.clamp(1, 100),
        'p_offset': offset.clamp(0, 5000),
      },
    );
    return AdminPayoutReadiness.fromJson(_asJsonMap(response));
  }

  @override
  Future<AdminAuditLogResult> adminListAuditLog({
    int limit = 50,
    int? beforeId,
  }) async {
    _requireUserId('Sign in as an administrator to view the audit log.');
    final dynamic response = await _client.rpc(
      'work_hire_admin_list_audit_log',
      params: <String, dynamic>{
        'p_limit': limit.clamp(1, 100),
        'p_before_id': beforeId,
      },
    );
    return AdminAuditLogResult.fromJson(_asJsonMap(response));
  }

  static String? _emptyToNull(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  void _validateReserveInput(WorkBookingReserveInput input) {
    for (final String? message in <String?>[
      if (input.workerId.trim().isEmpty ||
          input.serviceId.trim().isEmpty ||
          input.slotId.trim().isEmpty)
        'Choose a worker, service and time slot.',
      WorkBookingReserveInput.validateLocality(input.locality),
      WorkBookingReserveInput.validateServiceAddress(input.serviceAddress),
      WorkBookingReserveInput.validateContactNumber(input.contactNumber),
      WorkBookingReserveInput.validateTaskNotes(input.taskNotes),
      WorkBookingReserveInput.validateRequestKey(input.requestKey),
      if (input.expectedTotalPaise <= 0 ||
          input.acceptedPolicyVersion.trim().isEmpty)
        'Review the updated quote before reserving.',
    ]) {
      if (message != null) throw ValidationFailureException(message);
    }
  }

  static bool _workerSeesExactDetails(WorkerBookingStatus status) {
    return switch (status) {
      WorkerBookingStatus.confirmed ||
      WorkerBookingStatus.inProgress ||
      WorkerBookingStatus.workDone ||
      WorkerBookingStatus.balanceDue ||
      WorkerBookingStatus.completed ||
      WorkerBookingStatus.disputed => true,
      _ => false,
    };
  }

  static bool _isMissingFunction(PostgrestException error) {
    return error.code == 'PGRST202' ||
        error.code == '42883' ||
        error.code == 'PGRST205';
  }

  // PostgreSQL raises 54023 ("too many arguments") when a deployed
  // jsonb_build_object call exceeds the 100-argument function limit.
  static bool _isProjectionArgumentLimit(PostgrestException error) {
    return error.code == '54023';
  }

  /// Whether [getBooking] should fall back to the participant-scoped table
  /// read because the role-safe projection RPC is unavailable (not deployed
  /// yet) or cannot execute because of the Phase 3 argument-limit bug.
  ///
  /// Business and permission failures are never swallowed here.
  static bool shouldFallbackForBookingDetail(PostgrestException error) {
    return _isMissingFunction(error) || _isProjectionArgumentLimit(error);
  }

  /// Applies the projection RPC's exact-details privacy rule to a booking
  /// loaded from the underlying table.
  ///
  /// Workers only see exact contact/address details after accepting a Phase 3
  /// booking. Legacy rows keep their original participant visibility.
  static WorkBookingModel bookingForViewer(
    WorkBookingModel booking, {
    required bool workerView,
  }) {
    if (workerView &&
        booking.isPhase3 &&
        !_workerSeesExactDetails(booking.status)) {
      return booking.copyWith(
        contactNumber: '',
        serviceAddress: null,
        privateDetailsVisible: false,
      );
    }
    return booking;
  }

  static Map<String, dynamic> _asJsonMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const UnexpectedException(
      cause: 'Unexpected non-object response from Work Hire RPC.',
    );
  }

  String _requireUserId([
    String message = 'Sign in again before saving your worker profile.',
  ]) {
    final String? userId = currentUserId;
    if (userId == null) {
      throw AuthFailureException(message);
    }
    return userId;
  }
}
