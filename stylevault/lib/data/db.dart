import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../backend/profile.dart';
import '../engine/outfit_engine.dart';
import '../services/ai_client.dart';
import '../services/weather.dart';
import 'image_store.dart';
import 'models.dart';
import 'sync.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();
int _nowMs() => DateTime.now().millisecondsSinceEpoch;

String _join(List<String> l) => l.join(',');
List<String> _split(Object? s) => (s == null || (s as String).isEmpty) ? [] : s.split(',');

// ───────────────────────── local SQLite (an offline cache of the user's cloud data) ─────────────────────────
// Every table has:  updatedAt (ms, set on every edit; last write wins)  and  dirty (1 = not uploaded yet).
// items/looks also have  deleted (1 = removed on this phone, waiting to be removed in the cloud).
const _itemsSql = '''CREATE TABLE items(
  id TEXT PRIMARY KEY, name TEXT, imagePath TEXT DEFAULT '', category TEXT, subType TEXT, colorHex INTEGER, colorName TEXT,
  pattern TEXT, formality INTEGER, styles TEXT, occasions TEXT, seasons TEXT, sleeve TEXT, isFavourite INTEGER, timesWorn INTEGER,
  lastWorn INTEGER, isHidden INTEGER DEFAULT 0, createdAt INTEGER, updatedAt INTEGER,
  dirty INTEGER DEFAULT 0, imageDirty INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0)''';
const _looksSql = '''CREATE TABLE looks(
  id TEXT PRIMARY KEY, itemIds TEXT, occasion TEXT, style TEXT, score REAL, explanation TEXT, isSaved INTEGER, wornOn INTEGER,
  createdAt INTEGER, updatedAt INTEGER, dirty INTEGER DEFAULT 0, deleted INTEGER DEFAULT 0)''';
const _plansSql = '''CREATE TABLE plans(
  date TEXT PRIMARY KEY, activity TEXT, itemIds TEXT, score REAL, explanation TEXT, isLocked INTEGER, updatedAt INTEGER, dirty INTEGER DEFAULT 0)''';

Future<Database> openDb(String path) => openDatabase(
      path,
      version: 4, // 1-3 were the single-user prototype (int ids); see migrateLegacyDb
      onCreate: (db, _) async {
        await db.execute(_itemsSql);
        await db.execute(_looksSql);
        await db.execute(_plansSql);
      },
    );

Map<String, Object?> toRow(Item i, {int? now, bool dirty = true, bool imageDirty = false, int? createdAt}) => {
      'id': i.id, 'name': i.name, 'imagePath': i.imageRel, 'category': i.cat.name, 'subType': i.subType,
      'colorHex': i.color.toARGB32(), 'colorName': i.colorName, 'pattern': i.pattern, 'formality': i.formality,
      'styles': _join(i.styles), 'occasions': _join(i.occasions), 'seasons': _join(i.seasons), 'sleeve': i.sleeve,
      'isFavourite': i.fav ? 1 : 0, 'timesWorn': i.timesWorn, 'lastWorn': i.lastWorn?.millisecondsSinceEpoch,
      'isHidden': i.hidden ? 1 : 0, 'updatedAt': now ?? _nowMs(), 'dirty': dirty ? 1 : 0,
      if (imageDirty) 'imageDirty': 1,
      'createdAt': ?createdAt,
    };

Item fromRow(Map<String, Object?> r, ImageStore images) {
  final cat = Cat.values.byName(r['category'] as String);
  final rel = (r['imagePath'] as String?) ?? '';
  return Item(r['name'] as String, r['colorName'] as String, cat, Color(r['colorHex'] as int), catIcon[cat]!,
      id: r['id'] as String, imageRel: rel, imagePath: images.resolve(rel), subType: r['subType'] as String, pattern: r['pattern'] as String,
      formality: r['formality'] as int, styles: _split(r['styles']), occasions: _split(r['occasions']), seasons: _split(r['seasons']),
      sleeve: r['sleeve'] as String, fav: r['isFavourite'] == 1, timesWorn: r['timesWorn'] as int,
      lastWorn: r['lastWorn'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['lastWorn'] as int), hidden: r['isHidden'] == 1);
}

