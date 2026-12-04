import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'errors.dart';
import 'profile.dart';

// ───────────────────────── who is signed in ─────────────────────────
class AppUser {
  final String id;
  final String? email;
  const AppUser(this.id, this.email);
}

abstract class AuthApi {
  AppUser? get current;
  Stream<AppUser?> get changes;
  /// Mobile number + 4-digit PIN through the pin-auth Edge Function ([create] = new account).
  Future<void> signInWithPin(String phone, String pin, {bool create = false, String name = ''});
  Future<void> signInWithGoogle();
  Future<void> signOut();
}

String friendlyAuthMessage(String m) {
  final s = m.toLowerCase();
  if (s.contains('rate limit') || s.contains('too many')) return 'Too many attempts — please wait a minute and try again';
  if (s.contains('socket') || s.contains('network') || s.contains('failed host lookup') || s.contains('connection')) return 'No internet connection';
  return m;
}

class SupabaseAuthApi implements AuthApi {
  GoTrueClient get _a => Supabase.instance.client.auth;
  static bool _googleReady = false;
  AppUser? _map(User? u) => u == null ? null : AppUser(u.id, u.email);

  @override
  AppUser? get current => _map(_a.currentUser);
  @override
  Stream<AppUser?> get changes => _a.onAuthStateChange.map((s) => _map(s.session?.user)).distinct((a, b) => a?.id == b?.id);

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on AuthException catch (e) {
      throw AuthFailure(friendlyAuthMessage(e.message));
    } on SocketException {
      throw const AuthFailure('No internet connection');
    }
  }

  @override
  Future<void> signInWithPin(String phone, String pin, {bool create = false, String name = ''}) => _guard(() async {
        try {
          final r = await Supabase.instance.client.functions
              .invoke('pin-auth', body: {'action': create ? 'signup' : 'login', 'phone': phone, 'pin': pin, 'name': name})
              .timeout(const Duration(seconds: 30));
          final d = r.data;
          if (d is! Map || d['refresh_token'] == null) throw const AuthFailure('Could not sign you in. Please try again.');
          await _a.setSession('${d['refresh_token']}');
        } on FunctionException catch (e) {
          final d = e.details;
          throw AuthFailure(d is Map && d['message'] != null ? '${d['message']}' : 'Could not sign you in (${e.status})');
        } on TimeoutException {
          throw const AuthFailure('No internet connection');
        }
      });

  @override
  Future<void> signInWithGoogle() async {
    if (Env.googleWebClientId.isEmpty) throw const AuthFailure('Google sign-in is not set up in this build (GOOGLE_WEB_CLIENT_ID missing)');
    try {
      if (!_googleReady) {
        await GoogleSignIn.instance.initialize(serverClientId: Env.googleWebClientId);
        _googleReady = true;
      }
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw const AuthFailure('Google did not return a sign-in token');
      await _guard(() => _a.signInWithIdToken(provider: OAuthProvider.google, idToken: idToken));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return; // user closed the chooser: not an error
      throw AuthFailure('Google sign-in failed (${e.code.name}). Check the Google setup in SETUP.md');
    }
  }

  @override
  Future<void> signOut() async {
    try { await GoogleSignIn.instance.signOut(); } catch (_) {}
    await _a.signOut();
  }
}

final authApiProvider = Provider<AuthApi>((_) => SupabaseAuthApi());

/// null = signed out.
final authUserProvider = StreamProvider<AppUser?>((ref) async* {
  final api = ref.watch(authApiProvider);
  yield api.current;
  yield* api.changes;
});

// ───────────────────────── server calls ─────────────────────────
abstract class Backend {
  Future<Map<String, dynamic>?> fetchProfile(String uid);
  Future<void> upsertProfile(Map<String, dynamic> row);
  /// Calls the gemini-proxy Edge Function. Throws [AiLimitException] (402) or [AiException].
  Future<Map<String, dynamic>> callAi(Map<String, dynamic> body);
  /// Calls the delete-account Edge Function (deletes photos, then the login and everything linked to it).
  Future<void> deleteAccount();
}

class SupabaseBackend implements Backend {
  SupabaseClient get _c => Supabase.instance.client;

  @override
  Future<Map<String, dynamic>?> fetchProfile(String uid) => _c.from('profiles').select().eq('id', uid).maybeSingle();
  @override
  Future<void> upsertProfile(Map<String, dynamic> row) async { await _c.from('profiles').upsert(row); }

  static String _msg(Object? details, String fallback) =>
      details is Map && details['message'] != null ? '${details['message']}' : (details is String && details.isNotEmpty ? details : fallback);

