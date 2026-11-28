import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show Color;
import 'package:shared_preferences/shared_preferences.dart';
import '../data/demo.dart';
import '../engine/outfit_engine.dart';
import 'weather.dart';

/// Build-time config: flutter build apk --dart-define=GEMINI_API_KEY=... [--dart-define=GEMINI_MODEL=...]
const geminiEnvKey = String.fromEnvironment('GEMINI_API_KEY');
const geminiModelOverride = String.fromEnvironment('GEMINI_MODEL');
/// Steady free-tier models first; newer ones can be rationed for free keys. Anything else the key can use comes after.
const preferredModels = ['gemini-2.5-flash', 'gemini-2.5-flash-lite', 'gemini-3.6-flash', 'gemini-3.5-flash-lite', 'gemini-3.7-flash', 'gemini-3.8-flash'];
const _base = 'https://generativelanguage.googleapis.com/v1beta/models';

/// Order to try models in: build override, last model that worked, preferred list, other text "flash" models.
/// [available] comes from the key's model list; when that list could not be fetched it is empty and nothing is filtered.
List<String> orderModels(List<String> available, {String? lastGood}) {
  final out = <String>[];
  void add(String? m, {bool force = false}) {
    if (m != null && m.isNotEmpty && !out.contains(m) && (force || available.isEmpty || available.contains(m))) out.add(m);
  }
  add(geminiModelOverride, force: true);
  add(lastGood);
  for (final m in preferredModels) { add(m); }
  for (final m in available) {
    if (m.contains('flash') && !RegExp('preview|exp|image|tts|audio|live|embed').hasMatch(m)) add(m);
  }
  return out;
}

/// Errors worth trying the next model for (quota, paid-only, missing model, overload); a bad key is not.
bool retryableGeminiError(int code, String body) {
  if (body.contains('API_KEY_INVALID') || body.contains('API key not valid') || body.contains('SERVICE_DISABLED')) return false;
  return code == 404 || code == 429 || code == 403 || code >= 500 || (code == 400 && RegExp('not found|not supported|unsupported', caseSensitive: false).hasMatch(body));
}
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
  final Outfit? outfit; // null = a chat reply that needs no outfit (greeting, general question)
  final String occasion, reply;
  const GeminiLook(this.outfit, this.occasion, this.reply);
}

/// Readable reason for a failed call, shown to the user.
class GeminiException implements Exception {
  final String message;
  const GeminiException(this.message);
  @override
  String toString() => message;
}

