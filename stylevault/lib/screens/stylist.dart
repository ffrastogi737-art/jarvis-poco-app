import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../backend/profile.dart';
import '../backend/retail.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../services/ai.dart';
import '../services/ai_client.dart';
import '../services/engagement.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'finishing.dart';
import '../widgets/garment.dart';
import 'look_builder.dart';
import 'pass.dart';
import 'shop.dart' show openShopTab;

class ChatMsg {
  final bool user;
  final String text;
  final Uint8List? photo; // anchor photo the customer attached
  final ChatAnswer? answer; // AI reply: closet matches, jewellery hints, shopping ideas
  final Outfit? outfit; // on-device fallback look
  final String occasion;
  final bool limit; // pass expired: show the unlock-code button
  final String? note; // small grey line, e.g. why Gemini was not used
  const ChatMsg(this.user, this.text, {this.photo, this.answer, this.outfit, this.occasion = '', this.limit = false, this.note});
}

/// Picks an anchor photo (camera or gallery). Replaced in tests.
final anchorPickerProvider = Provider<Future<Uint8List?> Function(bool camera)>((_) => (camera) async {
      final x = await ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, maxWidth: 640, maxHeight: 640, imageQuality: 70);
      return x?.readAsBytes();
    });

class ChatNotifier extends Notifier<List<ChatMsg>> {
  @override
  List<ChatMsg> build() => [ChatMsg(false, 'Hi ${ref.read(profileProvider).value?.firstName ?? 'there'}! Ask me what to wear, or tap + to share a photo of an outfit — I will style it and suggest what to add. Hindi, Hinglish or English, all fine.')];

  LookSession? _session; // on-device fallback for "another one"
  final _cache = <String, ChatAnswer>{}; // same question + closet + tone again: no new AI call
  static final _refine = RegExp(r'\b(another|different|other|else|change|more|less|dusra|doosra|dusri|aur koi|koi aur|nahi|nhi|pasand)\b', caseSensitive: false);
  static final _hello = RegExp(r'^\s*(hi+|hello|hey+|namaste|yo|good (morning|evening|afternoon))\b', caseSensitive: false);

