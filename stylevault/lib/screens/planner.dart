import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'result.dart';

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({super.key});
  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends State<PlannerScreen> {
  final locked = <int>{};
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        const Heading('Weekly Outfit Planner', sub: 'Mon, 24 Nov – Sun, 30 Nov'),
        const SizedBox(height: 14),
        for (var i = 0; i < weekPlan.length; i++) _row(i, weekPlan[i]),
        const SizedBox(height: 10),
        GreenButton('Regenerate Weekly Plan', icon: Icons.refresh, sparkle: false, onTap: () {}),
      ]);

  Widget _row(int i, DayRow d) => GestureDetector(
        onTap: () => go(context, ResultScreen(look: Look(d.activity, [d.top, d.bottom]))),
        onLongPress: () => setState(() => locked.contains(i) ? locked.remove(i) : locked.add(i)),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12), decoration: cardDeco(context, r: 18),
          child: Row(children: [
            SizedBox(width: 52, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.day, style: const TextStyle(fontWeight: FontWeight.w700)), Text(d.date, style: const TextStyle(color: C.grey, fontSize: 11))])),
            Icon(d.weather, color: C.gold, size: 22), const SizedBox(width: 6),
            SizedBox(width: 78, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d.temp, style: const TextStyle(fontSize: 12)), Text(d.activity, style: const TextStyle(fontSize: 11, color: C.grey))])),
            const Spacer(),
            ItemTile(d.top, size: 42), const SizedBox(width: 6), ItemTile(d.bottom, size: 42),
            const SizedBox(width: 6),
            Icon(locked.contains(i) ? Icons.lock : Icons.chevron_right, size: 20, color: locked.contains(i) ? C.gold : C.grey),
          ]),
        ),
      );
}
