import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../backend/backend.dart';
import 'db.dart';
import 'image_store.dart';

// ───────────────────────── local row  <->  cloud row ─────────────────────────
// Local columns are camelCase (SQLite); cloud columns are snake_case (Postgres). Times: local ms, cloud ISO-8601.
String _iso(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true).toIso8601String();
String? _isoN(Object? ms) => ms == null ? null : _iso(ms);
int _ms(Object? iso) => DateTime.parse('$iso').millisecondsSinceEpoch;
int? _msN(Object? iso) => iso == null ? null : _ms(iso);
List<String> _list(Object? v) => v is List ? [for (final e in v) '$e'] : const [];
List<String> _csv(Object? s) => (s == null || (s as String).isEmpty) ? const [] : s.split(',');

Map<String, dynamic> itemToRemote(Map<String, Object?> r, String uid) => {
      'id': r['id'], 'user_id': uid, 'name': r['name'], 'image_path': r['imagePath'] ?? '', 'category': r['category'],
      'sub_type': r['subType'] ?? '', 'color_hex': r['colorHex'], 'color_name': r['colorName'] ?? '', 'pattern': r['pattern'] ?? 'solid',
      'formality': r['formality'] ?? 3, 'styles': _csv(r['styles']), 'occasions': _csv(r['occasions']), 'seasons': _csv(r['seasons']),
      'sleeve': r['sleeve'] ?? '', 'is_favourite': r['isFavourite'] == 1, 'times_worn': r['timesWorn'] ?? 0, 'last_worn': _isoN(r['lastWorn']),
      'is_hidden': r['isHidden'] == 1, 'created_at': _iso(r['createdAt'] ?? r['updatedAt']), 'updated_at': _iso(r['updatedAt']),
    };

Map<String, Object?> itemFromRemote(Map<String, dynamic> r) => {
      'id': r['id'], 'name': r['name'], 'imagePath': r['image_path'] ?? '', 'category': r['category'], 'subType': r['sub_type'] ?? '',
      'colorHex': (r['color_hex'] as num).toInt(), 'colorName': r['color_name'] ?? '', 'pattern': r['pattern'] ?? 'solid',
      'formality': r['formality'] ?? 3, 'styles': _list(r['styles']).join(','), 'occasions': _list(r['occasions']).join(','),
      'seasons': _list(r['seasons']).join(','), 'sleeve': r['sleeve'] ?? '', 'isFavourite': r['is_favourite'] == true ? 1 : 0,
      'timesWorn': r['times_worn'] ?? 0, 'lastWorn': _msN(r['last_worn']), 'isHidden': r['is_hidden'] == true ? 1 : 0,
      'createdAt': _ms(r['created_at']), 'updatedAt': _ms(r['updated_at']), 'dirty': 0, 'imageDirty': 0, 'deleted': 0,
    };

Map<String, dynamic> lookToRemote(Map<String, Object?> r, String uid) => {
      'id': r['id'], 'user_id': uid, 'item_ids': _csv(r['itemIds']), 'occasion': r['occasion'], 'style': r['style'], 'score': r['score'],
      'explanation': r['explanation'], 'is_saved': r['isSaved'] == 1, 'worn_on': _isoN(r['wornOn']),
      'created_at': _iso(r['createdAt']), 'updated_at': _iso(r['updatedAt']),
    };

Map<String, Object?> lookFromRemote(Map<String, dynamic> r) => {
      'id': r['id'], 'itemIds': _list(r['item_ids']).join(','), 'occasion': r['occasion'], 'style': r['style'], 'score': r['score'],
      'explanation': r['explanation'], 'isSaved': r['is_saved'] == true ? 1 : 0, 'wornOn': _msN(r['worn_on']),
      'createdAt': _ms(r['created_at']), 'updatedAt': _ms(r['updated_at']), 'dirty': 0, 'deleted': 0,
    };

Map<String, dynamic> planToRemote(Map<String, Object?> r, String uid) => {
      'user_id': uid, 'plan_date': r['date'], 'activity': r['activity'], 'item_ids': _csv(r['itemIds']), 'score': r['score'],
      'explanation': r['explanation'], 'is_locked': r['isLocked'] == 1, 'updated_at': _iso(r['updatedAt']),
    };

Map<String, Object?> planFromRemote(Map<String, dynamic> r) => {
      'date': r['plan_date'], 'activity': r['activity'], 'itemIds': _list(r['item_ids']).join(','), 'score': r['score'],
      'explanation': r['explanation'], 'isLocked': r['is_locked'] == true ? 1 : 0, 'updatedAt': _ms(r['updated_at']), 'dirty': 0,
    };

