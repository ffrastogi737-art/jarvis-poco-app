import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/profile.dart';
import '../backend/retail.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../services/ai.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'pass.dart';
import 'result.dart';

class ChatMsg {
  final bool user;
  final String text;
  final Outfit? outfit;
  final bool ai;
  final String? note; // small grey line, e.g. why Gemini was not used
  const ChatMsg(this.user, this.text, [this.outfit, this.ai = false, this.note]);
}

class ChatNotifier extends Notifier<List<ChatMsg>> {
  @override
  List<ChatMsg> build() => [ChatMsg(false, 'Hi ${ref.read(profileProvider).value?.firstName ?? 'there'}! Ask me what to wear — e.g. "birthday party", "office meeting" or "kal shaadi hai".')];

  LookSession? _session; // on-device fallback for "another one"
  static final _refine = RegExp(r'\b(another|different|other|else|change|more|less|dusra|doosra|dusri|aur koi|koi aur|nahi|nhi|pasand)\b', caseSensitive: false);

  Future<void> send(WidgetRef r, String q) async {
    q = q.trim();
    if (q.isEmpty) return;
    final profile = ref.read(profileProvider).value ?? const UserProfile();
    String line(ChatMsg m) => m.user
        ? '${profile.firstName}: ${m.text}'
        : 'Stylist: ${m.text}${m.outfit == null ? '' : ' [suggested ids ${m.outfit!.items.map((i) => i.id).join(',')}: ${m.outfit!.items.map((i) => i.name).join(', ')}]'}';
    final history = [for (final m in state.skip(1).toList().reversed.take(10).toList().reversed) line(m)];
    final refine = _refine.hasMatch(q);
    state = [...state, ChatMsg(true, q)];
    final occ = parseOccasion(q), w = ref.read(wardrobeProvider).value ?? [], miss = missingFor(w);
    if (RegExp(r'^\s*(hi+|hello|hey+|namaste|yo|good (morning|evening|afternoon))\b', caseSensitive: false).hasMatch(q) && occ == null) {
      // A plain greeting needs no AI (and must not use up the free daily AI calls).
      state = [...state, ChatMsg(false, "Hi ${profile.firstName}! 👋 Tell me where you're headed — office, a party, a date, a wedding — and I'll pick an outfit from your closet.")];
      return;
    }
    String? note;
    if (miss == null) {
      try {
        final wx = ref.read(weatherProvider).value ?? Weather.fallback;
        final avoid = refine ? [for (final m in state) if (m.outfit != null) {for (final i in m.outfit!.items) ?i.id}] : <Set<String>>[];
        final look = await ref.read(aiClientProvider).suggest(w, makeRequest(r, occ ?? 'Casual Outing'), wx, profile, question: q, history: history, avoid: avoid);
        state = [...state, ChatMsg(false, look.reply, look.outfit, true)];
        return;
      } catch (e) {
        note = '$e — answered on-device instead.';
      }
    }
    if (refine && occ == null && _session != null) {
      final o = _session!.next();
      state = [...state, ChatMsg(false, o == null ? "That's every combination I can make for this from your closet — add a few more pieces for new ideas." : 'No problem — how about this instead? ${o.why}', o, false, note)];
      return;
    }
    if (miss != null) { state = [...state, ChatMsg(false, miss, null, false, note)]; return; }
    if (occ == null) { state = [...state, ChatMsg(false, 'Tell me the occasion — party, office, wedding, date, college, festival, travel or a casual outing.', null, false, note)]; return; }
    final e = OutfitEngine();
    _session = LookSession(e, e.rank(w, makeRequest(r, occ)));
    final o = _session!.first();
    if (o == null) { state = [...state, ChatMsg(false, 'I could not build an outfit for that yet.', null, false, note)]; return; }
    state = [...state, ChatMsg(false, "Here's a stylish $occ look from your wardrobe. ${o.why}", o, false, note)];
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
          const LookPlanner(),
          const SizedBox(height: 16),
          for (final m in msgs) ...[
            if (m.user)
              Align(alignment: Alignment.centerRight, child: Container(margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(18)), child: Text(m.text, style: const TextStyle(color: Colors.white))))
            else ...[
              Padding(padding: EdgeInsets.only(bottom: m.note == null ? 10 : 4), child: Text(m.text)),
              if (m.note != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(m.note!, style: const TextStyle(color: C.grey, fontSize: 11.5))),
              if (m.outfit != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(12), decoration: cardDeco(context),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ItemRow(m.outfit!.items, size: 64),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 6, children: [const Tag('From My Wardrobe'), if (m.ai) const Tag('AI Stylist'), for (final t in m.outfit!.tags.take(3)) Tag(t)]),
                  ]),
                ),
            ],
          ],
          if (!busy && msgs.length > 1 && !msgs.last.user && msgs.last.outfit != null)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final q in ['Another option', 'More formal', 'More casual'])
                ActionChip(label: Text(q), avatar: const Icon(Icons.auto_awesome, size: 16, color: C.primary), onPressed: () { input.text = q; send(); }),
            ]),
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

