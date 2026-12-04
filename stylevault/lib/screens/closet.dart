import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../engine/outfit_engine.dart';
import '../services/weather.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'add_clothing.dart';
import 'generator.dart';
import 'result.dart';
import 'saved_outfits.dart';
import 'settings.dart';
import 'tryon.dart';

/// Main screen: "My Closet | Styling" switch at the top.
class ClosetScreen extends ConsumerStatefulWidget {
  final void Function(int) onTab;
  const ClosetScreen({super.key, required this.onTab});
  @override
  ConsumerState<ClosetScreen> createState() => _ClosetScreenState();
}

class _ClosetScreenState extends ConsumerState<ClosetScreen> {
  bool styling = false;

  void addSheet() => showModalBottomSheet(
        context: context,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (c) => SafeArea(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.addClothing, style: heading(22)),
            const SizedBox(height: 8),
            for (final o in [(Icons.photo_camera_outlined, 'Camera', ImageSource.camera), (Icons.image_outlined, 'Gallery', ImageSource.gallery), (Icons.center_focus_strong, 'AI Scan', ImageSource.camera)])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(backgroundColor: context.tint, child: Icon(o.$1, color: context.onTint)),
                title: Text(o.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: o.$2 == 'AI Scan' ? Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(10)), child: const Text('NEW', style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w700))) : null,
                onTap: () { Navigator.pop(c); go(context, AddClothingScreen(source: o.$3)); },
              ),
          ]),
        )),
      );

  @override
  Widget build(BuildContext context) => Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
            child: Row(children: [
              GestureDetector(
                onTap: () => go(context, const SettingsScreen()),
                child: CircleAvatar(radius: 22, backgroundColor: C.primary, child: Text(ref.watch(profileProvider).value?.initial ?? '?', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              ),
              Expanded(child: Center(child: _Segment(styling: styling, onChanged: (v) => setState(() => styling = v)))),
              IconButton(tooltip: 'Settings', onPressed: () => go(context, const SettingsScreen()), icon: const Icon(Icons.settings_outlined)),
            ]),
          ),
          Expanded(child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: styling ? const _Styling(key: ValueKey('s')) : _MyCloset(key: const ValueKey('c'), onTab: widget.onTab),
          )),
        ]),
        if (!styling)
          Positioned(
            right: 16, bottom: 16,
            child: Semantics(
              button: true, label: S.addClothing,
              child: GestureDetector(
                key: const Key('add-fab'),
                onTap: addSheet,
                child: Container(
                  width: 62, height: 62,
                  decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: C.primary.withValues(alpha: .35), blurRadius: 16, offset: const Offset(0, 6))]),
                  child: const Stack(alignment: Alignment.center, children: [
                    Icon(Icons.checkroom, color: Colors.white, size: 28),
                    Positioned(right: 12, bottom: 12, child: Icon(Icons.add_circle, color: Colors.white, size: 16)),
                  ]),
                ),
              ),
            ),
          ),
      ]);
}

class _Segment extends StatelessWidget {
  final bool styling;
  final ValueChanged<bool> onChanged;
  const _Segment({required this.styling, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    Widget opt(String label, bool on, bool value) => Expanded(
          child: GestureDetector(
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200), alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? C.primary : Colors.transparent, borderRadius: BorderRadius.circular(26)),
              child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: on ? Colors.white : C.grey)),
            ),
          ),
        );
    return Container(
      height: 48, width: 250, padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(30), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 18, offset: const Offset(0, 6))]),
      child: Row(children: [opt('My Closet', !styling, false), opt('Styling', styling, true)]),
    );
  }
}

// ───────────────────────── My Closet ─────────────────────────

const _collections = ['Casual', 'Smart Casual', 'Formal'];
String _bucket(Item i) => formalityOf(i) <= 2 ? 'Casual' : formalityOf(i) == 3 ? 'Smart Casual' : 'Formal';

class _MyCloset extends ConsumerStatefulWidget {
  final void Function(int) onTab;
  const _MyCloset({super.key, required this.onTab});
  @override
  ConsumerState<_MyCloset> createState() => _MyClosetState();
}

