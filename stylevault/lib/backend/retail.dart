import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// The two shops (also the only brands the database accepts for catalogue pieces).
const shopBrands = ['Shri Radha Krishna Jewellers', 'Neeraj Jewellers'];
const jewelleryTones = {'yellow': '22K Yellow 1-Gram Gold', 'rose': 'Rose Gold', 'antique': 'Antique'};
const jewelleryKinds = ['necklace', 'chain', 'pendant', 'earrings', 'bangles', 'bracelet', 'kada', 'ring', 'mangalsutra', 'maang tikka', 'set', 'other'];
/// Who a piece is made for (`for_gender`): shown next to the owner's choice and used to match the customer.
const jewelleryFor = {'all': 'Everyone', 'men': 'Men', 'women': 'Women'};

/// One piece in the shop catalogue (`shop_jewellery`).
class ShopPiece {
  final String id, title, category, brand, tone, imagePath, forGender;
  final int? priceMin, priceMax;
  final List<String> occasions;
  final bool exchangeBadge, isActive, isFeatured;
  final DateTime? createdAt;
  const ShopPiece({required this.id, required this.title, this.category = 'set', this.brand = 'Shri Radha Krishna Jewellers',
      this.tone = 'yellow', this.imagePath = '', this.priceMin, this.priceMax, this.occasions = const [], this.exchangeBadge = false, this.isActive = true, this.forGender = 'all', this.isFeatured = false, this.createdAt});

  factory ShopPiece.fromRow(Map<String, dynamic> r) => ShopPiece(
        id: '${r['id']}', title: '${r['title'] ?? ''}', category: '${r['category'] ?? 'set'}', brand: '${r['brand'] ?? ''}',
        tone: '${r['tone'] ?? 'yellow'}', imagePath: '${r['image_path'] ?? ''}',
        priceMin: (r['price_min'] as num?)?.toInt(), priceMax: (r['price_max'] as num?)?.toInt(),
        occasions: [for (final o in (r['occasions'] as List? ?? const [])) '$o'],
        exchangeBadge: r['exchange_badge'] == true, isActive: r['is_active'] != false, forGender: '${r['for_gender'] ?? 'all'}',
        isFeatured: r['is_featured'] == true, createdAt: DateTime.tryParse('${r['created_at'] ?? ''}'),
      );

  Map<String, dynamic> toRow() => {
        'id': id, 'title': title, 'category': category, 'brand': brand, 'tone': tone, 'image_path': imagePath,
        'price_min': priceMin, 'price_max': priceMax, 'occasions': occasions, 'exchange_badge': exchangeBadge, 'is_active': isActive, 'for_gender': forGender, 'is_featured': isFeatured,
      };

  String get price => switch ((priceMin, priceMax)) {
        (null, null) => '',
        (final a?, null) => '₹$a+',
        (null, final b?) => 'up to ₹$b',
        (final a?, final b?) => a == b ? '₹$a' : '₹$a – ₹$b',
      };
}

/// A hand-picked affiliate product (`curated_affiliate_links`).
class AffLink {
  final String id, category, keyword, store, title, url, imagePath;
  final bool isActive;
  const AffLink({this.id = '', this.category = '', this.keyword = '', this.store = '', required this.title, required this.url, this.imagePath = '', this.isActive = true});
  factory AffLink.fromRow(Map<String, dynamic> r) => AffLink(
      id: '${r['id'] ?? ''}', category: '${r['category'] ?? ''}', keyword: '${r['keyword'] ?? ''}', store: '${r['store'] ?? ''}', title: '${r['title'] ?? ''}',
      url: '${r['url'] ?? ''}', imagePath: '${r['image_path'] ?? ''}', isActive: r['is_active'] != false);
  Map<String, dynamic> toRow() => {'id': id, 'category': category, 'keyword': keyword.trim(), 'store': store.trim(), 'title': title.trim(), 'url': url.trim(), 'image_path': imagePath, 'is_active': isActive};
}

/// A 24-hour hold, with who made it (owner view).
class Lead {
  final String id, status, itemTitle, name, phone;
  final DateTime createdAt, expiresAt;
  const Lead({required this.id, required this.status, required this.itemTitle, required this.name, required this.phone, required this.createdAt, required this.expiresAt});
}

/// An owner-uploaded reference photo shown next to a shopping idea whose name contains [keyword].
class StyleRef {
  final String id, keyword, category, imagePath;
  const StyleRef({required this.id, required this.keyword, this.category = 'other', required this.imagePath});
  factory StyleRef.fromRow(Map<String, dynamic> r) =>
      StyleRef(id: '${r['id']}', keyword: '${r['keyword']}', category: '${r['category'] ?? 'other'}', imagePath: '${r['image_path']}');
}

