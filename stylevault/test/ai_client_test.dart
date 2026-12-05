import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:stylevault/backend/errors.dart';
import 'package:stylevault/backend/profile.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/services/ai.dart';
import 'package:stylevault/services/ai_client.dart';
import 'package:stylevault/services/weather.dart';
import 'helpers.dart';

final w = [
  mk('uuid-top', 'Navy Shirt', 'Navy', Cat.top, sub: 'shirt'), mk('uuid-bot', 'Beige Chinos', 'Beige', Cat.bottom, hex: 0xFFD9C7A0),
  mk('uuid-shoe', 'Brown Loafers', 'Brown', Cat.shoes, hex: 0xFF6B4423), mk('uuid-out', 'Navy Blazer', 'Navy', Cat.outer),
  mk('uuid-watch', 'Gold Watch', 'Gold', Cat.accessory, hex: 0xFFC9A24A), mk('uuid-hidden', 'Hidden Shirt', 'Olive', Cat.top, hidden: true),
  mk('uuid-dress', 'Red Dress', 'Red', Cat.dress, hex: 0xFFC0272D), mk('uuid-ethnic', 'Maroon Kurta Set', 'Burgundy', Cat.ethnic, hex: 0xFF6E1A28),
];
final r = Request('Office', temp: 22, date: DateTime(2026, 12, 3));
const profile = UserProfile(displayName: 'Asha Rao', gender: 'women', city: 'Pune', styleIdentity: 'Casual Chic', fitPreference: 'Relaxed');
Map<String, dynamic> reply(Map<String, dynamic> data) => {'ok': true, 'data': data};

