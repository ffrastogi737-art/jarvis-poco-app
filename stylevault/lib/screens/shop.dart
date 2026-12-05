import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../backend/backend.dart' show profileProvider;
import '../backend/retail.dart';
import '../services/engagement.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'finishing.dart' show ShowroomRow;
import 'look_builder.dart' show lookBuilderProvider;
import 'owner.dart' show ShopImage;

const gold = Color(0xFFB08A3E);
const expiredHint = 'इसे अपने कपड़ों के साथ देखना है? Stylist खोलने का कोड दुकान से लो';

// ───────────────────────── bottom-nav tab (Shop is the landing tab) ─────────────────────────
abstract final class Tabs { static const closet = 0, planner = 1, shop = 2, stylist = 3, insights = 4; }

class TabIndex extends Notifier<int> {
  @override
  int build() => Tabs.shop;
  void go(int i) => state = i;
}

final tabProvider = NotifierProvider<TabIndex, int>(TabIndex.new);

/// Closes any open pages and shows the Shop tab (used by every "pass ended / ending" prompt).
void openShopTab(BuildContext context, WidgetRef ref) {
  final tab = ref.read(tabProvider.notifier);
  Navigator.of(context).popUntil((r) => r.isFirst);
  tab.go(Tabs.shop);
}

// ───────────────────────── wishlist + recently viewed (on this phone only) ─────────────────────────
class ShopMemory extends Notifier<({Set<String> saved, List<String> recent})> {
  @override
  ({Set<String> saved, List<String> recent}) build() {
    _load();
    return (saved: <String>{}, recent: <String>[]);
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = (saved: {...?p.getStringList('shop_saved'), ...state.saved}, recent: <String>{...state.recent, ...?p.getStringList('shop_recent')}.take(12).toList());
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('shop_saved', state.saved.toList());
      await p.setStringList('shop_recent', state.recent);
    } catch (_) {}
  }

  void toggle(String id) {
    final s = {...state.saved};
    if (!s.remove(id)) s.add(id);
    state = (saved: s, recent: state.recent);
    _save();
  }

  void viewed(String id) {
    state = (saved: state.saved, recent: [id, ...state.recent.where((x) => x != id)].take(12).toList());
    _save();
  }
}

final shopMemoryProvider = NotifierProvider<ShopMemory, ({Set<String> saved, List<String> recent})>(ShopMemory.new);

// ───────────────────────── Buy at Shop ─────────────────────────
/// Records the lead for the owner first, then opens WhatsApp to that piece's own shop.
Future<void> buyAtShop(BuildContext context, WidgetRef ref, ShopPiece p) async {
  final messenger = ScaffoldMessenger.of(context);
  final shop = shopInfo(ref.read(appConfigProvider).value ?? const {}, p.brand);
  try {
    await ref.read(retailProvider).hold(p.id);
  } catch (_) {} // the WhatsApp message still reaches the shop
  final wa = whatsappUrl('${shop['whatsapp'] ?? ''}',
      'Namaste! I want to buy "${p.title}"${p.price.isEmpty ? '' : ' (${p.price})'} — seen in the StyleVault app. Is it available?');
  if (wa.isNotEmpty && context.mounted) return openLink(context, wa);
  messenger.showSnackBar(SnackBar(content: Text('Request sent to ${p.brand}. ${shop['address'] ?? ''}')));
}

bool _expired(WidgetRef ref) {
  final p = ref.watch(profileProvider).value;
  return p != null && !p.passActive(DateTime.now());
}

String _short(String brand) => brand.replaceAll(' Jewellers', '');