  Future<void> send(WidgetRef r, String q, {Uint8List? image, String tone = '', String occasion = ''}) async {
    q = q.trim();
    if (q.isEmpty && image == null) return;
    final profile = ref.read(profileProvider).value ?? const UserProfile();
    String line(ChatMsg m) => m.user
        ? '${profile.firstName}: ${m.text}${m.photo == null ? '' : ' [sent a photo]'}'
        : 'Stylist: ${m.text}${m.answer == null || m.answer!.closet.isEmpty ? '' : ' [closet: ${m.answer!.closet.map((i) => i.name).join(', ')}]'}'
            '${m.answer == null || m.answer!.recs.isEmpty ? '' : ' [suggested buys: ${m.answer!.recs.map((x) => x.title).join(', ')}]'}';
    final history = [for (final m in state.skip(1).toList().reversed.take(10).toList().reversed) line(m)];
    final refine = _refine.hasMatch(q);
    state = [...state, ChatMsg(true, q, photo: image)];
    final look = ref.read(lookBuilderProvider.notifier);
    if (image != null) look.setAnchor(image, '');
    final occ = occasion.isNotEmpty ? occasion : parseOccasion(q);
    if (image == null && occ == null && _hello.hasMatch(q)) {
      // A plain greeting needs no AI (and must not use up the free daily AI calls).
      state = [...state, ChatMsg(false, "Hi ${profile.firstName}! 👋 Tell me where you're headed — office, a party, a date, a wedding — or share a photo of an outfit, and I'll style it.")];
      return;
    }
    // "Why this?" is answered from the reasons already in the last reply: it costs no AI call.
    final prev = state.length > 2 ? state[state.length - 2] : null;
    if (image == null && q.toLowerCase().startsWith('why this') && prev?.answer != null && (prev!.answer!.recs.isNotEmpty || prev.answer!.closet.isNotEmpty)) {
      final a = prev.answer!;
      final lines = [for (final i in a.closet) '• ${i.name} (from your closet)', for (final x in a.recs) '• ${x.title}${x.reason.isEmpty ? '' : ' — ${x.reason}'}'];
      state = [...state, ChatMsg(false, 'Here is why I picked these:\n${lines.join('\n')}')];
      return;
    }
    final w = ref.read(wardrobeProvider).value ?? [];
    final key = '${q.toLowerCase()}|$tone|${w.map((i) => i.id).join(',')}';
    String? note;
    try {
      var a = image == null && !refine ? _cache[key] : null;
      if (a == null) {
        final wx = ref.read(weatherProvider).value ?? Weather.fallback;
        a = await ref.read(aiClientProvider).chat(w, makeRequest(r, occ ?? 'Casual Outing'), wx, profile, message: q, history: history, image: image, tone: tone);
        if (image == null && !refine) _cache[key] = a;
      }
      for (final i in a.closet) { look.suggestCloset(i); }
      if (image != null && a.anchorSlot.isNotEmpty) look.moveAnchor(image, a.anchorSlot);
      state = [...state, ChatMsg(false, a.reply.isEmpty ? 'Here are some ideas for you.' : a.reply, answer: a, occasion: occ ?? '')];
      return;
    } on AiLimitException catch (e) {
      state = [...state, ChatMsg(false, e.message, limit: true)];
      return;
    } catch (e) {
      note = '$e';
    }
    // The AI is unreachable: a closet-only look still works on the device, otherwise just say what went wrong.
    final miss = missingFor(w);
    if (image == null && miss == null) {
      if (refine && occ == null && _session != null) {
        final o = _session!.next();
        state = [...state, ChatMsg(false, o == null ? "That's every combination I can make for this from your closet." : 'No problem — how about this instead? ${o.why}', outfit: o, note: '$note — answered on-device instead.')];
        return;
      }
      if (occ != null) {
        final e = OutfitEngine();
        _session = LookSession(e, e.rank(w, makeRequest(r, occ)));
        final o = _session!.first();
        if (o != null) {
          state = [...state, ChatMsg(false, "Here's a stylish $occ look from your wardrobe. ${o.why}", outfit: o, note: '$note — answered on-device instead.')];
          return;
        }
      }
    }
    state = [...state, ChatMsg(false, 'Sorry, I could not reach the stylist just now. $note')];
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
  String busyText = '';
  Uint8List? attach; // photo waiting to be sent
  String tone = '';

  Future<void> send([String? text, String occasion = '']) async {
    final t = text ?? input.text, photo = attach;
    if (busy || (t.trim().isEmpty && photo == null)) return;
    input.clear();
    setState(() { busy = true; attach = null; busyText = photo != null ? 'Looking at your photo…' : 'Finding your look…'; });
    _toEnd();
    await ref.read(chatProvider.notifier).send(ref, t, image: photo, tone: tone, occasion: occasion);
    if (!mounted) return;
    setState(() => busy = false);
    _toEnd();
  }

  Future<void> _toEnd() async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (mounted && scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _attach() async {
    final camera = await showModalBottomSheet<bool>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Camera'), onTap: () => Navigator.pop(c, true)),
      ListTile(leading: const Icon(Icons.photo_library), title: const Text('Gallery'), onTap: () => Navigator.pop(c, false)),
    ])));
    if (camera == null) return;
    try {
      final bytes = await ref.read(anchorPickerProvider)(camera);
      if (bytes != null && mounted) setState(() => attach = bytes);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the photo — please try again')));
    }
  }

  @override
  void dispose() { input.dispose(); scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final msgs = ref.watch(chatProvider);
    final picked = ref.watch(lookBuilderProvider.select((s) => s.picked));
    final last = msgs.last;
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
      if (picked > 0) const LookBuilderBar(),
      Expanded(
        child: ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
          LookPlanner(tone: tone, onTone: (t) => setState(() => tone = t), onAsk: send),
          const SizedBox(height: 16),
          for (final m in msgs) _Bubble(m),
          if (!busy && msgs.length > 1 && !last.user && (last.answer != null || last.outfit != null))
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final q in ['Under ₹500', 'Heavy Bridal Look', 'Light Daily-Wear', 'Why this?', 'Show different style'])
                ActionChip(label: Text(q), avatar: const Icon(Icons.auto_awesome, size: 16, color: C.primary), onPressed: () => send(q)),
            ]),
          if (busy) Padding(padding: const EdgeInsets.only(bottom: 14), child: Row(children: [
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 10),
            Text(busyText, key: const Key('busy-text'), style: const TextStyle(color: C.grey)),
          ])),
        ]),
      ),
      if (attach != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Align(alignment: Alignment.centerLeft, child: Stack(clipBehavior: Clip.none, children: [
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(attach!, key: const Key('attach-preview'), width: 64, height: 64, fit: BoxFit.cover, cacheWidth: 200)),
            Positioned(right: -8, top: -8, child: GestureDetector(onTap: () => setState(() => attach = null), child: const CircleAvatar(radius: 11, backgroundColor: Colors.black87, child: Icon(Icons.close, size: 14, color: Colors.white)))),
          ])),
        ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          IconButton(key: const Key('attach-btn'), tooltip: 'Add a photo', onPressed: busy ? null : _attach, icon: const Icon(Icons.add_circle_outline, color: C.primary, size: 30)),
          Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16), decoration: cardDeco(context, r: 30), child: TextField(controller: input, onSubmitted: (_) => send(), textInputAction: TextInputAction.send, decoration: const InputDecoration(hintText: 'Ask anything about style...', border: InputBorder.none, filled: false)))),
          const SizedBox(width: 8),
          GestureDetector(onTap: () => send(), child: const CircleAvatar(radius: 24, backgroundColor: C.primary, child: Icon(Icons.arrow_forward, color: Colors.white))),
        ]),
      ),
    ]);
  }
}

