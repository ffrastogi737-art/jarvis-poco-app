import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stylevault/data/session.dart';
import 'package:stylevault/backend/backend.dart';
import 'package:stylevault/backend/errors.dart';
import 'package:stylevault/backend/profile.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/image_store.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/data/sync.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/services/weather.dart';
import 'helpers.dart';

class Rig {
  final FakeAuth auth;
  final FakeBackend backend;
  final Database db;
  final ImageStore images;
  final ProviderContainer c;
  Rig(this.auth, this.backend, this.db, this.images, this.c);

  static Future<Rig> create({FakeBackend? backend, bool signedIn = true, Weather weather = const Weather(22, 1)}) async {
    SharedPreferences.setMockInitialValues({});
    final auth = FakeAuth(signedIn ? const AppUser('u1', 'asha@x.com') : null), be = backend ?? FakeBackend();
    final db = await freshDb(), images = tempImages();
    final c = ProviderContainer(retry: (_, _) => null, overrides: [
      authApiProvider.overrideWithValue(auth), backendProvider.overrideWithValue(be),
      dbProvider.overrideWith((_) async => db), imageStoreProvider.overrideWith((_) async => images),
      syncProvider.overrideWith(NoSync.new), weatherProvider.overrideWith((_) async => weather),
    ]);
    c.listen(authUserProvider, (_, _) {}); // Riverpod 3 pauses unlistened stream providers; the app always has a listener
    await c.read(authUserProvider.future);
    return Rig(auth, be, db, images, c);
  }

  NoSync get sync => c.read(syncProvider.notifier) as NoSync;
  Future<void> seed(List<Item> items) async {
    for (final i in items) { await c.read(wardrobeProvider.notifier).add(i); }
  }
  Future<Map<String, Object?>?> row(String id) async => (await db.query('items', where: 'id=?', whereArgs: [id])).firstOrNull;
  void dispose() => c.dispose();
}

