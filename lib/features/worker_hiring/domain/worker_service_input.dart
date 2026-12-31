/// Validated fixed-price service offered by a worker.
///
/// This is only what the worker types. Ownership, worker id and timestamps are
/// assigned or checked by database triggers/RLS on `public.worker_services`.
class WorkerServiceInput {
  const WorkerServiceInput({
    required this.title,
    required this.scopeDescription,
    required this.pricePaise,
    required this.durationMinutes,
    this.categoryId,
    this.active = true,
  });

  final String title;
  final String scopeDescription;

  /// Integer paise; never store or compare rupees as a double.
  final int pricePaise;
  final int durationMinutes;
  final String? categoryId;
  final bool active;

  static const int maxPricePaise = 100000000;
  static const int minDurationMinutes = 15;
  static const int maxDurationMinutes = 1440;

  static String? validateTitle(String? value) {
    final String title = value?.trim() ?? '';
    if (title.length < 3 || title.length > 100) {
      return 'Enter a service title between 3 and 100 characters.';
    }
    return null;
  }

  static String? validateScope(String? value) {
    final String scope = value?.trim() ?? '';
    if (scope.length < 10 || scope.length > 1000) {
      return 'Describe the scope in 10 to 1000 characters.';
    }
    return null;
  }

  static String? validatePricePaise(int? paise) {
    if (paise == null || paise <= 0 || paise > maxPricePaise) {
      return 'Enter a fixed price greater than ₹0 up to ₹10,00,000.';
    }
    return null;
  }

  static String? validateDurationMinutes(int? minutes) {
    if (minutes == null ||
        minutes < minDurationMinutes ||
        minutes > maxDurationMinutes) {
      return 'Enter a duration between 15 minutes and 24 hours.';
    }
    return null;
  }

  /// Column map for `public.worker_services` insert/update.
  ///
  /// Deliberately excludes `worker_id`, `currency`, `created_at` and
  /// `updated_at` so the client cannot dictate ownership or timestamps.
  Map<String, dynamic> toRow() => <String, dynamic>{
    'category_id': categoryId,
    'title': title.trim(),
    'scope_description': scopeDescription.trim(),
    'price_paise': pricePaise,
    'duration_minutes': durationMinutes,
    'active': active,
  };
}
