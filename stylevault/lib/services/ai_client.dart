import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' show Color;
import '../backend/backend.dart';
import '../backend/profile.dart';
import '../data/models.dart';
import '../engine/outfit_engine.dart';
import 'weather.dart';

const knownOccasions = ['Office', 'Wedding', 'Party', 'Birthday', 'Date', 'College', 'Festival', 'Travel', 'Casual Outing'];
const knownStyles = ['Casual', 'Smart Casual', 'Formal', 'Ethnic', 'Streetwear'];

class Detection {
  final String name, subType, colorName, style;
  final Cat cat;
  final Color? color;
  final List<String> occasions;
  const Detection(this.name, this.cat, this.subType, this.colorName, this.color, this.occasions, this.style);
}

class AiLook {
  final Outfit? outfit; // null = a chat reply that needs no outfit (greeting, general question)
  final String occasion, reply;
  const AiLook(this.outfit, this.occasion, this.reply);
}

Color? parseHex(Object? v) {
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch('${v ?? ''}'.trim());
  return m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// Validates a photo-tagging answer; throws FormatException on anything unusable.
Detection parseDetection(Map<String, dynamic> j) {
  final cat = Cat.values.where((c) => c.name == '${j['category']}'.toLowerCase().trim()).firstOrNull;
  if (cat == null) throw FormatException('Unknown category ${j['category']}');
  String str(String k) => '${j[k] ?? ''}'.trim();
  final occ = [for (final o in (j['occasions'] as List? ?? [])) ...knownOccasions.where((k) => k.toLowerCase() == '$o'.toLowerCase().trim())];
  final style = knownStyles.where((s) => s.toLowerCase() == str('style').toLowerCase()).firstOrNull ?? 'Casual';
  return Detection(str('name'), cat, str('subType').toLowerCase(), str('colorName'), parseHex(j['colorHex']), occ, style);
}

/// Turns a stylist answer into an outfit made ONLY of the user's visible items, or throws.
/// An outfit is top + bottom, or ONE one-piece (dress / ethnic set), plus exactly one pair of shoes.
AiLook parseLook(Map<String, dynamic> j, List<Item> wardrobe, Request r, {bool allowTextOnly = false}) {
  final byId = {for (final i in wardrobe.where((i) => !i.hidden && i.id != null)) i.id!: i};
  final ids = [for (final v in (j['itemIds'] as List? ?? [])) '$v'];
  final text = '${j['reply'] ?? ''}'.trim();
  if (ids.isEmpty && allowTextOnly && text.isNotEmpty) return AiLook(null, r.occasion, text);
  if (ids.isEmpty || ids.any((id) => !byId.containsKey(id)) || ids.toSet().length != ids.length) {
    throw FormatException('Answer used items that are not in your wardrobe: $ids');
  }
  var items = [for (final id in ids) byId[id]!];
  int n(Cat c) => items.where((i) => i.cat == c).length;
  final onePieces = n(Cat.dress) + n(Cat.ethnic);
  final hasBase = onePieces == 1 ? n(Cat.top) == 0 && n(Cat.bottom) == 0 : onePieces == 0 && n(Cat.top) == 1 && n(Cat.bottom) == 1;
  if (!hasBase || n(Cat.shoes) != 1 || n(Cat.outer) > 1 || n(Cat.accessory) > 2 || n(Cat.jewellery) > 3) {
    throw const FormatException('Answer is not a top + bottom (or one dress / ethnic set) with one pair of shoes');
  }
  if (r.temp > 26) items = items.where((i) => i.cat != Cat.outer).toList(); // too warm for a layer
  final occasion = knownOccasions.where((o) => o.toLowerCase() == '${j['occasion'] ?? ''}'.toLowerCase().trim()).firstOrNull ?? r.occasion;
  final why = '${j['why'] ?? ''}'.trim();
  final outfit = OutfitEngine().evaluate(items, Request(occasion, style: r.style, temp: r.temp, date: r.date), why: why.isEmpty ? null : why);
  return AiLook(outfit, occasion, text.isEmpty ? outfit.why : text);
}

/// Talks to the server-side `gemini-proxy` function (the Gemini key lives only there). Builds compact requests
/// with short ids ("1", "2", …) so the model never has to handle long uuids, then maps the answer back.
class AiClient {
  final Backend backend;
  const AiClient(this.backend);

  Future<Detection> detect(Uint8List jpeg, {String gender = 'other'}) async {
    final r = await backend.callAi({'action': 'tag_photo', 'image': base64Encode(jpeg), 'mimeType': 'image/jpeg', 'profile': {'gender': gender}});
    return parseDetection(Map<String, dynamic>.from(r['data'] as Map));
  }

  /// [wardrobe] is the user's real wardrobe; the answer is validated against it. [question] set = chat mode.
  Future<AiLook> suggest(List<Item> wardrobe, Request r, Weather wx, UserProfile profile,
      {String? question, List<String> history = const [], List<Set<String>> avoid = const [], String event = '', String tone = ''}) async {
    final now = DateTime.now();
    final usable = [for (final i in wardrobe) if (!i.hidden && i.id != null) i];
    final shortToReal = <String, String>{}, realToShort = <String, String>{};
    final entries = <Map<String, Object?>>[];
    for (var k = 0; k < usable.length; k++) {
      final i = usable[k], s = '${k + 1}';
      shortToReal[s] = i.id!;
      realToShort[i.id!] = s;
      entries.add({
        'id': s, 'name': i.name, 'category': i.cat.name, 'type': i.subType, 'colour': i.colorName, 'formality': formalityOf(i),
        'styles': i.styles, 'occasions': i.occasions, 'timesWorn': i.timesWorn,
        'lastWornDaysAgo': i.lastWorn == null ? null : now.difference(i.lastWorn!).inDays,
      });
    }
    final res = await backend.callAi({
      'action': question == null ? 'todays_look' : 'stylist_chat',
      'wardrobe': entries,
      'profile': {'name': profile.displayName, 'gender': profile.gender, 'city': profile.city, 'styleIdentity': profile.styleIdentity, 'fit': profile.fitPreference},
      'weather': {'temp': wx.temp, 'condition': wx.condition, 'todayMax': wx.tempOn(now)},
      'occasion': r.occasion, 'style': r.style,
      'avoid': [for (final a in avoid) [for (final id in a) ?realToShort[id]]],
      'message': ?question,
      if (event.isNotEmpty) 'event': event,
      if (tone.isNotEmpty) 'tone': tone,
      if (question != null) 'history': history,
    });
    final data = Map<String, dynamic>.from(res['data'] as Map);
    data['itemIds'] = [for (final v in (data['itemIds'] as List? ?? [])) shortToReal['$v'] ?? '?$v']; // unknown short id -> rejected below
    return parseLook(data, wardrobe, r, allowTextOnly: question != null);
  }
}
