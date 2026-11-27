import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';

class StylistScreen extends StatelessWidget {
  const StylistScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final look = partyLook;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(children: [
          const Icon(Icons.auto_awesome, color: C.gold), const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AI Personal Stylist', style: serif(22)),
            const Row(children: [Icon(Icons.circle, size: 8, color: Colors.green), SizedBox(width: 4), Flexible(child: Text('Online • Your Fashion Assistant', overflow: TextOverflow.ellipsis, style: TextStyle(color: C.grey, fontSize: 12)))]),
          ])),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Align(alignment: Alignment.centerRight, child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: C.green, borderRadius: BorderRadius.circular(18)), child: const Text('What should I wear for a birthday party?', style: TextStyle(color: Colors.white)))),
          const SizedBox(height: 14),
          const Text("Here's a stylish birthday look from your wardrobe:"),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12), decoration: cardDeco(context),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ItemRow(look.items, size: 64),
              const SizedBox(height: 10),
              const Wrap(spacing: 8, runSpacing: 6, children: [Tag('Stylish'), Tag('Party Ready'), Tag('From My Wardrobe')]),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), decoration: cardDeco(context, r: 30), child: const Row(children: [Expanded(child: Text('Ask anything about style...', style: TextStyle(color: C.grey))), Icon(Icons.mic_none, color: C.grey)]))),
          const SizedBox(width: 8),
          const CircleAvatar(radius: 24, backgroundColor: C.green, child: Icon(Icons.arrow_forward, color: Colors.white)),
        ]),
      ),
    ]);
  }
}