class _MyClosetState extends ConsumerState<_MyCloset> {
  Cat? filter;
  String q = '';
  bool favOnly = false;
  String? collection;
  static const cats = [(null, 'All', Icons.apps), (Cat.top, 'Tops', Icons.checkroom), (Cat.bottom, 'Bottoms', Icons.straighten), (Cat.outer, 'Outer', Icons.dry_cleaning), (Cat.shoes, 'Footwear', Icons.directions_walk), (Cat.accessory, 'Accessories', Icons.watch), (Cat.dress, 'Dresses', Icons.woman), (Cat.ethnic, 'Ethnic', Icons.auto_awesome), (Cat.jewellery, 'Jewellery', Icons.diamond_outlined)];

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(wardrobeProvider).value ?? [];
    final items = all.where((i) =>
        (filter == null || i.cat == filter) && (!favOnly || i.fav) && (collection == null || _bucket(i) == collection) &&
        (q.isEmpty || '${i.name} ${i.colorName} ${i.subType} ${i.styles.join(' ')} ${_bucket(i)}'.toLowerCase().contains(q.toLowerCase()))).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
      _summary(all),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Pill('Favourites', icon: favOnly ? Icons.favorite : Icons.favorite_border, selected: favOnly, height: 52, onTap: () => setState(() => favOnly = !favOnly))),
        const SizedBox(width: 12),
        Expanded(child: Pill('Saved Outfits', icon: Icons.bookmark_border, height: 52, onTap: () => go(context, const SavedOutfitsScreen()))),
      ]),
      const SizedBox(height: 20),
      const Divider(height: 1),
      const SizedBox(height: 20),
      Text('Explore by Collection', style: heading(28, w: FontWeight.w500)),
      const SizedBox(height: 14),
      _bleed(168, [
          _collectionCard('New', null, all, onTap: () => (context.findAncestorStateOfType<_ClosetScreenState>())?.addSheet()),
          for (final c in _collections) _collectionCard(c, c, all.where((i) => _bucket(i) == c).toList(), onTap: () => setState(() => collection = collection == c ? null : c)),
        ]),
      const SizedBox(height: 22),
      Text('Inside Your Closet', style: heading(28, w: FontWeight.w500)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(
          onChanged: (v) => setState(() => q = v),
          decoration: const InputDecoration(hintText: 'Search by name or tags', prefixIcon: Icon(Icons.search), isDense: true),
        )),
        IconButton(tooltip: 'Favourites only', onPressed: () => setState(() => favOnly = !favOnly), icon: Icon(favOnly ? Icons.favorite : Icons.favorite_border, color: favOnly ? Colors.redAccent : null)),
      ]),
      const SizedBox(height: 12),
      _bleed(46, [
          for (final c in cats)
            GestureDetector(
              onTap: () => setState(() => filter = c.$1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16), margin: const EdgeInsets.only(right: 8), alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: filter == c.$1 ? C.primary : Theme.of(context).cardColor, borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: filter == c.$1 ? C.primary : Theme.of(context).dividerColor),
                ),
                child: Row(children: [
                  Icon(c.$3, size: 18, color: filter == c.$1 ? Colors.white : null), const SizedBox(width: 6),
                  Text(c.$1 == null ? '${c.$2} (${all.length})' : c.$2, style: TextStyle(fontWeight: FontWeight.w600, color: filter == c.$1 ? Colors.white : null)),
                ]),
              ),
            ),
        ]),
      if (collection != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: InputChip(label: Text(collection!), onDeleted: () => setState(() => collection = null)))),
      const SizedBox(height: 14),
      if (items.isEmpty)
        const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nothing here yet — tap + to add a piece.', style: TextStyle(color: C.grey))))
      else
        LayoutBuilder(builder: (_, c) {
          final w = (c.maxWidth - 14) / 2;
          return GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 18, mainAxisExtent: w + 76),
            itemBuilder: (_, i) => _ItemCard(items[i], w),
          );
        }),
    ]);
  }

  Widget _summary(List<Item> all) => Container(
        padding: const EdgeInsets.all(14), decoration: cardDeco(context),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 84, height: 104, padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(12)),
            child: GridView.count(crossAxisCount: 2, mainAxisSpacing: 4, crossAxisSpacing: 4, physics: const NeverScrollableScrollPhysics(), childAspectRatio: .8,
                children: [for (final i in all.take(4)) LayoutBuilder(builder: (_, c) => ItemTile(i, size: c.maxWidth))]),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(styleSummary(all), maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, height: 1.35)),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => widget.onTab(3),
              child: Row(children: [
                Container(width: 40, height: 1.5, color: C.grey), const SizedBox(width: 8),
                const Flexible(child: Text('View style breakdown', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
            ),
          ])),
        ]),
      );

  Widget _collectionCard(String label, String? key, List<Item> its, {required VoidCallback onTap}) {
    final on = key != null && collection == key;
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Column(children: [
          Container(
            width: 120, height: 136, padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? C.primary : Colors.transparent, width: 2)),
            child: key == null
                ? const Icon(Icons.add, size: 40, color: C.grey)
                : GridView.count(crossAxisCount: 2, mainAxisSpacing: 4, crossAxisSpacing: 4, physics: const NeverScrollableScrollPhysics(), childAspectRatio: .85,
                    children: [for (final i in its.take(4)) LayoutBuilder(builder: (_, c) => ItemTile(i, size: c.maxWidth))]),
          ),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: on ? C.primary : null)),
        ]),
      ),
    );
  }
}