/// One-time adoption of the prototype's single-user database (`stylevault.db`) by the first account that signs in:
/// new uuid ids, photos copied into the user's folder, everything marked "not uploaded yet" so it syncs to the cloud.
/// Demo items from the prototype are dropped. Returns how many items were adopted.
Future<int> migrateLegacyDb(String legacyPath, Database target, String uid, ImageStore images) async {
  final old = await openDatabase(legacyPath, readOnly: true);
  try {
    final now = _nowMs(), idMap = <int, String>{};
    var n = 0;
    final items = await old.query('items');
    for (final r in items) {
      if (r['isDemo'] == 1) continue;
      final id = newId(), oldPath = (r['imagePath'] as String?) ?? '';
      var rel = '';
      if (oldPath.isNotEmpty && File(oldPath).existsSync()) {
        rel = '$uid/$id.jpg';
        await images.write(rel, await File(oldPath).readAsBytes());
      }
      idMap[r['id'] as int] = id;
      await target.insert('items', {
        'id': id, 'name': r['name'], 'imagePath': rel, 'category': r['category'], 'subType': r['subType'] ?? '',
        'colorHex': r['colorHex'], 'colorName': r['colorName'] ?? '', 'pattern': r['pattern'] ?? 'solid', 'formality': r['formality'] ?? 3,
        'styles': r['styles'] ?? '', 'occasions': r['occasions'] ?? '', 'seasons': r['seasons'] ?? '', 'sleeve': r['sleeve'] ?? '',
        'isFavourite': r['isFavourite'] ?? 0, 'timesWorn': r['timesWorn'] ?? 0, 'lastWorn': r['lastWorn'], 'isHidden': r['isHidden'] ?? 0,
        'createdAt': r['createdAt'] ?? now, 'updatedAt': now, 'dirty': 1, 'imageDirty': rel.isEmpty ? 0 : 1, 'deleted': 0,
      });
      n++;
    }
    for (final r in await old.query('looks')) {
      final ids = [for (final s in (r['itemIds'] as String).split(',')) ?idMap[int.tryParse(s)]];
      if (ids.isEmpty) continue;
      await target.insert('looks', {
        'id': newId(), 'itemIds': ids.join(','), 'occasion': r['occasion'], 'style': r['style'], 'score': r['score'],
        'explanation': r['explanation'], 'isSaved': r['isSaved'] ?? 0, 'wornOn': r['wornOn'], 'createdAt': r['createdAt'] ?? now,
        'updatedAt': now, 'dirty': 1, 'deleted': 0,
      });
    }
    return n;
  } finally {
    await old.close();
  }
}

final imageStoreProvider = FutureProvider<ImageStore>((_) async => ImageStore(p.join((await getApplicationDocumentsDirectory()).path, 'clothes')));

final dbDirProvider = FutureProvider<String>((_) => getDatabasesPath());

/// One database file PER USER (`stylevault_<userId>.db`), so accounts on the same phone never mix.
final dbProvider = FutureProvider<Database>((ref) async {
  final user = await ref.watch(authUserProvider.future);
  if (user == null) throw StateError('Not signed in');
  final dir = await ref.watch(dbDirProvider.future), path = p.join(dir, 'stylevault_${user.id}.db');
  final fresh = !await databaseExists(path);
  final db = await openDb(path);
  if (fresh) {
    final legacy = p.join(dir, 'stylevault.db');
    if (await databaseExists(legacy)) {
      try {
        await migrateLegacyDb(legacy, db, user.id, await ref.watch(imageStoreProvider.future));
        await File(legacy).rename('$legacy.migrated'); // kept as a safety copy; never adopted twice
      } catch (_) {/* the cloud copy (if any) will fill the phone; the legacy file stays untouched */}
    }
  }
  return db;
});