/// Quick look planning above the chat: festival card, occasion chips, an event planner and an optional jewellery tone.
class LookPlanner extends ConsumerStatefulWidget {
  const LookPlanner({super.key});
  @override
  ConsumerState<LookPlanner> createState() => _LookPlannerState();
}

class _LookPlannerState extends ConsumerState<LookPlanner> {
  static const chips = [('Wedding', 'Wedding'), ('Festival/Puja', 'Festival'), ('Party', 'Party'), ('Office', 'Office'), ('Casual', 'Casual Outing')];
  String tone = '';

  void _open(String occasion, {String event = '', DateTime? date}) {
    final base = makeRequest(ref, occasion);
    go(context, ResultScreen(
      request: Request(occasion, style: base.style, temp: base.temp, date: date ?? base.date),
      plan: LookPlan(event: event, tone: tone),
    ));
  }

  Future<void> _event() async {
    final text = TextEditingController();
    var date = DateTime.now().add(const Duration(days: 1));
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
      title: const Text('Plan for an event'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: text, autofocus: true, textCapitalization: TextCapitalization.sentences, maxLength: 80,
            decoration: const InputDecoration(labelText: 'What is it?', hintText: "e.g. Cousin's sangeet")),
        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event), title: Text('${date.day}/${date.month}/${date.year}'), trailing: const Text('Change'),
            onTap: () async {
              final d = await showDatePicker(context: c, initialDate: date, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
              if (d != null) set(() => date = d);
            }),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, text.text.trim().isNotEmpty), child: const Text('Style me')),
      ],
    )));
    final what = text.text.trim();
    text.dispose();
    if (ok == true && mounted) _open(parseOccasion(what) ?? 'Party', event: '$what on ${date.day}/${date.month}/${date.year}', date: date);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final p = ref.watch(profileProvider).value;
    final fest = nextFestival(ref.watch(appConfigProvider).value?['festivals'], now);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (p != null && !p.passActive(now))
        Card(child: ListTile(
          key: const Key('paused-banner'), leading: const Icon(Icons.pause_circle_filled, color: C.accent),
          title: const Text('Your AI Stylist is paused', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Shop ₹100+ at Shri Radha Krishna Jewellers (6 Netaji Street, Tilak Road) for your 6-digit unlock code.'),
          trailing: const Icon(Icons.chevron_right), onTap: () => go(context, const PassScreen()),
        )),
      if (fest != null)
        Card(child: ListTile(
          key: const Key('festival-card'), leading: const Text('🪔', style: TextStyle(fontSize: 26)),
          title: Text('${fest.$1} ${fest.$2.difference(DateTime(now.year, now.month, now.day)).inDays == 0 ? 'is today!' : 'in ${fest.$2.difference(DateTime(now.year, now.month, now.day)).inDays} days'}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Plan your festive look'), trailing: const Icon(Icons.auto_awesome, color: C.primary),
          onTap: () => _open('Festival', event: fest.$1, date: fest.$2),
        )),
      const SizedBox(height: 6),
      const Text('Style me for…', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, occ) in chips) ActionChip(label: Text(label), onPressed: () => _open(occ)),
        ActionChip(avatar: const Icon(Icons.event, size: 16), label: const Text('Plan an event'), onPressed: _event),
      ]),
      const SizedBox(height: 10),
      const Text('Jewellery Tone Match (optional)', style: TextStyle(color: C.grey, fontSize: 12)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final t in jewelleryTones.entries)
          ChoiceChip(label: Text(t.value, style: const TextStyle(fontSize: 12)), selected: tone == t.key, onSelected: (v) => setState(() => tone = v ? t.key : '')),
      ]),
    ]);
  }
}
