import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../services/weather.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'generator.dart';
import 'occasions.dart';
import 'settings.dart';
import 'tryon.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final void Function(int) onTab;
  const HomeScreen({super.key, required this.onTab});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int? savedId;
  bool worn = false;
  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final wx = ref.watch(weatherProvider).value ?? Weather.fallback;
    final o = today.outfit;
    final now = DateTime.now();
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'], mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hello = now.hour < 12 ? 'Good Morning' : now.hour < 17 ? 'Good Afternoon' : 'Good Evening';
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text('$hello, ${S.userName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(22))),
              const SizedBox(width: 6), const Icon(Icons.workspace_premium, color: C.gold, size: 22),
            ]),
            Text('${wd[now.weekday - 1]}, ${now.day} ${mo[now.month - 1]}', style: const TextStyle(color: C.grey)),
          ]),
        ),
        IconButton(onPressed: () => go(context, const SettingsScreen()), icon: const Icon(Icons.settings_outlined)),
        const CircleAvatar(backgroundColor: C.green, child: Text('K', style: TextStyle(color: Colors.white))),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14), decoration: cardDeco(context),
        child: Row(children: [
          Icon(wx.icon, color: C.gold, size: 36), const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.city, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${wx.temp.round()}°C', style: serif(26)),
            Text(wx.condition, style: const TextStyle(color: C.grey, fontSize: 12)),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF16361F), C.green2], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(S.todaysLook, style: serif(30, color: Colors.white)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(20)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.auto_awesome, color: C.gold, size: 14), SizedBox(width: 6),
              Text('AI Recommended', style: TextStyle(color: Colors.white, fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 12),
          if (o == null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(today.message ?? 'No outfit found.', style: const TextStyle(color: Colors.white70)))
          else ...[
            Wrap(spacing: 8, children: [Text(today.request.occasion, style: const TextStyle(color: C.gold)), for (final t in o.tags.take(2)) Text('• $t', style: const TextStyle(color: Colors.white70))]),
            const SizedBox(height: 16),
            ItemRow(o.items, size: 58),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () { ref.read(todayProvider.notifier).another(); setState(() { savedId = null; worn = false; }); },
                  child: Container(
                    height: 46, alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFF1D98F), borderRadius: BorderRadius.circular(26)),
                    child: const Text('${S.tryAnother} ✨', style: TextStyle(color: C.ink, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.white12),
                onPressed: () async {
                  final n = ref.read(looksProvider.notifier);
                  if (savedId != null) { await n.remove(savedId!); setState(() => savedId = null); }
                  else { final id = await n.add(o, today.request); setState(() => savedId = id); }
                },
                icon: Icon(savedId != null ? Icons.favorite : Icons.favorite_border, color: savedId != null ? Colors.redAccent : Colors.white),
              ),
            ]),
            TextButton(
              onPressed: worn ? null : () async { await ref.read(looksProvider.notifier).wear(o, today.request); setState(() => worn = true); },
              child: Text(worn ? 'Marked as worn ✓' : 'I wore this today', style: const TextStyle(color: Colors.white70)),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Pill('AI Generator', icon: Icons.auto_awesome, onTap: () => go(context, const GeneratorScreen()))),
        const SizedBox(width: 8),
        Expanded(child: Pill('Occasions', icon: Icons.celebration, onTap: () => go(context, const OccasionsScreen()))),
        const SizedBox(width: 8),
        Expanded(child: Pill('Try-On', icon: Icons.person, onTap: () => go(context, const TryOnScreen()))),
      ]),
    ]);
  }
}
