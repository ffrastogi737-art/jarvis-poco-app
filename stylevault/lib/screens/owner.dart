import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../backend/retail.dart';
import '../services/engagement.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Shop owner panel (only shown to profiles with is_owner = true; the database refuses everyone else anyway).
class OwnerPanel extends StatelessWidget {
  const OwnerPanel({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: Text('Shop Owner', style: heading(22)),
            bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Unlock codes'), Tab(text: 'Catalogue'), Tab(text: 'Photos'), Tab(text: 'Links'), Tab(text: 'Leads')]),
          ),
          body: const TabBarView(children: [_Codes(), _Catalogue(), _Photos(), _Links(), _Leads()]),
        ),
      );
}

String _date(DateTime d) {
  final l = d.toLocal();
  return '${l.day}/${l.month} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

// ───────────────────────── 1. unlock codes ─────────────────────────
final _codesProvider = FutureProvider.autoDispose((ref) => ref.read(retailProvider).codes());

class _Codes extends ConsumerStatefulWidget {
  const _Codes();
  @override
  ConsumerState<_Codes> createState() => _CodesState();
}

class _CodesState extends ConsumerState<_Codes> {
  String? fresh;
  bool busy = false;

  Future<void> _make() async {
    setState(() => busy = true);
    try {
      final c = await ref.read(retailProvider).createCode();
      setState(() => fresh = c);
      ref.invalidate(_codesProvider);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not create a code: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(_codesProvider);
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Give one code to a customer who shopped for ₹100 or more. Each code works once and adds 30 days.', style: TextStyle(color: C.grey, height: 1.4)),
      const SizedBox(height: 14),
      PrimaryButton(busy ? 'Creating…' : 'Generate 30-day code', icon: Icons.add, sparkle: false, onTap: busy ? null : _make),
      if (fresh != null) ...[
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: context.tint, borderRadius: BorderRadius.circular(20)),
          child: Row(children: [
            Expanded(child: Text(fresh!, key: const Key('new-code'), style: TextStyle(fontSize: 38, letterSpacing: 8, fontWeight: FontWeight.w800, color: context.onTint))),
            IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => Clipboard.setData(ClipboardData(text: fresh!))),
          ]),
        ),
      ],
      const SizedBox(height: 22),
      Text('Recent codes', style: heading(18)),
      list.when(
        loading: () => const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => Text('Could not load codes: $e', style: const TextStyle(color: C.grey)),
        data: (rows) => Column(children: [
          for (final r in rows)
            ListTile(
              contentPadding: EdgeInsets.zero, dense: true,
              leading: Icon(r['used_by'] == null ? Icons.confirmation_number_outlined : Icons.check_circle, color: r['used_by'] == null ? C.primary : Colors.green),
              title: Text('${r['code']}', style: const TextStyle(letterSpacing: 3, fontWeight: FontWeight.w600)),
              subtitle: Text(r['used_by'] == null ? 'Not used yet · made ${_date(DateTime.parse('${r['created_at']}'))}' : 'Used ${_date(DateTime.parse('${r['used_at']}'))}'),
            ),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── 2. jewellery catalogue ─────────────────────────
class _Catalogue extends ConsumerWidget {
  const _Catalogue();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(shopJewelleryProvider);
    final api = ref.read(retailProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const JewelleryEditor())), icon: const Icon(Icons.add_a_photo), label: const Text('Add piece')),
      body: list.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load the catalogue: $e')),
        data: (items) => items.isEmpty
            ? const Center(child: Text('No pieces yet — tap "Add piece".', style: TextStyle(color: C.grey)))
            : RefreshIndicator(
                onRefresh: () async => ref.invalidate(shopJewelleryProvider),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                  for (final p in items)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: ShopImage(api.imageUrl(p.imagePath), size: 56)),
                      title: Text(p.title, style: TextStyle(fontWeight: FontWeight.w600, color: p.isActive ? null : C.grey)),
                      subtitle: Text('${p.brand}\n${[p.price, jewelleryTones[p.tone] ?? '', if (p.forGender != 'all') 'For ${jewelleryFor[p.forGender] ?? p.forGender}', if (p.exchangeBadge) '50% Exchange', if (p.isFeatured) 'Featured'].where((s) => s.isNotEmpty).join(' · ')}'),
                      isThreeLine: true,
                      trailing: Switch(value: p.isActive, onChanged: (v) async {
                        await api.saveJewellery(ShopPiece.fromRow({...p.toRow(), 'is_active': v}), null);
                        ref.invalidate(shopJewelleryProvider);
                      }),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => JewelleryEditor(piece: p))),
                    ),
                ]),
              ),
      ),
    );
  }
}

