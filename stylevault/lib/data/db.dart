import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../engine/outfit_engine.dart';
import '../services/ai.dart';
import '../services/gemini.dart';
import '../services/weather.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'demo.dart';

String _join(List<String> l) => l.join(',');
List<String> _split(Object? s) => (s as String).isEmpty ? [] : (s).split(',');

Map<String, Object?> toRow(Item i) => {
      'name': i.name, 'imagePath': i.imagePath, 'category': i.cat.name, 'subType': i.subType,
      'colorHex': i.color.toARGB32(), 'colorName': i.colorName, 'pattern': i.pattern, 'formality': i.formality,
      'styles': _join(i.styles), 'occasions': _join(i.occasions), 'seasons': _join(i.seasons), 'sleeve': i.sleeve,
      'isFavourite': i.fav ? 1 : 0, 'timesWorn': i.timesWorn, 'lastWorn': i.lastWorn?.millisecondsSinceEpoch,
      'isDemo': i.isDemo ? 1 : 0, 'isHidden': i.hidden ? 1 : 0,
    };

Item fromRow(Map<String, Object?> r) {
  final cat = Cat.values.byName(r['category'] as String);
  return Item(r['name'] as String, r['colorName'] as String, cat, Color(r['colorHex'] as int), catIcon[cat]!,
      id: r['id'] as int, imagePath: r['imagePath'] as String, subType: r['subType'] as String, pattern: r['pattern'] as String,
      formality: r['formality'] as int, styles: _split(r['styles']), occasions: _split(r['occasions']), seasons: _split(r['seasons']),
      sleeve: r['sleeve'] as String, fav: r['isFavourite'] == 1, timesWorn: r['timesWorn'] as int,
      lastWorn: r['lastWorn'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['lastWorn'] as int), isDemo: r['isDemo'] == 1, hidden: r['isHidden'] == 1);
}