/// The photo for a shopping idea: the longest keyword found in its text wins; a photo made for another slot is skipped.
StyleRef? refFor(List<StyleRef> refs, String category, String text) {
  final t = text.toLowerCase();
  StyleRef? best;
  for (final r in refs) {
    final k = r.keyword.trim().toLowerCase();
    if (k.isEmpty || !t.contains(k)) continue;
    if (r.category != 'other' && category != 'other' && r.category != category) continue;
    if (best == null || k.length > best.keyword.trim().length) best = r;
  }
  return best;
}

/// Everything the shop side of the app needs from Supabase. Faked in tests.
abstract class RetailApi {
  Future<Map<String, dynamic>> config();
  Future<List<ShopPiece>> jewellery();
  Future<List<AffLink>> affiliateLinks();
  Future<void> hold(String jewelleryId);
  /// {ok, error?, active_until, referral_applied}
  Future<Map<String, dynamic>> redeem(String code, String referral);
  String imageUrl(String path);
  // shop owner only (the database refuses everyone else)
  Future<String> createCode();
  Future<List<Map<String, dynamic>>> codes();
  Future<void> saveJewellery(ShopPiece p, Uint8List? photo);
  Future<List<Lead>> leads();
  Future<void> setLeadStatus(String id, String status);
  Future<List<AffLink>> allAffiliateLinks();
  Future<void> saveAffiliateLink(AffLink l, Uint8List? photo);
  Future<void> deleteAffiliateLink(AffLink l);
  Future<List<StyleRef>> styleRefs();
  Future<void> addStyleRef(String keyword, String category, Uint8List photo);
  Future<void> deleteStyleRef(StyleRef r);
}

class SupabaseRetail implements RetailApi {
  SupabaseClient get _c => Supabase.instance.client;

  @override
  Future<Map<String, dynamic>> config() async =>
      {for (final r in await _c.from('app_config').select('key, value')) '${r['key']}': r['value']};
  @override
  Future<List<ShopPiece>> jewellery() async =>
      [for (final r in await _c.from('shop_jewellery').select().order('created_at', ascending: false)) ShopPiece.fromRow(r)];
  @override
  Future<List<AffLink>> affiliateLinks() async =>
      [for (final r in await _c.from('curated_affiliate_links').select().eq('is_active', true).order('sort')) AffLink.fromRow(r)];
  @override
  Future<void> hold(String jewelleryId) async { await _c.from('shop_reservations').insert({'jewellery_id': jewelleryId}); }
  @override
  Future<Map<String, dynamic>> redeem(String code, String referral) async =>
      Map<String, dynamic>.from(await _c.rpc('redeem_unlock_code', params: {'p_code': code.trim(), 'p_referral': referral.trim()}) as Map);
  @override
  String imageUrl(String path) => path.isEmpty ? '' : _c.storage.from('shop').getPublicUrl(path);

  @override
  Future<String> createCode() async => '${await _c.rpc('owner_create_unlock_code')}';
  @override
  Future<List<Map<String, dynamic>>> codes() async => await _c.from('unlock_codes').select().order('created_at', ascending: false).limit(50);
  @override
  Future<void> saveJewellery(ShopPiece p, Uint8List? photo) async {
    var row = p.toRow();
    if (photo != null) {
      final path = '${const Uuid().v4()}.jpg';
      await _c.storage.from('shop').uploadBinary(path, photo, fileOptions: const FileOptions(contentType: 'image/jpeg'));
      if (p.imagePath.isNotEmpty) await _c.storage.from('shop').remove([p.imagePath]).catchError((_) => <FileObject>[]);
      row = {...row, 'image_path': path};
    }
    await _c.from('shop_jewellery').upsert({...row, 'updated_at': DateTime.now().toUtc().toIso8601String()});
  }

  @override
  Future<List<Lead>> leads() async {
    final rows = await _c.from('shop_reservations').select('*, shop_jewellery(title)').order('created_at', ascending: false).limit(200);
    final ids = {for (final r in rows) '${r['user_id']}'}.toList();
    final people = ids.isEmpty ? <Map<String, dynamic>>[] : await _c.from('profiles').select('id, display_name, phone').inFilter('id', ids);
    final byId = {for (final p in people) '${p['id']}': p};
    return [
      for (final r in rows)
        Lead(
          id: '${r['id']}', status: '${r['status']}', itemTitle: '${(r['shop_jewellery'] as Map?)?['title'] ?? 'Removed item'}',
          name: '${byId['${r['user_id']}']?['display_name'] ?? ''}', phone: '${byId['${r['user_id']}']?['phone'] ?? ''}',
          createdAt: DateTime.parse('${r['created_at']}'), expiresAt: DateTime.parse('${r['expires_at']}'),
        ),
    ];
  }