/// Network photo of a catalogue piece, with a neutral placeholder.
class ShopImage extends StatelessWidget {
  final String url;
  final double size;
  const ShopImage(this.url, {super.key, this.size = 120});
  @override
  Widget build(BuildContext context) {
    final ph = Container(width: size, height: size, color: context.soft, child: Icon(Icons.diamond_outlined, color: C.accent, size: size * .4));
    return url.isEmpty ? ph : Image.network(url, width: size, height: size, fit: BoxFit.cover, cacheWidth: (size * 3).round(), errorBuilder: (_, _, _) => ph);
  }
}

class JewelleryEditor extends ConsumerStatefulWidget {
  final ShopPiece? piece;
  const JewelleryEditor({super.key, this.piece});
  @override
  ConsumerState<JewelleryEditor> createState() => _JewelleryEditorState();
}

class _JewelleryEditorState extends ConsumerState<JewelleryEditor> {
  late final p = widget.piece;
  late final title = TextEditingController(text: p?.title ?? ''), min = TextEditingController(text: p?.priceMin?.toString() ?? ''), max = TextEditingController(text: p?.priceMax?.toString() ?? '');
  late String category = p?.category ?? 'set', brand = p?.brand ?? shopBrands.first, tone = p?.tone ?? 'yellow', forGender = p?.forGender ?? 'all';
  late bool badge = p?.exchangeBadge ?? false, active = p?.isActive ?? true, featured = p?.isFeatured ?? false;
  late final occ = <String>{...?p?.occasions};
  Uint8List? photo;
  bool busy = false;

  @override
  void dispose() { title.dispose(); min.dispose(); max.dispose(); super.dispose(); }

  Future<void> _pick(ImageSource s) async {
    final x = await ImagePicker().pickImage(source: s, maxWidth: 1200, maxHeight: 1200, imageQuality: 75);
    if (x != null) { final b = await x.readAsBytes(); setState(() => photo = b); }
  }

