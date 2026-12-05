/// Build-time settings, passed with --dart-define (the CI workflow does this from GitHub secrets).
/// Both Supabase values are PUBLIC by design (the anon key only works within the database's Row-Level Security rules).
/// No AI key lives here: Gemini is called only by the server-side `gemini-proxy` function.
class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get configured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
