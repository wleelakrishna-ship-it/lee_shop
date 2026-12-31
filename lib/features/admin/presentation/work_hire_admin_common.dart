import 'package:flutter/material.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/format/money.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../worker_hiring/domain/booking_engine_action.dart';

/// Shared admin formatting for UTC timestamps.
String formatAdminDateTime(DateTime value) {
  final DateTime local = value.toLocal();
  final String day = local.day.toString().padLeft(2, '0');
  final String month = local.month.toString().padLeft(2, '0');
  final String hour = local.hour.toString().padLeft(2, '0');
  final String minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year} $hour:$minute';
}

/// Shared admin date-only formatting for work dates.
String formatAdminDate(DateTime value) {
  final String day = value.day.toString().padLeft(2, '0');
  final String month = value.month.toString().padLeft(2, '0');
  return '$day/$month/${value.year}';
}

String formatAdminPaise(int paise) => Money.formatPaise(paise);

/// Small status/label chip used across admin support screens.
class AdminStatusChip extends StatelessWidget {
  const AdminStatusChip({super.key, required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color effective = color ?? colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: effective.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: effective, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Horizontal, scrollable status filter chips.
class AdminFilterChips extends StatelessWidget {
  const AdminFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.keyPrefix,
  });

  final List<({String value, String label})> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          for (final ({String value, String label}) option in options)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                key: Key(
                  '${keyPrefix}_${option.value.isEmpty ? 'ALL' : option.value}',
                ),
                label: Text(option.label),
                selected: selected == option.value,
                onSelected: (_) => onSelected(option.value),
              ),
            ),
        ],
      ),
    );
  }
}

/// A label/value line inside admin summary cards.
class AdminInfoRow extends StatelessWidget {
  const AdminInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueKey,
  });

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: text.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, key: valueKey, style: text.bodyMedium),
          ),
        ],
      ),
    );
  }
}

/// Section heading card used by admin support pages.
class AdminSection extends StatelessWidget {
  const AdminSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

/// Collects a resolution outcome + note before resolving a dispute.
class DisputeResolutionInput {
  const DisputeResolutionInput({
    required this.outcome,
    required this.resolution,
  });

  final DisputeResolutionOutcome outcome;
  final String resolution;
}

Future<DisputeResolutionInput?> showResolveDisputeDialog(
  BuildContext context, {
  required String disputeId,
}) {
  return showDialog<DisputeResolutionInput>(
    context: context,
    builder: (_) => _ResolveDisputeDialog(disputeId: disputeId),
  );
}

class _ResolveDisputeDialog extends StatefulWidget {
  const _ResolveDisputeDialog({required this.disputeId});

  final String disputeId;

  @override
  State<_ResolveDisputeDialog> createState() => _ResolveDisputeDialogState();
}

class _ResolveDisputeDialogState extends State<_ResolveDisputeDialog> {
  final TextEditingController _note = TextEditingController();
  DisputeResolutionOutcome _outcome = DisputeResolutionOutcome.cancel;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final String note = _note.text.trim();
    if (note.length < 5) {
      setState(() {
        _error = 'Enter a resolution note (at least 5 characters).';
      });
      return;
    }
    Navigator.of(context)
        .pop(DisputeResolutionInput(outcome: _outcome, resolution: note));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Resolve dispute'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Dispute ${widget.disputeId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              children: <Widget>[
                ChoiceChip(
                  key: const Key('dispute_outcome_CANCEL'),
                  label: const Text('Cancel booking'),
                  selected: _outcome == DisputeResolutionOutcome.cancel,
                  onSelected: (_) => setState(
                    () => _outcome = DisputeResolutionOutcome.cancel,
                  ),
                ),
                ChoiceChip(
                  key: const Key('dispute_outcome_COMPLETE'),
                  label: const Text('Complete booking'),
                  selected: _outcome == DisputeResolutionOutcome.complete,
                  onSelected: (_) => setState(
                    () => _outcome = DisputeResolutionOutcome.complete,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              key: const Key('dispute_resolution_note'),
              controller: _note,
              label: 'Resolution note',
              hint: 'Explain the support decision',
              maxLines: 3,
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                key: const Key('dispute_resolution_error'),
                style: TextStyle(color: colors.error),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('dispute_resolve_submit'),
          onPressed: _submit,
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}