  Future<void> _save() async {
    if (title.text.trim().isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Give the piece a title'))); return; }
    setState(() => busy = true);
    try {
      await ref.read(retailProvider).saveJewellery(ShopPiece(
        id: p?.id ?? const Uuid().v4(), title: title.text.trim(), category: category, brand: brand, tone: tone, imagePath: p?.imagePath ?? '',
        priceMin: int.tryParse(min.text.trim()), priceMax: int.tryParse(max.text.trim()), occasions: occ.toList(), exchangeBadge: badge, isActive: active, forGender: forGender, isFeatured: featured,
      ), photo);
      ref.invalidate(shopJewelleryProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = ref.read(retailProvider).imageUrl(p?.imagePath ?? '');
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? 'New piece' : 'Edit piece', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ClipRRect(borderRadius: BorderRadius.circular(20), child: SizedBox(height: 220, child: photo != null ? Image.memory(photo!, fit: BoxFit.cover) : ShopImage(url, size: 220))),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextButton.icon(onPressed: () => _pick(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Camera')),
          TextButton.icon(onPressed: () => _pick(ImageSource.gallery), icon: const Icon(Icons.image_outlined), label: const Text('Gallery')),
        ]),
        TextField(controller: title, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Title (e.g. Kundan Bridal Set)')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: category, decoration: const InputDecoration(labelText: 'Category'),
            items: [for (final k in jewelleryKinds) DropdownMenuItem(value: k, child: Text(k[0].toUpperCase() + k.substring(1)))], onChanged: (v) => setState(() => category = v!)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: min, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price from ₹'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: max, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price to ₹'))),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: forGender, decoration: const InputDecoration(labelText: 'Made for'),
            items: [for (final g in jewelleryFor.entries) DropdownMenuItem(value: g.key, child: Text(g.value))], onChanged: (v) => setState(() => forGender = v!)),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: brand, decoration: const InputDecoration(labelText: 'Shop'),
            items: [for (final b in shopBrands) DropdownMenuItem(value: b, child: Text(b))], onChanged: (v) => setState(() => brand = v!)),
        const SizedBox(height: 14),
        const Text('Metal tone', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final t in jewelleryTones.entries) ChoiceChip(label: Text(t.value), selected: tone == t.key, onSelected: (_) => setState(() => tone = t.key))]),
        const SizedBox(height: 14),
        const Text('Good for', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in const ['Wedding', 'Festival', 'Party', 'Office', 'Casual Outing'])
            FilterChip(label: Text(o), selected: occ.contains(o), onSelected: (v) => setState(() => v ? occ.add(o) : occ.remove(o))),
        ]),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('"50% Retail Exchange" badge'), value: badge, onChanged: (v) => setState(() => badge = v)),
        SwitchListTile(key: const Key('featured'), contentPadding: EdgeInsets.zero, title: const Text('Featured (shows first under "Popular")'), value: featured, onChanged: (v) => setState(() => featured = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show in the app (active)'), value: active, onChanged: (v) => setState(() => active = v)),
        const SizedBox(height: 10),
        PrimaryButton(busy ? 'Saving…' : 'Save', sparkle: false, onTap: busy ? null : _save),
      ]),
    );
  }
}

// ───────────────────────── 2b. reference photos for the stylist's shopping ideas ─────────────────────────
const _refCats = ['top', 'bottom', 'footwear', 'jewellery', 'bag', 'other'];

class _Photos extends ConsumerWidget {
  const _Photos();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(retailProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _RefEditor())), icon: const Icon(Icons.add_photo_alternate_outlined), label: const Text('Add photo')),
      body: ref.watch(styleRefsProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (refs) => refs.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No photos yet. Add a good photo and a keyword, e.g. "block heels": the stylist shows it next to every suggestion with that word in its name.', textAlign: TextAlign.center, style: TextStyle(color: C.grey))))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                for (final r in refs)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: ShopImage(api.imageUrl(r.imagePath), size: 56)),
                    title: Text(r.keyword, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(r.category),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete photo', onPressed: () async {
                      await api.deleteStyleRef(r);
                      ref.invalidate(styleRefsProvider);
                    }),
                  ),
              ]),
      ),
    );
  }
}

class _RefEditor extends ConsumerStatefulWidget {
  const _RefEditor();
  @override
  ConsumerState<_RefEditor> createState() => _RefEditorState();
}

class _RefEditorState extends ConsumerState<_RefEditor> {
  final keyword = TextEditingController();
  String category = 'other';
  Uint8List? photo;
  bool busy = false;