class _Bubble extends ConsumerWidget {
  final ChatMsg m;
  const _Bubble(this.m);
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (m.user) {
      return Align(alignment: Alignment.centerRight, child: Container(
        margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          if (m.photo != null) ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(m.photo!, width: 150, height: 150, fit: BoxFit.cover, cacheWidth: 300)),
          if (m.text.isNotEmpty) Padding(padding: const EdgeInsets.all(4), child: Text(m.text, style: const TextStyle(color: Colors.white))),
        ]),
      ));
    }
    final a = m.answer;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (a != null) const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('Stylist Advice', style: TextStyle(fontWeight: FontWeight.w700, color: C.primary, fontSize: 12.5))),
      Padding(padding: EdgeInsets.only(bottom: m.note == null ? 10 : 4), child: Text(m.text)),
      if (m.note != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(m.note!, style: const TextStyle(color: C.grey, fontSize: 11.5))),
      if (m.limit) Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 8, runSpacing: 6, children: [
        FilledButton(onPressed: () => go(context, const PassScreen()), child: const Text('Enter unlock code')),
        OutlinedButton.icon(onPressed: () => openShopTab(context, ref), icon: const Icon(Icons.storefront), label: const Text('Browse Shop')),
      ])),
      if (m.outfit != null)
        Container(
          margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(12), decoration: cardDeco(context),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ItemRow(m.outfit!.items, size: 64),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [const Tag('From My Wardrobe'), for (final t in m.outfit!.tags.take(3)) Tag(t)]),
          ]),
        ),
      if (a != null) _Rich(a, m.occasion),
    ]);
  }
}

