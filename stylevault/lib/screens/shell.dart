import 'package:material_ui/material_ui.dart';
import '../theme.dart';
import 'home.dart';
import 'insights.dart';
import 'planner.dart';
import 'stylist.dart';
import 'wardrobe.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  static const tabs = [
    (Icons.home_rounded, 'Home'), (Icons.checkroom, 'Wardrobe'), (Icons.calendar_month, 'Planner'),
    (Icons.auto_awesome, 'AI Stylist'), (Icons.insights, 'Insights'),
  ];
  @override
  Widget build(BuildContext context) {
    final pages = [HomeScreen(onTab: (n) => setState(() => i = n)), const WardrobeScreen(), const PlannerScreen(), const StylistScreen(), const InsightsScreen()];
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: KeyedSubtree(key: ValueKey(i), child: pages[i]),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(color: Theme.of(context).cardColor, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 16)]),
        child: SafeArea(
          top: false,
          child: Row(children: [
            for (var n = 0; n < tabs.length; n++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => i = n),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: i == n ? C.green : Colors.transparent, borderRadius: BorderRadius.circular(18)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(tabs[n].$1, size: 22, color: i == n ? Colors.white : C.grey),
                      Text(tabs[n].$2, style: TextStyle(fontSize: 10.5, color: i == n ? Colors.white : C.grey)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