  @override
  void dispose() { keyword.dispose(); super.dispose(); }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 80);
    if (x != null) { final b = await x.readAsBytes(); setState(() => photo = b); }
  }

  Future<void> _save() async {
    if (keyword.text.trim().isEmpty || photo == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick a photo and type a keyword'))); return; }
    setState(() => busy = true);
    try {
      await ref.read(retailProvider).addStyleRef(keyword.text, category, photo!);
      ref.invalidate(styleRefsProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Reference photo', style: heading(22))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          GestureDetector(
            onTap: _pick,
            child: ClipRRect(borderRadius: BorderRadius.circular(20), child: Container(
              height: 220, color: context.soft, alignment: Alignment.center,
              child: photo != null ? Image.memory(photo!, fit: BoxFit.cover, width: double.infinity, height: 220) : const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_photo_alternate_outlined, size: 40, color: C.grey), Text('Tap to pick a photo', style: TextStyle(color: C.grey))]),
            )),
          ),
          const SizedBox(height: 14),
          TextField(controller: keyword, textCapitalization: TextCapitalization.none, decoration: const InputDecoration(labelText: 'Keyword in the item name (e.g. block heels, chinos, potli bag)')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(initialValue: category, decoration: const InputDecoration(labelText: 'Goes with'),
              items: [for (final c in _refCats) DropdownMenuItem(value: c, child: Text(c[0].toUpperCase() + c.substring(1)))], onChanged: (v) => setState(() => category = v!)),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Saving…' : 'Save photo')),
        ]),
      );
}

// ───────────────────────── 2c. affiliate links pasted by the owner ─────────────────────────
final _allLinksProvider = FutureProvider.autoDispose((ref) => ref.read(retailProvider).allAffiliateLinks());

class _Links extends ConsumerWidget {
  const _Links();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(retailProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _LinkEditor())), icon: const Icon(Icons.add_link), label: const Text('Add link')),
      body: ref.watch(_allLinksProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load links: $e')),
        data: (links) => links.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No links yet. Paste an affiliate link for one product with a keyword, e.g. "block heels": when the stylist suggests that, Buy Now opens your link.', textAlign: TextAlign.center, style: TextStyle(color: C.grey))))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
                for (final l in links)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: ShopImage(api.imageUrl(l.imagePath), size: 56)),
                    title: Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: l.isActive ? null : C.grey)),
                    subtitle: Text('${l.store.isEmpty ? 'Link' : l.store} · for "${l.keyword}"\n${l.url}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    isThreeLine: true,
                    trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete link', onPressed: () async {
                      await api.deleteAffiliateLink(l);
                      ref.invalidate(_allLinksProvider);
                      ref.invalidate(affiliateLinksProvider);
                    }),
                    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _LinkEditor(link: l))),
                  ),
              ]),
      ),
    );
  }
}

class _LinkEditor extends ConsumerStatefulWidget {
  final AffLink? link;
  const _LinkEditor({this.link});
  @override
  ConsumerState<_LinkEditor> createState() => _LinkEditorState();
}

class _LinkEditorState extends ConsumerState<_LinkEditor> {
  late final l = widget.link;
  late final url = TextEditingController(text: l?.url ?? ''), keyword = TextEditingController(text: l?.keyword ?? ''), title = TextEditingController(text: l?.title ?? ''), store = TextEditingController(text: l?.store ?? '');
  late bool active = l?.isActive ?? true;
  Uint8List? photo;
  bool busy = false;