void main() {
  sessionTests();
  test('wardrobe: add marks the row for upload (with its photo) and asks for a sync; edits and worn-counts too', () async {
    final rig = await Rig.create();
    addTearDown(rig.dispose);
    await rig.images.write('u1/i1.jpg', [1, 2]);
    await rig.c.read(wardrobeProvider.notifier).add(mk('i1', 'Olive Shirt', 'Olive', Cat.top, rel: 'u1/i1.jpg'));
    var r = (await rig.row('i1'))!;
    expect([r['dirty'], r['imageDirty'], r['deleted'], r['imagePath']], [1, 1, 0, 'u1/i1.jpg']);
    final list = (await rig.c.read(wardrobeProvider.future));
    expect(list.single.imagePath, endsWith('u1/i1.jpg')); // resolved to a real file on this phone
    expect(rig.sync.requests, greaterThan(0));

    await rig.db.update('items', {'dirty': 0, 'imageDirty': 0}, where: 'id=?', whereArgs: ['i1']); // pretend it synced
    await rig.c.read(wardrobeProvider.notifier).toggleFav(list.single);
    r = (await rig.row('i1'))!;
    expect([r['isFavourite'], r['dirty'], r['imageDirty']], [1, 1, 0]); // a favourite tap does NOT re-upload the photo
    await rig.c.read(wardrobeProvider.notifier).markWorn([list.single]);
    expect((await rig.row('i1'))!['timesWorn'], 1);
  });

  test('wardrobe: delete removes the photo from the phone at once, leaves a tombstone for the cloud, and hides the item', () async {
    final rig = await Rig.create();
    addTearDown(rig.dispose);
    await rig.images.write('u1/i1.jpg', [1]);
    await rig.seed([mk('i1', 'Shirt', 'Navy', Cat.top, rel: 'u1/i1.jpg')]);
    final item = (await rig.c.read(wardrobeProvider.future)).single;
    await rig.c.read(wardrobeProvider.notifier).delete(item);
    final r = (await rig.row('i1'))!;
    expect([r['deleted'], r['dirty']], [1, 1]);
    expect(rig.images.fileFor('u1/i1.jpg').existsSync(), isFalse);
    expect(await rig.c.read(wardrobeProvider.future), isEmpty);
  });

  test('looks: save and remove are tombstoned for sync; wear updates the wardrobe', () async {
    final rig = await Rig.create();
    addTearDown(rig.dispose);
    await rig.seed(sampleWardrobe());
    final w = await rig.c.read(wardrobeProvider.future);
    final req = makeRequest0();
    final o = OutfitEngineHolder.pick(w, req)!;
    final id = await rig.c.read(looksProvider.notifier).add(o, req);
    expect((await rig.db.query('looks')).single['dirty'], 1);
    expect((await rig.c.read(looksProvider.future)).single.id, id);
    await rig.c.read(looksProvider.notifier).remove(id);
    expect((await rig.db.query('looks')).single['deleted'], 1);
    expect(await rig.c.read(looksProvider.future), isEmpty);
    await rig.c.read(looksProvider.notifier).wear(o, req);
    expect((await rig.db.query('looks', where: 'deleted=0')).single['isSaved'], 0);
    expect((await rig.c.read(wardrobeProvider.future)).any((i) => i.timesWorn == 1), isTrue);
  });

  test('plan: a wardrobe of only dresses/ethnic sets + shoes gets a full week, saved for sync', () async {
    final rig = await Rig.create();
    addTearDown(rig.dispose);
    await rig.seed([
      for (var i = 0; i < 4; i++) mk('d$i', 'Dress $i', 'Navy', Cat.dress, sub: 'dress'),
      for (var i = 0; i < 4; i++) mk('e$i', 'Kurta Set $i', 'Burgundy', Cat.ethnic, hex: 0xFF6E1A28, sub: 'kurta set'),
      mk('s1', 'Flats', 'Brown', Cat.shoes, hex: 0xFF6B4423, sub: 'flats'),
    ]);
    final plan = await rig.c.read(planProvider.future);
    expect(plan.length, 7);
    expect(plan.every((d) => d.outfit != null && d.outfit!.hasBase), isTrue);
    expect((await rig.db.query('plans')).length, 7);
    expect((await rig.db.query('plans')).every((r) => r['dirty'] == 1), isTrue);
    await rig.c.read(planProvider.notifier).toggleLock(2);
    expect((await rig.c.read(planProvider.future))[2].locked, isTrue);
  });

  group('profile', () {
    test('no profile row yet → null (onboarding); saving writes the cloud + a local cache', () async {
      final rig = await Rig.create();
      addTearDown(rig.dispose);
      expect(await rig.c.read(profileProvider.future), isNull);
      await rig.c.read(profileProvider.notifier).save(const UserProfile(displayName: 'Asha Rao', gender: 'women', city: 'Pune', lat: 18.52, lon: 73.85, timezone: 'Asia/Kolkata'));
      expect(rig.backend.upserts.single, containsPair('id', 'u1'));
      expect(rig.backend.upserts.single, containsPair('city', 'Pune'));
      expect(rig.c.read(profileProvider).value!.firstName, 'Asha');
      await rig.c.read(profileProvider.notifier).setStyle(styleIdentity: 'Boho');
      expect(rig.backend.upserts.last, containsPair('style_identity', 'Boho'));
    });

    test('existing profile loads; once cached it opens instantly and even works with no internet', () async {
      final be = FakeBackend()..profileRow = {'id': 'u1', 'display_name': 'Asha', 'gender': 'women', 'city': 'Pune', 'lat': 18.52, 'lon': 73.85, 'timezone': 'Asia/Kolkata', 'style_identity': 'Casual Chic', 'fit_preference': 'Relaxed'};
      final rig = await Rig.create(backend: be);
      expect((await rig.c.read(profileProvider.future))!.city, 'Pune');
      rig.dispose();

      // new app start, offline: the cache answers
      be.profileError = const SocketException('offline');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('profile_u1'), isNotNull);
      final c2 = ProviderContainer(retry: (_, _) => null, overrides: [authApiProvider.overrideWithValue(FakeAuth(const AppUser('u1', 'a@x.com'))), backendProvider.overrideWithValue(be)]);
      addTearDown(c2.dispose);
      c2.listen(authUserProvider, (_, _) {});
      await c2.read(authUserProvider.future);
      expect((await c2.read(profileProvider.future))!.displayName, 'Asha');
    });

    test('brand-new phone + offline + no cache → an error the app can retry (never a wrong "new user" onboarding)', () async {
      final be = FakeBackend()..profileError = const SocketException('offline');
      final rig = await Rig.create(backend: be);
      addTearDown(rig.dispose);
      rig.c.listen(profileProvider, (_, _) {});
      await expectLater(rig.c.read(profileProvider.future), throwsA(isA<SocketException>()));
    });
  });

  group("today's look", () {
    FakeBackend aiBackend({void Function()? onCall}) => FakeBackend()
      ..ai = (body) async {
        onCall?.call();
        final items = (body['wardrobe'] as List).cast<Map>();
        String first(String cat) => items.firstWhere((e) => e['category'] == cat)['id'] as String;
        return {'ok': true, 'data': {'itemIds': [first('top'), first('bottom'), first('shoes')], 'occasion': 'Office', 'why': 'AI says: navy works in 22°C.', 'reply': 'r'}};
      };

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 700));

    test('upgrades the instant on-device pick to the AI pick, and remembers it for the day (no second AI call on restart)', () async {
      var calls = 0;
      final be = aiBackend(onCall: () => calls++);
      final rig = await Rig.create(backend: be);
      addTearDown(rig.dispose);
      await rig.seed(sampleWardrobe());
      await rig.c.read(profileProvider.future);
      rig.c.listen(todayProvider, (_, _) {});
      expect(rig.c.read(todayProvider).outfit, isNotNull); // instant local pick
      await settle();
      var t = rig.c.read(todayProvider);
      expect((t.ai, t.loading), (true, false));
      expect(t.outfit!.why, 'AI says: navy works in 22°C.');
      expect(calls, 1);

      // "restart": new container, same phone data
      rig.c.invalidate(todayProvider);
      await settle();
      expect(rig.c.read(todayProvider).ai, isTrue);
      expect(rig.c.read(todayProvider).outfit!.why, 'AI says: navy works in 22°C.');
      expect(calls, 1); // came from the day cache
    });

    test('free plan used up → on-device look stays, with the upgrade message; "Try another" still moves on', () async {
      final be = FakeBackend()..ai = (_) async => throw const AiLimitException();
      final rig = await Rig.create(backend: be);
      addTearDown(rig.dispose);
      await rig.seed(sampleWardrobe());
      await rig.c.read(profileProvider.future);
      rig.c.listen(todayProvider, (_, _) {});
      await settle();
      var t = rig.c.read(todayProvider);
      expect(t.ai, isFalse);
      expect(t.note, contains('Upgrade to Pro to unlock unlimited AI styling'));
      expect(t.outfit, isNotNull);
      final first = t.outfit!.items.map((i) => i.id).toList();
      rig.c.read(todayProvider.notifier).another();
      await settle();
      t = rig.c.read(todayProvider);
      expect(t.outfit!.items.map((i) => i.id).toList(), isNot(first));
    });

    test('empty wardrobe → a clear message, no AI call', () async {
      var calls = 0;
      final rig = await Rig.create(backend: aiBackend(onCall: () => calls++));
      addTearDown(rig.dispose);
      rig.c.listen(todayProvider, (_, _) {});
      await settle();
      expect(rig.c.read(todayProvider).message, contains('Add'));
      expect(calls, 0);
    });
  });
}

