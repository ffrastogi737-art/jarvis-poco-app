import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show Color;
import '../data/demo.dart';
import '../engine/outfit_engine.dart';
import 'weather.dart';

/// Build-time config: flutter build apk --dart-define=GEMINI_API_KEY=... [--dart-define=GEMINI_MODEL=...]
const geminiEnvKey = String.fromEnvironment('GEMINI_API_KEY');
const geminiModel = String.fromEnvironment('GEMINI_MODEL', defaultValue: 'gemini-3.8-flash');
const knownOccasions = ['Office', 'Wedding', 'Party', 'Birthday', 'Date', 'College', 'Festival', 'Travel', 'Casual Outing'];
const knownStyles = ['Casual', 'Smart Casual', 'Formal', 'Ethnic', 'Streetwear'];

class Detection {
  final String name, subType, colorName, style;
  final Cat cat;
  final Color? color;
  final List<String> occasions;
  const Detection(this.name, this.cat, this.subType, this.colorName, this.color, this.occasions, this.style);
}

class GeminiLook {
  final Outfit outfit;
  final String occasion, reply;
  const GeminiLook(this.outfit, this.occasion, this.reply);
}

/// Strips ```json fences some models add even in JSON mode.
Map<String, dynamic> decodeJsonText(String t) {
  final s = t.trim().replaceFirst(RegExp(r'^```(json)?\s*'), '').replaceFirst(RegExp(r'\s*```$'), '');
  return jsonDecode(s) as Map<String, dynamic>;
}

