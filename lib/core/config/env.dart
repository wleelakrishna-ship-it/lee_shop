/// Compile-time configuration supplied with `--dart-define` or
/// `--dart-define-from-file=env/dev.json`.
///
/// Only public values (project URL and the anon key) belong here. Never add a
/// service-role key or other secret to the Flutter build.
abstract final class Env {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  /// Rollout flag for the Work Hire marketplace module.
  ///
  /// Enabled by default so release builds expose Work Hire. It can be turned
  /// off with `--dart-define=WORKER_HIRING_ENABLED=false` or the same key in
  /// `env/dev.json`. The flag only hides navigation; all authorization stays
  /// server-side.
  static const bool workerHiringEnabled = bool.fromEnvironment(
    'WORKER_HIRING_ENABLED',
    defaultValue: true,
  );

  static bool get hasSupabaseConfig =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