// tiny local helpers (kept out of the shared helpers to keep that file generic)
Request makeRequest0() => Request('Office', temp: 22, date: DateTime.now());
class OutfitEngineHolder {
  static Outfit? pick(List<Item> w, Request r) { final e = OutfitEngine(); return e.pick(e.rank(w, r)); }
}

void sessionTests() {
  test('logout/delete: the user\'s database, photos, cached profile and sync cursors are wiped, sync stops, auth signs out', () async {
    SharedPreferences.setMockInitialValues({'profile_u1': '{}', 'sync_u1_items': 'x', 'today_u1': 'y', 'profile_u2': 'keep-other-user', 'theme': 'keep'});
    final auth = FakeAuth(const AppUser('u1', 'a@x.com'));
    final dir = Directory.systemTemp.createTempSync('sess').path, images = tempImages();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final path = '$dir/stylevault_u1.db';
    final db = await openDb(path);
    await images.write('u1/a.jpg', [1]);
    await images.write('u2/b.jpg', [2]);
    final c = ProviderContainer(retry: (_, _) => null, overrides: [
      authApiProvider.overrideWithValue(auth), backendProvider.overrideWithValue(FakeBackend()),
      dbProvider.overrideWith((_) async => db), dbDirProvider.overrideWith((_) async => dir), imageStoreProvider.overrideWith((_) async => images),
      syncProvider.overrideWith(NoSync.new),
    ]);
    addTearDown(c.dispose);
    c.listen(authUserProvider, (_, _) {});
    await c.read(authUserProvider.future);
    await c.read(wardrobeProvider.notifier).add(mk('i1', 'Shirt', 'Navy', Cat.top, rel: 'u1/a.jpg'));
    expect(File(path).existsSync(), isTrue);

    await c.read(sessionProvider).end();
    expect(File(path).existsSync(), isFalse);
    expect(images.fileFor('u1/a.jpg').existsSync(), isFalse);
    expect(images.fileFor('u2/b.jpg').existsSync(), isTrue); // another user's data is untouched
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().toSet(), {'profile_u2', 'theme'});
    expect(auth.calls, contains('signout'));
  });
}
