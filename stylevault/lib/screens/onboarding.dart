import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/profile.dart';
import '../data/session.dart';
import '../services/geocode.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// One quick screen shown once, right after the first sign-in: who you are, what you wear, where you live, your style.
/// Replaceable in tests.
final citySearchProvider = Provider<Future<List<GeoPlace>> Function(String)>((_) => (q) => searchCity(q));

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final name = TextEditingController(), cityText = TextEditingController();
  String gender = 'women', style = 'Smart Casual', fit = 'Regular';
  GeoPlace? place;
  List<GeoPlace> results = [];
  String? cityError;
  bool searching = false, saving = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    name.text = ref.read(profileProvider).value?.displayName ?? ''; // name given at PIN signup / by Google
  }

  @override
  void dispose() { _debounce?.cancel(); name.dispose(); cityText.dispose(); super.dispose(); }

  void _onCityChanged(String v) {
    place = null;
    _debounce?.cancel();
    if (v.trim().length < 2) { setState(() { results = []; cityError = null; }); return; }
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      setState(() { searching = true; cityError = null; });
      try {
        final r = await ref.read(citySearchProvider)(v);
        if (!mounted || cityText.text != v) return;
        setState(() { results = r; searching = false; if (r.isEmpty) cityError = 'No city found — try the nearest big city'; });
      } catch (_) {
        if (mounted) setState(() { searching = false; cityError = 'Could not search cities — check your internet'; });
      }
    });
  }

  bool get valid => name.text.trim().isNotEmpty && place != null;

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      final pl = place!;
      await ref.read(profileProvider.notifier).save(UserProfile(
        displayName: name.text.trim(), gender: gender, city: pl.name, lat: pl.lat, lon: pl.lon,
        timezone: pl.timezone, styleIdentity: style, fitPreference: fit,
      ));
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save your profile: $e')));
      }
    }
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 8), child: Text(t, style: heading(18)));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false, title: Text('Welcome to StyleVault', style: heading(22)),
          actions: [TextButton(onPressed: saving ? null : () => ref.read(sessionProvider).end(), child: const Text('Sign out'))],
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: [
          const Text('Four quick questions so your stylist knows you.', style: TextStyle(color: C.grey)),
          _label('Your name'),
          TextField(controller: name, textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'e.g. Asha')),
          _label('Wardrobe type'),
          Row(children: [
            for (final g in const [('men', 'Men'), ('women', 'Women'), ('other', 'Other')])
              Expanded(child: Padding(padding: const EdgeInsets.only(right: 8), child: Pill(g.$2, selected: gender == g.$1, onTap: () => setState(() => gender = g.$1)))),
          ]),
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Dresses and Indian ethnic wear (kurta sets, sarees, lehengas, sherwanis) are supported for everyone.', style: TextStyle(color: C.grey, fontSize: 12))),
          _label('Your city (for the weather)'),
          TextField(
            controller: cityText, onChanged: _onCityChanged, textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Start typing your city', prefixIcon: const Icon(Icons.location_on_outlined),
              suffixIcon: searching ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : (place != null ? const Icon(Icons.check_circle, color: Colors.green) : null),
            ),
          ),
          if (cityError != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(cityError!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
          if (place == null)
            for (final r in results)
              ListTile(
                dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.place_outlined), title: Text(r.label),
                onTap: () => setState(() { place = r; cityText.text = r.name; results = []; }),
              ),
          if (place != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('📍 ${place!.label} · ${place!.timezone}', style: const TextStyle(color: C.grey, fontSize: 12))),
          _label('Style identity'),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final s in styleIdentities) Pill(s, selected: style == s, onTap: () => setState(() => style = s))]),
          _label('Fit preference'),
          Row(children: [for (final f in fitPreferences) Expanded(child: Padding(padding: const EdgeInsets.only(right: 8), child: Pill(f, selected: fit == f, onTap: () => setState(() => fit = f))))]),
          const SizedBox(height: 28),
          PrimaryButton(saving ? 'Saving…' : 'Continue', onTap: valid && !saving ? _save : null),
        ]),
      );
}
