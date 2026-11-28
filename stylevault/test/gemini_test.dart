import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stylevault/data/demo.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/services/gemini.dart';
import 'package:stylevault/services/weather.dart';

Item mk(int id, String name, String colour, Cat c, {bool hidden = false}) =>
    Item(name, colour, c, const Color(0xFF1F2F55), catIcon[c]!, id: id, hidden: hidden);

final w = [
  mk(1, 'Navy Shirt', 'Navy', Cat.top), mk(2, 'Beige Chinos', 'Beige', Cat.bottom), mk(3, 'Brown Loafers', 'Brown', Cat.shoes),
  mk(4, 'Navy Blazer', 'Navy', Cat.outer), mk(5, 'Gold Watch', 'Gold', Cat.accessory), mk(6, 'Olive Shirt', 'Olive', Cat.top, hidden: true),
];
final r = Request('Office', temp: 22, date: DateTime(2026, 11, 28));

http.Response geminiReply(Object json) => http.Response(jsonEncode({
      'candidates': [{'content': {'parts': [{'text': '```json\n${jsonEncode(json)}\n```'}]}}],
    }), 200);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Gemini.lastGood = null;
  });

  test('model order: override, last good, steady free-tier models, then other flash text models', () {
    expect(orderModels(['gemini-3.8-flash', 'gemini-2.5-flash', 'gemini-9-flash', 'gemini-9-flash-image', 'gemini-9-pro'], lastGood: 'gemini-3.8-flash'),
        ['gemini-3.8-flash', 'gemini-2.5-flash', 'gemini-9-flash']);
    expect(orderModels([]).first, preferredModels.first); // list unavailable: try the preferred list
  });

  test('falls back to the next model on quota / paid-only errors, stops on a bad key', () async {
    final posts = <String>[];
    final g = Gemini('k', MockClient((req) async {
      if (req.method == 'GET') {
        return http.Response(jsonEncode({'models': [
          {'name': 'models/gemini-2.5-flash', 'supportedGenerationMethods': ['generateContent']},
          {'name': 'models/gemini-3.8-flash', 'supportedGenerationMethods': ['generateContent']},
        ]}), 200);
      }
      posts.add(req.url.pathSegments.last);
      return req.url.path.contains('gemini-2.5-flash') ? http.Response('{"error":{"status":"RESOURCE_EXHAUSTED"}}', 429) : geminiReply({'ok': true});
    }));
    await g.ping();
    expect(posts, ['gemini-2.5-flash:generateContent', 'gemini-3.8-flash:generateContent']);
    expect((g.modelInUse, Gemini.lastGood), ('gemini-3.8-flash', 'gemini-3.8-flash'));

    var calls = 0;
    final bad = Gemini('bad', MockClient((req) async {
      if (req.method == 'POST') { calls++; }
      return http.Response('{"error":{"message":"API key not valid","details":[{"reason":"API_KEY_INVALID"}]}}', 400);
    }));
    await expectLater(bad.ping(), throwsA(predicate((e) => '$e'.contains('API key is not valid'))));
    expect(calls, 1);
  });

  test('parseLook keeps only real, visible wardrobe items', () {
    final ok = parseLook({'itemIds': [1, '2', 3, 5], 'occasion': 'office', 'why': 'Navy and beige.', 'reply': 'Wear this!'}, w, r);
    expect(ok.outfit!.items.map((i) => i.id), [1, 2, 3, 5]);
    expect((ok.occasion, ok.reply, ok.outfit!.why), ('Office', 'Wear this!', 'Navy and beige.'));
    expect(() => parseLook({'itemIds': [1, 2, 3, 99]}, w, r), throwsFormatException); // invented item
    expect(() => parseLook({'itemIds': [6, 2, 3]}, w, r), throwsFormatException); // hidden item
    expect(() => parseLook({'itemIds': [1, 2]}, w, r), throwsFormatException); // no shoes
    expect(() => parseLook({'itemIds': [1, 1, 2, 3]}, w, r), throwsFormatException); // duplicate
    final hot = parseLook({'itemIds': [1, 2, 3, 4]}, w, Request('Office', temp: 31, date: r.date));
    expect(hot.outfit!.of(Cat.outer), isNull); // blazer dropped in the heat
  });

  test('chat may answer without an outfit (greeting), Today\'s Look may not', () {
    final hi = parseLook({'itemIds': [], 'reply': 'Hi Krishna!'}, w, r, allowTextOnly: true);
    expect((hi.outfit, hi.reply), (null, 'Hi Krishna!'));
    expect(() => parseLook({'itemIds': [], 'reply': 'Hi'}, w, r), throwsFormatException);
  });

  test('Gemini errors become readable reasons', () async {
    Future<String> err(int code, String body) async {
      try { await Gemini('k', MockClient((_) async => http.Response(body, code))).ping(); return 'no error'; } catch (e) { return '$e'; }
    }
    expect(await err(400, '{"error":{"message":"API key not valid. Please pass a valid API key.","details":[{"reason":"API_KEY_INVALID"}]}}'), contains('API key is not valid'));
    expect(await err(404, '{}'), contains('not found'));
    expect(await err(429, '{}'), contains('quota'));
  });

  test('parseDetection validates category, colour and occasions', () {
    final d = parseDetection({'name': 'Olive Linen Shirt', 'category': 'Top', 'subType': 'Shirt', 'colorName': 'Olive', 'colorHex': '#5B6B2E', 'occasions': ['office', 'Moon Party'], 'style': 'smart casual'});
    expect((d.cat, d.subType, d.color, d.style), (Cat.top, 'shirt', const Color(0xFF5B6B2E), 'Smart Casual'));
    expect(d.occasions, ['Office']);
    expect(() => parseDetection({'category': 'hat'}), throwsFormatException);
    expect(parseHex('nope'), isNull);
  });

  test('Gemini client sends key + wardrobe + weather and parses the answer', () async {
    late http.Request sent;
    final g = Gemini('test-key', MockClient((req) async {
      sent = req;
      return geminiReply({'itemIds': [1, 2, 3], 'occasion': 'Office', 'why': 'w', 'reply': 'r'});
    }));
    final look = await g.suggest(w, r, const Weather(18, 3), question: 'office meeting?');
    expect(look.outfit!.items.length, 3);
    expect(sent.headers['x-goog-api-key'], 'test-key');
    expect(sent.url.path, contains(':generateContent'));
    final prompt = sent.body;
    expect(prompt, contains('Dehradun'));
    expect(prompt, contains('18°C'));
    expect(prompt, contains('1 | Navy Shirt'));
    expect(prompt, isNot(contains('Olive Shirt'))); // hidden items are not offered

    final d = await Gemini('k', MockClient((_) async => geminiReply({'name': 'Jeans', 'category': 'bottom', 'colorName': 'Denim', 'colorHex': '4B79B5'}))).detect(Uint8List(3));
    expect((d.cat, d.color), (Cat.bottom, const Color(0xFF4B79B5)));

    expect(() => Gemini('bad', MockClient((_) async => http.Response('{"error":"denied"}', 403))).detect(Uint8List(1)), throwsException);
  });
}
