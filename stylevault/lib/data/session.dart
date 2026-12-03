import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../backend/backend.dart';
import '../services/notify.dart';
import 'db.dart';
import 'sync.dart';

/// Ends the session (logout, or after the account was deleted) and leaves nothing of the user on this phone:
/// stops syncing, cancels the reminder, deletes the user's local database + photos + cached data, signs out.
class SessionControl {
  SessionControl(this._ref);
  final Ref _ref;

  Future<void> end() async {
    final uid = _ref.read(authApiProvider).current?.id;
    _ref.read(syncProvider.notifier).stop();
    await cancelMorningNotification();
    if (uid != null) {
      try { await (await _ref.read(dbProvider.future)).close(); } catch (_) {}
      await wipeLocalData(uid, await _ref.read(imageStoreProvider.future), await _ref.read(dbDirProvider.future));
      await ProfileNotifier.forget(uid);
    }
    try {
      await _ref.read(authApiProvider).signOut();
    } catch (_) {/* an already-deleted account can't be signed out on the server; the local session is cleared regardless */}
  }
}

/// Overridable in tests.
final sessionProvider = Provider<SessionControl>((ref) => SessionControl(ref));
