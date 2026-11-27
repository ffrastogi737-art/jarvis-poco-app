import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int tab = 0, style = 0, fit = 1;
  static const styles = ['Minimalist Rich', 'Old Money', 'Quiet Luxury', 'Smart Casual', 'Streetwear', 'Indian Ethnic'];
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

  List<Widget> _profile() => [
        Text('My Style Identity', style: serif(18)), const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [for (var i = 0; i < styles.length; i++) Pill(styles[i], selected: style == i, onTap: () => setState(() => style = i))]),
        const SizedBox(height: 16), Text('Favourite Colours', style: serif(18)), const SizedBox(height: 8),
        Row(children: [for (final c in [olive, navy, cream, white, burgundy, const Color(0xFFE0A820)]) _dot(c)]),
        const SizedBox(height: 16), Text('Fit Preference', style: serif(18)), const SizedBox(height: 8),
        Row(children: [for (var i = 0; i < 3; i++) Expanded(child: Padding(padding: const EdgeInsets.only(right: 8), child: Pill(['Regular', 'Tailored', 'Relaxed'][i], selected: fit == i, onTap: () => setState(() => fit = i))))]),
        const SizedBox(height: 16), Text('My Occasions', style: serif(18)), const SizedBox(height: 4),
        const Text('Office, Party, Date, Travel', style: TextStyle(color: C.grey)),
      ];

  List<Widget> _insights() => [
        Row(children: [
          SizedBox(width: 110, height: 110, child: Stack(alignment: Alignment.center, children: [
            const SizedBox(width: 110, height: 110, child: CircularProgressIndicator(value: .78, strokeWidth: 10, color: C.green, backgroundColor: Color(0x22000000))),
            Column(mainAxisSize: MainAxisSize.min, children: [Text('78%', style: serif(24)), const Text('Wardrobe Usage', style: TextStyle(fontSize: 9, color: C.grey))]),
          ])),
          const Spacer(),
          Flexible(child: _stat('52', 'Total Items')), const SizedBox(width: 16), Flexible(child: _stat('41', 'Looks Created')),
        ]),
        const SizedBox(height: 18), Text('Most Worn', style: serif(18)), const SizedBox(height: 8),
        ItemRow([byName('Olive Shirt'), byName('Cream Trousers'), byName('White Sneakers')], size: 56),
        const SizedBox(height: 16), Text('Least Used', style: serif(18)), const SizedBox(height: 8),
        ItemRow([byName('Navy Polo'), byName('Cream Sweater'), byName('Black Trousers')], size: 56),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: C.green.withValues(alpha: .1), borderRadius: BorderRadius.circular(18)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(Icons.lightbulb_outline, color: C.gold, size: 18), SizedBox(width: 6), Text('Insight', style: TextStyle(fontWeight: FontWeight.w700))]),
            SizedBox(height: 4), Text(S.insight, style: TextStyle(color: C.grey, height: 1.4)),
          ]),
        ),
      ];

  Widget _dot(Color c) => Container(margin: const EdgeInsets.only(right: 10), width: 30, height: 30, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: C.grey.withValues(alpha: .3))));
  Widget _stat(String n, String l) => FittedBox(fit: BoxFit.scaleDown, child: Column(children: [Text(n, style: serif(26)), Text(l, style: const TextStyle(fontSize: 10, color: C.grey))]));
}