// ───────────────────────── the cloud, as the sync engine sees it ─────────────────────────
abstract class RemoteStore {
  /// Rows of [table] whose server-side `synced_at` is later than [since] (everything when null), oldest first.
  Future<List<Map<String, dynamic>>> fetchChanged(String table, String? since);
  Future<Set<String>> fetchIds(String table);
  Future<void> upsert(String table, Map<String, dynamic> row);
  Future<void> delete(String table, String id);
  Future<void> uploadImage(String rel, Uint8List bytes);
  Future<Uint8List?> downloadImage(String rel); // null = not found
  Future<void> deleteImage(String rel);
}

class SupabaseRemoteStore implements RemoteStore {
  SupabaseClient get _c => Supabase.instance.client;
  StorageFileApi get _bucket => _c.storage.from('wardrobe');

  /// Without a live session the database would answer as "anonymous" (empty), which must never look like "you have no data".
  void _requireSession() {
    if (_c.auth.currentSession == null) throw StateError('Not signed in');
  }

  @override
  Future<List<Map<String, dynamic>>> fetchChanged(String table, String? since) async {
    _requireSession();
    final out = <Map<String, dynamic>>[];
    var cursor = since;
    while (true) {
      var q = _c.from(table).select();
      if (cursor != null) q = q.gt('synced_at', cursor);
      final page = await q.order('synced_at').limit(1000);
      out.addAll(page);
      if (page.length < 1000) break;
      cursor = '${page.last['synced_at']}';
    }
    return out;
  }

  @override
  Future<Set<String>> fetchIds(String table) async {
    _requireSession();
    return {for (final r in await _c.from(table).select('id')) '${r['id']}'};
  }

  @override
  Future<void> upsert(String table, Map<String, dynamic> row) async {
    _requireSession();
    await _c.from(table).upsert(row, onConflict: table == 'plans' ? 'user_id,plan_date' : 'id');
  }

  @override
  Future<void> delete(String table, String id) async {
    _requireSession();
    await _c.from(table).delete().eq('id', id);
  }

  @override
  Future<void> uploadImage(String rel, Uint8List bytes) async {
    _requireSession();
    await _bucket.uploadBinary(rel, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true));
  }

  @override
  Future<Uint8List?> downloadImage(String rel) async {
    _requireSession();
    try {
      return await _bucket.download(rel);
    } on StorageException catch (e) {
      if (e.statusCode == '404' || e.statusCode == '400') return null;
      rethrow;
    }
  }

  @override
  Future<void> deleteImage(String rel) async {
    _requireSession();
    await _bucket.remove([rel]);
  }
}

final remoteStoreProvider = Provider<RemoteStore>((_) => SupabaseRemoteStore());

// ───────────────────────── the engine ─────────────────────────
class SyncReport {
  int pushed = 0, pulled = 0, removed = 0, imagesDownloaded = 0, orphansDeleted = 0;
  /// Something on the phone changed because of a pull, so screens should reload.
  bool get changedLocal => pulled > 0 || removed > 0 || imagesDownloaded > 0;
}

class SyncException implements Exception {
  final String first;
  final int failures;
  const SyncException(this.first, this.failures);
  @override
  String toString() => failures > 1 ? '$first (+${failures - 1} more)' : first;
}

/// Local-first sync. The phone's SQLite is the source of truth for the UI; this keeps it equal to the cloud.
///  • pull:  rows the server changed since our cursor come down; the newer `updatedAt` wins.
///  • push:  rows still marked dirty (and delete tombstones) go up; photos are uploaded first.
///  • full:  also removes local rows that no longer exist in the cloud (deleted on another device) and deletes orphan photos.
class SyncEngine {
  SyncEngine({required this.db, required this.remote, required this.images, required this.uid, required this.prefs, String? namespace}) : _ns = namespace ?? 'sync_$uid';
  final Database db;
  final RemoteStore remote;
  final ImageStore images;
  final String uid;
  final SharedPreferences prefs;

  final String _ns; // where this phone remembers how far it has pulled (overridable so tests can simulate two phones)
  String _cursorKey(String t) => '${_ns}_$t';

  Future<int> pendingCount() async {
    var n = 0;
    for (final t in ['items', 'looks', 'plans']) {
      n += Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $t WHERE dirty=1')) ?? 0;
    }
    return n;
  }

