import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' show Color;
import '../backend/backend.dart';
import '../backend/profile.dart';
import '../backend/retail.dart' show jewelleryTones;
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
  final Outfit outfit;
  final String occasion, reply;
  const AiLook(this.outfit, this.occasion, this.reply);
}

/// Something worth buying that the closet lacks, e.g. "Golden Block Heels".
class ShopRec {
  final String title, reason, query;
  final String category; // Look Builder slot: top | bottom | footwear | jewellery | bag | other
  final String color; // one colour word for the reference drawing, or ''
  const ShopRec(this.title, this.reason, this.query, {this.category = 'other', this.color = ''});
}

/// The stylist chat answer: advice, matching closet pieces, jewellery hints and things to buy. Any part may be empty.
class ChatAnswer {
  final String reply;
  final List<Item> closet;
  final List<String> tags;
  final String tone; // 'yellow' | 'rose' | 'antique' | '' (key of [jewelleryTones])
  final String anchorSlot; // what the attached photo shows (same slot names as [ShopRec.category]) or ''
  final List<ShopRec> recs;
  const ChatAnswer(this.reply, {this.closet = const [], this.tags = const [], this.tone = '', this.anchorSlot = '', this.recs = const []});
}

/// Reads a `stylist_chat` answer. Unknown closet ids are dropped (the closet may be empty); never throws on missing parts.
ChatAnswer parseChat(Map<String, dynamic> j, Map<String, Item> byShortId) {
  String s(Object? v) => '${v ?? ''}'.trim();
  final ids = {for (final v in (j['matched_closet_ids'] as List? ?? const [])) s(v)};
  final label = s(j['recommended_tone']).toLowerCase();
  return ChatAnswer(
    s(j['reply_text']),
    closet: [for (final id in ids) ?byShortId[id]],
    tags: [for (final t in (j['jewellery_style_tags'] as List? ?? const [])) if (s(t).isNotEmpty) s(t)],
    tone: jewelleryTones.entries.where((e) => e.value.toLowerCase() == label).firstOrNull?.key ?? '',
    anchorSlot: s(j['anchor_slot']).toLowerCase(),
    recs: [
      for (final x in (j['shopping_recommendations'] as List? ?? const []))
        if (x is Map && s(x['item_title']).isNotEmpty && s(x['search_query']).isNotEmpty)
          ShopRec(s(x['item_title']), s(x['reason']), s(x['search_query']), category: s(x['category']).isEmpty ? 'other' : s(x['category']).toLowerCase(), color: s(x['color'])),
    ],
  );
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
/// An outfit is top + bottom, or ONE one-piece (dress / ethnic set), plus at most one pair of shoes.
AiLook parseLook(Map<String, dynamic> j, List<Item> wardrobe, Request r) {
  final byId = {for (final i in wardrobe.where((i) => !i.hidden && i.id != null)) i.id!: i};
  final ids = [for (final v in (j['itemIds'] as List? ?? [])) '$v'];
  final text = '${j['reply'] ?? ''}'.trim();
  if (ids.isEmpty || ids.any((id) => !byId.containsKey(id)) || ids.toSet().length != ids.length) {
    throw FormatException('Answer used items that are not in your wardrobe: $ids');
  }
  var items = [for (final id in ids) byId[id]!];
  int n(Cat c) => items.where((i) => i.cat == c).length;
  final onePieces = n(Cat.dress) + n(Cat.ethnic);
  final hasBase = onePieces == 1 ? n(Cat.top) == 0 && n(Cat.bottom) == 0 : onePieces == 0 && n(Cat.top) == 1 && n(Cat.bottom) == 1;
  if (!hasBase || n(Cat.shoes) > 1 || n(Cat.outer) > 1 || n(Cat.accessory) > 2 || n(Cat.jewellery) > 3) {
    throw const FormatException('Answer is not a top + bottom (or one dress / ethnic set) with at most one pair of shoes');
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

  /// Short ids ("1", "2", …) for the usable (visible) items, and the lookup back to the real items.
  (List<Map<String, Object?>>, Map<String, Item>) _entries(List<Item> wardrobe) {
    final now = DateTime.now(), entries = <Map<String, Object?>>[], byShort = <String, Item>{};
    for (final i in wardrobe.where((i) => !i.hidden && i.id != null)) {
      final s = '${byShort.length + 1}';
      byShort[s] = i;
      entries.add({
        'id': s, 'name': i.name, 'category': i.cat.name, 'type': i.subType, 'colour': i.colorName, 'formality': formalityOf(i),
        'styles': i.styles, 'occasions': i.occasions, 'timesWorn': i.timesWorn,
        'lastWornDaysAgo': i.lastWorn == null ? null : now.difference(i.lastWorn!).inDays,
      });
    }
    return (entries, byShort);
  }

  Map<String, Object?> _context(UserProfile profile, Weather wx, Request r) => {
        'profile': {'name': profile.displayName, 'gender': profile.gender, 'city': profile.city, 'styleIdentity': profile.styleIdentity, 'fit': profile.fitPreference},
        'weather': {'temp': wx.temp, 'condition': wx.condition, 'todayMax': wx.tempOn(DateTime.now())},
        'occasion': r.occasion, 'style': r.style,
      };

  /// "Today's look": [wardrobe] is the user's real wardrobe and the answer is validated against it.
  Future<AiLook> suggest(List<Item> wardrobe, Request r, Weather wx, UserProfile profile, {List<Set<String>> avoid = const []}) async {
    final (entries, byShort) = _entries(wardrobe);
    final realToShort = {for (final e in byShort.entries) e.value.id!: e.key};
    final res = await backend.callAi({
      'action': 'todays_look', 'wardrobe': entries, ..._context(profile, wx, r),
      'avoid': [for (final a in avoid) [for (final id in a) ?realToShort[id]]],
    });
    final data = Map<String, dynamic>.from(res['data'] as Map);
    data['itemIds'] = [for (final v in (data['itemIds'] as List? ?? [])) byShort['$v']?.id ?? '?$v']; // unknown short id -> rejected below
    return parseLook(data, wardrobe, r);
  }

  /// The conversational stylist. Works with an empty closet; [image] is an optional "anchor" garment photo (JPEG).
  Future<ChatAnswer> chat(List<Item> wardrobe, Request r, Weather wx, UserProfile profile,
      {required String message, List<String> history = const [], Uint8List? image, String tone = ''}) async {
    final (entries, byShort) = _entries(wardrobe);
    final res = await backend.callAi({
      'action': 'stylist_chat', 'wardrobe': entries, ..._context(profile, wx, r), 'message': message, 'history': history,
      if (image != null) ...{'image': base64Encode(image), 'mimeType': 'image/jpeg'},
      if (tone.isNotEmpty) 'tone': tone,
    });
    return parseChat(Map<String, dynamic>.from(res['data'] as Map), byShort);
  }
}