class _ItemCard extends ConsumerWidget {
  final Item item;
  final double w;
  const _ItemCard(this.item, this.w);
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(wardrobeProvider.notifier);
    return Opacity(
      opacity: item.hidden ? .45 : 1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () => go(context, AddClothingScreen(editing: item)),
          child: Stack(children: [
            ItemTile(item, size: w),
            Positioned(left: 2, bottom: 2, child: IconButton(
              tooltip: item.hidden ? 'Show in outfits' : 'Hide from outfits (in wash, lent…)',
              onPressed: () => n.toggleHidden(item),
              icon: Icon(item.hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 22, color: C.grey),
            )),
            Positioned(right: 2, bottom: 2, child: IconButton(
              tooltip: 'Favourite',
              onPressed: () => n.toggleFav(item),
              icon: Icon(item.fav ? Icons.favorite : Icons.favorite_border, size: 22, color: item.fav ? Colors.redAccent : C.grey),
            )),
          ]),
        ),
        const Divider(height: 14),
        GestureDetector(
          onTap: () => go(context, AddClothingScreen(editing: item)),
          child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
        ),
        SizedBox(
          height: 30,
          child: PopupMenuButton<String>(
            padding: EdgeInsets.zero, tooltip: 'More', child: const Icon(Icons.more_horiz),
            onSelected: (v) async {
              if (v == 'edit') go(context, AddClothingScreen(editing: item));
              if (v == 'worn') await n.markWorn([item]);
              if (v == 'delete') await n.delete(item);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'worn', child: Text('Mark as worn today')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Styling ─────────────────────────

class _Styling extends ConsumerStatefulWidget {
  const _Styling({super.key});
  @override
  ConsumerState<_Styling> createState() => _StylingState();
}

class _StylingState extends ConsumerState<_Styling> {
  String? savedId;
  bool worn = false;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final wx = ref.watch(weatherProvider).value ?? Weather.fallback;
    final o = today.outfit, now = DateTime.now();
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'], mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hello = now.hour < 12 ? 'Good Morning' : now.hour < 17 ? 'Good Afternoon' : 'Good Evening';
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$hello,\n${ref.watch(profileProvider).value?.firstName ?? ''}', maxLines: 2, style: heading(24, w: FontWeight.w500)),
          Text('${wd[now.weekday - 1]}, ${now.day} ${mo[now.month - 1]}', style: const TextStyle(color: C.grey)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: context.tint, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [Icon(wx.icon, size: 18, color: context.onTint), const SizedBox(width: 6), Text('${wx.temp.round()}°C ${ref.watch(profileProvider).value?.city ?? ''}'.trim(), style: TextStyle(color: context.onTint, fontWeight: FontWeight.w600, fontSize: 12))]),
        ),
      ]),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16), decoration: cardDeco(context),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(S.todaysLook, style: heading(24, w: FontWeight.w500))),
            if (o != null) IconButton(
              tooltip: 'Save look',
              onPressed: () async {
                final n = ref.read(looksProvider.notifier);
                if (savedId != null) { await n.remove(savedId!); setState(() => savedId = null); }
                else { final id = await n.add(o, today.request); setState(() => savedId = id); }
              },
              icon: Icon(savedId != null ? Icons.favorite : Icons.favorite_border, color: savedId != null ? Colors.redAccent : null),
            ),
          ]),
          if (o == null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(today.message ?? 'No outfit found.', style: const TextStyle(color: C.grey)))
          else ...[
            Wrap(spacing: 6, runSpacing: 6, children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(20)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.auto_awesome, size: 13, color: Colors.white), const SizedBox(width: 4), Text(today.request.occasion, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))])),
              if (today.ai) const Tag('AI pick'),
              for (final t in o.tags.take(today.ai ? 1 : 2)) Tag(t),
            ]),
            if (today.loading) const Padding(padding: EdgeInsets.only(top: 8), child: Row(children: [SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 8), Text('Your AI stylist is choosing…', style: TextStyle(color: C.grey, fontSize: 12))])),
            if (today.note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(today.note!, style: const TextStyle(color: C.grey, fontSize: 12))),
            if (today.ai) Padding(padding: const EdgeInsets.only(top: 8), child: Text(o.why, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.grey, fontSize: 13, height: 1.35))),
            const SizedBox(height: 14),
            ItemRow(o.items, size: 76),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: Pill('Try another', icon: Icons.refresh, height: 50, onTap: today.loading ? null : () { ref.read(todayProvider.notifier).another(); setState(() { savedId = null; worn = false; }); })),
              const SizedBox(width: 10),
              Expanded(child: PrimaryButton(worn ? 'Worn ✓' : 'I wore this', sparkle: false, onTap: worn ? null : () async {
                await ref.read(looksProvider.notifier).wear(o, today.request);
                setState(() => worn = true);
              })),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 22),
      Text('Style by Occasion', style: heading(28, w: FontWeight.w500)),
      const SizedBox(height: 12),
      _bleed(132, [
          for (final oc in occasions)
            GestureDetector(
              onTap: () => go(context, ResultScreen(request: makeRequest(ref, oc.$1))),
              child: Container(
                width: 104, margin: const EdgeInsets.only(right: 10), padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(18)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CircleAvatar(radius: 26, backgroundColor: context.tint, child: Icon(oc.$2, color: context.onTint)),
                  const SizedBox(height: 10),
                  Text(oc.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              ),
            ),
        ]),
      const SizedBox(height: 22),
      PrimaryButton('Create an Outfit', onTap: () => go(context, const GeneratorScreen())),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Pill('Try-On', icon: Icons.person_outline, height: 50, onTap: () => go(context, const TryOnScreen()))),
        const SizedBox(width: 10),
        Expanded(child: Pill('Saved Outfits', icon: Icons.bookmark_border, height: 50, onTap: () => go(context, const SavedOutfitsScreen()))),
      ]),
    ]);
  }
}

/// Horizontal list that scrolls edge-to-edge past the page's 16px padding, so cards slide off the
/// screen edge instead of looking clipped at the margin.
Widget _bleed(double h, List<Widget> children) => SizedBox(
      height: h,
      child: LayoutBuilder(builder: (_, c) => OverflowBox(
            minWidth: c.maxWidth + 32, maxWidth: c.maxWidth + 32,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: children),
          )),
    );