  Future<SyncReport> run({bool full = false}) async {
    final rep = SyncReport();
    final errors = <Object>[];
    Future<void> step(Future<void> Function() f) async {
      try { await f(); } catch (e) { errors.add(e); }
    }

    // Pull BEFORE push: if another phone changed a row more recently than our pending edit, theirs wins (last write wins);
    // only edits that are still the newest are then uploaded, so an older edit can never overwrite a newer one in the cloud.
    await step(() => _pullItems(rep));
    await step(() => _pullLooks(rep));
    await step(() => _pullPlans(rep));
    await step(() => _pushItems(rep, errors));
    await step(() => _pushLooks(rep, errors));
    await step(() => _pushPlans(rep, errors));
    if (full) {
      await step(() => _removeDeletedRemotely('items', rep));
      await step(() => _removeDeletedRemotely('looks', rep));
    }
    await step(() => _fetchMissingImages(rep));
    if (full) await step(() async => rep.orphansDeleted = await _sweep());
    if (errors.isNotEmpty) throw SyncException('${errors.first}', errors.length);
    return rep;
  }

  // ── push ──
  Future<void> _pushItems(SyncReport rep, List<Object> errors) async {
    for (final r in await db.query('items', where: 'dirty=1')) {
      final id = r['id'] as String, rel = (r['imagePath'] as String?) ?? '';
      try {
        if (r['deleted'] == 1) {
          await remote.delete('items', id);
          if (rel.isNotEmpty) await remote.deleteImage(rel);
          await db.delete('items', where: 'id=? AND deleted=1', whereArgs: [id]);
        } else {
          if (r['imageDirty'] == 1 && rel.isNotEmpty) {
            final f = images.fileFor(rel);
            if (f.existsSync()) await remote.uploadImage(rel, await f.readAsBytes());
          }
          await remote.upsert('items', itemToRemote(r, uid));
          // Only clear the flags if nobody edited the row while we were uploading.
          await db.update('items', {'dirty': 0, 'imageDirty': 0}, where: 'id=? AND updatedAt=?', whereArgs: [id, r['updatedAt']]);
        }
        rep.pushed++;
      } catch (e) {
        errors.add(e);
      }
    }
  }

  Future<void> _pushLooks(SyncReport rep, List<Object> errors) async {
    for (final r in await db.query('looks', where: 'dirty=1')) {
      final id = r['id'] as String;
      try {
        if (r['deleted'] == 1) {
          await remote.delete('looks', id);
          await db.delete('looks', where: 'id=? AND deleted=1', whereArgs: [id]);
        } else {
          await remote.upsert('looks', lookToRemote(r, uid));
          await db.update('looks', {'dirty': 0}, where: 'id=? AND updatedAt=?', whereArgs: [id, r['updatedAt']]);
        }
        rep.pushed++;
      } catch (e) {
        errors.add(e);
      }
    }
  }

  Future<void> _pushPlans(SyncReport rep, List<Object> errors) async {
    for (final r in await db.query('plans', where: 'dirty=1')) {
      try {
        await remote.upsert('plans', planToRemote(r, uid));
        await db.update('plans', {'dirty': 0}, where: 'date=? AND updatedAt=?', whereArgs: [r['date'], r['updatedAt']]);
        rep.pushed++;
      } catch (e) {
        errors.add(e);
      }
    }
  }

  // ── pull ──
  /// Returns the newest `synced_at` seen (kept as the server's own string, so microseconds are never rounded away).
  String? _newest(String? a, Object? b) {
    if (b == null) return a;
    if (a == null) return '$b';
    return DateTime.parse('$b').isAfter(DateTime.parse(a)) ? '$b' : a;
  }

  Future<void> _pull(String table, String keyCol, String remoteKey, Map<String, Object?> Function(Map<String, dynamic>) toLocal, SyncReport rep) async {
    final since = prefs.getString(_cursorKey(table));
    final rows = await remote.fetchChanged(table, since);
    var newest = since;
    for (final r in rows) {
      newest = _newest(newest, r['synced_at']);
      final key = '${r[remoteKey]}';
      final local = (await db.query(table, where: '$keyCol=?', whereArgs: [key], limit: 1)).firstOrNull;
      final remoteUpdated = _ms(r['updated_at']);
      // Newer wins, even over a pending local edit or delete; on a tie the phone keeps its own copy.
      final take = local == null || remoteUpdated > (local['updatedAt'] as int? ?? 0);
      if (take) {
        await db.insert(table, toLocal(r), conflictAlgorithm: ConflictAlgorithm.replace);
        rep.pulled++;
      }
    }
    if (newest != null && newest != since) await prefs.setString(_cursorKey(table), newest);
  }

  Future<void> _pullItems(SyncReport rep) => _pull('items', 'id', 'id', itemFromRemote, rep);
  Future<void> _pullLooks(SyncReport rep) => _pull('looks', 'id', 'id', lookFromRemote, rep);
  Future<void> _pullPlans(SyncReport rep) => _pull('plans', 'date', 'plan_date', planFromRemote, rep);