// ───────────────────────── Shop tab ─────────────────────────
class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});
  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends ConsumerState<ShopScreen> {
  String? forGender; // null = not chosen yet → from the profile
  String category = '', brand = '', tone = '', query = '';
  int price = 0;
  bool savedOnly = false;
  ShopSort sort = ShopSort.recent;

  Widget _chips<T>(List<(String, T)> options, T value, void Function(T) pick) => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final (label, v) in options)
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), selected: v == value, onSelected: (_) => setState(() => pick(v)))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(shopJewelleryProvider).value ?? const <ShopPiece>[];
    final mem = ref.watch(shopMemoryProvider);
    final g = ref.watch(profileProvider).value?.gender ?? '';
    final who = forGender ?? (g == 'men' || g == 'women' ? g : 'all');
    final pr = priceRanges[price];
    final shown = shopFilter(all, forGender: who, category: category, brand: brand, tone: tone, price: (pr.$2, pr.$3), query: query, sort: sort, onlyIds: savedOnly ? mem.saved : null);
    final byId = {for (final p in all) p.id: p};
    final recent = [for (final id in mem.recent) ?byId[id]];
    final kinds = [for (final k in jewelleryKinds) if (all.any((p) => p.category == k)) k];
    final brands = {for (final p in all) p.brand}.where((b) => b.isNotEmpty).toList()..sort();
    final expired = _expired(ref);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(shopJewelleryProvider.future),
      child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Shri Radha Krishna Jewellers', style: heading(24)),
              const Text('1-Gram Gold-Plated Jewellery', style: TextStyle(color: gold, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              const Text('Neeraj Jewellers · Estd. 1976  ·  50% Retail Exchange', style: TextStyle(color: C.grey, fontSize: 12.5)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              key: const Key('shop-search'),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search necklaces, rings, chains…', isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(30))),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          _chips([('All', 'all'), ('Men', 'men'), ('Women', 'women')], who, (v) => forGender = v),
          const SizedBox(height: 6),
          _chips([('All', ''), for (final k in kinds) (k[0].toUpperCase() + k.substring(1), k)], category, (v) => category = v),
          const SizedBox(height: 6),
          _chips([('All shops', ''), for (final b in brands) (_short(b), b)], brand, (v) => brand = v),
          const SizedBox(height: 6),
          _chips([('Any tone', ''), for (final e in jewelleryTones.entries) (e.value, e.key)], tone, (v) => tone = v),
          const SizedBox(height: 6),
          _chips([for (var n = 0; n < priceRanges.length; n++) (priceRanges[n].$1, n)], price, (v) => price = v),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
            child: Row(children: [
              FilterChip(avatar: const Icon(Icons.favorite, size: 16, color: Colors.redAccent), label: Text('Saved (${mem.saved.length})'),
                  selected: savedOnly, onSelected: (v) => setState(() => savedOnly = v)),
              const Spacer(),
              DropdownButton<ShopSort>(
                key: const Key('shop-sort'), value: sort, underline: const SizedBox(),
                items: [for (final s in ShopSort.values) DropdownMenuItem(value: s, child: Text(s.label, style: const TextStyle(fontSize: 13)))],
                onChanged: (s) => setState(() => sort = s ?? sort),
              ),
            ]),
          ),
          if (recent.isNotEmpty) ...[
            const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 6), child: Text('Recently Viewed', style: TextStyle(fontWeight: FontWeight.w700))),
            SizedBox(
              height: 76,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                for (final p in recent)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () => go(context, PieceScreen(p)),
                      child: ClipRRect(borderRadius: BorderRadius.circular(14), child: ShopImage(ref.read(retailProvider).imageUrl(p.imagePath), size: 76)),
                    ),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 10),
        ])),
        if (shown.isEmpty)
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(all.isEmpty ? 'New pieces are coming soon.' : 'Nothing matches these filters.', textAlign: TextAlign.center, style: const TextStyle(color: C.grey)),
          ))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: expired ? .5 : .58),
              delegate: SliverChildBuilderDelegate((_, i) => ShopCard(shown[i], expired: expired), childCount: shown.length),
            ),
          ),
      ]),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge(this.text, this.color);
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 4, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
      );
}

List<Widget> _badges(ShopPiece p) => [
      if (isNewPiece(p, DateTime.now())) const _Badge('New', Colors.teal),
      if (p.isFeatured) const _Badge('Popular', C.primary),
      if (p.exchangeBadge) const _Badge('50% Exchange', gold),
    ];

