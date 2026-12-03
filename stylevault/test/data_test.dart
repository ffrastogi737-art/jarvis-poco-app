import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stylevault/backend/backend.dart';
import 'package:stylevault/backend/entitlement.dart';
import 'package:stylevault/backend/profile.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/services/geocode.dart';
import 'package:stylevault/services/vision.dart';
import 'package:stylevault/services/weather.dart';
import 'helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('on-device vision', () {
    test('dominant colour ignores edges and names it', () {
      const w = 10, h = 10;
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final inner = i % w >= 2 && i % w < 8 && i ~/ w >= 2 && i ~/ w < 8;
        px.setAll(i * 4, inner ? [0x1F, 0x2F, 0x55, 255] : [255, 255, 255, 255]);
      }
      expect(colorName(dominantFromRgba(px, w, h)), 'Navy');
    });

    test('label mapping incl. dresses, saree, lehenga and "dress shirt" (a top!)', () {
      expect(guessFromLabels(['Fashion', 'Polo shirt']), (Cat.top, 'polo'));
      expect(guessFromLabels(['Jeans']), (Cat.bottom, 'jeans'));
      expect(guessFromLabels(['Dress']), (Cat.dress, 'dress'));
      expect(guessFromLabels(['Dress shirt']), (Cat.top, 'shirt'));
      expect(guessFromLabels(['Dress shoe']), (Cat.shoes, 'formal shoes'));
      expect(guessFromLabels(['Sari']), (Cat.ethnic, 'saree'));
      expect(guessFromLabels(['Lehenga']), (Cat.ethnic, 'lehenga'));
      expect(guessFromLabels(['Cat']), isNull);
    });
  });

  group('local database', () {
    test('schema: items/looks/plans exist with sync columns; rows round-trip through toRow/fromRow', () async {
      final db = await freshDb();
      for (final t in ['items', 'looks', 'plans']) {
        final cols = (await db.rawQuery('PRAGMA table_info($t)')).map((c) => c['name']).toSet();
        expect(cols, containsAll(['updatedAt', 'dirty']), reason: t);
      }
      final images = tempImages();
      await images.write('u1/a.jpg', [1]);
      final item = Item('Maroon Kurta Set', 'Burgundy', Cat.ethnic, const Color(0xFF6E1A28), catIcon[Cat.ethnic]!,
          id: 'a', imageRel: 'u1/a.jpg', subType: 'kurta set', styles: const ['Ethnic', 'Formal'], occasions: const ['Wedding'], timesWorn: 2, lastWorn: DateTime(2026, 12, 1), hidden: true, fav: true);
      await db.insert('items', toRow(item));
      final back = fromRow((await db.query('items')).single, images);
      expect([back.id, back.cat, back.color, back.subType, back.fav, back.hidden, back.timesWorn, back.lastWorn, back.imageRel],
          ['a', Cat.ethnic, const Color(0xFF6E1A28), 'kurta set', true, true, 2, DateTime(2026, 12, 1), 'u1/a.jpg']);
      expect(back.styles, ['Ethnic', 'Formal']);
      expect(back.occasions, ['Wedding']);
      expect(back.imagePath, endsWith('u1/a.jpg'));
      // a photo that is not on this phone yet resolves to '' (so the UI shows the drawing until it downloads)
      expect(fromRow({...(await db.query('items')).single, 'imagePath': 'u1/missing.jpg'}, images).imagePath, '');
    });

    test('the old single-user database is adopted once: new uuids, photos copied, demo items dropped, looks re-linked, all marked for upload', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tmp = Directory.systemTemp.createTempSync('legacy');
      final photo = File('${tmp.path}/old.jpg')..writeAsBytesSync([5, 5, 5]);
      final legacyPath = '${tmp.path}/stylevault.db';
      final old = await openDatabase(legacyPath, version: 3, onCreate: (db, _) async {
        await db.execute('CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, imagePath TEXT, category TEXT, subType TEXT, colorHex INTEGER, colorName TEXT, pattern TEXT, formality INTEGER, styles TEXT, occasions TEXT, seasons TEXT, sleeve TEXT, isFavourite INTEGER, timesWorn INTEGER, lastWorn INTEGER, isDemo INTEGER, isHidden INTEGER DEFAULT 0, createdAt INTEGER)');
        await db.execute('CREATE TABLE looks(id INTEGER PRIMARY KEY AUTOINCREMENT, itemIds TEXT, occasion TEXT, style TEXT, score REAL, explanation TEXT, createdAt INTEGER, isSaved INTEGER, wornOn INTEGER)');
      });
      Future<int> addOld(String name, String cat, {String path = '', int demo = 0}) => old.insert('items', {
            'name': name, 'imagePath': path, 'category': cat, 'subType': 'shirt', 'colorHex': 0xFF1F2F55, 'colorName': 'Navy', 'pattern': 'solid',
            'formality': 3, 'styles': 'Casual', 'occasions': '', 'seasons': 'all', 'sleeve': '', 'isFavourite': 1, 'timesWorn': 4, 'lastWorn': null,
            'isDemo': demo, 'isHidden': 0, 'createdAt': 1700000000000,
          });
      final demo = await addOld('Demo Shirt', 'top', demo: 1);
      final mine = await addOld('My Shirt', 'top', path: photo.path);
      final mine2 = await addOld('My Trousers', 'bottom');
      await old.insert('looks', {'itemIds': '$mine,$mine2', 'occasion': 'Office', 'style': '', 'score': 80.0, 'explanation': 'x', 'createdAt': 1, 'isSaved': 1, 'wornOn': null});
      await old.insert('looks', {'itemIds': '$demo', 'occasion': 'Party', 'style': '', 'score': 1.0, 'explanation': 'only demo', 'createdAt': 2, 'isSaved': 1, 'wornOn': null});
      await old.close();

      final target = await freshDb(), images = tempImages();
      final n = await migrateLegacyDb(legacyPath, target, 'u9', images);
      expect(n, 2);
      final items = await target.query('items', orderBy: 'name');
      expect(items.map((r) => r['name']), ['My Shirt', 'My Trousers']);
      expect(items.every((r) => (r['id'] as String).length == 36 && r['dirty'] == 1 && r['deleted'] == 0), isTrue); // uuids, queued for upload
      final shirt = items.first;
      expect([shirt['imagePath'], shirt['imageDirty'], shirt['isFavourite'], shirt['timesWorn'], shirt['createdAt']], ['u9/${shirt['id']}.jpg', 1, 1, 4, 1700000000000]);
      expect(images.fileFor(shirt['imagePath'] as String).readAsBytesSync(), [5, 5, 5]);
      expect(items.last['imageDirty'], 0);
      final looks = await target.query('looks');
      expect(looks.length, 1); // the look made only of a demo item is dropped
      expect((looks.single['itemIds'] as String).split(','), items.map((r) => r['id']).toList());
    });
  });

  group('profile, plan label, city search, weather', () {
    test('UserProfile: row round trip, first name, initial, unknown gender is safe', () {
      const p = UserProfile(displayName: 'Asha  Rao', gender: 'women', city: 'Pune', lat: 18.52, lon: 73.85, timezone: 'Asia/Kolkata', styleIdentity: 'Boho', fitPreference: 'Relaxed');
      final back = UserProfile.fromRow(p.toRow('u1'));
      expect([back.displayName, back.gender, back.city, back.lat, back.lon, back.timezone, back.styleIdentity, back.fitPreference], ['Asha  Rao', 'women', 'Pune', 18.52, 73.85, 'Asia/Kolkata', 'Boho', 'Relaxed']);
      expect([p.firstName, p.initial, p.hasLocation], ['Asha', 'A', true]);
      expect(UserProfile.fromRow({'gender': 'robot'}).gender, 'other');
      expect(const UserProfile().firstName, 'there');
      expect(styleTag('Indian Ethnic'), 'Ethnic');
      expect(styleTag('Boho'), 'Casual');
    });

    test('plan label: trial days (rounded up), pro, free with remaining AI calls', () {
      final now = DateTime.utc(2026, 12, 3, 12);
      Entitlement e(Map<String, dynamic> r) => Entitlement.fromRow(r);
      expect(e({'plan': 'trial', 'trial_ends_at': now.add(const Duration(days: 29, hours: 3)).toIso8601String()}).label(now), 'Pro Trial — 30 days left');
      expect(e({'plan': 'trial', 'trial_ends_at': now.add(const Duration(days: 28, hours: 12)).toIso8601String()}).label(now), 'Pro Trial — 29 days left');
      expect(e({'plan': 'trial', 'trial_ends_at': now.add(const Duration(hours: 5)).toIso8601String()}).label(now), 'Pro Trial — 1 day left');
      expect(e({'plan': 'pro', 'pro_expires_at': DateTime.utc(2027, 1, 20).toIso8601String()}).label(now), 'Pro — until 20 Jan 2027');
      expect(e({'plan': 'pro'}).label(now), 'Pro');
      final expired = {'plan': 'trial', 'trial_ends_at': now.subtract(const Duration(days: 1)).toIso8601String()};
      expect(e({...expired, 'ai_calls_today': 2, 'last_ai_call_date': '2026-12-03'}).label(now), 'Free plan — 1 of 3 AI calls left today');
      expect(e({...expired, 'ai_calls_today': 3, 'last_ai_call_date': '2026-12-02'}).label(now), 'Free plan — 3 of 3 AI calls left today'); // yesterday's count is irrelevant
      expect(e({'plan': 'pro', 'pro_expires_at': now.subtract(const Duration(days: 1)).toIso8601String()}).unlimited(now), isFalse);
    });

    test('city search parses Open-Meteo results and ignores junk', () async {
      const body = '{"results":[{"name":"Dehradun","latitude":30.3165,"longitude":78.0322,"country":"India","admin1":"Uttarakhand","timezone":"Asia/Kolkata"},{"name":"No coords"},{"name":"Pune","latitude":18.5,"longitude":73.8,"country":"India","admin1":"Maharashtra","timezone":"Asia/Kolkata"}]}';
      late Uri seen;
      final r = await searchCity('Dehra', client: MockClient((req) async { seen = req.url; return http.Response(body, 200); }));
      expect(r.map((p) => p.label), ['Dehradun, Uttarakhand, India', 'Pune, Maharashtra, India']);
      expect([r.first.lat, r.first.lon, r.first.timezone], [30.3165, 78.0322, 'Asia/Kolkata']);
      expect(seen.host, 'geocoding-api.open-meteo.com');
      expect(seen.queryParameters['name'], 'Dehra');
      expect(parseGeocode('{}'), isEmpty);
      expect(await searchCity('a'), isEmpty);
    });

    test('weather: uses the user\'s own coordinates, caches per place, and falls back offline', () async {
      const body = '{"current":{"temperature_2m":18.4,"weather_code":61},"daily":{"time":["2026-12-03"],"temperature_2m_max":[21.0]}}';
      final seen = <Uri>[];
      final ok = MockClient((req) async { seen.add(req.url); return http.Response(body, 200); });
      final w = await loadWeather(18.52, 73.85, client: ok);
      expect([w.temp, w.condition, w.tempOn(DateTime(2026, 12, 3))], [18.4, 'Rainy', 21.0]);
      expect(seen.single.queryParameters['latitude'], '18.5200');
      expect(seen.single.queryParameters['longitude'], '73.8500');
      await loadWeather(18.52, 73.85, client: ok); // cached for an hour
      expect(seen.length, 1);
      await loadWeather(30.3165, 78.0322, client: ok); // a different city is NOT served from the first city's cache
      expect(seen.length, 2);
      final offline = MockClient((_) async => throw const SocketException('offline'));
      expect((await loadWeather(12.97, 77.59, client: offline)).temp, Weather.fallback.temp); // unknown place + offline
    });

    test('friendly auth messages', () {
      expect(friendlyAuthMessage('Invalid login credentials'), 'Wrong email or password');
      expect(friendlyAuthMessage('Email not confirmed'), contains('confirm your email'));
      expect(friendlyAuthMessage('User already registered'), contains('already exists'));
      expect(friendlyAuthMessage('Failed host lookup: x'), 'No internet connection');
      expect(friendlyAuthMessage('Password should be at least 6 characters'), 'Password should be at least 6 characters');
    });
  });
}
