import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stylevault/backend/backend.dart';
import 'package:stylevault/backend/errors.dart';
import 'package:stylevault/backend/retail.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/image_store.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/data/sync.dart';

Item mk(String id, String name, String colour, Cat c, {int hex = 0xFF1F2F55, String sub = '', bool hidden = false, int times = 0, DateTime? worn, String rel = '', List<String> styles = const ['Casual'], List<String> occasions = const []}) =>
    Item(name, colour, c, Color(hex), catIcon[c]!, id: id, subType: sub, hidden: hidden, timesWorn: times, lastWorn: worn, imageRel: rel, styles: styles, occasions: occasions);

/// A realistic small men's+women's wardrobe used by UI and provider tests.
List<Item> sampleWardrobe() => [
      mk('t1', 'Olive Shirt', 'Olive', Cat.top, hex: 0xFF5B6B2E, sub: 'shirt'),
      mk('t2', 'Navy Polo', 'Navy', Cat.top, sub: 'polo'),
      mk('t3', 'White Shirt', 'White', Cat.top, hex: 0xFFF4F1EA, sub: 'shirt'),
      mk('b1', 'Cream Trousers', 'Cream', Cat.bottom, hex: 0xFFE8DBBE, sub: 'trousers'),
      mk('b2', 'Black Trousers', 'Black', Cat.bottom, hex: 0xFF1B1B1B, sub: 'trousers'),
      mk('s1', 'White Sneakers', 'White', Cat.shoes, hex: 0xFFF4F1EA, sub: 'sneakers'),
      mk('s2', 'Brown Loafers', 'Brown', Cat.shoes, hex: 0xFF6B4423, sub: 'loafers'),
      mk('o1', 'Navy Blazer', 'Navy', Cat.outer, sub: 'blazer'),
      mk('a1', 'Gold Watch', 'Gold', Cat.accessory, hex: 0xFFC9A24A, sub: 'watch'),
      mk('d1', 'Red Wrap Dress', 'Red', Cat.dress, hex: 0xFFC0272D, sub: 'dress'),
      mk('e1', 'Maroon Kurta Set', 'Burgundy', Cat.ethnic, hex: 0xFF6E1A28, sub: 'kurta set', styles: const ['Ethnic']),
    ];

class FakeAuth implements AuthApi {
  AppUser? user;
  final _c = StreamController<AppUser?>.broadcast();
  final calls = <String>[];
  FakeAuth([this.user]);
  @override
  AppUser? get current => user;
  @override
  Stream<AppUser?> get changes => _c.stream;
  void emit(AppUser? u) { user = u; _c.add(u); }
  @override
  Future<void> signInWithPin(String phone, String pin, {bool create = false, String name = ''}) async {
    calls.add('${create ? 'signup' : 'login'}:$phone:$name');
    if (pin == '0000') throw const AuthFailure('Wrong PIN. 4 tries left.');
    emit(AppUser('u1', null));
  }
  @override
  Future<void> signInWithGoogle() async { calls.add('google'); emit(const AppUser('u1', 'g@x.com')); }
  @override
  Future<void> signOut() async { calls.add('signout'); emit(null); }
}

class FakeBackend implements Backend {
  Map<String, dynamic>? profileRow;
  Object? profileError;
  final upserts = <Map<String, dynamic>>[];
  final aiBodies = <Map<String, dynamic>>[];
  Future<Map<String, dynamic>> Function(Map<String, dynamic> body)? ai;
  bool deleted = false;
  Object? deleteError;
  @override
  Future<Map<String, dynamic>?> fetchProfile(String uid) async { if (profileError != null) throw profileError!; return profileRow; }
  @override
  Future<void> upsertProfile(Map<String, dynamic> row) async { upserts.add(row); profileRow = row; }
  @override
  Future<Map<String, dynamic>> callAi(Map<String, dynamic> body) { aiBodies.add(body); return ai != null ? ai!(body) : Future.error(const AiException('AI not configured in test')); }
  @override
  Future<void> deleteAccount() async { if (deleteError != null) throw deleteError!; deleted = true; }
}

/// Never syncs for real; counts requests.
class NoSync extends SyncController {
  int requests = 0;
  @override
  void request({bool immediate = false, bool full = false}) => requests++;
  @override
  void start() {}
  @override
  Future<bool> syncNow({bool full = false}) async => true;
  @override
  Future<int> pending() async => 0;
}

/// In-memory stand-in for Supabase (rows + photos), shared by two "phones" to test real sync behaviour.
class FakeRemote implements RemoteStore {
  final tables = <String, Map<String, Map<String, dynamic>>>{'items': {}, 'looks': {}, 'plans': {}};
  final images = <String, Uint8List>{};
  final log = <String>[];
  int _tick = 0;
  Object? failWith; // set to simulate being offline
  bool emptyReads = false; // simulate an "anonymous" empty answer