/// Removes everything this phone stores for [uid] (used on logout and account deletion).
Future<void> wipeLocalData(String uid, ImageStore images, String dbDir) async {
  await deleteDatabase(p.join(dbDir, 'stylevault_$uid.db'));
  images.wipeUser(uid);
  final prefs = await SharedPreferences.getInstance();
  for (final k in prefs.getKeys().where((k) => k.contains(uid))) {
    await prefs.remove(k);
  }
}

// ───────────────────────── wardrobe ─────────────────────────
class WardrobeNotifier extends AsyncNotifier<List<Item>> {
  @override
  Future<List<Item>> build() async => _load(await ref.watch(dbProvider.future), await ref.watch(imageStoreProvider.future));

  Future<List<Item>> _load(Database db, ImageStore images) async =>
      (await db.query('items', where: 'deleted=0', orderBy: 'createdAt DESC')).map((r) => fromRow(r, images)).toList();

  Future<void> _run(Future<void> Function(Database db, ImageStore images) f) async {
    final db = await ref.read(dbProvider.future), images = await ref.read(imageStoreProvider.future);
    await f(db, images);
    state = AsyncData(await _load(db, images));
    ref.read(syncProvider.notifier).request();
  }

  /// Re-reads the phone's database (after a sync pulled changes).
  Future<void> reload() async {
    final db = await ref.read(dbProvider.future), images = await ref.read(imageStoreProvider.future);
    state = AsyncData(await _load(db, images));
  }

  /// [i.id] must be set (use [newId]); a photo, if any, must already be saved at `i.imageRel`.
  Future<void> add(Item i) => _run((db, _) => db.insert('items', toRow(i, imageDirty: i.imageRel.isNotEmpty, createdAt: _nowMs())));
  Future<void> save(Item i) => _run((db, _) => db.update('items', toRow(i), where: 'id=?', whereArgs: [i.id]));
  Future<void> toggleFav(Item i) => save(i.copyWith(fav: !i.fav));
  /// Hidden items (in the wash, lent out…) are skipped by the outfit engine.
  Future<void> toggleHidden(Item i) => save(i.copyWith(hidden: !i.hidden));

  /// Removes the item and its photo from this phone now; the cloud copy (row + photo) is removed on the next sync.
  Future<void> delete(Item i) => _run((db, images) async {
        images.delete(i.imageRel);
        await db.update('items', {'deleted': 1, 'dirty': 1, 'updatedAt': _nowMs()}, where: 'id=?', whereArgs: [i.id]);
      });

  Future<void> markWorn(List<Item> items) => _run((db, _) async {
        final now = DateTime.now();
        for (final i in items) {
          await db.update('items', {'timesWorn': i.timesWorn + 1, 'lastWorn': now.millisecondsSinceEpoch, 'updatedAt': now.millisecondsSinceEpoch, 'dirty': 1},
              where: 'id=?', whereArgs: [i.id]);
        }
      });
}

final wardrobeProvider = AsyncNotifierProvider<WardrobeNotifier, List<Item>>(WardrobeNotifier.new);

/// Changes only when the set of usable items changes (not on every favourite tap or sync), so "Today's Look" doesn't re-roll.
String wardrobeSignature(AsyncValue<List<Item>> a) {
  final w = a.value;
  return w == null ? '' : ([for (final i in w) if (!i.hidden) '${i.id}']..sort()).join(',');
}

Outfit outfitFrom(List<Item> wardrobe, String ids, double score, String why) {
  final byId = {for (final i in wardrobe) '${i.id}': i};
  return Outfit([for (final id in ids.split(',')) ?byId[id]], score, why, const []);
}

// ───────────────────────── looks (saved / worn outfits) ─────────────────────────
class SavedLook {
  final String id;
  final List<String> itemIds;
  final bool isSaved;
  final DateTime? wornOn;
  final String occasion, why;
  const SavedLook(this.id, this.itemIds, this.isSaved, this.wornOn, {this.occasion = '', this.why = ''});
}

