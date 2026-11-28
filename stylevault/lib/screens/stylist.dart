import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../services/ai.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ChatMsg {
  final bool user;
  final String text;
  final Outfit? outfit;
  final bool ai;
  const ChatMsg(this.user, this.text, [this.outfit, this.ai = false]);
}

class ChatNotifier extends Notifier<List<ChatMsg>> {
  @override
  List<ChatMsg> build() => const [ChatMsg(false, 'Hi Krishna! Ask me what to wear — e.g. "birthday party", "office meeting" or "kal shaadi hai".')];

  Future<void> send(WidgetRef r, String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    state = [...state, ChatMsg(true, q)];
    final occ = parseOccasion(q), w = ref.read(wardrobeProvider).value ?? [], miss = missingFor(w);
    if (miss != null) { state = [...state, ChatMsg(false, miss)]; return; }
    String? note;
    final gem = await ref.read(geminiProvider.future);
    if (gem != null) {
      try {
        final wx = ref.read(weatherProvider).value ?? Weather.fallback;
        final look = await gem.suggest(w, makeRequest(r, occ ?? 'Casual Outing'), wx, question: q);
        state = [...state, ChatMsg(false, look.reply, look.outfit, true)];
        return;
      } catch (e) {
        note = 'Gemini could not answer just now, so this one is from the on-device stylist.';
      }
    }
    if (occ == null) { state = [...state, ChatMsg(false, '${note == null ? '' : '$note '}Tell me the occasion — party, office, wedding, date, college, festival, travel or a casual outing.')]; return; }
    final e = OutfitEngine(), o = e.pick(e.rank(w, makeRequest(r, occ)));
    if (o == null) { state = [...state, const ChatMsg(false, 'I could not build an outfit for that yet.')]; return; }
    state = [...state, ChatMsg(false, "${note == null ? '' : '$note '}Here's a stylish $occ look from your wardrobe. ${o.why}", o)];
  }
}

final chatProvider = NotifierProvider<ChatNotifier, List<ChatMsg>>(ChatNotifier.new);

class StylistScreen extends ConsumerStatefulWidget {
  const StylistScreen({super.key});
  @override
  ConsumerState<StylistScreen> createState() => _StylistScreenState();
}

class _StylistScreenState extends ConsumerState<StylistScreen> {
  final input = TextEditingController(), scroll = ScrollController();
  bool busy = false;

  Future<void> send() async {
    final t = input.text;
    if (busy || t.trim().isEmpty) return;
    input.clear();
    setState(() => busy = true);
    await ref.read(chatProvider.notifier).send(ref, t);
    if (!mounted) return;
    setState(() => busy = false);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  void dispose() { input.dispose(); scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(chatProvider);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(children: [
          const Icon(Icons.auto_awesome, color: C.accent), const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AI Personal Stylist', style: heading(22)),
            const Row(children: [Icon(Icons.circle, size: 8, color: Colors.green), SizedBox(width: 4), Flexible(child: Text('Online • Your Fashion Assistant', overflow: TextOverflow.ellipsis, style: TextStyle(color: C.grey, fontSize: 12)))]),
          ])),
        ]),
      ),
      Expanded(
        child: ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
          for (final m in msgs) ...[
            if (m.user)
              Align(alignment: Alignment.centerRight, child: Container(margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(18)), child: Text(m.text, style: const TextStyle(color: Colors.white))))
            else ...[
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(m.text)),
              if (m.outfit != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(12), decoration: cardDeco(context),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ItemRow(m.outfit!.items, size: 64),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 6, children: [const Tag('From My Wardrobe'), if (m.ai) const Tag('Gemini'), for (final t in m.outfit!.tags.take(3)) Tag(t)]),
                  ]),
                ),
            ],
          ],
          if (busy) const Padding(padding: EdgeInsets.only(bottom: 14), child: Shimmer(h: 40)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16), decoration: cardDeco(context, r: 30), child: TextField(controller: input, onSubmitted: (_) => send(), textInputAction: TextInputAction.send, decoration: const InputDecoration(hintText: 'Ask anything about style...', border: InputBorder.none, filled: false)))),
          const SizedBox(width: 8),
          GestureDetector(onTap: send, child: const CircleAvatar(radius: 24, backgroundColor: C.primary, child: Icon(Icons.arrow_forward, color: Colors.white))),
        ]),
      ),
    ]);
  }
}
