import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../services/engagement.dart';
import '../theme.dart';
import 'closet.dart';
import 'insights.dart';
import 'planner.dart';
import 'shop.dart';
import 'stylist.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with SingleTickerProviderStateMixin {
  // Order matches Tabs.closet … Tabs.insights; Shop sits in the centre.
  static const tabs = [
    (Icons.checkroom, 'Closet'), (Icons.calendar_month, 'Planner'), (Icons.storefront, 'Shop'), (Icons.auto_awesome, 'AI Stylist'), (Icons.insights, 'Insights'),
  ];
  late final glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      glow.stop();
      glow.value = .5;
    } else if (!glow.isAnimating) {
      glow.repeat(reverse: true);
    }
  }

  @override
  void dispose() { glow.dispose(); super.dispose(); }

  void _go(int n) {
    if (n != ref.read(tabProvider)) maybeAskForReview(context, ref, ReviewTrigger.navigation);
    ref.read(tabProvider.notifier).go(n);
  }

  Widget _icon(int n, bool on) {
    if (n != Tabs.shop) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        decoration: BoxDecoration(color: on ? context.tint : Colors.transparent, borderRadius: BorderRadius.circular(16)),
        child: Icon(tabs[n].$1, size: 24, color: on ? context.onTint : C.grey),
      );
    }
    return AnimatedBuilder(
      animation: glow,
      builder: (_, child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFE2C275), gold]),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: const Color(0xFFE2B04A).withValues(alpha: .25 + .35 * glow.value), blurRadius: 6 + 8 * glow.value)],
        ),
        child: child,
      ),
      child: const Icon(Icons.storefront, size: 24, color: Colors.white),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = ref.watch(tabProvider);
    final pages = [ClosetScreen(onTab: _go), const PlannerScreen(), const ShopScreen(), const StylistScreen(), const InsightsScreen()];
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
                      onTap: () => _go(n),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        _icon(n, i == n),
                        const SizedBox(height: 4),
                        Text(tabs[n].$2, maxLines: 1, overflow: TextOverflow.fade, softWrap: false,
                            style: TextStyle(fontSize: 11, fontWeight: i == n || n == Tabs.shop ? FontWeight.w700 : FontWeight.w500,
                                color: n == Tabs.shop ? gold : i == n ? context.onTint : C.grey)),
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