void main() {
  group('parseLook (strictly the user\'s own, visible items)', () {
    test('accepts top+bottom+shoes(+outer, accessories)', () {
      final l = parseLook({'itemIds': ['uuid-top', 'uuid-bot', 'uuid-shoe', 'uuid-watch'], 'occasion': 'office', 'why': 'Navy and beige.', 'reply': 'Wear this!'}, w, r);
      expect(l.outfit.items.map((i) => i.id), ['uuid-top', 'uuid-bot', 'uuid-shoe', 'uuid-watch']);
      expect([l.occasion, l.reply, l.outfit.why], ['Office', 'Wear this!', 'Navy and beige.']);
    });
    test('accepts ONE dress or ethnic set + shoes', () {
      expect(parseLook({'itemIds': ['uuid-dress', 'uuid-shoe']}, w, r).outfit.primary!.name, 'Red Dress');
      expect(parseLook({'itemIds': ['uuid-top', 'uuid-bot']}, w, r).outfit.of(Cat.shoes), isNull); // shoes are optional
      expect(parseLook({'itemIds': ['uuid-ethnic', 'uuid-shoe', 'uuid-out']}, w, r).outfit.of(Cat.outer), isNotNull);
    });
    test('rejects invented ids, hidden items, duplicates and malformed outfits', () {
      for (final bad in [
        ['uuid-top', 'uuid-bot', 'invented'], // not in the wardrobe
        ['uuid-hidden', 'uuid-bot', 'uuid-shoe'], // hidden item
        ['uuid-top', 'uuid-top', 'uuid-bot', 'uuid-shoe'], // duplicate
        ['uuid-dress', 'uuid-top', 'uuid-bot', 'uuid-shoe'], // dress AND top+bottom
        ['uuid-dress', 'uuid-ethnic', 'uuid-shoe'], // two one-pieces
        ['uuid-top', 'uuid-shoe'], // top without bottom
        [],
      ]) {
        expect(() => parseLook({'itemIds': bad}, w, r), throwsFormatException, reason: '$bad');
      }
    });
    test('drops the outer layer in the heat; an answer with no items is rejected', () {
      final hot = parseLook({'itemIds': ['uuid-top', 'uuid-bot', 'uuid-shoe', 'uuid-out']}, w, Request('Office', temp: 31, date: r.date));
      expect(hot.outfit.of(Cat.outer), isNull);
      expect(() => parseLook({'itemIds': [], 'reply': 'Hi!'}, w, r), throwsFormatException);
    });
  });

  test('parseDetection validates category (incl. dress/ethnic), colour and occasions', () {
    final d = parseDetection({'name': 'Red Saree', 'category': 'Ethnic', 'subType': 'Saree', 'colorName': 'Red', 'colorHex': '#C0272D', 'occasions': ['wedding', 'Moon Party'], 'style': 'ethnic'});
    expect([d.cat, d.subType, d.style], [Cat.ethnic, 'saree', 'Ethnic']);
    expect(d.occasions, ['Wedding']);
    expect(parseDetection({'category': 'dress'}).cat, Cat.dress);
    expect(() => parseDetection({'category': 'hat'}), throwsFormatException);
    expect(parseHex('nope'), isNull);
  });

  group('AiClient', () {
    test('suggest(): sends SHORT ids, the profile, the weather and ONLY visible items; maps the answer back to real ids', () async {
      final b = FakeBackend()..ai = (body) async => reply({'itemIds': ['1', '2', '3'], 'occasion': 'Office', 'why': 'w', 'reply': 'r'});
      final look = await AiClient(b).suggest(w, r, const Weather(18, 3, {}), profile, avoid: [{'uuid-top', 'uuid-bot', 'uuid-shoe'}]);
      expect(look.outfit.items.map((i) => i.id), ['uuid-top', 'uuid-bot', 'uuid-shoe']);
      final body = b.aiBodies.single;
      expect(body['action'], 'todays_look');
      expect(body['profile'], {'name': 'Asha Rao', 'gender': 'women', 'city': 'Pune', 'styleIdentity': 'Casual Chic', 'fit': 'Relaxed'});
      expect((body['weather'] as Map)['temp'], 18);
      expect(body['avoid'], [['1', '2', '3']]);
      final sent = (body['wardrobe'] as List).cast<Map>();
      expect(sent.map((e) => e['id']), ['1', '2', '3', '4', '5', '6', '7']); // 8 items minus the hidden one
      expect(sent.any((e) => e['name'] == 'Hidden Shirt'), isFalse);
      expect(sent.first, containsPair('category', 'top'));
      expect(jsonEncode(body), isNot(contains('uuid-'))); // real ids never leave the phone
    });

    test('an answer that uses an id we never sent is rejected', () async {
      final b = FakeBackend()..ai = (_) async => reply({'itemIds': ['1', '2', '99']});
      await expectLater(AiClient(b).suggest(w, r, const Weather(20, 1), profile), throwsFormatException);
    });

    test('chat: works with an EMPTY closet, sends message + history + anchor photo + tone, and reads every part of the answer', () async {
      final b = FakeBackend()..ai = (_) async => reply({
            'reply_text': 'Golden heels lo!', 'matched_closet_ids': [], 'jewellery_style_tags': ['kundan choker', ''], 'recommended_tone': 'Rose Gold',
            'shopping_recommendations': [
              {'item_title': 'Golden Block Heels', 'reason': 'Match the border', 'search_query': 'golden block heels'},
              {'item_title': '', 'reason': 'dropped', 'search_query': 'x'},
            ],
          });
      final a = await AiClient(b).chat(const [], r, const Weather(20, 1), profile, message: 'shadi ka lya kya panu', history: ['Asha: hi'], image: Uint8List.fromList([1, 2, 3]), tone: 'rose');
      expect([a.reply, a.closet, a.tags, a.tone], ['Golden heels lo!', isEmpty, ['kundan choker'], 'rose']);
      expect(a.recs.single.title, 'Golden Block Heels');
      expect(a.recs.single.query, 'golden block heels');
      final body = b.aiBodies.single;
      expect(body, containsPair('action', 'stylist_chat'));
      expect(body, containsPair('message', 'shadi ka lya kya panu'));
      expect(body, containsPair('image', base64Encode([1, 2, 3])));
      expect(body, containsPair('tone', 'rose'));
      expect(body['wardrobe'], isEmpty);
    });

    test('chat: matched ids map back to the real closet pieces; hidden items are never offered and unknown ids are ignored', () async {
      final b = FakeBackend()..ai = (_) async => reply({'reply_text': 'ok', 'matched_closet_ids': ['2', '1', '99']});
      final a = await AiClient(b).chat(w, r, const Weather(20, 1), profile, message: 'office?');
      expect(a.closet.map((i) => i.id), ['uuid-bot', 'uuid-top']);
      expect((b.aiBodies.single['wardrobe'] as List).length, w.where((i) => !i.hidden).length);
    });

    test('the expired-pass answer and other server errors reach the caller unchanged', () async {
      final limit = FakeBackend()..ai = (_) async => throw const AiLimitException();
      await expectLater(AiClient(limit).suggest(w, r, const Weather(20, 1), profile), throwsA(isA<AiLimitException>()));
      expect(const AiLimitException().message, contains('6-digit unlock code'));
    });

    test('detect(): sends the photo as base64 with the user\'s wardrobe type and parses the tags', () async {
      final b = FakeBackend()..ai = (_) async => reply({'name': 'Olive Shirt', 'category': 'top', 'colorHex': '#5B6B2E'});
      final d = await AiClient(b).detect(Uint8List.fromList([1, 2, 3]), gender: 'men');
      expect(d.cat, Cat.top);
      expect(b.aiBodies.single, containsPair('image', base64Encode([1, 2, 3])));
      expect(b.aiBodies.single['profile'], {'gender': 'men'});
    });
  });

  test('local fallback parser understands English and Hinglish occasions', () {
    expect(parseOccasion('What should I wear for a birthday party?'), 'Birthday');
    expect(parseOccasion('kal shaadi hai'), 'Wedding');
    expect(parseOccasion('diwali puja ke liye'), 'Festival');
    expect(parseOccasion('hello there'), isNull);
  });

  test('parseChat keeps each suggestion slot and colour and the photo slot; missing parts never throw', () {
    final a = parseChat({
      'reply_text': 'Nice', 'anchor_slot': 'Bottom',
      'shopping_recommendations': [
        {'item_title': 'Brown Loafers', 'category': 'Footwear', 'color': 'brown', 'search_query': 'brown loafers'},
        {'item_title': 'Clutch', 'search_query': 'clutch'},
      ],
    }, const {});
    expect(a.anchorSlot, 'bottom');
    expect([a.recs[0].category, a.recs[0].color, a.recs[1].category, a.recs[1].color], ['footwear', 'brown', 'other', '']);
    expect(parseChat(const {}, const {}).recs, isEmpty);
  });
}