class LooksNotifier extends AsyncNotifier<List<SavedLook>> {
  @override
  Future<List<SavedLook>> build() async => _load(await ref.watch(dbProvider.future));
  Future<List<SavedLook>> _load(Database db) async => [
        for (final r in await db.query('looks', where: 'deleted=0', orderBy: 'createdAt'))
          SavedLook(r['id'] as String, _split(r['itemIds']), r['isSaved'] == 1,
              r['wornOn'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['wornOn'] as int),
              occasion: r['occasion'] as String? ?? '', why: r['explanation'] as String? ?? ''),
      ];

  Future<void> reload() async => state = AsyncData(await _load(await ref.read(dbProvider.future)));

  Future<String> add(Outfit o, Request r, {bool worn = false}) async {
    final db = await ref.read(dbProvider.future), now = _nowMs(), id = newId();
    await db.insert('looks', {
      'id': id, 'itemIds': o.items.map((i) => i.id).join(','), 'occasion': r.occasion, 'style': r.style, 'score': o.score,
      'explanation': o.why, 'createdAt': now, 'updatedAt': now, 'isSaved': worn ? 0 : 1, 'wornOn': worn ? now : null, 'dirty': 1, 'deleted': 0,
    });
    state = AsyncData(await _load(db));
    ref.read(syncProvider.notifier).request();
    return id;
  }

  Future<void> remove(String id) async {
    final db = await ref.read(dbProvider.future);
    await db.update('looks', {'deleted': 1, 'dirty': 1, 'updatedAt': _nowMs()}, where: 'id=?', whereArgs: [id]);
    state = AsyncData(await _load(db));
    ref.read(syncProvider.notifier).request();
  }

  /// Records the outfit as worn today and bumps timesWorn/lastWorn on every piece.
  Future<void> wear(Outfit o, Request r) async {
    await add(o, r, worn: true);
    await ref.read(wardrobeProvider.notifier).markWorn(o.items);
  }
}

final looksProvider = AsyncNotifierProvider<LooksNotifier, List<SavedLook>>(LooksNotifier.new);

// ───────────────────────── weekly plan ─────────────────────────
class PlanDay {
  final DateTime date;
  final String activity;
  final Outfit? outfit;
  final bool locked;
  const PlanDay(this.date, this.activity, this.outfit, this.locked);
}

const defaultActivities = ['Office', 'Office', 'College', 'Meeting', 'Casual', 'Party', 'Relaxed'];
const activityOptions = ['Office', 'College', 'Gym / Active', 'Meeting', 'Casual', 'Party', 'Relaxed'];