  @override
  Future<void> setLeadStatus(String id, String status) async { await _c.from('shop_reservations').update({'status': status}).eq('id', id); }

  @override
  Future<List<AffLink>> allAffiliateLinks() async => [for (final r in await _c.from('curated_affiliate_links').select().order('sort').order('title')) AffLink.fromRow(r)];
  @override
  Future<void> saveAffiliateLink(AffLink l, Uint8List? photo) async {
    var row = l.toRow();
    if (photo != null) {
      final path = 'ref/${const Uuid().v4()}.jpg';
      await _c.storage.from('shop').uploadBinary(path, photo, fileOptions: const FileOptions(contentType: 'image/jpeg'));
      if (l.imagePath.isNotEmpty) await _c.storage.from('shop').remove([l.imagePath]).catchError((_) => <FileObject>[]);
      row = {...row, 'image_path': path};
    }
    await _c.from('curated_affiliate_links').upsert(row);
  }
  @override
  Future<void> deleteAffiliateLink(AffLink l) async {
    await _c.from('curated_affiliate_links').delete().eq('id', l.id);
    if (l.imagePath.isNotEmpty) await _c.storage.from('shop').remove([l.imagePath]).catchError((_) => <FileObject>[]);
  }
  @override
  Future<List<StyleRef>> styleRefs() async => [for (final r in await _c.from('style_refs').select().order('created_at', ascending: false)) StyleRef.fromRow(r)];
  @override
  Future<void> addStyleRef(String keyword, String category, Uint8List photo) async {
    final path = 'ref/${const Uuid().v4()}.jpg';
    await _c.storage.from('shop').uploadBinary(path, photo, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    await _c.from('style_refs').insert({'keyword': keyword.trim(), 'category': category, 'image_path': path});
  }
  @override
  Future<void> deleteStyleRef(StyleRef r) async {
    await _c.from('style_refs').delete().eq('id', r.id);
    await _c.storage.from('shop').remove([r.imagePath]).catchError((_) => <FileObject>[]);
  }
}

final retailProvider = Provider<RetailApi>((_) => SupabaseRetail());

/// `app_config` (version check, review link, affiliate templates, festivals, shop contacts). Cached for offline use.
final appConfigProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  try {
    final c = await ref.read(retailProvider).config().timeout(const Duration(seconds: 10));
    await prefs.setString('app_config', jsonEncode(c));
    return c;
  } catch (_) {
    final s = prefs.getString('app_config');
    return s == null ? {} : Map<String, dynamic>.from(jsonDecode(s) as Map);
  }
});

final shopJewelleryProvider = FutureProvider.autoDispose<List<ShopPiece>>((ref) => ref.read(retailProvider).jewellery());
/// Reference photos; a failure just means the stylist falls back to drawn art.
final styleRefsProvider = FutureProvider.autoDispose<List<StyleRef>>((ref) async {
  try { return await ref.read(retailProvider).styleRefs(); } catch (_) { return const []; }
});
final affiliateLinksProvider = FutureProvider.autoDispose<List<AffLink>>((ref) => ref.read(retailProvider).affiliateLinks());

// ───────────────────────── small pure helpers (unit-tested) ─────────────────────────
enum ShopSort {
  recent('Recently Arrived'), priceLow('Price: Low to High'), priceHigh('Price: High to Low'), featured('Popular / Featured');
  final String label;
  const ShopSort(this.label);
}

/// Price filter chips: (label, min, max) in rupees; null = open-ended.
const priceRanges = <(String, int?, int?)>[('Any price', null, null), ('Under ₹500', null, 499), ('₹500 – ₹1000', 500, 1000), ('₹1000 – ₹2500', 1000, 2500), ('₹2500+', 2500, null)];

/// Added in the last 14 days.
bool isNewPiece(ShopPiece p, DateTime now) => p.createdAt != null && now.difference(p.createdAt!).inDays < 14;

