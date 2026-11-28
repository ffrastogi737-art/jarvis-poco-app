import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'result.dart';

class SavedOutfitsScreen extends ConsumerWidget {
  const SavedOutfitsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(wardrobeProvider).value ?? [];
    final looks = (ref.watch(looksProvider).value ?? []).where((l) => l.isSaved).toList().reversed.toList();
    return Scaffold(
      appBar: AppBar(title: Text('Saved Outfits', style: heading(22))),
      body: looks.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Tap ♥ on any look to save it here.', style: TextStyle(color: C.grey))))
          : ListView.separated(
              padding: const EdgeInsets.all(16), itemCount: looks.length, separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final l = looks[i], o = outfitFrom(w, l.itemIds.join(','), 0, l.why);
                return GestureDetector(
                  onTap: o.items.isEmpty ? null : () => go(context, ResultScreen(request: Request(l.occasion.isEmpty ? 'Casual Outing' : l.occasion, date: DateTime.now()), initial: o)),
                  child: Container(
                    padding: const EdgeInsets.all(12), decoration: cardDeco(context),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(l.occasion.isEmpty ? 'Look' : l.occasion, style: const TextStyle(fontWeight: FontWeight.w700))),
                        IconButton(tooltip: 'Remove', onPressed: () => ref.read(looksProvider.notifier).remove(l.id), icon: const Icon(Icons.delete_outline)),
                      ]),
                      if (o.items.isEmpty) const Text('These items were deleted.', style: TextStyle(color: C.grey)) else ItemRow(o.items, size: 64),
                    ]),
                  ),
                );
              },
            ),
    );
  }
}