  /// Rows deleted on another device disappear here too. Never trusts an empty answer for a non-trivial local set.
  Future<void> _removeDeletedRemotely(String table, SyncReport rep) async {
    final remoteIds = await remote.fetchIds(table);
    final local = await db.query(table, columns: ['id', if (table == 'items') 'imagePath'], where: 'dirty=0 AND deleted=0');
    if (remoteIds.isEmpty && local.length > 5) return; // looks like a read problem, not a real wipe
    for (final r in local) {
      if (!remoteIds.contains(r['id'])) {
        if (table == 'items') images.delete((r['imagePath'] as String?) ?? '');
        await db.delete(table, where: 'id=?', whereArgs: [r['id']]);
        rep.removed++;
      }
    }
  }

  /// Photos of items that arrived from the cloud (or from another device) are downloaded in small batches.
  Future<void> _fetchMissingImages(SyncReport rep) async {
    final rows = await db.query('items', columns: ['imagePath'], where: "deleted=0 AND imagePath<>''");
    var budget = 25;
    for (final r in rows) {
      final rel = r['imagePath'] as String;
      if (images.fileFor(rel).existsSync()) continue;
      if (budget-- <= 0) break;
      try {
        final bytes = await remote.downloadImage(rel);
        if (bytes != null) {
          await images.write(rel, bytes);
          rep.imagesDownloaded++;
        }
      } catch (_) {/* try again next sync */}
    }
  }

  /// Deletes photo files no item refers to (left behind by a crash, a retake, or an old version).
  Future<int> _sweep() async {
    final keep = {for (final r in await db.query('items', columns: ['imagePath'], where: "imagePath<>''")) r['imagePath'] as String};
    return images.sweep(uid, keep);
  }
}

// ───────────────────────── when to sync ─────────────────────────
enum SyncPhase { idle, syncing, error }

class SyncStatus {
  final SyncPhase phase;
  final DateTime? lastSync;
  final String? error;
  const SyncStatus(this.phase, {this.lastSync, this.error});
}

class SyncController extends Notifier<SyncStatus> {
  Timer? _debounce, _periodic;
  bool _running = false, _started = false, _fullNext = true;

  @override
  SyncStatus build() {
    ref.onDispose(stop);
    return const SyncStatus(SyncPhase.idle);
  }

  /// Called once the user is signed in and has a profile: syncs now, then every 90 s while the app is open.
  void start() {
    if (_started) return;
    _started = true;
    _periodic = Timer.periodic(const Duration(seconds: 90), (_) => request(immediate: true));
    request(immediate: true, full: true);
  }

  void stop() {
    _started = false;
    _debounce?.cancel();
    _periodic?.cancel();
  }

  /// Schedules a sync shortly (so a burst of edits becomes one upload). Does nothing before [start].
  void request({bool immediate = false, bool full = false}) {
    if (!_started) return;
    if (full) _fullNext = true;
    _debounce?.cancel();
    _debounce = Timer(immediate ? Duration.zero : const Duration(seconds: 2), () => syncNow());
  }

  /// Runs one sync; returns true if it finished without errors. Safe to call from anywhere (never overlaps itself).
  Future<bool> syncNow({bool full = false}) async {
    if (_running) return false;
    _running = true;
    final doFull = full || _fullNext;
    state = SyncStatus(SyncPhase.syncing, lastSync: state.lastSync);
    try {
      final user = ref.read(authApiProvider).current;
      if (user == null) return false;
      final engine = SyncEngine(
        db: await ref.read(dbProvider.future), remote: ref.read(remoteStoreProvider), images: await ref.read(imageStoreProvider.future),
        uid: user.id, prefs: await SharedPreferences.getInstance(),
      );
      final rep = await engine.run(full: doFull);
      _fullNext = false;
      if (rep.changedLocal) {
        await ref.read(wardrobeProvider.notifier).reload();
        await ref.read(looksProvider.notifier).reload();
        await ref.read(planProvider.notifier).reload();
      }
      state = SyncStatus(SyncPhase.idle, lastSync: DateTime.now());
      return true;
    } catch (e) {
      state = SyncStatus(SyncPhase.error, lastSync: state.lastSync, error: '$e');
      return false;
    } finally {
      _running = false;
    }
  }

  /// Number of local changes not uploaded yet.
  Future<int> pending() async {
    final user = ref.read(authApiProvider).current;
    if (user == null) return 0;
    final db = await ref.read(dbProvider.future);
    return SyncEngine(db: db, remote: ref.read(remoteStoreProvider), images: await ref.read(imageStoreProvider.future), uid: user.id, prefs: await SharedPreferences.getInstance()).pendingCount();
  }
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
