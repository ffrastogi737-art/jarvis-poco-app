import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/demo.dart';
import 'package:stylevault/services/vision.dart';

void main() {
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
    final db = await openDb(inMemoryDatabasePath);
    expect((await db.query('items')).length, demoItems.length);
    final id = await db.insert('items', toRow(Item('Rust Kurta', 'Rust', Cat.top, Color(0xFFB7410E), catIcon[Cat.top]!, subType: 'kurta')));
    final back = fromRow((await db.query('items', where: 'id=?', whereArgs: [id])).single);
    expect((back.name, back.cat, back.color, back.isDemo), ('Rust Kurta', Cat.top, const Color(0xFFB7410E), false));
    await db.delete('items', where: 'isDemo=1');
    expect((await db.query('items')).length, 1);
  });
}
