import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'demo.dart';

String _join(List<String> l) => l.join(',');
List<String> _split(Object? s) => (s as String).isEmpty ? [] : (s).split(',');

Map<String, Object?> toRow(Item i) => {
      'name': i.name, 'imagePath': i.imagePath, 'category': i.cat.name, 'subType': i.subType,
      'colorHex': i.color.toARGB32(), 'colorName': i.colorName, 'pattern': i.pattern, 'formality': i.formality,
      'styles': _join(i.styles), 'occasions': _join(i.occasions), 'seasons': _join(i.seasons), 'sleeve': i.sleeve,
      'isFavourite': i.fav ? 1 : 0, 'timesWorn': i.timesWorn, 'lastWorn': i.lastWorn?.millisecondsSinceEpoch,
      'isDemo': i.isDemo ? 1 : 0,
    };

Item fromRow(Map<String, Object?> r) {
  final cat = Cat.values.byName(r['category'] as String);
  return Item(r['name'] as String, r['colorName'] as String, cat, Color(r['colorHex'] as int), catIcon[cat]!,
      id: r['id'] as int, imagePath: r['imagePath'] as String, subType: r['subType'] as String, pattern: r['pattern'] as String,
      formality: r['formality'] as int, styles: _split(r['styles']), occasions: _split(r['occasions']), seasons: _split(r['seasons']),
      sleeve: r['sleeve'] as String, fav: r['isFavourite'] == 1, timesWorn: r['timesWorn'] as int,
      lastWorn: r['lastWorn'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['lastWorn'] as int), isDemo: r['isDemo'] == 1);
}

Future<Database> openDb([String? path]) async => openDatabase(
      path ?? p.join(await getDatabasesPath(), 'stylevault.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, imagePath TEXT, category TEXT,
          subType TEXT, colorHex INTEGER, colorName TEXT, pattern TEXT, formality INTEGER, styles TEXT, occasions TEXT,
          seasons TEXT, sleeve TEXT, isFavourite INTEGER, timesWorn INTEGER, lastWorn INTEGER, isDemo INTEGER,
          createdAt INTEGER DEFAULT (strftime('%s','now')*1000))''');
        for (final i in demoItems) {
          await db.insert('items', toRow(Item(i.name, i.colorName, i.cat, i.color, i.icon, fav: i.fav, isDemo: true)));
        }
      },
    );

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
  Future<void> delete(Item i) => _run((db) => db.delete('items', where: 'id=?', whereArgs: [i.id]));
  Future<void> clearDemo() => _run((db) => db.delete('items', where: 'isDemo=1'));
}

final wardrobeProvider = AsyncNotifierProvider<WardrobeNotifier, List<Item>>(WardrobeNotifier.new);
