/// Admin-managed Work Hire service category input.
///
/// Ownership and admin authorization are enforced by the database trigger and
/// RLS policies on `public.work_categories`; the client only sends the
/// editable catalogue fields.
class WorkCategoryInput {
  const WorkCategoryInput({
    required this.slug,
    required this.displayName,
    this.description,
    required this.active,
    required this.ordering,
  });

  final String slug;
  final String displayName;
  final String? description;
  final bool active;
  final int ordering;

  static final RegExp _slugPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

  static String? validateSlug(String? value) {
    final String slug = value?.trim().toLowerCase() ?? '';
    if (slug.length < 2 || slug.length > 60 || !_slugPattern.hasMatch(slug)) {
      return 'Use 2 to 60 lowercase letters, numbers or single hyphens.';
    }
    return null;
  }

  static String? validateDisplayName(String? value) {
    final String name = value?.trim() ?? '';
    if (name.length < 2 || name.length > 80) {
      return 'Enter a category name between 2 and 80 characters.';
    }
    return null;
  }

  static String? validateDescription(String? value) {
    if ((value?.trim().length ?? 0) > 500) {
      return 'Use 500 characters or fewer for the description.';
    }
    return null;
  }

  static String? validateOrdering(int? value) {
    if (value == null || value < 0 || value > 10000) {
      return 'Ordering must be between 0 and 10000.';
    }
    return null;
  }

  /// Column map for `public.work_categories` insert/update.
  Map<String, dynamic> toRow() {
    final String trimmedDescription = description?.trim() ?? '';
    return <String, dynamic>{
      'slug': slug.trim().toLowerCase(),
      'display_name': displayName.trim(),
      'description': trimmedDescription.isEmpty ? null : trimmedDescription,
      'active': active,
      'ordering': ordering,
    };
  }
}
