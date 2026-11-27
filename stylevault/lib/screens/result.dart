import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ResultScreen extends StatefulWidget {
  final Look look;
  const ResultScreen({super.key, required this.look});
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  bool saved = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Outfit Result', style: serif(22)), actions: [
          IconButton(onPressed: () => setState(() => saved = !saved), icon: Icon(saved ? Icons.favorite : Icons.favorite_border)),
          IconButton(onPressed: () {}, icon: const Icon(Icons.ios_share)),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Container(
                height: 300, decoration: BoxDecoration(color: C.green.withValues(alpha: .1), borderRadius: BorderRadius.circular(24)),
                child: Stack(children: [
                  Center(child: Column(mainAxisSize: MainAxisSize.min, children: [for (final i in widget.look.items.take(3)) Padding(padding: const EdgeInsets.all(4), child: ItemTile(i, size: 70))])),
                  Positioned(top: 10, left: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: C.green, borderRadius: BorderRadius.circular(12)), child: const Text('From Your Wardrobe ✓', style: TextStyle(color: Colors.white, fontSize: 11)))),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Outfit Items', style: TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8),
              for (final i in widget.look.items) Padding(padding: const EdgeInsets.only(bottom: 8), child: ItemTile(i, size: 48)),
            ]),
          ]),
          const SizedBox(height: 16),
          Text(S.whyWorks, style: serif(20)),
          const SizedBox(height: 6),
          const Text('A clean, balanced and versatile look. The olive shirt with cream trousers creates a refined contrast, perfect for office or casual meetings.', style: TextStyle(color: C.grey, height: 1.4)),
          const SizedBox(height: 10),
          const Wrap(spacing: 8, runSpacing: 6, children: [Tag('Colour Harmony'), Tag('Weather Ready'), Tag('Comfortable')]),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Pill(saved ? 'Saved ♥' : 'Save Look ♥', onTap: () => setState(() => saved = !saved))),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: GreenButton('Try Another', icon: Icons.refresh, sparkle: false, onTap: () => Navigator.pop(context))),
          ]),
        ]),
      );
}
