import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../data/demo.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'add_clothing.dart';

class WardrobeScreen extends ConsumerStatefulWidget {
  const WardrobeScreen({super.key});
  @override
  ConsumerState<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends ConsumerState<WardrobeScreen> {
  Cat? filter;
  String q = '';
  bool searching = false;

  void add(ImageSource? src, {Item? edit}) => go(context, AddClothingScreen(source: src, editing: edit));

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(wardrobeProvider).value ?? [];
    final items = all.where((i) => (filter == null || i.cat == filter) && (q.isEmpty || '${i.name} ${i.colorName} ${i.subType}'.toLowerCase().contains(q.toLowerCase()))).toList();
    int n(Cat c) => all.where((i) => i.cat == c).length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        const Expanded(child: Heading(S.wardrobe, sub: S.wardrobeSub)),
        IconButton(onPressed: () => setState(() { searching = !searching; q = ''; }), icon: const Icon(Icons.search)),
        PopupMenuButton<String>(
          onSelected: (_) => ref.read(wardrobeProvider.notifier).clearDemo(),
          itemBuilder: (_) => const [PopupMenuItem(value: 'demo', child: Text('Clear demo data'))],
        ),
      ]),
      if (searching) TextField(autofocus: true, onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(hintText: 'Search name, colour, type', prefixIcon: Icon(Icons.search))),
      const SizedBox(height: 14),
      SizedBox(
        height: 38,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          Pill('All (${all.length})', selected: filter == null, onTap: () => setState(() => filter = null)),
          for (final c in Cat.values) ...[
            const SizedBox(width: 8),
            Pill('${c.name[0].toUpperCase()}${c.name.substring(1)} (${n(c)})', selected: filter == c, onTap: () => setState(() => filter = c)),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (items.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nothing here yet — add your first piece!', style: TextStyle(color: C.grey)))),
      GridView.builder(
        shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: items.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _sheet(items[i]),
          child: LayoutBuilder(builder: (_, c) => Stack(children: [
            ItemTile(items[i], size: c.maxWidth),
            Positioned(right: 4, bottom: 4, child: GestureDetector(
              onTap: () => ref.read(wardrobeProvider.notifier).toggleFav(items[i]),
              child: Padding(padding: const EdgeInsets.all(4), child: Icon(items[i].fav ? Icons.favorite : Icons.favorite_border, size: 18, color: items[i].fav ? Colors.redAccent : C.grey)),
            )),
          ])),
        ),
      ),
      const SizedBox(height: 16),
      GreenButton(S.addClothing, icon: Icons.add, sparkle: false, onTap: () => add(null)),
      const SizedBox(height: 12),
      Row(children: [
        for (final o in [(Icons.photo_camera_outlined, 'Camera', ImageSource.camera, false), (Icons.image_outlined, 'Gallery', ImageSource.gallery, false), (Icons.center_focus_strong, 'AI Scan', ImageSource.camera, true)])
          Expanded(
            child: GestureDetector(
              onTap: () => add(o.$3),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: cardDeco(context, r: 18),
                child: Column(children: [
                  Icon(o.$1, color: C.green),
                  Text(o.$2, style: const TextStyle(fontSize: 12)),
                  if (o.$4) Container(margin: const EdgeInsets.only(top: 2), padding: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: C.gold, borderRadius: BorderRadius.circular(8)), child: const Text('NEW', style: TextStyle(fontSize: 9, color: Colors.white))),
                ]),
              ),
            ),
          ),
      ]),
    ]);
  }

  void _sheet(Item i) => showModalBottomSheet(
        context: context,
        builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(i.name, style: serif(18)), subtitle: Text('${i.colorName} • ${i.subType.isEmpty ? i.cat.name : i.subType}')),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Edit'), onTap: () { Navigator.pop(context); add(null, edit: i); }),
          ListTile(leading: const Icon(Icons.delete_outline, color: Colors.redAccent), title: const Text('Delete'), onTap: () { Navigator.pop(context); ref.read(wardrobeProvider.notifier).delete(i); }),
        ])),
      );
}