/// The sections under a stylist answer: closet pieces, the showroom's jewellery, and things to buy online.
class _Rich extends ConsumerWidget {
  final ChatAnswer a;
  final String occasion;
  const _Rich(this.a, this.occasion);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lb = ref.watch(lookBuilderProvider), look = ref.read(lookBuilderProvider.notifier);
    final shop = ref.watch(shopJewelleryProvider).value ?? const [];
    final config = ref.watch(appConfigProvider).value ?? const {};
    final curated = ref.watch(affiliateLinksProvider).value ?? const [];
    final templates = config['affiliate_tags'] is Map ? Map<String, dynamic>.from(config['affiliate_tags'] as Map) : <String, dynamic>{};
    final matches = showroomMatches(shop, occasion: occasion, tone: a.tone, tags: a.tags, gender: ref.watch(profileProvider).value?.gender ?? '').take(8).toList();
    Widget title(String t) => Padding(padding: const EdgeInsets.only(top: 6, bottom: 8), child: Text(t, style: heading(18)));
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (a.closet.isNotEmpty) ...[
          title('From Your Closet'),
          SizedBox(height: 214, child: ListView.separated(
            key: const Key('closet-cards'), scrollDirection: Axis.horizontal, itemCount: a.closet.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final it = a.closet[i];
              return Container(width: 120, padding: const EdgeInsets.all(8), decoration: cardDeco(context, r: 18), child: Column(children: [
                ItemTile(it, size: 90),
                const SizedBox(height: 4),
                Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const Spacer(),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => look.chooseCloset(it), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(32), padding: EdgeInsets.zero),
                    child: Text(lb.picks[slotForCat(it.cat)]?.item?.id == it.id ? 'Chosen ✓' : 'Choose this', style: const TextStyle(fontSize: 12)))),
              ]));
            },
          )),
        ],
        // a plain chat answer ("suggest a movie") carries no look, so no showroom under it
        if (matches.isNotEmpty && (a.closet.isNotEmpty || a.recs.isNotEmpty || a.tags.isNotEmpty || a.tone.isNotEmpty)) ...[
          title('Explore Finishing Touches — Our Showroom'),
          ShowroomRow(matches, onChoose: look.chooseJewellery, chosenId: lb.picks[Slot.jewellery]?.piece?.id),
        ],
        if (a.recs.isNotEmpty) ...[
          title('Shop Suggested Items'),
          SizedBox(height: 334, child: ListView.separated(
            key: const Key('rec-cards'), scrollDirection: Axis.horizontal, itemCount: a.recs.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => _RecCard(a.recs[i], linksForRec(a.recs[i].title, a.recs[i].query, curated, templates), chosen: lb.picks[slotForName(a.recs[i].category)]?.rec?.title == a.recs[i].title),
          )),
          const SizedBox(height: 6),
          if (templates.isNotEmpty || curated.isNotEmpty)
            const Text('Some links are affiliate links: we may earn a small commission at no extra cost to you.', style: TextStyle(color: C.grey, fontSize: 11)),
        ],
      ]),
    );
  }
}

class _RecCard extends ConsumerWidget {
  final ShopRec rec;
  final List<AffLink> links;
  final bool chosen;
  const _RecCard(this.rec, this.links, {required this.chosen});

  // One Buy Now per store in app_config.affiliate_tags (any key with a {q} template), so new stores need no app update.
  Future<void> _buy(BuildContext context) async {
    if (links.length == 1) return openLink(context, links.first.url);
    final url = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.all(12), child: Text('Buy "${rec.title}" on', style: const TextStyle(fontWeight: FontWeight.w700))),
      for (final l in links) ListTile(leading: const Icon(Icons.open_in_new), title: Text(l.store.isEmpty ? l.title : l.store), onTap: () => Navigator.pop(c, l.url)),
    ])));
    if (url != null && context.mounted) await openLink(context, url);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = refFor(ref.watch(styleRefsProvider).value ?? const [], rec.category, '${rec.title} ${rec.query}');
    // a hand-added link's own product photo beats a keyword reference photo
    final linkPhoto = links.map((l) => l.imagePath).firstWhere((p) => p.isNotEmpty, orElse: () => '');
    final path = linkPhoto.isNotEmpty ? linkPhoto : photo?.imagePath ?? '';
    final photoUrl = path.isEmpty ? '' : ref.read(retailProvider).imageUrl(path);
    Widget art({bool label = true}) => Container(color: context.soft, padding: const EdgeInsets.all(12), child: Stack(children: [
          Positioned.fill(child: RecArt(category: rec.category, text: rec.title, color: rec.color)),
          if (label) const Positioned(left: 0, bottom: 0, child: Text('Similar style', style: TextStyle(color: C.grey, fontSize: 10))),
        ]));
    return Container(
        width: 176, decoration: cardDeco(context, r: 18), clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 128, width: double.infinity,
            child: photoUrl.isNotEmpty
                ? Stack(fit: StackFit.expand, children: [
                    Image.network(photoUrl, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, _, _) => art(label: false)),
                    const Positioned(left: 8, bottom: 6, child: Text('Similar style', style: TextStyle(color: Colors.white, fontSize: 10, shadows: [Shadow(blurRadius: 4)]))),
                  ])
                : art(),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: Text(rec.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          if (rec.reason.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(12, 2, 12, 0), child: Text(rec.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.grey, fontSize: 12))),
          const Spacer(),
          Center(child: TextButton.icon(onPressed: links.isEmpty ? null : () => _buy(context), icon: const Icon(Icons.shopping_cart_outlined, size: 16), label: const Text('Buy Now'))),
          Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 10), child: SizedBox(width: double.infinity, child: FilledButton(
            onPressed: () => ref.read(lookBuilderProvider.notifier).chooseRec(rec, links.isEmpty ? '' : links.first.url, image: photoUrl),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(36), padding: EdgeInsets.zero),
            child: Text(chosen ? 'Chosen ✓' : 'Choose this')))),
        ]),
      );
  }
}

