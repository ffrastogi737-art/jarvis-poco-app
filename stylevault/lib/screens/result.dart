import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/flatlay.dart';

class ResultScreen extends ConsumerStatefulWidget {
  final Request request;
  final Outfit? initial;
  const ResultScreen({super.key, required this.request, this.initial});
  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  LookSession? session;
  Outfit? outfit;
  String? message;
  String? savedId;
  bool worn = false;
  final shot = GlobalKey();

  @override
  void initState() {
    super.initState();
    final w = ref.read(wardrobeProvider).value ?? [];
    message = missingFor(w);
    if (message == null) {
      final e = OutfitEngine();
      session = LookSession(e, e.rank(w, widget.request));
      outfit = widget.initial ?? session!.first();
    }
  }

  void another() {
    final o = session?.next();
    if (o == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("That's every combination from your wardrobe — add more clothes for more looks.")));
      return;
    }
    setState(() { outfit = o; savedId = null; worn = false; });
  }

  Future<void> toggleSave() async {
    final n = ref.read(looksProvider.notifier);
    if (savedId != null) {
      await n.remove(savedId!);
      setState(() => savedId = null);
    } else {
      final id = await n.add(outfit!, widget.request);
      setState(() => savedId = id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = outfit;
    return Scaffold(
      appBar: AppBar(title: Text('Outfit Result', style: heading(22)), actions: [
        if (o != null) IconButton(onPressed: () => shareFlatLay(shot), icon: const Icon(Icons.ios_share)),
        if (o != null) IconButton(onPressed: toggleSave, icon: Icon(savedId != null ? Icons.favorite : Icons.favorite_border, color: savedId != null ? Colors.redAccent : null)),
      ]),
      body: o == null
          ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(message ?? 'No outfit found for this occasion.', textAlign: TextAlign.center, style: const TextStyle(color: C.grey))))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(12)), child: const Text('From Your Wardrobe ✓', style: TextStyle(color: Colors.white, fontSize: 11)))),
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(24), child: FlatLay(o, boundary: shot)),
              const SizedBox(height: 16),
              Text(S.whyWorks, style: heading(20)),
              const SizedBox(height: 6),
              Text(o.why, style: const TextStyle(color: C.grey, height: 1.4)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [for (final t in o.tags) Tag(t)]),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: Pill(savedId != null ? 'Saved ♥' : 'Save Look ♥', onTap: toggleSave)),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: PrimaryButton('Try Another', icon: Icons.refresh, sparkle: false, onTap: another)),
              ]),
              const SizedBox(height: 12),
              PrimaryButton(worn ? 'Marked as worn ✓' : 'Mark as worn today', sparkle: false, onTap: worn ? null : () async {
                await ref.read(looksProvider.notifier).wear(o, widget.request);
                if (mounted) setState(() => worn = true);
              }),
            ]),
    );
  }
}
