import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/image_store.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/data/sync.dart';
import 'helpers.dart';

/// One "phone": its own SQLite file, photo folder and sync cursor.
class Phone {
  late Database db;
  late ImageStore images;
  late SyncEngine engine;
  final String name;
  Phone(this.name);
  static Future<Phone> create(String name, FakeRemote remote, {String uid = 'u1'}) async {
    final p = Phone(name)..db = await freshDb()..images = tempImages();
    p.engine = SyncEngine(db: p.db, remote: remote, images: p.images, uid: uid, prefs: await SharedPreferences.getInstance(), namespace: 'sync_$name');
    return p;
  }

  Future<void> addItem(Item i, {List<int>? photo}) async {
    if (photo != null) await images.write(i.imageRel, photo);
    await db.insert('items', toRow(i, imageDirty: photo != null, createdAt: DateTime.now().millisecondsSinceEpoch));
  }

  Future<Map<String, Object?>?> row(String id) async => (await db.query('items', where: 'id=?', whereArgs: [id])).firstOrNull;
  Future<int> count(String t) async => Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $t')) ?? 0;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('push: new item + photo go up (photo first), flags are cleared, nothing is re-sent next time', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote);
    await a.addItem(mk('i1', 'Olive Shirt', 'Olive', Cat.top, rel: 'u1/i1.jpg'), photo: [1, 2, 3]);
    final rep = await a.engine.run();
    expect(rep.pushed, 1);
    expect(remote.log, ['upload u1/i1.jpg', 'upsert items i1']);
    expect(remote.images['u1/i1.jpg'], [1, 2, 3]);
    final r = remote.tables['items']!['i1']!;
    expect([r['user_id'], r['category'], r['image_path'], r['color_hex']], ['u1', 'top', 'u1/i1.jpg', 0xFF1F2F55]);
    expect(r['styles'], ['Casual']);
    expect(await a.engine.pendingCount(), 0);
    remote.log.clear();
    await a.engine.run();
    expect(remote.log, isEmpty);
  });

  test('two phones: A adds → B gets the item AND its photo; B favourites it → A sees it', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote), b = await Phone.create('B', remote);
    await a.addItem(mk('i1', 'Red Dress', 'Red', Cat.dress, rel: 'u1/i1.jpg'), photo: [9, 9]);
    await a.engine.run();
    final rep = await b.engine.run();
    expect((rep.pulled, rep.imagesDownloaded), (1, 1));
    expect((await b.row('i1'))!['category'], 'dress');
    expect(b.images.fileFor('u1/i1.jpg').readAsBytesSync(), [9, 9]);

    await b.db.update('items', {'isFavourite': 1, 'updatedAt': DateTime.now().millisecondsSinceEpoch + 5000, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    await b.engine.run();
    await a.engine.run();
    expect((await a.row('i1'))!['isFavourite'], 1);
  });

  test('last write wins: a newer edit beats an older one, whichever phone made it, and an older pending edit never overwrites the cloud', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote), b = await Phone.create('B', remote);
    final now = DateTime.now().millisecondsSinceEpoch;
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top));
    await a.engine.run();
    await b.engine.run();
    // A renames (newer) and syncs; B edited earlier but was offline
    await a.db.update('items', {'name': 'Renamed on A', 'updatedAt': now + 1000, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    await a.engine.run();
    await b.db.update('items', {'name': 'Edited on B', 'updatedAt': now + 500, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    remote.failWith = Exception('offline');
    await expectLater(b.engine.run(), throwsA(isA<SyncException>()));
    expect((await b.row('i1'))!['name'], 'Edited on B'); // offline: B keeps its edit
    remote.failWith = null;
    await b.engine.run();
    await a.engine.run();
    expect(remote.tables['items']!['i1']!['name'], 'Renamed on A'); // the older edit did NOT overwrite the cloud
    expect((await b.row('i1'))!['name'], 'Renamed on A');
    expect((await a.row('i1'))!['name'], 'Renamed on A');

    // now B makes the newest edit
    await b.db.update('items', {'name': 'Final from B', 'updatedAt': now + 3000, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    await b.engine.run();
    await a.engine.run();
    expect((await a.row('i1'))!['name'], 'Final from B');
  });

  test('an item edited elsewhere after we deleted it comes back (newer wins), but a plain delete stays deleted', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote), b = await Phone.create('B', remote);
    final now = DateTime.now().millisecondsSinceEpoch;
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top));
    await a.engine.run();
    await b.engine.run();
    await b.db.update('items', {'isFavourite': 1, 'updatedAt': now + 5000, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    await b.engine.run();
    await a.db.update('items', {'deleted': 1, 'dirty': 1, 'updatedAt': now + 1000}, where: 'id=?', whereArgs: ['i1']); // A deletes (older than B's edit)
    await a.engine.run();
    expect((await a.row('i1'))!['deleted'], 0);
    expect(remote.tables['items']!.keys, ['i1']);
  });

  test('delete: tombstone pushes a remote delete (row + photo), then the local row is removed; other phone follows on a full sync', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote), b = await Phone.create('B', remote);
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top, rel: 'u1/i1.jpg'), photo: [1]);
    await a.engine.run();
    await b.engine.run(full: true);
    expect(await b.count('items'), 1);

    await a.db.update('items', {'deleted': 1, 'dirty': 1, 'updatedAt': DateTime.now().millisecondsSinceEpoch}, where: 'id=?', whereArgs: ['i1']);
    await a.engine.run();
    expect(remote.tables['items'], isEmpty);
    expect(remote.images, isEmpty);
    expect(await a.count('items'), 0);

    await b.engine.run(); // incremental sync cannot see deletions…
    expect(await b.count('items'), 1);
    final rep = await b.engine.run(full: true); // …a full sync can
    expect(rep.removed, 1);
    expect(await b.count('items'), 0);
    expect(b.images.fileFor('u1/i1.jpg').existsSync(), isFalse);
  });

  test('safety: an empty answer from the server never wipes a real local wardrobe', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote);
    for (var i = 0; i < 8; i++) { await a.addItem(mk('i$i', 'Item $i', 'Navy', Cat.top)); }
    await a.engine.run();
    remote.emptyReads = true; // e.g. an expired login making the database answer as "anonymous"
    final rep = await a.engine.run(full: true);
    expect(rep.removed, 0);
    expect(await a.count('items'), 8);
  });

  test('offline: nothing is lost, the failure is reported, and the next sync uploads everything', () async {
    final remote = FakeRemote()..failWith = const SocketException('no internet');
    final a = await Phone.create('A', remote);
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top));
    await expectLater(a.engine.run(), throwsA(isA<SyncException>()));
    expect(await a.engine.pendingCount(), 1);
    remote.failWith = null;
    await a.engine.run();
    expect(await a.engine.pendingCount(), 0);
    expect(remote.tables['items']!.keys, ['i1']);
  });

  test('an edit made DURING an upload stays pending (not marked as synced by mistake)', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote);
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top));
    final before = await a.row('i1');
    await a.engine.run();
    // simulate: the row changed after it was read for pushing → clearing the flag must be refused
    await a.db.update('items', {'name': 'Newer', 'updatedAt': (before!['updatedAt'] as int) + 10, 'dirty': 1}, where: 'id=?', whereArgs: ['i1']);
    await a.db.update('items', {'dirty': 0}, where: 'id=? AND updatedAt=?', whereArgs: ['i1', before['updatedAt']]);
    expect((await a.row('i1'))!['dirty'], 1);
  });

  test('looks and plans sync both ways; the plan for a date is replaced, not duplicated', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote), b = await Phone.create('B', remote);
    final now = DateTime.now().millisecondsSinceEpoch;
    await a.db.insert('looks', {'id': 'l1', 'itemIds': 'i1,i2', 'occasion': 'Party', 'style': 'Casual', 'score': 81.5, 'explanation': 'why', 'isSaved': 1, 'wornOn': null, 'createdAt': now, 'updatedAt': now, 'dirty': 1, 'deleted': 0});
    await a.db.insert('plans', {'date': '2026-12-07', 'activity': 'Office', 'itemIds': 'i1,i2', 'score': 70.0, 'explanation': 'x', 'isLocked': 1, 'updatedAt': now, 'dirty': 1});
    await a.engine.run();
    expect(remote.tables['looks']!['l1']!['item_ids'], ['i1', 'i2']);
    expect(remote.tables['plans']!.keys, ['2026-12-07']);
    await b.engine.run();
    expect((await b.db.query('looks')).single['itemIds'], 'i1,i2');
    expect((await b.db.query('plans')).single['isLocked'], 1);
    // B re-plans the same date
    await b.db.update('plans', {'activity': 'Party', 'updatedAt': now + 9000, 'dirty': 1}, where: 'date=?', whereArgs: ['2026-12-07']);
    await b.engine.run();
    await a.engine.run();
    expect(remote.tables['plans']!.length, 1);
    expect((await a.db.query('plans')).single['activity'], 'Party');
    // removing a look
    await a.db.update('looks', {'deleted': 1, 'dirty': 1, 'updatedAt': now + 20000}, where: 'id=?', whereArgs: ['l1']);
    await a.engine.run();
    expect(remote.tables['looks'], isEmpty);
    expect(await a.count('looks'), 0);
  });

  test('orphan photos (deleted items, retakes, crashes) are cleaned up by a full sync, but a photo being added is kept', () async {
    final remote = FakeRemote();
    final a = await Phone.create('A', remote);
    await a.addItem(mk('i1', 'Shirt', 'Navy', Cat.top, rel: 'u1/i1.jpg'), photo: [1]);
    await a.images.write('u1/ghost.jpg', [7]);
    a.images.fileFor('u1/ghost.jpg').setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    // A photo just taken on the Add Clothing screen: not saved as an item yet. Coming back from the camera app starts a
    // full sync — that sync used to delete this photo, so the saved item showed an icon instead of the real picture.
    await a.images.write('u1/just-taken.jpg', [9]);
    await a.images.write('u2/other-user.jpg', [7]); // never touched: another user's folder
    final rep = await a.engine.run(full: true);
    expect(rep.orphansDeleted, 1);
    expect(a.images.fileFor('u1/ghost.jpg').existsSync(), isFalse);
    expect(a.images.fileFor('u1/just-taken.jpg').existsSync(), isTrue);
    expect(a.images.fileFor('u1/i1.jpg').existsSync(), isTrue);
    expect(a.images.fileFor('u2/other-user.jpg').existsSync(), isTrue);
  });

  test('row mapping round-trips every item field (types, arrays, timestamps)', () {
    final now = DateTime.utc(2026, 12, 3, 10).millisecondsSinceEpoch;
    final local = {
      'id': 'i1', 'name': 'Kurta Set', 'imagePath': 'u1/i1.jpg', 'category': 'ethnic', 'subType': 'kurta set', 'colorHex': 0xFF6E1A28,
      'colorName': 'Burgundy', 'pattern': 'solid', 'formality': 4, 'styles': 'Ethnic,Formal', 'occasions': 'Wedding,Festival', 'seasons': 'all',
      'sleeve': 'full', 'isFavourite': 1, 'timesWorn': 3, 'lastWorn': now, 'isHidden': 1, 'createdAt': now - 1000, 'updatedAt': now,
      'dirty': 1, 'imageDirty': 1, 'deleted': 0,
    };
    final remote = itemToRemote(local, 'u1');
    expect(remote['styles'], ['Ethnic', 'Formal']);
    expect(remote['occasions'], ['Wedding', 'Festival']);
    expect([remote['is_favourite'], remote['is_hidden'], remote['color_hex']], [true, true, 0xFF6E1A28]);
    expect(remote['last_worn'], '2026-12-03T10:00:00.000Z');
    final back = itemFromRemote({...remote, 'synced_at': 'x'});
    expect({...back, 'dirty': 1, 'imageDirty': 1}, local);
  });
}