/// Quick look planning above the chat: festival card, occasion chips, an event planner and an optional jewellery tone.
/// Everything is sent to the chat as a message, so the stylist answers the same way as for typed questions.
class LookPlanner extends ConsumerWidget {
  final String tone;
  final void Function(String) onTone;
  final Future<void> Function([String? text, String occasion]) onAsk;
  const LookPlanner({super.key, required this.tone, required this.onTone, required this.onAsk});
  static const chips = [('Wedding', 'Wedding'), ('Festival/Puja', 'Festival'), ('Party', 'Party'), ('Office', 'Office'), ('Casual', 'Casual Outing')];

  Future<void> _event(BuildContext context) async {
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
    if (ok == true) await onAsk('Style me for $what on ${date.day}/${date.month}/${date.year}', parseOccasion(what) ?? 'Party');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day);
    final p = ref.watch(profileProvider).value;
    final fest = nextFestival(ref.watch(appConfigProvider).value?['festivals'], now);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (p != null && !p.passActive(now))
        Card(child: Column(children: [
          ListTile(
            key: const Key('paused-banner'), leading: const Icon(Icons.pause_circle_filled, color: C.accent),
            title: const Text('Your 30-day AI Stylist pass has ended', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Shop ₹100+ at Shri Radha Krishna Jewellers (6 Netaji Street, Tilak Road) for your next 6-digit unlock code.'),
            trailing: const Icon(Icons.chevron_right), onTap: () => go(context, const PassScreen()),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: SizedBox(width: double.infinity, child: FilledButton.icon(
            key: const Key('paused-shop'), onPressed: () => openShopTab(context, ref), icon: const Icon(Icons.storefront), label: const Text('Browse Shop')))),
        ]))
      else if (p != null && !p.isOwner && p.activeUntil != null && p.passDaysLeft(now) <= 3)
        Card(child: ListTile(
          key: const Key('expiring-banner'), leading: const Icon(Icons.timer_outlined, color: Colors.orange),
          title: Text('Your AI Stylist pass ends in ${p.passDaysLeft(now)} day${p.passDaysLeft(now) == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Your next purchase at the shop gives a fresh 30 days. Browse the Shop →'),
          trailing: const Icon(Icons.storefront), onTap: () => openShopTab(context, ref),
        )),
      if (fest != null)
        Card(child: ListTile(
          key: const Key('festival-card'), leading: const Text('🪔', style: TextStyle(fontSize: 26)),
          title: Text('${fest.$1} ${fest.$2.difference(today).inDays == 0 ? 'is today!' : 'in ${fest.$2.difference(today).inDays} days'}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Plan your festive look'), trailing: const Icon(Icons.auto_awesome, color: C.primary),
          onTap: () => onAsk('Style me for ${fest.$1} on ${fest.$2.day}/${fest.$2.month}/${fest.$2.year}', 'Festival'),
        )),
      const SizedBox(height: 6),
      const Text('Style me for…', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, occ) in chips) ActionChip(label: Text(label), onPressed: () => onAsk('Style me for $label', occ)),
        ActionChip(avatar: const Icon(Icons.event, size: 16), label: const Text('Plan an event'), onPressed: () => _event(context)),
      ]),
      const SizedBox(height: 10),
      const Text('Jewellery Tone Match (optional)', style: TextStyle(color: C.grey, fontSize: 12)),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final t in jewelleryTones.entries)
          ChoiceChip(label: Text(t.value, style: const TextStyle(fontSize: 12)), selected: tone == t.key, onSelected: (v) => onTone(v ? t.key : '')),
      ]),
    ]);
  }
}