String explainGeminiError(int code, String body, [String model = '']) {
  if (body.contains('API_KEY_INVALID') || body.contains('API key not valid')) return 'Gemini: the API key is not valid';
  if (body.contains('SERVICE_DISABLED')) return 'Gemini: the Generative Language API is not enabled for this key';
  return switch (code) {
    404 => 'Gemini: model "$model" not found for this key',
    429 => 'Gemini: free quota used up or too many requests, try again later',
    403 => 'Gemini: this key is not allowed to use the Gemini API',
    _ => 'Gemini error $code',
  };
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
GeminiLook parseLook(Map<String, dynamic> j, List<Item> wardrobe, Request r, {bool allowTextOnly = false}) {
  final byId = {for (final i in wardrobe.where((i) => !i.hidden && i.id != null)) i.id!: i};
  final ids = [for (final v in (j['itemIds'] as List? ?? [])) int.tryParse('$v')];
  final text = '${j['reply'] ?? ''}'.trim();
  if (ids.isEmpty && allowTextOnly && text.isNotEmpty) return GeminiLook(null, r.occasion, text);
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

  static String? lastGood; // remembered for the app session and in prefs
  String? modelInUse;
  List<String>? _models;

  Future<List<String>> _candidates() async {
    if (_models != null) return _models!;
    var available = <String>[];
    try {
      final r = await _client.get(Uri.parse('$_base?pageSize=200'), headers: {'x-goog-api-key': key}).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        available = [
          for (final m in (jsonDecode(r.body)['models'] as List? ?? []))
            if ((m['supportedGenerationMethods'] as List? ?? []).contains('generateContent')) '${m['name']}'.replaceFirst('models/', ''),
        ];
      }
    } catch (_) {/* fall back to the preferred list */}
    String? saved;
    try { saved = (await SharedPreferences.getInstance()).getString('gemini_model_ok'); } catch (_) {}
    return _models = orderModels(available, lastGood: lastGood ?? saved);
  }

  Future<Map<String, dynamic>> _ask(List<Map<String, Object>> parts) async {
    final tried = <String>[];
    GeminiException? last;
    for (final m in (await _candidates()).take(6)) {
      final r = await _client.post(
        Uri.parse('$_base/$m:generateContent'),
        headers: {'x-goog-api-key': key, 'content-type': 'application/json'},
        body: jsonEncode({
          'contents': [{'role': 'user', 'parts': parts}],
          'generationConfig': {'responseMimeType': 'application/json', 'temperature': .6},
        }),
      ).timeout(const Duration(seconds: 40), onTimeout: () => throw const GeminiException('Gemini took too long to answer (check internet)'));
      if (r.statusCode == 200) {
        if (modelInUse != m) {
          lastGood = modelInUse = m;
          try { await (await SharedPreferences.getInstance()).setString('gemini_model_ok', m); } catch (_) {}
        }
        final parts0 = (jsonDecode(r.body)['candidates'] as List).first['content']['parts'] as List;
        return decodeJsonText(parts0.map((p) => p['text'] ?? '').join());
      }
      final e = GeminiException(explainGeminiError(r.statusCode, r.body, m));
      if (!retryableGeminiError(r.statusCode, r.body)) throw e;
      tried.add(m);
      last = e;
    }
    throw GeminiException('${last?.message ?? 'Gemini: no usable model for this key'} (tried ${tried.join(', ')})');
  }

  Future<Detection> detect(Uint8List jpeg) async => parseDetection(await _ask([
        {'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(jpeg)}},
        {'text': 'Tag the single clothing item in this photo for a men\'s wardrobe app. Reply with JSON only: '
            '{"name": short product name like "Olive Linen Shirt", "category": one of top|bottom|outer|shoes|accessory, '
            '"subType": e.g. shirt, t-shirt, polo, kurta, sweater, jeans, trousers, chinos, shorts, blazer, jacket, sneakers, loafers, formal shoes, watch, sunglasses, belt, '
            '"colorName": main colour in one or two plain words (e.g. Navy, Olive, Beige, Burgundy, Rust, Cream), "colorHex": "#RRGGBB" of that colour, '
            '"occasions": the suitable ones from ${jsonEncode(knownOccasions)}, "style": one of ${jsonEncode(knownStyles)}}'},
      ]));

  /// Tiny request used by Settings → Test Gemini.
  Future<void> ping() async => await _ask([{'text': 'Reply with JSON only: {"ok": true}'}]);

  /// Outfit from the user's own wardrobe for the request; [question] is the chat message, if any
  /// (then a text-only reply is allowed for greetings and general questions).
  Future<GeminiLook> suggest(List<Item> wardrobe, Request r, Weather wx, {String? question, List<String> history = const [], List<Set<int>> avoid = const []}) async {
    final now = DateTime.now();
    final j = await _ask([{'text': '''You are a personal stylist for Krishna, a man in Dehradun, India, with a warm wheatish skin tone (best colours: navy, burgundy/maroon, olive, rust, cream/beige, white, black).
Weather in Dehradun right now: ${wx.temp.round()}°C, ${wx.condition}; today's max ${wx.tempOn(now).round()}°C.
${question == null ? 'Occasion: ${r.occasion}. Preferred style: ${r.style.isEmpty ? 'any' : r.style}.' : '''${history.isEmpty ? '' : 'Recent chat:\n${history.join('\n')}\n'}Krishna's new message: "$question".
Talk like a friendly stylist, in the same language he uses (English or Hinglish).
- Greeting, small talk, or a question that needs no outfit: reply warmly and return "itemIds": [].
- He rejects or wants to change the last outfit ("ye pasand nahi", "dusra", "something else", "more formal", "no jeans"): give a DIFFERENT combination that follows his feedback — swap what he disliked, keep what he said he liked. Never repeat an outfit from the recent chat unless he asks for it.
- Otherwise work out the occasion (default ${r.occasion}) and build an outfit.'''}

His wardrobe (id | name | category | type | colour | formality 1-5 | styles | occasions | wear history):
${wardrobeLines(wardrobe, now)}

Rules:
- Use ONLY ids from the list above. Never invent items.
- Exactly one top, one bottom, one pair of shoes. Add at most one outer layer (only if it is cooler than about 22°C or the occasion is formal; never above 26°C) and 0-2 accessories.
- Match the occasion's formality, keep colours harmonious (at most one bold colour), prefer items not worn in the last 3 days.
${avoid.isEmpty ? '' : '- Do not repeat these combinations: ${avoid.map((s) => s.toList()).toList()}.\n'}
Reply with JSON only: {"occasion": one of ${jsonEncode(knownOccasions)}, "itemIds": [ids], "why": "2 short sentences on why it works, mentioning the weather", "reply": "a warm 1-3 sentence answer to Krishna"}'''}]);
    return parseLook(j, wardrobe, r, allowTextOnly: question != null);
  }
}