  void _check() { if (failWith != null) throw failWith!; }
  String _key(String t, Map<String, dynamic> r) => t == 'plans' ? '${r['plan_date']}' : '${r['id']}';

  static String _ts(int tick) => DateTime.utc(2026, 1, 1).add(Duration(seconds: tick)).toIso8601String();

  @override
  Future<List<Map<String, dynamic>>> fetchChanged(String table, String? since) async {
    _check();
    if (emptyReads) return [];
    final after = since == null ? null : DateTime.parse(since);
    final rows = tables[table]!.values.where((r) => after == null || DateTime.parse(r['synced_at'] as String).isAfter(after)).toList()
      ..sort((a, b) => (a['synced_at'] as String).compareTo(b['synced_at'] as String));
    return [for (final r in rows) {...r}];
  }

  @override
  Future<Set<String>> fetchIds(String table) async { _check(); return emptyReads ? <String>{} : tables[table]!.keys.toSet(); }
  @override
  Future<void> upsert(String table, Map<String, dynamic> row) async {
    _check();
    log.add('upsert $table ${_key(table, row)}');
    tables[table]![_key(table, row)] = {...row, 'synced_at': _ts(++_tick)};
  }
  @override
  Future<void> delete(String table, String id) async { _check(); log.add('delete $table $id'); tables[table]!.remove(id); }
  @override
  Future<void> uploadImage(String rel, Uint8List bytes) async { _check(); log.add('upload $rel'); images[rel] = bytes; }
  @override
  Future<Uint8List?> downloadImage(String rel) async { _check(); return images[rel]; }
  @override
  Future<void> deleteImage(String rel) async { _check(); log.add('deleteImage $rel'); images.remove(rel); }
}

int dbCounter = 0;
Future<Database> freshDb() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  return openDb('${Directory.systemTemp.createTempSync('svdb').path}/t${dbCounter++}.db');
}

ImageStore tempImages() => ImageStore(Directory.systemTemp.createTempSync('svimg').path);

/// In-memory shop side (codes, catalogue, holds) for widget tests.
class FakeRetail implements RetailApi {
  Map<String, dynamic> cfg = {};
  final pieces = <ShopPiece>[];
  final links = <AffLink>[];
  final holds = <String>[];
  final redeemed = <(String, String)>[];
  final saved = <ShopPiece>[];
  Map<String, dynamic> Function(String code, String referral)? onRedeem;
  int codesMade = 0;
  @override
  Future<Map<String, dynamic>> config() async => cfg;
  @override
  Future<List<ShopPiece>> jewellery() async => pieces;
  @override
  Future<List<AffLink>> affiliateLinks() async => links;
  @override
  Future<void> hold(String id) async => holds.add(id);
  @override
  Future<Map<String, dynamic>> redeem(String code, String referral) async {
    redeemed.add((code, referral));
    return onRedeem?.call(code, referral) ?? {'ok': false, 'error': 'INVALID_CODE'};
  }
  @override
  String imageUrl(String path) => path.isEmpty ? '' : 'https://img.test/$path';
  @override
  Future<String> createCode() async => '${482910 + codesMade++}';
  @override
  Future<List<Map<String, dynamic>>> codes() async => [];
  @override
  Future<void> saveJewellery(ShopPiece p, Uint8List? photo) async => saved.add(p);
  @override
  Future<List<Lead>> leads() async => [Lead(id: 'r1', status: 'held', itemTitle: 'Kundan Set', name: 'Asha', phone: '919876543210', createdAt: DateTime.now(), expiresAt: DateTime.now().add(const Duration(hours: 20)))];
  @override
  Future<void> setLeadStatus(String id, String status) async {}
  final allLinks = <AffLink>[];
  @override
  Future<List<AffLink>> allAffiliateLinks() async => allLinks;
  @override
  Future<void> saveAffiliateLink(AffLink l, Uint8List? photo) async => allLinks.add(l);
  @override
  Future<void> deleteAffiliateLink(AffLink l) async => allLinks.removeWhere((x) => x.id == l.id);
  final refs = <StyleRef>[];
  @override
  Future<List<StyleRef>> styleRefs() async => refs;
  @override
  Future<void> addStyleRef(String keyword, String category, Uint8List photo) async => refs.add(StyleRef(id: 'r${refs.length}', keyword: keyword, category: category, imagePath: 'ref/x.jpg'));
  @override
  Future<void> deleteStyleRef(StyleRef r) async => refs.removeWhere((x) => x.id == r.id);
}
