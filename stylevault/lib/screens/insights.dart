import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/profile.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});
  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        const Heading('Style Profile & Insights'),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Pill('Style Profile', selected: tab == 0, onTap: () => setState(() => tab = 0))), const SizedBox(width: 8),
          Expanded(child: Pill('Wardrobe Insights', selected: tab == 1, onTap: () => setState(() => tab = 1))),
        ]),
        const SizedBox(height: 16),
        if (tab == 0) ..._profile() else ..._insights(),
      ]);

  List<Item> get _items => ref.watch(wardrobeProvider).value ?? [];

  /// Most common colour per name, by item count; first item's swatch represents the name.
  List<Item> _favColours() {
    final by = <String, List<Item>>{};
    for (final i in _items) { by.putIfAbsent(i.colorName, () => []).add(i); }
    final l = by.values.toList()..sort((a, b) => b.length.compareTo(a.length));
    return [for (final g in l.take(6)) g.first];
  }

  List<Widget> _profile() {
    final p = ref.watch(profileProvider).value ?? const UserProfile();
    final n = ref.read(profileProvider.notifier);
    return [
      Text('My Style Identity', style: heading(18)), const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final s in styleIdentities) Pill(s, selected: p.styleIdentity == s, onTap: () => n.setStyle(styleIdentity: s))]),
      const SizedBox(height: 16), Text('Favourite Colours', style: heading(18)), const SizedBox(height: 8),
      Row(children: [for (final i in _favColours()) _dot(i.color)]),
      const SizedBox(height: 16), Text('Fit Preference', style: heading(18)), const SizedBox(height: 8),
      Row(children: [for (final f in fitPreferences) Expanded(child: Padding(padding: const EdgeInsets.only(right: 8), child: Pill(f, selected: p.fitPreference == f, onTap: () => n.setStyle(fitPreference: f))))]),
    ];
  }

  /// Best-performing colour pair among saved/worn looks (top + bottom colours).
  String _insight() {
    final byId = {for (final i in _items) i.id: i};
    final pairs = <String, int>{};
    for (final l in ref.watch(looksProvider).value ?? <SavedLook>[]) {
      final its = [for (final id in l.itemIds) ?byId[id]];
      final t = its.where((i) => i.cat == Cat.top).firstOrNull, b = its.where((i) => i.cat == Cat.bottom).firstOrNull;
      if (t != null && b != null) pairs.update('${t.colorName} and ${b.colorName}', (v) => v + 1, ifAbsent: () => 1);
    }
    if (pairs.isEmpty) return 'Save or wear a few looks and I will find the colour combinations that work best for you.';
    final best = pairs.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    return 'Your $best combinations perform best. Try more variations with these colours.';
  }

  List<Widget> _insights() {
    final items = _items, looks = ref.watch(looksProvider).value ?? [];
    final worn = items.where((i) => i.timesWorn > 0).length;
    final usage = items.isEmpty ? 0.0 : worn / items.length;
    final most = ([...items.where((i) => i.timesWorn > 0)]..sort((a, b) => b.timesWorn.compareTo(a.timesWorn))).take(3).toList();
    final least = ([...items]..sort((a, b) => a.timesWorn.compareTo(b.timesWorn))).take(3).toList();
    return [
      Row(children: [
        SizedBox(width: 110, height: 110, child: Stack(alignment: Alignment.center, children: [
          SizedBox(width: 110, height: 110, child: CircularProgressIndicator(value: usage, strokeWidth: 10, color: C.primary, backgroundColor: const Color(0x22000000))),
          Column(mainAxisSize: MainAxisSize.min, children: [Text('${(usage * 100).round()}%', style: heading(24)), const Text('Wardrobe Usage', style: TextStyle(fontSize: 9, color: C.grey))]),
        ])),
        const Spacer(),
        Flexible(child: _stat('${items.length}', 'Total Items')), const SizedBox(width: 16), Flexible(child: _stat('${looks.length}', 'Looks Created')),
      ]),
      const SizedBox(height: 18), Text('Most Worn', style: heading(18)), const SizedBox(height: 8),
      if (most.isEmpty) const Text('Mark outfits as worn to see this.', style: TextStyle(color: C.grey)) else ItemRow(most, size: 56),
      const SizedBox(height: 16), Text('Least Used', style: heading(18)), const SizedBox(height: 8),
      if (least.isEmpty) const Text('Add clothes to see this.', style: TextStyle(color: C.grey)) else ItemRow(least, size: 56),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: C.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [Icon(Icons.lightbulb_outline, color: C.accent, size: 18), SizedBox(width: 6), Text('Insight', style: TextStyle(fontWeight: FontWeight.w700))]),
          const SizedBox(height: 4), Text(_insight(), style: const TextStyle(color: C.grey, height: 1.4)),
        ]),
      ),
    ];
  }

  Widget _dot(Color c) => Container(margin: const EdgeInsets.only(right: 10), width: 30, height: 30, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: C.grey.withValues(alpha: .3))));
  Widget _stat(String n, String l) => FittedBox(fit: BoxFit.scaleDown, child: Column(children: [Text(n, style: heading(26)), Text(l, style: const TextStyle(fontSize: 10, color: C.grey))]));
}