String _dk(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime weekStart(DateTime n) => DateTime(n.year, n.month, n.day).subtract(Duration(days: n.weekday - 1));

class PlanNotifier extends AsyncNotifier<List<PlanDay>> {
  final _engine = OutfitEngine();
  List<Item> get _w => ref.read(wardrobeProvider).value ?? [];
  Weather get _wx => ref.read(weatherProvider).value ?? Weather.fallback;

  @override
  Future<List<PlanDay>> build() async {
    final db = await ref.watch(dbProvider.future);
    await ref.read(wardrobeProvider.future);
    ref.watch(wardrobeProvider.select(wardrobeSignature));
    final start = weekStart(DateTime.now());
    final rows = {for (final r in await db.query('plans', where: 'date>=? AND date<?', whereArgs: [_dk(start), _dk(start.add(const Duration(days: 7)))])) r['date'] as String: r};
    final days = <PlanDay>[];
    for (var i = 0; i < 7; i++) {
      final d = start.add(Duration(days: i)), r = rows[_dk(d)];
      Outfit? o;
      if (r != null && (r['itemIds'] as String).isNotEmpty) {
        final c = outfitFrom(_w, r['itemIds'] as String, (r['score'] as num?)?.toDouble() ?? 0, (r['explanation'] as String?) ?? '');
        o = c.hasBase ? c : null; // an item was deleted: needs a new plan
      }
      days.add(PlanDay(d, r?['activity'] as String? ?? defaultActivities[i], o, r?['isLocked'] == 1));
    }
    if (days.any((d) => d.outfit == null) && missingFor(_w) == null) return _generate(days, db);
    return days;
  }

  /// Re-reads the plan rows (after a sync pulled changes).
  Future<void> reload() async => ref.invalidateSelf();

  Future<List<PlanDay>> _generate(List<PlanDay> days, Database db, {Set<int> keep = const {}}) async {
    final plan = _engine.week(_w, [
      for (var i = 0; i < 7; i++)
        DayInput(days[i].date, days[i].activity, _wx.tempOn(days[i].date), locked: days[i].locked || keep.contains(i) ? days[i].outfit : null),
    ]);
    final out = [for (var i = 0; i < 7; i++) PlanDay(days[i].date, days[i].activity, plan[i], days[i].locked)];
    final now = _nowMs();
    for (final d in out) {
      await db.insert('plans', {
        'date': _dk(d.date), 'activity': d.activity, 'itemIds': d.outfit?.items.map((i) => i.id).join(',') ?? '',
        'score': d.outfit?.score ?? 0, 'explanation': d.outfit?.why ?? '', 'isLocked': d.locked ? 1 : 0, 'updatedAt': now, 'dirty': 1,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    ref.read(syncProvider.notifier).request();
    return out;
  }

  Future<void> _apply(Future<List<PlanDay>> Function(Database, List<PlanDay>) f) async {
    final db = await ref.read(dbProvider.future);
    state = AsyncData(await f(db, state.value!));
  }

  Future<void> regenerate() => _apply((db, d) => _generate(d, db));
  Future<void> toggleLock(int i) => _apply((db, d) {
        final n = [...d]..[i] = PlanDay(d[i].date, d[i].activity, d[i].outfit, !d[i].locked);
        return _generate(n, db);
      });
  /// Changes one day's activity and re-plans only that day.
  Future<void> setActivity(int i, String a) => _apply((db, d) {
        final n = [...d]..[i] = PlanDay(d[i].date, a, null, false);
        return _generate(n, db, keep: {for (var k = 0; k < 7; k++) if (k != i) k});
      });
}

final planProvider = AsyncNotifierProvider<PlanNotifier, List<PlanDay>>(PlanNotifier.new);

// ───────────────────────── weather (for the user's own city) ─────────────────────────
final weatherProvider = FutureProvider<Weather>((ref) async {
  final p = await ref.watch(profileProvider.future);
  if (p == null || !p.hasLocation) return Weather.fallback;
  return loadWeather(p.lat!, p.lon!);
});

/// Builds a request from live weather + the user's style identity.
Request makeRequest(WidgetRef ref, String occasion, {String? style}) => Request(occasion,
    style: style ?? styleTag(ref.read(profileProvider).value?.styleIdentity ?? 'Smart Casual'),
    temp: (ref.read(weatherProvider).value ?? Weather.fallback).temp, date: DateTime.now());

// ───────────────────────── today's look ─────────────────────────
class Today {
  final Outfit? outfit;
  final String? message;
  final Request request;
  final bool ai, loading;
  final String? note;
  const Today(this.outfit, this.message, this.request, {this.ai = false, this.loading = false, this.note});
}

final aiClientProvider = Provider<AiClient>((ref) => AiClient(ref.watch(backendProvider)));

/// Today's Look: an instant on-device pick, upgraded by the AI stylist (server-side Gemini) from the user's real wardrobe + weather.
/// The AI answer is remembered for the day, so reopening the app doesn't spend the free daily AI quota again.
class TodayNotifier extends Notifier<Today> {
  LookSession? _s;
  final _shown = <Set<String>>[];
  int _gen = 0;
  List<Item> _w = [];
  Weather _wx = Weather.fallback;
  UserProfile _profile = const UserProfile();
  String? _uid;
  Timer? _timer;

  @override
  Today build() {
    ref.watch(wardrobeProvider.select(wardrobeSignature));
    _w = ref.read(wardrobeProvider).value ?? [];
    final wxAsync = ref.watch(weatherProvider), profAsync = ref.watch(profileProvider);
    _wx = wxAsync.value ?? Weather.fallback;
    _profile = profAsync.value ?? const UserProfile();
    _uid = ref.watch(authUserProvider).value?.id;
    final now = DateTime.now();
    final r = Request(now.weekday >= 6 ? 'Casual Outing' : 'Office', style: styleTag(_profile.styleIdentity), temp: _wx.temp, date: now);
    final miss = missingFor(_w);
    _gen++;
    _timer?.cancel();
    ref.onDispose(() { _gen++; _timer?.cancel(); }); // late AI answers for a disposed state are dropped
    _shown.clear();
    if (miss != null) return Today(null, miss, r);
    final e = OutfitEngine();
    _s = LookSession(e, e.rank(_w, r));
    final local = _s!.first();
    final gen = _gen;
    // Weather/profile still loading, or the wardrobe is changing: wait, so a burst of rebuilds costs ONE AI call (free users only get 3 a day).
    if (!wxAsync.isLoading && !profAsync.isLoading) _timer = Timer(const Duration(milliseconds: 300), () => _loadAi(r, gen, local));
    return Today(local, null, r, loading: _uid != null);
  }

  String _cacheKey(Request r) =>
      '${r.date.year}-${r.date.month}-${r.date.day}|${r.occasion}|${r.style}|${_wx.temp.round()}|${wardrobeSignature(AsyncData(_w))}';

  Future<void> _loadAi(Request r, int gen, Outfit? local) async {
    if (_uid == null || local == null) return;
    final prefs = await SharedPreferences.getInstance(), pk = 'today_$_uid', key = _cacheKey(r);
    try {
      final c = prefs.getString(pk);
      if (c != null) {
        final j = jsonDecode(c) as Map<String, dynamic>;
        if (j['key'] == key) {
          final o = outfitFrom(_w, (j['ids'] as List).join(','), 0, '${j['why']}');
          if (o.hasBase && gen == _gen) {
            _shown.add(_ids(o));
            state = Today(o, null, r, ai: true);
            return;
          }
        }
      }
    } catch (_) {/* ignore a bad cache entry */}
    await _fetch(r, gen, cacheTo: (o) => prefs.setString(pk, jsonEncode({'key': key, 'ids': [for (final i in o.items) i.id], 'why': o.why})));
  }

  Set<String> _ids(Outfit o) => {for (final i in o.items) ?i.id};

  Future<void> _fetch(Request r, int gen, {Future<void> Function(Outfit)? cacheTo}) async {
    try {
      final look = await ref.read(aiClientProvider).suggest(_w, r, _wx, _profile, avoid: [..._shown]);
      if (gen != _gen) return;
      final o = look.outfit!; // no question asked, so an outfit is always returned
      await cacheTo?.call(o);
      _shown.add(_ids(o));
      state = Today(o, null, r, ai: true);
    } on AiLimitException catch (e) {
      if (gen != _gen) return;
      state = Today(state.outfit ?? _s?.next(), null, r, note: '$e — showing the on-device pick');
    } catch (e) {
      if (gen != _gen) return;
      state = Today(state.outfit ?? _s?.next(), null, r, note: '$e — showing the on-device pick');
    }
  }

  void another() {
    if (_uid != null && state.outfit != null && !state.loading) {
      final gen = ++_gen;
      state = Today(state.outfit, null, state.request, ai: state.ai, loading: true);
      _fetch(state.request, gen).then((_) {
        // If the AI could not answer (limit / offline) "Try another" must still move on with the on-device engine.
        if (gen == _gen && !state.ai && state.note != null) {
          final o = _s?.next();
          if (o != null) state = Today(o, null, state.request, note: state.note);
        }
      });
      return;
    }
    final o = _s?.next();
    if (o != null) state = Today(o, null, state.request);
  }
}

final todayProvider = NotifierProvider<TodayNotifier, Today>(TodayNotifier.new);
