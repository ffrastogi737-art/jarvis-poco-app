import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'result.dart';

class OccasionsScreen extends StatelessWidget {
  const OccasionsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Occasion Styling', style: serif(22))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Get the perfect look for every occasion', style: TextStyle(color: C.grey)),
          const SizedBox(height: 14),
          GridView.count(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .75,
            children: [
              for (final o in occasions)
                GestureDetector(
                  onTap: () => go(context, ResultScreen(look: o.$1 == 'Party' || o.$1 == 'Birthday' ? partyLook : todayLook)),
                  child: Container(
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [o.$3, o.$3.withValues(alpha: .6)], begin: Alignment.topCenter, end: Alignment.bottomCenter), borderRadius: BorderRadius.circular(20)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Icon(o.$2, color: C.gold, size: 28), const SizedBox(height: 6),
                      Text(o.$1, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 12),
                    ]),
                  ),
                ),
            ],
          ),
        ]),
      );
}