/// The Shop tab: active pieces after the chosen filters, in the chosen order. Pieces with no price go last when sorting by price.
List<ShopPiece> shopFilter(List<ShopPiece> all, {String forGender = 'all', String category = '', String brand = '', String tone = '',
    (int?, int?) price = (null, null), String query = '', ShopSort sort = ShopSort.recent, Set<String>? onlyIds}) {
  final q = query.trim().toLowerCase();
  final (lo, hi) = price;
  final out = all.where((p) {
    if (!p.isActive) return false;
    if (forGender != 'all' && p.forGender != 'all' && p.forGender != forGender) return false;
    if (category.isNotEmpty && p.category != category) return false;
    if (brand.isNotEmpty && p.brand != brand) return false;
    if (tone.isNotEmpty && p.tone != tone) return false;
    if (lo != null || hi != null) {
      final v = p.priceMin ?? p.priceMax;
      if (v == null || (lo != null && v < lo) || (hi != null && v > hi)) return false;
    }
    if (q.isNotEmpty && !'${p.title} ${p.category} ${p.brand}'.toLowerCase().contains(q)) return false;
    return onlyIds == null || onlyIds.contains(p.id);
  }).toList();
  int newest(ShopPiece a, ShopPiece b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000));
  int byPrice(ShopPiece a, ShopPiece b, int Function(ShopPiece) v, bool asc) {
    final x = a.priceMin ?? a.priceMax, y = b.priceMin ?? b.priceMax;
    if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
    return asc ? v(a).compareTo(v(b)) : v(b).compareTo(v(a));
  }
  out.sort(switch (sort) {
    ShopSort.recent => newest,
    ShopSort.priceLow => (a, b) => byPrice(a, b, (p) => p.priceMin ?? p.priceMax!, true),
    ShopSort.priceHigh => (a, b) => byPrice(a, b, (p) => p.priceMax ?? p.priceMin!, false),
    ShopSort.featured => (a, b) => a.isFeatured == b.isFeatured ? newest(a, b) : (a.isFeatured ? -1 : 1),
  });
  return out;
}

/// Showroom pieces that suit this look: active, the chosen metal tone first, then ones made for the occasion.
/// [gender] ('men' / 'women') drops pieces made for the other one and puts ones made for this customer first.
List<ShopPiece> showroomMatches(List<ShopPiece> all, {String occasion = '', String tone = '', List<String> tags = const [], String gender = ''}) {
  final active = all.where((p) => p.isActive && (p.forGender == 'all' || gender != 'men' && gender != 'women' || p.forGender == gender)).toList();
  bool tagged(ShopPiece p) => tags.any((t) => t.length > 2 && '${p.title} ${p.category}'.toLowerCase().contains(t.toLowerCase()));
  int score(ShopPiece p) => (gender.isNotEmpty && p.forGender == gender ? 4 : 0) + (tagged(p) ? 3 : 0) + (tone.isNotEmpty && p.tone == tone ? 2 : 0) + (p.occasions.any((o) => o.toLowerCase() == occasion.toLowerCase()) ? 1 : 0);
  return active..sort((a, b) => score(b).compareTo(score(a)));
}

/// Shop links for something the look is missing: curated ones first, otherwise a search on each store built from the
/// `affiliate_tags` templates in app_config, e.g. {"amazon": "https://www.amazon.in/s?k={q}&tag=mytag-21"}.
List<AffLink> completeTheLook(String category, String query, List<AffLink> curated, Map<String, dynamic> templates) {
  final q = query.toLowerCase();
  final hand = curated.where((l) => l.category == category && (l.keyword.isEmpty || q.contains(l.keyword.toLowerCase()))).toList();
  return hand.isNotEmpty ? hand : searchLinks(category, query, templates);
}

/// Chat shopping ideas ("Golden Block Heels"): a curated link whose keyword appears in [text] wins; otherwise Meesho,
/// Amazon and Myntra searches for [query] built from the `affiliate_tags` templates (which carry your affiliate tags).
List<AffLink> linksForRec(String text, String query, List<AffLink> curated, Map<String, dynamic> templates) {
  final t = text.toLowerCase();
  final hand = curated.where((l) => l.keyword.isNotEmpty && t.contains(l.keyword.toLowerCase())).toList();
  return hand.isNotEmpty ? hand : searchLinks('', query, templates, title: text);
}

List<AffLink> searchLinks(String category, String query, Map<String, dynamic> templates, {String? title}) {
  const order = ['meesho', 'amazon', 'myntra'];
  int rank(String k) { final i = order.indexOf(k); return i < 0 ? order.length : i; }
  final keys = templates.keys.where((k) => '${templates[k]}'.startsWith('https://') && '${templates[k]}'.contains('{q}')).toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return [
    for (final k in keys)
      AffLink(category: category, store: _storeName(k), title: '${title ?? query} on ${_storeName(k)}', url: '${templates[k]}'.replaceAll('{q}', Uri.encodeQueryComponent(query))),
  ];
}

String _storeName(String k) => k.isEmpty ? k : k[0].toUpperCase() + k.substring(1);

/// The next festival from app_config `festivals` ([{name, date: "YYYY-MM-DD"}]) within [withinDays].
(String, DateTime)? nextFestival(Object? festivals, DateTime now, {int withinDays = 45}) {
  final today = DateTime(now.year, now.month, now.day);
  (String, DateTime)? best;
  for (final f in festivals is List ? festivals : const []) {
    if (f is! Map) continue;
    final d = DateTime.tryParse('${f['date']}');
    if (d == null || d.isBefore(today) || d.difference(today).inDays > withinDays) continue;
    if (best == null || d.isBefore(best.$2)) best = ('${f['name']}', d);
  }
  return best;
}