Future<Database> openDb([String? path]) async => openDatabase(
      path ?? p.join(await getDatabasesPath(), 'stylevault.db'),
      version: 3,
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, imagePath TEXT, category TEXT,
          subType TEXT, colorHex INTEGER, colorName TEXT, pattern TEXT, formality INTEGER, styles TEXT, occasions TEXT,
          seasons TEXT, sleeve TEXT, isFavourite INTEGER, timesWorn INTEGER, lastWorn INTEGER, isDemo INTEGER, isHidden INTEGER DEFAULT 0,
          createdAt INTEGER DEFAULT (strftime('%s','now')*1000))''');
        await _v2(db);
        for (final i in demoItems) {
          await db.insert('items', toRow(Item(i.name, i.colorName, i.cat, i.color, i.icon, fav: i.fav, isDemo: true)));
        }
      },
      onUpgrade: (db, old, _) async {
        if (old < 2) await _v2(db);
        if (old < 3) await db.execute('ALTER TABLE items ADD COLUMN isHidden INTEGER DEFAULT 0');
      },
    );

Future<void> _v2(Database db) async {
  await db.execute('CREATE TABLE looks(id INTEGER PRIMARY KEY AUTOINCREMENT, itemIds TEXT, occasion TEXT, style TEXT, score REAL, explanation TEXT, createdAt INTEGER, isSaved INTEGER, wornOn INTEGER)');
  await db.execute('CREATE TABLE plans(date TEXT PRIMARY KEY, activity TEXT, itemIds TEXT, score REAL, explanation TEXT, isLocked INTEGER)');
}

final dbProvider = FutureProvider<Database>((_) => openDb());

class WardrobeNotifier extends AsyncNotifier<List<Item>> {
  @override
  Future<List<Item>> build() async => _load(await ref.watch(dbProvider.future));
  Future<List<Item>> _load(Database db) async => (await db.query('items', orderBy: 'id DESC')).map(fromRow).toList();
  Future<void> _run(Future<void> Function(Database) f) async {
    final db = await ref.read(dbProvider.future);
    await f(db);
    state = AsyncData(await _load(db));
  }

  Future<void> add(Item i) => _run((db) => db.insert('items', toRow(i)));
  Future<void> save(Item i) => _run((db) => db.update('items', toRow(i), where: 'id=?', whereArgs: [i.id]));
  Future<void> toggleFav(Item i) => save(i.copyWith(fav: !i.fav));
  /// Hidden items (in the wash, lent out…) are skipped by the outfit engine.
  Future<void> toggleHidden(Item i) => save(i.copyWith(hidden: !i.hidden));
  Future<void> delete(Item i) => _run((db) => db.delete('items', where: 'id=?', whereArgs: [i.id]));
  Future<void> markWorn(List<Item> items) => _run((db) async {
        final now = DateTime.now();
        for (final i in items) {
          await db.update('items', {'timesWorn': i.timesWorn + 1, 'lastWorn': now.millisecondsSinceEpoch}, where: 'id=?', whereArgs: [i.id]);
        }
      });
  Future<void> clearDemo() => _run((db) => db.delete('items', where: 'isDemo=1'));
}

final wardrobeProvider = AsyncNotifierProvider<WardrobeNotifier, List<Item>>(WardrobeNotifier.new);

Outfit outfitFrom(List<Item> wardrobe, String ids, double score, String why) {
  final byId = {for (final i in wardrobe) '${i.id}': i};
  return Outfit([for (final id in ids.split(',')) ?byId[id]], score, why, const []);
}

class SavedLook {
  final int id;
  final List<int> itemIds;
  final bool isSaved;
  final DateTime? wornOn;
  final String occasion, why;
  const SavedLook(this.id, this.itemIds, this.isSaved, this.wornOn, {this.occasion = '', this.why = ''});
}

class LooksNotifier extends AsyncNotifier<List<SavedLook>> {
  @override
  Future<List<SavedLook>> build() async => _load(await ref.watch(dbProvider.future));
  Future<List<SavedLook>> _load(Database db) async => [
        for (final r in await db.query('looks'))
          SavedLook(r['id'] as int, (r['itemIds'] as String).split(',').map(int.parse).toList(), r['isSaved'] == 1,
              r['wornOn'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['wornOn'] as int),
              occasion: r['occasion'] as String? ?? '', why: r['explanation'] as String? ?? ''),
      ];

  Future<int> add(Outfit o, Request r, {bool worn = false}) async {
    final db = await ref.read(dbProvider.future);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert('looks', {
      'itemIds': o.items.map((i) => i.id).join(','), 'occasion': r.occasion, 'style': r.style, 'score': o.score,
      'explanation': o.why, 'createdAt': now, 'isSaved': worn ? 0 : 1, 'wornOn': worn ? now : null,
    });
    state = AsyncData(await _load(db));
    return id;
  }

  Future<void> remove(int id) async {
    final db = await ref.read(dbProvider.future);
    await db.delete('looks', where: 'id=?', whereArgs: [id]);
    state = AsyncData(await _load(db));
  }

  /// Records the outfit as worn today and bumps timesWorn/lastWorn on every piece.
  Future<void> wear(Outfit o, Request r) async {
    await add(o, r, worn: true);
    await ref.read(wardrobeProvider.notifier).markWorn(o.items);
  }
}

final looksProvider = AsyncNotifierProvider<LooksNotifier, List<SavedLook>>(LooksNotifier.new);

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
    await ref.watch(wardrobeProvider.future);
    final start = weekStart(DateTime.now());
    final rows = {for (final r in await db.query('plans', where: 'date>=? AND date<?', whereArgs: [_dk(start), _dk(start.add(const Duration(days: 7)))])) r['date'] as String: r};
    final days = <PlanDay>[];
    for (var i = 0; i < 7; i++) {
      final d = start.add(Duration(days: i)), r = rows[_dk(d)];
      Outfit? o;
      if (r != null && (r['itemIds'] as String).isNotEmpty) {
        final c = outfitFrom(_w, r['itemIds'] as String, r['score'] as double, r['explanation'] as String);
        o = c.of(Cat.top) != null && c.of(Cat.bottom) != null ? c : null; // an item was deleted: needs a new plan
      }
      days.add(PlanDay(d, r?['activity'] as String? ?? defaultActivities[i], o, r?['isLocked'] == 1));
    }
    if (days.any((d) => d.outfit == null) && missingFor(_w) == null) return _generate(days, db);
    return days;
  }

  Future<List<PlanDay>> _generate(List<PlanDay> days, Database db, {Set<int> keep = const {}}) async {
    final plan = _engine.week(_w, [
      for (var i = 0; i < 7; i++)
        DayInput(days[i].date, days[i].activity, _wx.tempOn(days[i].date), locked: days[i].locked || keep.contains(i) ? days[i].outfit : null),
    ]);
    final out = [for (var i = 0; i < 7; i++) PlanDay(days[i].date, days[i].activity, plan[i], days[i].locked)];
    for (final d in out) {
      await db.insert('plans', {
        'date': _dk(d.date), 'activity': d.activity, 'itemIds': d.outfit?.items.map((i) => i.id).join(',') ?? '',
        'score': d.outfit?.score ?? 0, 'explanation': d.outfit?.why ?? '', 'isLocked': d.locked ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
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

final weatherProvider = FutureProvider<Weather>((_) => loadWeather());

const styleIdentities = ['Minimalist Rich', 'Old Money', 'Quiet Luxury', 'Smart Casual', 'Streetwear', 'Indian Ethnic'];
/// Style identity -> the style tag stored on items.
String styleTag(String identity) => switch (identity) { 'Streetwear' => 'Streetwear', 'Indian Ethnic' => 'Ethnic', _ => 'Smart Casual' };

class Profile {
  final String style, fit;
  const Profile(this.style, this.fit);
}

class ProfileNotifier extends AsyncNotifier<Profile> {
  @override
  Future<Profile> build() async {
    final p = await SharedPreferences.getInstance();
    return Profile(p.getString('style') ?? 'Smart Casual', p.getString('fit') ?? 'Tailored');
  }

  Future<void> set({String? style, String? fit}) async {
    final p = await SharedPreferences.getInstance(), cur = state.value ?? const Profile('Smart Casual', 'Tailored');
    final n = Profile(style ?? cur.style, fit ?? cur.fit);
    await p.setString('style', n.style);
    await p.setString('fit', n.fit);
    state = AsyncData(n);
  }
}

final profileProvider = AsyncNotifierProvider<ProfileNotifier, Profile>(ProfileNotifier.new);

/// Builds a request from live weather + profile style.
Request makeRequest(WidgetRef ref, String occasion, {String? style}) => Request(occasion,
    style: style ?? styleTag(ref.read(profileProvider).value?.style ?? 'Smart Casual'),
    temp: (ref.read(weatherProvider).value ?? Weather.fallback).temp, date: DateTime.now());

class Today {
  final Outfit? outfit;
  final String? message;
  final Request request;
  final bool ai, loading;
  final String? note;
  const Today(this.outfit, this.message, this.request, {this.ai = false, this.loading = false, this.note});
}

/// Today's Look: instant on-device pick, then upgraded by Gemini (when a key is set) using the real wardrobe + weather.
class TodayNotifier extends Notifier<Today> {
  LookSession? _s;
  static final _cache = <String, (List<int>, String)>{}; // one Gemini call per day/wardrobe/weather, not per rebuild
  final _shown = <Set<int>>[];
  int _gen = 0;
  List<Item> _w = [];
  Weather _wx = Weather.fallback;
  Gemini? _gem;

  @override
  Today build() {
    _w = ref.watch(wardrobeProvider).value ?? [];
    _wx = ref.watch(weatherProvider).value ?? Weather.fallback;
    _gem = ref.watch(geminiProvider).value;
    final prof = ref.watch(profileProvider).value;
    final now = DateTime.now();
    final r = Request(now.weekday >= 6 ? 'Casual Outing' : 'Office', style: styleTag(prof?.style ?? 'Smart Casual'), temp: _wx.temp, date: now);
    final miss = missingFor(_w);
    _gen++;
    _shown.clear();
    if (miss != null) return Today(null, miss, r);
    final e = OutfitEngine();
    _s = LookSession(e, e.rank(_w, r));
    final local = _s!.first();
    if (_gem == null) return Today(local, null, r);
    final key = '${now.year}-${now.month}-${now.day}|${r.occasion}|${r.style}|${_wx.temp.round()}|${[for (final i in _w) if (!i.hidden) i.id].join(',')}';
    final hit = _cache[key];
    if (hit != null) {
      try {
        final o = parseLook({'itemIds': hit.$1, 'why': hit.$2, 'occasion': r.occasion}, _w, r).outfit!;
        _shown.add(_ids(o));
        return Today(o, null, r, ai: true);
      } catch (_) {/* items changed: ask again */}
    }
    final gen = _gen;
    Future(() => _fetch(r, gen, key));
    return Today(local, null, r, loading: true);
  }

  Set<int> _ids(Outfit o) => {for (final i in o.items) ?i.id};

  Future<void> _fetch(Request r, int gen, String? cacheKey) async {
    try {
      final look = await _gem!.suggest(_w, r, _wx, avoid: [..._shown]);
      if (gen != _gen) return;
      final o = look.outfit!; // no question asked, so parseLook always returns an outfit
      if (cacheKey != null) _cache[cacheKey] = ([for (final i in o.items) i.id!], o.why);
      _shown.add(_ids(o));
      state = Today(o, null, r, ai: true);
    } catch (e) {
      if (gen != _gen) return;
      final o = cacheKey == null ? (_s?.next() ?? state.outfit) : state.outfit; // "Try another" still moves on
      state = Today(o, null, r, note: '$e — showing the on-device pick');
    }
  }

  void another() {
    if (_gem != null && state.outfit != null) {
      final gen = ++_gen;
      state = Today(state.outfit, null, state.request, ai: state.ai, loading: true);
      _fetch(state.request, gen, null);
      return;
    }
    final o = _s?.next();
    if (o != null) state = Today(o, null, state.request);
  }
}

final todayProvider = NotifierProvider<TodayNotifier, Today>(TodayNotifier.new);
