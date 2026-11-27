import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/demo.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/services/ai.dart';
import 'package:stylevault/services/backup.dart';
import 'package:stylevault/services/vision.dart';
import 'package:stylevault/services/weather.dart';

// sqflite caches :memory: databases per path, so give every test its own file.
var _db = 0;
Future<Database> freshDb() => openDb('${Directory.systemTemp.createTempSync('svdb').path}/t${_db++}.db');

void main() {
  dbTests();
  test('dominant colour ignores edges and names it', () {
    const w = 10, h = 10;
    final px = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      final inner = i % w >= 2 && i % w < 8 && i ~/ w >= 2 && i ~/ w < 8;
      px.setAll(i * 4, inner ? [0x1F, 0x2F, 0x55, 255] : [255, 255, 255, 255]);
    }
    final c = dominantFromRgba(px, w, h);
    expect(colorName(c), 'Navy');
  });

  test('label mapping', () {
    expect(guessFromLabels(['Fashion', 'Polo shirt']), (Cat.top, 'polo'));
    expect(guessFromLabels(['Jeans']), (Cat.bottom, 'jeans'));
    expect(guessFromLabels(['Cat']), isNull);
  });

  test('db seeds demo, round-trips, clears demo only', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final db = await freshDb();
    expect((await db.query('items')).length, demoItems.length);
    final id = await db.insert('items', toRow(Item('Rust Kurta', 'Rust', Cat.top, Color(0xFFB7410E), catIcon[Cat.top]!, subType: 'kurta')));
    final back = fromRow((await db.query('items', where: 'id=?', whereArgs: [id])).single);
    expect((back.name, back.cat, back.color, back.isDemo), ('Rust Kurta', Cat.top, const Color(0xFFB7410E), false));
    await db.delete('items', where: 'isDemo=1');
    expect((await db.query('items')).length, 1);
  });
}

void dbTests() {
  test('stylist parses occasions incl. Hinglish', () {
    expect(parseOccasion('What should I wear for a birthday party?'), 'Birthday');
    expect(parseOccasion('kal shaadi hai'), 'Wedding');
    expect(parseOccasion('office meeting tomorrow'), 'Office');
    expect(parseOccasion('weekend cafe plan'), 'Casual Outing');
    expect(parseOccasion('hello there'), isNull);
  });

  test('backup zip round-trips items, looks and photos; rejects junk', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final tmp = Directory.systemTemp.createTempSync('sv');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final img = File('${tmp.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
    final src = await freshDb();
    await src.insert('items', toRow(Item('Photo Shirt', 'Navy', Cat.top, const Color(0xFF1F2F55), catIcon[Cat.top]!, imagePath: img.path)));
    await src.insert('looks', {'itemIds': '1,2', 'occasion': 'Office', 'style': '', 'score': 80.0, 'explanation': 'x', 'createdAt': 1, 'isSaved': 1, 'wornOn': null});
    final zip = await buildBackupZip(src);

    final dst = await freshDb();
    final n = await restoreBackupZip(dst, zip, '${tmp.path}/restored');
    expect(n, demoItems.length + 1);
    final photo = (await dst.query('items', where: 'name=?', whereArgs: ['Photo Shirt'])).single;
    expect(File(photo['imagePath'] as String).readAsBytesSync(), [1, 2, 3]);
    expect((await dst.query('looks')).length, 1);
    expect(() => restoreBackupZip(dst, [1, 2, 3], '${tmp.path}/r2'), throwsA(anything));
    expect((await dst.query('items')).length, n); // failed restore left data intact
  });

  test('weather parses open-meteo json and maps codes', () {
    final w = Weather.parse({'current': {'temperature_2m': 18.4, 'weather_code': 61}, 'daily': {'time': ['2026-11-27'], 'temperature_2m_max': [21.0]}});
    expect((w.temp, w.condition, w.tempOn(DateTime(2026, 11, 27)), w.tempOn(DateTime(2026, 12, 1))), (18.4, 'Rainy', 21.0, 18.4));
  });

  test('plan generates 7 persisted days, lock survives regenerate; wear bumps usage', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final db = await freshDb();
    final c = ProviderContainer(overrides: [dbProvider.overrideWith((_) => db), weatherProvider.overrideWith((_) async => Weather.fallback)]);
    addTearDown(c.dispose);
    final items = await c.read(wardrobeProvider.future);
    var plan = await c.read(planProvider.future);
    expect(plan.length, 7);
    expect(plan.every((d) => d.outfit != null), isTrue);
    expect((await db.query('plans')).length, 7);

    await c.read(planProvider.notifier).toggleLock(2);
    final locked = c.read(planProvider).value![2].outfit!.items.map((i) => i.id).toList();
    await c.read(planProvider.notifier).regenerate();
    plan = c.read(planProvider).value!;
    expect(plan[2].locked, isTrue);
    expect(plan[2].outfit!.items.map((i) => i.id).toList(), locked);

    final o = plan[0].outfit!;
    await c.read(looksProvider.notifier).wear(o, Request('Office', date: DateTime.now()));
    final after = c.read(wardrobeProvider).value!;
    final top = o.of(Cat.top)!;
    expect(after.firstWhere((i) => i.id == top.id).timesWorn, items.firstWhere((i) => i.id == top.id).timesWorn + 1);
    expect(c.read(looksProvider).value!.length, 1);
  });
}
