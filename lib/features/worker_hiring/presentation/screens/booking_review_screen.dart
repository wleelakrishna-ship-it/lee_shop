import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../../../core/widgets/price_text.dart';
import '../../data/models/work_booking_model.dart';
import '../../data/models/work_quote_model.dart';
import '../../domain/booking_time.dart';
import '../../domain/work_booking_engine_input.dart';
import '../providers/worker_hiring_providers.dart';

/// Phase 3 booking review: displays the server-computed quote for a chosen
/// worker/service/slot, collects the service address/contact/task notes and
/// reserves the slot atomically after the customer accepts the policy.
///
/// The server remains authoritative: a stale price or policy returns a
/// conflict, the screen asks the customer to refresh and accept the updated
/// quote, and retries of the same payload reuse the same idempotency key.
class BookingReviewScreen extends ConsumerStatefulWidget {
  const BookingReviewScreen({
    super.key,
    required this.workerId,
    required this.serviceId,
    required this.slotId,
  });

  final String workerId;
  final String serviceId;
  final String slotId;

  @override
  ConsumerState<BookingReviewScreen> createState() =>
      _BookingReviewScreenState();
}

class _BookingReviewScreenState extends ConsumerState<BookingReviewScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _locality = TextEditingController();
  final TextEditingController _address = TextEditingController();
  final TextEditingController _contact = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  bool _localityPrefillScheduled = false;
  bool _policyAccepted = false;
  String? _acceptedPolicyVersion;
  int? _acceptedTotalPaise;
  String? _requestKey;
  String? _submittedFingerprint;
  bool _submitting = false;
  String? _errorMessage;
  bool _conflict = false;

  WorkQuoteKey get _quoteKey => (
    workerId: widget.workerId,
    serviceId: widget.serviceId,
    slotId: widget.slotId,
  );

  @override
  void didUpdateWidget(covariant BookingReviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workerId != widget.workerId ||
        oldWidget.serviceId != widget.serviceId ||
        oldWidget.slotId != widget.slotId) {
      _locality.clear();
      _address.clear();
      _contact.clear();
      _notes.clear();
      _localityPrefillScheduled = false;
      _policyAccepted = false;
      _acceptedPolicyVersion = null;
      _acceptedTotalPaise = null;
      _requestKey = null;
      _submittedFingerprint = null;
      _errorMessage = null;
      _conflict = false;
    }
  }

  @override
  void dispose() {
    _locality.dispose();
    _address.dispose();
    _contact.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _scheduleLocalityPrefill(String locality) {
    if (_localityPrefillScheduled || locality.trim().isEmpty) return;
    _localityPrefillScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_locality.text.trim().isEmpty) {
        _locality.text = locality.trim();
      }
    });
  }

  bool _acceptanceMatches(WorkQuoteModel quote) {
    return _policyAccepted &&
        _acceptedPolicyVersion == quote.policyVersion &&
        _acceptedTotalPaise == quote.totalPaise;
  }

  void _refreshQuote() {
    setState(() {
      _errorMessage = null;
      _conflict = false;
    });
    ref.invalidate(workQuoteProvider(_quoteKey));
    ref.invalidate(publicWorkerSlotsProvider(widget.workerId));
  }

  Future<void> _submit(WorkQuoteModel quote) async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    final bool acceptanceCurrent = _acceptanceMatches(quote);
    if (!acceptanceCurrent) {
      setState(() {
        _errorMessage = _policyAccepted
            ? 'The quote changed. Review the updated totals and accept the policy again.'
            : 'Accept the cancellation policy and the quoted total before reserving.';
        _conflict = _policyAccepted;
      });
      return;
    }
    final bool formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid) return;

    final String notes = _notes.text.trim();
    final WorkBookingReserveInput draft = WorkBookingReserveInput(
      workerId: quote.workerId,
      serviceId: quote.serviceId,
      slotId: quote.slotId,
      expectedTotalPaise: quote.totalPaise,
      acceptedPolicyVersion: quote.policyVersion,
      locality: _locality.text.trim(),
      serviceAddress: _address.text.trim(),
      contactNumber: _contact.text.trim(),
      taskNotes: notes.isEmpty ? null : notes,
      requestKey: 'pending-request-key',
    );
    final String fingerprint = draft.payloadFingerprint;
    if (_requestKey == null || _submittedFingerprint != fingerprint) {
      _requestKey = generateRequestKey();
      _submittedFingerprint = fingerprint;
    }
    final WorkBookingReserveInput input = WorkBookingReserveInput(
      workerId: draft.workerId,
      serviceId: draft.serviceId,
      slotId: draft.slotId,
      expectedTotalPaise: draft.expectedTotalPaise,
      acceptedPolicyVersion: draft.acceptedPolicyVersion,
      locality: draft.locality,
      serviceAddress: draft.serviceAddress,
      contactNumber: draft.contactNumber,
      taskNotes: draft.taskNotes,
      requestKey: _requestKey!,
    );

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _conflict = false;
    });
    final WorkBookingModel? booking = await ref
        .read(workReserveControllerProvider.notifier)
        .reserve(input);
    if (!mounted) return;
    if (booking == null) {
      final Object? error = ref.read(workReserveControllerProvider).error;
      final AppException mapped = mapError(
        error ?? const UnexpectedException(),
      );
      setState(() {
        _submitting = false;
        _errorMessage = mapped.userMessage;
        _conflict = mapped is ConflictException;
      });
      return;
    }
    setState(() {
      _submitting = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Slot reserved. Pay the advance before the hold expires.',
          ),
        ),
      );
    if (!mounted) return;
    context.pushReplacement(
      AppRoutes.workHireAdvanceCheckoutPath(booking.id, purpose: 'advance'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<WorkQuoteModel> quoteState = ref.watch(
      workQuoteProvider(_quoteKey),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Review booking'),
        actions: <Widget>[
          IconButton(
            key: const Key('booking_review_refresh_button'),
            tooltip: 'Refresh quote',
            icon: const Icon(Icons.refresh),
            onPressed: _submitting ? null : _refreshQuote,
          ),
        ],
      ),
      body: quoteState.when(
        loading: () => const LoadingView(message: 'Loading your quote...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('booking_review_quote_error'),
          title: 'Could not load quote',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: _refreshQuote,
        ),
        data: (WorkQuoteModel quote) {
          _scheduleLocalityPrefill(quote.locality);
          return _buildContent(context, quote);
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, WorkQuoteModel quote) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool acceptanceCurrent = _acceptanceMatches(quote);
    final bool quoteChangedAfterAccept = _policyAccepted && !acceptanceCurrent;

    return ListView(
      key: const Key('booking_review_body'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      children: <Widget>[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Service & schedule', style: text.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                _ReviewRow(label: 'Worker', value: quote.workerName),
                _ReviewRow(
                  label: 'Primary skill',
                  value: quote.workerPrimarySkill,
                ),
                _ReviewRow(label: 'Service', value: quote.serviceTitle),
                if (quote.serviceScope.trim().isNotEmpty)
                  _ReviewRow(label: 'Scope', value: quote.serviceScope.trim()),
                _ReviewRow(
                  label: 'Duration',
                  value: '${quote.durationMinutes} min',
                ),
                _ReviewRow(
                  label: 'Time slot',
                  value: formatIstRange(quote.startsAt, quote.endsAt),
                  valueKey: const Key('booking_review_slot'),
                ),
                _ReviewRow(label: 'Worker locality', value: quote.locality),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          key: const Key('booking_review_price_card'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Price breakdown', style: text.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                _QuoteAmountRow(
                  label: 'Service total',
                  paise: quote.totalPaise,
                  valueKey: const Key('booking_review_total'),
                ),
                _QuoteAmountRow(
                  label: 'Advance due now (test policy)',
                  paise: quote.advancePaise,
                  valueKey: const Key('booking_review_advance'),
                ),
                _QuoteAmountRow(
                  label: 'Balance due after work',
                  paise: quote.balancePaise,
                  valueKey: const Key('booking_review_balance'),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'The slot is held for ${quote.holdMinutes} minutes after '
                  'you reserve. The worker has ${quote.acceptanceMinutes} '
                  'minutes to accept after the advance is paid in test mode.',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Task & contact details', style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'The exact address and contact number are only shared with '
                  'the worker after they accept this booking.',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Form(
                  key: _formKey,
                  child: Column(
                    children: <Widget>[
                      AppTextField(
                        key: const Key('booking_review_locality'),
                        controller: _locality,
                        label: 'Locality / area',
                        hint: 'e.g., Velachery, Chennai',
                        textInputAction: TextInputAction.next,
                        enabled: !_submitting,
                        validator: (String? value) =>
                            WorkBookingReserveInput.validateLocality(
                              value ?? '',
                            ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        key: const Key('booking_review_address'),
                        controller: _address,
                        label: 'Full service address',
                        hint: 'House / street / landmark',
                        maxLines: 2,
                        keyboardType: TextInputType.streetAddress,
                        enabled: !_submitting,
                        validator: (String? value) =>
                            WorkBookingReserveInput.validateServiceAddress(
                              value ?? '',
                            ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        key: const Key('booking_review_contact'),
                        controller: _contact,
                        label: 'Contact number',
                        hint: '10-digit Indian mobile number',
                        keyboardType: TextInputType.phone,
                        enabled: !_submitting,
                        validator: (String? value) =>
                            WorkBookingReserveInput.validateContactNumber(
                              value ?? '',
                            ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        key: const Key('booking_review_notes'),
                        controller: _notes,
                        label: 'Task notes (optional)',
                        hint: 'Describe the work, access details, etc.',
                        maxLines: 3,
                        keyboardType: TextInputType.multiline,
                        enabled: !_submitting,
                        validator: WorkBookingReserveInput.validateTaskNotes,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          key: const Key('booking_review_policy_card'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Cancellation & refund policy', style: text.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Policy ${quote.policyVersion} · minimum lead time '
                  '${quote.minLeadMinutes} min',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(quote.cancellationTerms, style: text.bodyMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Test policy only. Phase 3 uses a test gateway and no real '
                  'money moves; refunds are recorded as obligations and '
                  'processed in Phase 4.',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (quoteChangedAfterAccept)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      'The quote changed. Review the updated totals and '
                      'accept the policy again.',
                      key: const Key('booking_review_quote_changed'),
                      style: text.bodyMedium?.copyWith(color: colors.error),
                    ),
                  ),
                CheckboxListTile(
                  key: const Key('booking_review_policy_accept'),
                  value: acceptanceCurrent,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: _submitting
                      ? null
                      : (bool? value) {
                          setState(() {
                            if (value == true) {
                              _policyAccepted = true;
                              _acceptedPolicyVersion = quote.policyVersion;
                              _acceptedTotalPaise = quote.totalPaise;
                              _errorMessage = null;
                              _conflict = false;
                            } else {
                              _policyAccepted = false;
                              _acceptedPolicyVersion = null;
                              _acceptedTotalPaise = null;
                            }
                          });
                        },
                  title: Text(
                    'I accept policy ${quote.policyVersion} and the quoted '
                    'total of ${Money.formatPaise(quote.totalPaise)}.',
                    style: text.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_errorMessage != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('booking_review_error'),
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: colors.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _errorMessage!,
                  style: text.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
                if (_conflict)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('booking_review_refresh_quote'),
                      onPressed: _submitting ? null : _refreshQuote,
                      child: const Text('Refresh quote and try again'),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        AppButton(
          key: const Key('booking_review_submit'),
          label: 'Reserve slot & continue to advance',
          icon: Icons.event_available_outlined,
          isLoading: _submitting,
          onPressed: _submitting ? null : () => _submit(quote),
        ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.label, required this.value, this.valueKey});

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(value, key: valueKey, style: text.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _QuoteAmountRow extends StatelessWidget {
  const _QuoteAmountRow({
    required this.label,
    required this.paise,
    this.valueKey,
  });

  final String label;
  final int paise;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          PriceText(
            paise,
            key: valueKey,
            style: text.titleSmall?.copyWith(color: colors.onSurface),
          ),
        ],
      ),
    );
  }
}
