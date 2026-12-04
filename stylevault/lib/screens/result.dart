import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../backend/profile.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../engine/outfit_engine.dart';
import '../services/engagement.dart';
import '../services/weather.dart';
import '../strings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/flatlay.dart';
import 'finishing.dart';
import 'pass.dart';

/// Ask the AI stylist (not just the on-device engine) for this look, optionally for a named event and jewellery tone.
class LookPlan {
  final String event, tone;
  const LookPlan({this.event = '', this.tone = ''});
}

class ResultScreen extends ConsumerStatefulWidget {
  final Request request;
  final Outfit? initial;
  final LookPlan? plan;
  const ResultScreen({super.key, required this.request, this.initial, this.plan});
  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  LookSession? session;
  Outfit? outfit;
  String? message;
  String? savedId;
  bool worn = false, loadingAi = false, paused = false;
  String? note;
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
      if (widget.plan != null) _askAi(w);
    }
  }

  /// AI look for this occasion/event/tone. Cached for the day per wardrobe, so reopening costs no AI call.
  Future<void> _askAi(List<Item> w) async {
    final plan = widget.plan!, r = widget.request, d = r.date;
    final key = 'ailook|${d.year}-${d.month}-${d.day}|${r.occasion}|${plan.event}|${plan.tone}|${wardrobeSignature(AsyncData(w))}';
    final prefs = await SharedPreferences.getInstance();
    Outfit? build(List<String> ids, String why) {
      final byId = {for (final i in w) i.id: i};
      final items = [for (final id in ids) ?byId[id]];
      return items.length == ids.length && items.isNotEmpty ? OutfitEngine().evaluate(items, r, why: why) : null;
    }
    try {
      final c = prefs.getString(key);
      if (c != null) {
        final j = jsonDecode(c) as Map<String, dynamic>;
        final o = build([for (final v in j['ids'] as List) '$v'], '${j['why']}');
        if (o != null) { if (mounted) setState(() => outfit = o); return; }
      }
    } catch (_) {}
    setState(() => loadingAi = true);
    try {
      final look = await ref.read(aiClientProvider).suggest(w, r, ref.read(weatherProvider).value ?? Weather.fallback,
          ref.read(profileProvider).value ?? const UserProfile(), event: plan.event, tone: plan.tone);
      final o = look.outfit;
      if (o == null || !mounted) return;
      await prefs.setString(key, jsonEncode({'ids': [for (final i in o.items) i.id], 'why': o.why}));
      setState(() { outfit = o; savedId = null; worn = false; });
      if (mounted) maybeAskForReview(context, ref, ReviewTrigger.aiLook);
    } on AiLimitException {
      if (mounted) setState(() => paused = true);
    } catch (e) {
      if (mounted) setState(() => note = 'AI unavailable ($e) — showing an on-device pick.');
    } finally {
      if (mounted) setState(() => loadingAi = false);
    }
  }

  void _edit(List<Item> items) => setState(() { outfit = Outfit(items, outfit!.score, outfit!.why, outfit!.tags); savedId = null; worn = false; });

  /// Next item of the same kind from the wardrobe.
  void swap(Item i) {
    final o = outfit!, used = {for (final x in o.items) x.id};
    final pool = (ref.read(wardrobeProvider).value ?? []).where((x) => x.cat == i.cat && !x.hidden && (x.id == i.id || !used.contains(x.id))).toList();
    if (pool.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No other ${catLabel[i.cat]!.toLowerCase()} in your closet yet')));
      return;
    }
    final next = pool[(pool.indexWhere((x) => x.id == i.id) + 1) % pool.length];
    _edit([for (final x in o.items) x.id == i.id ? next : x]);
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
      if (mounted) maybeAskForReview(context, ref, ReviewTrigger.savedLook);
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
              if (loadingAi) const Padding(padding: EdgeInsets.only(bottom: 10), child: LinearProgressIndicator()),
              if (paused)
                Card(child: ListTile(
                  leading: const Icon(Icons.pause_circle_filled, color: C.accent),
                  title: const Text(AiLimitException.renew, style: TextStyle(fontSize: 13)),
                  trailing: const Icon(Icons.chevron_right), onTap: () => go(context, const PassScreen()),
                )),
              if (note != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(note!, style: const TextStyle(color: C.grey, fontSize: 12))),
              Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(12)), child: const Text('From Your Wardrobe ✓', style: TextStyle(color: Colors.white, fontSize: 11)))),
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(24), child: FlatLay(o, boundary: shot)),
              const SizedBox(height: 12),
              for (final i in o.items)
                ListTile(
                  key: ValueKey('piece-${i.id}'), contentPadding: EdgeInsets.zero, dense: true,
                  leading: ItemTile(i, size: 44), title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(catLabel[i.cat]!),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'Swap', icon: const Icon(Icons.swap_horiz), onPressed: () => swap(i)),
                    IconButton(tooltip: 'Remove', icon: const Icon(Icons.close), onPressed: o.items.length > 1 ? () => _edit([for (final x in o.items) if (x.id != i.id) x]) : null),
                  ]),
                ),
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
              const SizedBox(height: 26),
              FinishingTouches(o, occasion: widget.request.occasion, tone: widget.plan?.tone ?? ''),
              const SizedBox(height: 20),
            ]),
    );
  }
}