/// One piece in the Shop grid.
class ShopCard extends ConsumerWidget {
  final ShopPiece piece;
  final bool expired;
  const ShopCard(this.piece, {super.key, this.expired = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = piece, saved = ref.watch(shopMemoryProvider.select((m) => m.saved.contains(p.id)));
    return GestureDetector(
      onTap: () => go(context, PieceScreen(p)),
      child: Container(
        decoration: cardDeco(context, r: 18), clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LayoutBuilder(builder: (_, c) => Stack(children: [
                ShopImage(ref.read(retailProvider).imageUrl(p.imagePath), size: c.maxWidth),
                Positioned(left: 6, top: 6, right: 40, child: Wrap(children: _badges(p))),
                Positioned(right: 0, top: 0, child: IconButton(
                  tooltip: saved ? 'Remove from saved' : 'Save',
                  icon: Icon(saved ? Icons.favorite : Icons.favorite_border, color: saved ? Colors.redAccent : Colors.white, shadows: const [Shadow(blurRadius: 6)]),
                  onPressed: () => ref.read(shopMemoryProvider.notifier).toggle(p.id),
                )),
              ])),
          Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(p.price.isEmpty ? 'Price on request' : p.price, style: const TextStyle(color: gold, fontWeight: FontWeight.w700, fontSize: 13))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(_short(p.brand), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.grey, fontSize: 11.5))),
          if (expired) Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 0), child: Text(expiredHint, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: C.primary))),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: SizedBox(width: double.infinity, child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: gold, minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero),
              onPressed: () => buyAtShop(context, ref, p), child: const Text('Buy at Shop', style: TextStyle(fontSize: 12.5)))),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── one piece ─────────────────────────
class PieceScreen extends ConsumerStatefulWidget {
  final ShopPiece piece;
  const PieceScreen(this.piece, {super.key});
  @override
  ConsumerState<PieceScreen> createState() => _PieceScreenState();
}

class _PieceScreenState extends ConsumerState<PieceScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() { if (mounted) ref.read(shopMemoryProvider.notifier).viewed(widget.piece.id); });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.piece;
    final saved = ref.watch(shopMemoryProvider.select((m) => m.saved.contains(p.id)));
    final shop = shopInfo(ref.watch(appConfigProvider).value ?? const {}, p.brand);
    final all = ref.watch(shopJewelleryProvider).value ?? const <ShopPiece>[];
    // Complete the Look: other kinds of piece in the same tone, for the same wearer.
    final more = [for (final o in all) if (o.isActive && o.id != p.id && o.category != p.category && o.tone == p.tone && (o.forGender == 'all' || p.forGender == 'all' || o.forGender == p.forGender)) o].take(8).toList();
    final expired = _expired(ref);
    Widget row(String k, String v) => v.isEmpty ? const SizedBox() : Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 90, child: Text(k, style: const TextStyle(color: C.grey))),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(_short(p.brand), style: heading(18)), actions: [
        IconButton(tooltip: saved ? 'Remove from saved' : 'Save', icon: Icon(saved ? Icons.favorite : Icons.favorite_border, color: saved ? Colors.redAccent : null),
            onPressed: () => ref.read(shopMemoryProvider.notifier).toggle(p.id)),
      ]),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        LayoutBuilder(builder: (_, c) => ShopImage(ref.read(retailProvider).imageUrl(p.imagePath), size: c.maxWidth)),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(children: _badges(p)),
            Text(p.title, style: heading(22)),
            const SizedBox(height: 4),
            Text(p.price.isEmpty ? 'Price on request' : p.price, style: const TextStyle(color: gold, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            row('Tone', jewelleryTones[p.tone] ?? p.tone),
            row('Made for', jewelleryFor[p.forGender] ?? 'Everyone'),
            row('Type', p.category),
            row('Shop', [p.brand, '${shop['address'] ?? ''}'].where((s) => s.isNotEmpty).join('\n')),
            if (expired) Padding(padding: const EdgeInsets.only(top: 4), child: Text(expiredHint, style: const TextStyle(color: C.primary))),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: gold, minimumSize: const Size.fromHeight(48)),
              onPressed: () => buyAtShop(context, ref, p), icon: const Icon(Icons.storefront), label: const Text('Buy at Shop'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: () {
                  ref.read(lookBuilderProvider.notifier).chooseJewellery(p);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added to My Look — open AI Stylist to see it with your clothes')));
                },
                icon: const Icon(Icons.add), label: const Text('Add to My Look'),
              )),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(
                onPressed: () => openLink(context, 'https://wa.me/?text=${Uri.encodeComponent('Look at "${p.title}" at ${p.brand}${p.price.isEmpty ? '' : ' — ${p.price}'}. ${shop['address'] ?? ''}')}'),
                icon: const Icon(Icons.share, color: Colors.green), label: const Text('Share on WhatsApp'),
              )),
            ]),
            if (more.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('Complete the Look', style: heading(18)),
              const SizedBox(height: 8),
              ShowroomRow(more),
            ],
          ]),
        ),
      ]),
    );
  }
}
