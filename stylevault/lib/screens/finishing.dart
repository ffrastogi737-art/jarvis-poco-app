import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart' show profileProvider;
import '../backend/retail.dart';
import '../data/models.dart';
import '../engine/outfit_engine.dart';
import '../services/engagement.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'owner.dart' show ShopImage;

/// "Explore Finishing Touches" under a look: the shops' own jewellery first, then online links for what is missing.
class FinishingTouches extends ConsumerWidget {
  final Outfit outfit;
  final String occasion, tone;
  const FinishingTouches(this.outfit, {super.key, required this.occasion, this.tone = ''});

  /// What the look could still use, as (wardrobe category, search words).
  static List<(String, String)> missing(Outfit o, String occasion, String tone) {
    final ethnic = o.of(Cat.ethnic) != null || occasion == 'Wedding' || occasion == 'Festival';
    return [
      if (o.of(Cat.jewellery) == null) ('jewellery', '${jewelleryTones[tone] ?? 'gold plated'} ${ethnic ? 'jewellery set' : 'earrings'} for $occasion'.toLowerCase()),
      if (o.of(Cat.shoes) == null) ('shoes', ethnic ? 'ethnic mojari juttis' : 'casual footwear'),
      if (o.of(Cat.accessory) == null) ('accessory', ethnic ? 'potli bag' : 'sling bag'),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopJewelleryProvider).value ?? const [];
    final matches = showroomMatches(shop, occasion: occasion, tone: tone, gender: ref.watch(profileProvider).value?.gender ?? '').take(8).toList();
    final config = ref.watch(appConfigProvider).value ?? const {};
    final curated = ref.watch(affiliateLinksProvider).value ?? const [];
    final templates = config['affiliate_tags'] is Map ? Map<String, dynamic>.from(config['affiliate_tags'] as Map) : <String, dynamic>{};
    final gaps = missing(outfit, occasion, tone);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Explore Finishing Touches', style: heading(20)),
      if (matches.isNotEmpty) ...[
        const SizedBox(height: 10),
        const Text('Our Showroom Matches', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        ShowroomRow(matches),
      ],
      if (gaps.isNotEmpty) ...[
        const SizedBox(height: 16),
        const Text('Complete Your Look', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Row(children: [
          const Text('Pair with My Closet: ', style: TextStyle(color: C.grey, fontSize: 12)),
          Expanded(child: ItemRow(outfit.items, size: 34)),
        ]),
        for (final (cat, query) in gaps)
          for (final l in completeTheLook(cat, query, curated, templates).take(3))
            ListTile(
              contentPadding: EdgeInsets.zero, dense: true,
              leading: Icon(cat == 'jewellery' ? Icons.diamond_outlined : cat == 'shoes' ? Icons.directions_walk : Icons.shopping_bag_outlined, color: C.primary),
              title: Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: l.store.isEmpty ? null : Text(l.store),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => openLink(context, l.url),
            ),
        if (templates.isNotEmpty || curated.isNotEmpty)
          const Text('Some links are affiliate links: we may earn a small commission at no extra cost to you.', style: TextStyle(color: C.grey, fontSize: 11)),
      ],
    ]);
  }
}

/// Horizontal list of the shops' own pieces. With [onChoose] each card also gets a "Choose this" button (chat Look Builder).
class ShowroomRow extends ConsumerWidget {
  final List<ShopPiece> pieces;
  final void Function(ShopPiece)? onChoose;
  final String? chosenId;
  const ShowroomRow(this.pieces, {super.key, this.onChoose, this.chosenId});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider).value ?? const {}, api = ref.read(retailProvider);
    return SizedBox(
      height: onChoose == null ? 300 : 336,
      child: ListView.separated(
        key: const Key('showroom'), scrollDirection: Axis.horizontal, itemCount: pieces.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) => _ShowroomCard(pieces[i], api.imageUrl(pieces[i].imagePath), shopInfo(config, pieces[i].brand),
            onChoose: onChoose == null ? null : () => onChoose!(pieces[i]), chosen: chosenId == pieces[i].id),
      ),
    );
  }
}

class _ShowroomCard extends ConsumerStatefulWidget {
  final ShopPiece piece;
  final String url;
  final Map<String, dynamic> shop;
  final VoidCallback? onChoose;
  final bool chosen;
  const _ShowroomCard(this.piece, this.url, this.shop, {this.onChoose, this.chosen = false});
  @override
  ConsumerState<_ShowroomCard> createState() => _ShowroomCardState();
}

class _ShowroomCardState extends ConsumerState<_ShowroomCard> {
  bool held = false, busy = false;

  Future<void> _hold() async {
    setState(() => busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(retailProvider).hold(widget.piece.id);
      setState(() => held = true);
      messenger.showSnackBar(SnackBar(content: Text('Held for 24 hours at ${widget.piece.brand}. ${widget.shop['address'] ?? ''}')));
    } catch (e) {
      messenger.showSnackBar(const SnackBar(content: Text('Could not hold it — check your internet and try again')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.piece;
    final wa = whatsappUrl('${widget.shop['whatsapp'] ?? ''}', 'Namaste! I saw "${p.title}" in the StyleVault app. Is it available?');
    return Container(
      width: 190, decoration: cardDeco(context, r: 18), clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          ShopImage(widget.url, size: 190),
          if (p.exchangeBadge)
            Positioned(left: 8, top: 8, child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xFFB08A3E), borderRadius: BorderRadius.circular(10)),
              child: const Text('50% Retail Exchange', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)))),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text([p.price, p.brand.split(' ').first].where((s) => s.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.grey, fontSize: 12))),
        const Spacer(),
        Row(children: [
          Expanded(child: TextButton(onPressed: held || busy ? null : _hold, child: Text(held ? 'Held ✓' : 'Hold at Shop (24h)', style: const TextStyle(fontSize: 12)))),
          if (wa.isNotEmpty) IconButton(tooltip: 'Ask on WhatsApp', icon: const Icon(Icons.chat, color: Colors.green, size: 20), onPressed: () => openLink(context, wa)),
        ]),
        if (widget.onChoose != null)
          Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: SizedBox(width: double.infinity, child: FilledButton(
            onPressed: widget.onChoose, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero),
            child: Text(widget.chosen ? 'Chosen ✓' : 'Choose this', style: const TextStyle(fontSize: 12.5))))),
      ]),
    );
  }
}