Color? parseHex(Object? v) {
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch('${v ?? ''}'.trim());
  return m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// Validates a tagging answer; throws FormatException on anything unusable.
Detection parseDetection(Map<String, dynamic> j) {
  final cat = Cat.values.where((c) => c.name == '${j['category']}'.toLowerCase().trim()).firstOrNull;
  if (cat == null) throw FormatException('Unknown category ${j['category']}');
  String str(String k) => '${j[k] ?? ''}'.trim();
  final occ = [for (final o in (j['occasions'] as List? ?? [])) ...knownOccasions.where((k) => k.toLowerCase() == '$o'.toLowerCase().trim())];
  final style = knownStyles.where((s) => s.toLowerCase() == str('style').toLowerCase()).firstOrNull ?? 'Casual';
  return Detection(str('name'), cat, str('subType').toLowerCase(), str('colorName'), parseHex(j['colorHex']), occ, style);
}

/// Turns a stylist answer into an outfit made ONLY of the user's visible items, or throws.
GeminiLook parseLook(Map<String, dynamic> j, List<Item> wardrobe, Request r) {
  final byId = {for (final i in wardrobe.where((i) => !i.hidden && i.id != null)) i.id!: i};
  final ids = [for (final v in (j['itemIds'] as List? ?? [])) int.tryParse('$v')];
  if (ids.isEmpty || ids.any((id) => id == null || !byId.containsKey(id)) || ids.toSet().length != ids.length) {
    throw FormatException('Answer used items that are not in your wardrobe: $ids');
  }
  var items = [for (final id in ids) byId[id!]!];
  int n(Cat c) => items.where((i) => i.cat == c).length;
  if (n(Cat.top) != 1 || n(Cat.bottom) != 1 || n(Cat.shoes) != 1 || n(Cat.outer) > 1 || n(Cat.accessory) > 2) {
    throw const FormatException('Answer is not one top, one bottom and one pair of shoes');
  }
  if (r.temp > 26) items = items.where((i) => i.cat != Cat.outer).toList(); // too warm for a layer
  final occasion = knownOccasions.where((o) => o.toLowerCase() == '${j['occasion'] ?? ''}'.toLowerCase().trim()).firstOrNull ?? r.occasion;
  final why = '${j['why'] ?? ''}'.trim();
  final outfit = OutfitEngine().evaluate(items, Request(occasion, style: r.style, temp: r.temp, date: r.date), why: why.isEmpty ? null : why);
  final reply = '${j['reply'] ?? ''}'.trim();
  return GeminiLook(outfit, occasion, reply.isEmpty ? outfit.why : reply);
}

String wardrobeLines(List<Item> w, DateTime now) => [
      for (final i in w.where((i) => !i.hidden && i.id != null))
        '${i.id} | ${i.name} | ${i.cat.name} | ${i.subType.isEmpty ? '-' : i.subType} | ${i.colorName} | formality ${formalityOf(i)} | '
            '${i.styles.join('/')} | ${i.occasions.isEmpty ? '-' : i.occasions.join('/')} | worn ${i.timesWorn}x'
            '${i.lastWorn == null ? '' : ', last ${now.difference(i.lastWorn!).inDays} days ago'}',
    ].join('\n');

class Gemini {
  final String key;
  final http.Client _client;
  Gemini(this.key, [http.Client? client]) : _client = client ?? http.Client();

  Future<Map<String, dynamic>> _ask(List<Map<String, Object>> parts) async {
    final r = await _client.post(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$geminiModel:generateContent'),
      headers: {'x-goog-api-key': key, 'content-type': 'application/json'},
      body: jsonEncode({
        'contents': [{'role': 'user', 'parts': parts}],
        'generationConfig': {'responseMimeType': 'application/json', 'temperature': .6},
      }),
    ).timeout(const Duration(seconds: 40));
    if (r.statusCode != 200) {
      final msg = r.body.length > 160 ? r.body.substring(0, 160) : r.body;
      throw Exception('Gemini error ${r.statusCode}: $msg');
    }
    final parts0 = (jsonDecode(r.body)['candidates'] as List).first['content']['parts'] as List;
    return decodeJsonText(parts0.map((p) => p['text'] ?? '').join());
  }

  Future<Detection> detect(Uint8List jpeg) async => parseDetection(await _ask([
        {'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(jpeg)}},
        {'text': 'Tag the single clothing item in this photo for a men\'s wardrobe app. Reply with JSON only: '
            '{"name": short product name like "Olive Linen Shirt", "category": one of top|bottom|outer|shoes|accessory, '
            '"subType": e.g. shirt, t-shirt, polo, kurta, sweater, jeans, trousers, chinos, shorts, blazer, jacket, sneakers, loafers, formal shoes, watch, sunglasses, belt, '
            '"colorName": main colour in one or two plain words (e.g. Navy, Olive, Beige, Burgundy, Rust, Cream), "colorHex": "#RRGGBB" of that colour, '
            '"occasions": the suitable ones from ${jsonEncode(knownOccasions)}, "style": one of ${jsonEncode(knownStyles)}}'},
      ]));

  /// Outfit from the user's own wardrobe for the request; [question] is the chat message, if any.
  Future<GeminiLook> suggest(List<Item> wardrobe, Request r, Weather wx, {String? question, List<Set<int>> avoid = const []}) async {
    final now = DateTime.now();
    final j = await _ask([{'text': '''You are a personal stylist for Krishna, a man in Dehradun, India, with a warm wheatish skin tone (best colours: navy, burgundy/maroon, olive, rust, cream/beige, white, black).
Weather in Dehradun right now: ${wx.temp.round()}°C, ${wx.condition}; today's max ${wx.tempOn(now).round()}°C.
${question == null ? 'Occasion: ${r.occasion}. Preferred style: ${r.style.isEmpty ? 'any' : r.style}.' : 'Krishna asks: "$question". Work out the occasion from the question (default ${r.occasion}).'}

His wardrobe (id | name | category | type | colour | formality 1-5 | styles | occasions | wear history):
${wardrobeLines(wardrobe, now)}

Rules:
- Use ONLY ids from the list above. Never invent items.
- Exactly one top, one bottom, one pair of shoes. Add at most one outer layer (only if it is cooler than about 22°C or the occasion is formal; never above 26°C) and 0-2 accessories.
- Match the occasion's formality, keep colours harmonious (at most one bold colour), prefer items not worn in the last 3 days.
${avoid.isEmpty ? '' : '- Do not repeat these combinations: ${avoid.map((s) => s.toList()).toList()}.\n'}
Reply with JSON only: {"occasion": one of ${jsonEncode(knownOccasions)}, "itemIds": [ids], "why": "2 short sentences on why it works, mentioning the weather", "reply": "a warm 1-3 sentence answer to Krishna"}'''}]);
    return parseLook(j, wardrobe, r);
  }
}
