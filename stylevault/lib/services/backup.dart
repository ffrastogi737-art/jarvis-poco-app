import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Zip = data.json (items + looks) and an images folder. Plans are not saved; they regenerate.
Future<List<int>> buildBackupZip(Database db) async {
  final items = await db.query('items'), looks = await db.query('looks');
  final zip = Archive();
  final rows = <Map<String, Object?>>[];
  for (final r in items) {
    final m = {...r}, path = m['imagePath'] as String? ?? '';
    if (path.isNotEmpty && File(path).existsSync()) {
      zip.addFile(ArchiveFile('images/${p.basename(path)}', File(path).lengthSync(), File(path).readAsBytesSync()));
    }
    m['imagePath'] = path.isEmpty ? '' : p.basename(path);
    rows.add(m);
  }
  final json = utf8.encode(jsonEncode({'version': 1, 'items': rows, 'looks': looks}));
  zip.addFile(ArchiveFile('data.json', json.length, json));
  return ZipEncoder().encode(zip);
}

/// Replaces the current wardrobe with the backup. Validates before touching anything.
Future<int> restoreBackupZip(Database db, List<int> bytes, String clothesDir) async {
  final zip = ZipDecoder().decodeBytes(bytes);
  final data = zip.findFile('data.json');
  if (data == null) throw const FormatException('Not a StyleVault backup (data.json missing)');
  final j = jsonDecode(utf8.decode(data.content as List<int>)) as Map<String, dynamic>;
  if (j['version'] != 1 || j['items'] is! List) throw const FormatException('Unsupported backup version');
  Directory(clothesDir).createSync(recursive: true);
  for (final f in zip.files) {
    if (f.isFile && f.name.startsWith('images/')) {
      final name = p.basename(f.name); // basename blocks path traversal
      File(p.join(clothesDir, name)).writeAsBytesSync(f.content as List<int>);
    }
  }
  await db.transaction((t) async {
    await t.delete('items');
    await t.delete('looks');
    await t.delete('plans');
    for (final r in (j['items'] as List).cast<Map<String, dynamic>>()) {
      final m = {...r}, img = m['imagePath'] as String? ?? '';
      m['imagePath'] = img.isEmpty ? '' : p.join(clothesDir, p.basename(img));
      await t.insert('items', m);
    }
    for (final r in (j['looks'] as List? ?? []).cast<Map<String, dynamic>>()) {
      await t.insert('looks', r);
    }
  });
  return (j['items'] as List).length;
}