  @override
  Future<Map<String, dynamic>> callAi(Map<String, dynamic> body) async {
    try {
      final r = await _c.functions.invoke('gemini-proxy', body: body).timeout(const Duration(seconds: 60));
      final d = r.data;
      if (d is Map && d['ok'] == true) return Map<String, dynamic>.from(d);
      throw AiException(_msg(d, 'AI returned an unexpected answer'));
    } on FunctionException catch (e) {
      if (e.status == 402) throw AiLimitException(_msg(e.details, AiLimitException.renew));
      if (e.status == 401) throw const AiException('Please sign out and sign in again');
      throw AiException(_msg(e.details, 'AI error ${e.status}'));
    } on TimeoutException {
      throw const AiException('AI took too long to answer — check your internet');
    } on SocketException {
      throw const AiException('No internet connection');
    }
  }

  @override
  Future<void> deleteAccount() async {
    try {
      await _c.functions.invoke('delete-account').timeout(const Duration(seconds: 90));
    } on FunctionException catch (e) {
      throw Exception(_msg(e.details, 'Could not delete the account (${e.status})'));
    }
  }
}

final backendProvider = Provider<Backend>((_) => SupabaseBackend());

// ───────────────────────── profile (cached on the phone) ─────────────────────────
class ProfileNotifier extends AsyncNotifier<UserProfile?> {
  String? _uid;

  /// null = signed in but no profile yet → onboarding (also when the row has no name yet, see [UserProfile.complete]).
  @override
  Future<UserProfile?> build() async {
    final user = await ref.watch(authUserProvider.future);
    if (user == null) return null;
    _uid = user.id;
    final prefs = await SharedPreferences.getInstance();
    final key = 'profile_${user.id}';
    UserProfile? cached;
    try {
      final c = prefs.getString(key);
      if (c != null) cached = UserProfile.fromRow(jsonDecode(c) as Map<String, dynamic>);
    } catch (_) {}
    final backend = ref.read(backendProvider);
    if (cached != null) {
      // Open instantly from the cache; refresh quietly in the background.
      unawaited(backend.fetchProfile(user.id).timeout(const Duration(seconds: 10)).then((row) async {
        if (row == null) return;
        final raw = jsonEncode(row), changed = raw != prefs.getString(key);
        await prefs.setString(key, raw);
        if (ref.mounted && changed) state = AsyncData(UserProfile.fromRow(row)); // includes pass changes made by the shop
      }).catchError((_) {}));
      return cached;
    }
    final row = await backend.fetchProfile(user.id).timeout(const Duration(seconds: 12));
    if (row == null) return null;
    await prefs.setString(key, jsonEncode(row));
    return UserProfile.fromRow(row);
  }

  Future<void> save(UserProfile p) async {
    final uid = _uid ?? ref.read(authApiProvider).current?.id;
    if (uid == null) throw const AuthFailure('Please sign in again');
    final backend = ref.read(backendProvider);
    await backend.upsertProfile(p.toRow(uid));
    // Read it back: the server owns the pass / referral / owner fields.
    final row = await backend.fetchProfile(uid).catchError((_) => null) ?? {...p.toRow(uid), ..._serverFields(p)};
    await (await SharedPreferences.getInstance()).setString('profile_$uid', jsonEncode(row));
    state = AsyncData(UserProfile.fromRow(row));
  }

  static Map<String, dynamic> _serverFields(UserProfile p) => {
        'phone': p.phone, 'referral_code': p.referralCode, 'active_until': p.activeUntil?.toIso8601String(),
        'is_owner': p.isOwner, 'activated_once': p.activatedOnce,
      };

  /// Re-reads the profile from the server (e.g. after redeeming an unlock code).
  Future<void> refresh() async {
    final uid = _uid ?? ref.read(authApiProvider).current?.id;
    if (uid == null) return;
    final row = await ref.read(backendProvider).fetchProfile(uid);
    if (row == null) return;
    await (await SharedPreferences.getInstance()).setString('profile_$uid', jsonEncode(row));
    state = AsyncData(UserProfile.fromRow(row));
  }

  Future<void> setStyle({String? styleIdentity, String? fitPreference}) async {
    final cur = state.value;
    if (cur == null) return;
    await save(cur.copyWith(styleIdentity: styleIdentity, fitPreference: fitPreference));
  }

  /// Removes the cached copy (logout / account deletion).
  static Future<void> forget(String uid) async => (await SharedPreferences.getInstance()).remove('profile_$uid');
}

final profileProvider = AsyncNotifierProvider<ProfileNotifier, UserProfile?>(ProfileNotifier.new);
