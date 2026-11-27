import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'generator.dart';
import 'occasions.dart';
import 'result.dart';
import 'tryon.dart';

class HomeScreen extends StatefulWidget {
  final void Function(int) onTab;
  const HomeScreen({super.key, required this.onTab});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool saved = false;
  @override
  Widget build(BuildContext context) {
    final look = todayLook;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text('${S.greeting}, ${S.userName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(22))),
              const SizedBox(width: 6), const Icon(Icons.workspace_premium, color: C.gold, size: 22),
            ]),
            const Text('Thu, 27 Nov', style: TextStyle(color: C.grey)),
          ]),
        ),
        const Icon(Icons.notifications_none), const SizedBox(width: 10),
        const CircleAvatar(backgroundColor: C.green, child: Text('K', style: TextStyle(color: Colors.white))),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14), decoration: cardDeco(context),
        child: Row(children: [
          const Icon(Icons.wb_cloudy, color: C.gold, size: 36), const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(S.city, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('22°C', style: serif(26)),
            const Text('Partly Cloudy', style: TextStyle(color: C.grey, fontSize: 12)),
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
          const Wrap(spacing: 8, children: [Text('Smart Casual', style: TextStyle(color: C.gold)), Text('• Office', style: TextStyle(color: Colors.white70)), Text('• Comfortable', style: TextStyle(color: Colors.white70))]),
          const SizedBox(height: 16),
          ItemRow(look.items, size: 58),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: () => go(context, ResultScreen(look: look)),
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
              onPressed: () => setState(() => saved = !saved),
              icon: Icon(saved ? Icons.favorite : Icons.favorite_border, color: saved ? Colors.redAccent : Colors.white),
            ),
          ]),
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
