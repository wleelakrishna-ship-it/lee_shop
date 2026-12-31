/// Allowed primary skills shown in the app.
///
/// The database CHECK constraint also accepts the legacy value `Mason`; the
/// app maps that legacy value to `Construction Worker` when editing a profile.
const List<String> kWorkerPrimarySkills = <String>[
  'Electrician',
  'Plumber',
  'Carpenter',
  'Painter',
  'Construction Worker',
  'Cleaning',
  'Gardening',
  'Agricultural Worker',
  'Driver',
  'Housekeeping',
  'Other',
];

/// Allowed working types selected during worker registration.
const List<String> kWorkerWorkingTypes = <String>['Part Time', 'Full Time'];

/// Prefix used to store the selected working type in the existing
/// `worker_profiles.additional_skills` text array.
///
/// The Additional Skills field was removed from the worker form. Reusing the
/// existing array keeps the feature compatible with the current database
/// schema and the existing `worker_public_profiles` view without a migration.
const String kWorkingTypeMarkerPrefix = 'working_type:';

String encodeWorkerWorkingType(String workingType) =>
    '$kWorkingTypeMarkerPrefix$workingType';

String? decodeWorkerWorkingType(Iterable<String> values) {
  for (final String value in values) {
    if (value.startsWith(kWorkingTypeMarkerPrefix)) {
      final String type = value.substring(kWorkingTypeMarkerPrefix.length);
      if (kWorkerWorkingTypes.contains(type)) return type;
    }
  }
  return null;
}

List<String> withoutWorkingTypeMarkers(Iterable<String> values) {
  return values
      .where((String value) => !value.startsWith(kWorkingTypeMarkerPrefix))
      .toList(growable: false);
}

/// Maps legacy stored primary skills to the current list. Returns `null` if
/// the value is not selectable in the form.
String? normalizeWorkerPrimarySkill(String value) {
  final String mapped = value == 'Mason' ? 'Construction Worker' : value;
  return kWorkerPrimarySkills.contains(mapped) ? mapped : null;
}