  @override
  void dispose() { url.dispose(); keyword.dispose(); title.dispose(); store.dispose(); super.dispose(); }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 80);
    if (x != null) { final b = await x.readAsBytes(); setState(() => photo = b); }
  }

  /// Guess the shop from the pasted link so you only have to paste.
  String _guessStore(String u) {
    final h = (Uri.tryParse(u.trim())?.host ?? '').toLowerCase();
    for (final s in ['amazon', 'amzn', 'meesho', 'myntr', 'myntra', 'ajio', 'flipkart', 'fkrt', 'nykaa']) {
      if (h.contains(s)) return switch (s) { 'amzn' => 'Amazon', 'myntr' => 'Myntra', 'fkrt' => 'Flipkart', _ => s[0].toUpperCase() + s.substring(1) };
    }
    return '';
  }

  Future<void> _save() async {
    final u = url.text.trim();
    if (!u.startsWith('https://') || keyword.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Paste a link starting with https:// and type a keyword')));
      return;
    }
    setState(() => busy = true);
    try {
      await ref.read(retailProvider).saveAffiliateLink(AffLink(
        id: l?.id ?? const Uuid().v4(), keyword: keyword.text, store: store.text.trim().isEmpty ? _guessStore(u) : store.text,
        title: title.text.trim().isEmpty ? keyword.text : title.text, url: u, imagePath: l?.imagePath ?? '', isActive: active), photo);
      ref.invalidate(_allLinksProvider);
      ref.invalidate(affiliateLinksProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(l == null ? 'New link' : 'Edit link', style: heading(22))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Affiliate link (paste)')),
          const SizedBox(height: 12),
          TextField(controller: keyword, decoration: const InputDecoration(labelText: 'Keyword in the item name (e.g. block heels)')),
          const SizedBox(height: 12),
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Product name (optional)')),
          const SizedBox(height: 12),
          TextField(controller: store, decoration: const InputDecoration(labelText: 'Shop (optional, e.g. Amazon, Myntra)')),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: _pick,
            child: ClipRRect(borderRadius: BorderRadius.circular(20), child: Container(
              height: 180, color: context.soft, alignment: Alignment.center,
              child: photo != null
                  ? Image.memory(photo!, fit: BoxFit.cover, width: double.infinity, height: 180)
                  : (l?.imagePath ?? '').isNotEmpty
                      ? SizedBox(height: 180, width: double.infinity, child: Image.network(ref.read(retailProvider).imageUrl(l!.imagePath), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.image_outlined)))
                      : const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_photo_alternate_outlined, size: 36, color: C.grey), Text('Tap to add a product photo (optional)', style: TextStyle(color: C.grey))]),
            )),
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show to customers'), value: active, onChanged: (v) => setState(() => active = v)),
          FilledButton(onPressed: busy ? null : _save, child: Text(busy ? 'Saving…' : 'Save link')),
        ]),
      );
}

// ───────────────────────── 3. leads / 24h holds ─────────────────────────
final _leadsProvider = FutureProvider.autoDispose((ref) => ref.read(retailProvider).leads());

class _Leads extends ConsumerWidget {
  const _Leads();
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(_leadsProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load leads: $e')),
        data: (leads) => leads.isEmpty
            ? const Center(child: Text('No holds yet. Customers tap "Hold at Shop" on a showroom piece.', textAlign: TextAlign.center, style: TextStyle(color: C.grey)))
            : RefreshIndicator(
                onRefresh: () async => ref.invalidate(_leadsProvider),
                child: ListView(padding: const EdgeInsets.all(12), children: [
                  for (final l in leads)
                    Card(child: ListTile(
                      title: Text('${l.name.isEmpty ? 'Customer' : l.name} · ${l.itemTitle}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${l.phone.isEmpty ? 'No phone' : '+${l.phone}'}\n'
                          '${l.status == 'held' ? (l.expiresAt.isAfter(DateTime.now()) ? 'Held until ${_date(l.expiresAt)}' : 'Hold expired') : l.status == 'visited' ? 'Visited ✓' : 'Cancelled'}'),
                      isThreeLine: true,
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (l.phone.isNotEmpty)
                          IconButton(tooltip: 'WhatsApp', icon: const Icon(Icons.chat, color: Colors.green),
                              onPressed: () => openLink(context, whatsappUrl(l.phone, 'Namaste ${l.name}, your "${l.itemTitle}" is kept ready for you at our shop.'))),
                        if (l.status == 'held')
                          IconButton(tooltip: 'Mark visited', icon: const Icon(Icons.how_to_reg), onPressed: () async {
                            await ref.read(retailProvider).setLeadStatus(l.id, 'visited');
                            ref.invalidate(_leadsProvider);
                          }),
                      ]),
                    )),
                ]),
              ),
      );
}
