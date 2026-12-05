import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'add_clothing.dart';
import 'result.dart';

class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});
  static const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'], mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String f(DateTime d) => '${d.day} ${mo[d.month - 1]}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(planProvider);
    final wx = ref.watch(weatherProvider).value ?? Weather.fallback;
    final n = ref.read(planProvider.notifier);
    final days = plan.value;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Heading('Weekly Outfit Planner', sub: days == null ? '' : '${wd[0]}, ${f(days.first.date)} – ${wd[6]}, ${f(days.last.date)}'),
      const SizedBox(height: 14),
      if (days == null) ...[for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.only(bottom: 10), child: Shimmer(h: 66))]
      else ...[
        for (var i = 0; i < 7; i++) _row(context, ref, i, days[i], wx),
        const SizedBox(height: 10),
        PrimaryButton('Regenerate Weekly Plan', icon: Icons.refresh, sparkle: false, onTap: n.regenerate),
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Tap a day to open it • tap the activity to change it • tap the lock to keep a day', textAlign: TextAlign.center, style: TextStyle(color: C.grey, fontSize: 11))),
      ],
    ]);
  }

  Widget _row(BuildContext context, WidgetRef ref, int i, PlanDay d, Weather wx) {
    final o = d.outfit, n = ref.read(planProvider.notifier);
    return GestureDetector(
      onTap: () => o == null ? go(context, const AddClothingScreen()) : go(context, ResultScreen(request: Request(activityOccasion[d.activity] ?? 'Casual Outing', style: '', temp: wx.tempOn(d.date), date: d.date), initial: o)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12), decoration: cardDeco(context, r: 18),
        child: Row(children: [
          SizedBox(width: 52, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(wd[i], style: const TextStyle(fontWeight: FontWeight.w700)), Text(f(d.date), style: const TextStyle(color: C.grey, fontSize: 11))])),
          Icon(wx.icon, color: C.accent, size: 22), const SizedBox(width: 6),
          SizedBox(
            width: 84,
            child: PopupMenuButton<String>(
              onSelected: (a) => n.setActivity(i, a),
              itemBuilder: (_) => [for (final a in activityOptions) PopupMenuItem(value: a, child: Text(a))],
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${wx.tempOn(d.date).round()}°C', style: const TextStyle(fontSize: 12)), Row(children: [Flexible(child: Text(d.activity, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: C.grey))), const Icon(Icons.expand_more, size: 14, color: C.grey)])]),
            ),
          ),
          const Spacer(),
          if (o != null) ...[ItemTile(o.primary!, size: 42), if (o.secondary != null) ...[const SizedBox(width: 6), ItemTile(o.secondary!, size: 42)]]
          else const Text('Add clothes', style: TextStyle(fontSize: 11, color: C.grey)),
          IconButton(visualDensity: VisualDensity.compact, onPressed: o == null ? null : () => n.toggleLock(i), icon: Icon(d.locked ? Icons.lock : Icons.lock_open, size: 20, color: d.locked ? C.accent : C.grey)),
        ]),
      ),
    );
  }
}
