import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../services/engagement.dart';
import '../theme.dart';
import 'closet.dart';
import 'insights.dart';
import 'planner.dart';
import 'stylist.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int i = 0;
  static const tabs = [
    (Icons.checkroom, 'Closet'), (Icons.calendar_month, 'Planner'), (Icons.auto_awesome, 'AI Stylist'), (Icons.insights, 'Insights'),
  ];
  @override
  Widget build(BuildContext context) {
    final pages = [ClosetScreen(onTab: (n) => setState(() => i = n)), const PlannerScreen(), const StylistScreen(), const InsightsScreen()];
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: KeyedSubtree(key: ValueKey(i), child: pages[i]),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: Theme.of(context).cardColor, border: Border(top: BorderSide(color: Theme.of(context).dividerColor))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              for (var n = 0; n < tabs.length; n++)
                Expanded(
                  child: Semantics(
                    button: true, selected: i == n, label: tabs[n].$2,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (n != i) maybeAskForReview(context, ref, ReviewTrigger.navigation);
                        setState(() => i = n);
                      },
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                          decoration: BoxDecoration(color: i == n ? context.tint : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                          child: Icon(tabs[n].$1, size: 24, color: i == n ? context.onTint : C.grey),
                        ),
                        const SizedBox(height: 4),
                        Text(tabs[n].$2, style: TextStyle(fontSize: 11.5, fontWeight: i == n ? FontWeight.w700 : FontWeight.w500, color: i == n ? context.onTint : C.grey)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
