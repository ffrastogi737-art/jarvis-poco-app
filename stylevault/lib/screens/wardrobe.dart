import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'add_clothing.dart';

class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({super.key});
  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  Cat? filter;
  @override
  Widget build(BuildContext context) {
    final items = demoItems.where((i) => filter == null || i.cat == filter).toList();
    int n(Cat c) => demoItems.where((i) => i.cat == c).length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        const Expanded(child: Heading(S.wardrobe, sub: S.wardrobeSub)),
        const Icon(Icons.search), const SizedBox(width: 14), const Icon(Icons.filter_alt_outlined),
      ]),
      const SizedBox(height: 14),
      SizedBox(
        height: 38,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Pill('All (${demoItems.length})', selected: filter == null, onTap: () => setState(() => filter = null)),
          for (final c in Cat.values) ...[
            const SizedBox(width: 8),
            Pill('${c.name[0].toUpperCase()}${c.name.substring(1)} (${n(c)})', selected: filter == c, onTap: () => setState(() => filter = c)),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      GridView.builder(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10),
        itemBuilder: (_, i) => LayoutBuilder(builder: (_, c) => ItemTile(items[i], size: c.maxWidth, showFav: true)),
      ),
      const SizedBox(height: 16),
      GreenButton(S.addClothing, icon: Icons.add, sparkle: false, onTap: () => go(context, const AddClothingScreen())),
      const SizedBox(height: 12),
      Row(children: [
        for (final o in [(Icons.photo_camera_outlined, 'Camera', false), (Icons.image_outlined, 'Gallery', false), (Icons.center_focus_strong, 'AI Scan', true)])
          Expanded(
            child: GestureDetector(
              onTap: () => go(context, const AddClothingScreen()),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: cardDeco(context, r: 18),
                child: Column(children: [
                  Icon(o.$1, color: C.green),
                  Text(o.$2, style: const TextStyle(fontSize: 12)),
                  if (o.$3) Container(margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: C.gold, borderRadius: BorderRadius.circular(8)), child: const Text('NEW', style: TextStyle(fontSize: 9, color: Colors.white))),
                ]),
              ),
            ),
          ),
      ]),
    ]);
  }
}
