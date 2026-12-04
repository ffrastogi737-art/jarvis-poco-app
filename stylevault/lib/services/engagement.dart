import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../backend/retail.dart';

/// Opens a web / WhatsApp link outside the app.
Future<void> openLink(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = url.startsWith('https://') && await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Could not open the link')));
}

/// wa.me link to a shop number ("+91 98…" → "9198…"), or '' when the shop has no WhatsApp number set.
String whatsappUrl(String number, String text) {
  final d = number.replaceAll(RegExp(r'\D'), '');
  if (d.length < 10) return '';
  return 'https://wa.me/${d.length == 10 ? '91$d' : d}?text=${Uri.encodeComponent(text)}';
}

/// The shop entry (whatsapp, address, maps_url) from app_config `shops` for a brand.
Map<String, dynamic> shopInfo(Map<String, dynamic> config, String brand) {
  for (final s in config['shops'] is List ? config['shops'] as List : const []) {
    if (s is Map && s['brand'] == brand) return Map<String, dynamic>.from(s);
  }
  return {'brand': brand};
}

// ───────────────────────── Google review prompt ─────────────────────────
// Asks at most once a day, never again after "Rate Now". No reward is given for a review: Google's rules forbid
// incentivised reviews (it can get the shop's listing penalised).
enum ReviewTrigger { aiLook, savedLook, comeback, navigation }

class ReviewPrompter {
  final SharedPreferences prefs;
  final DateTime Function() now;
  final Random random;
  ReviewPrompter(this.prefs, {DateTime Function()? now, Random? random}) : now = now ?? DateTime.now, random = random ?? Random();

  static const _done = 'review_done', _last = 'review_last_prompt', _open = 'last_open';

  /// Call once per app start. true = the user is back after 2+ days away.
  bool markOpened() {
    final last = prefs.getInt(_open);
    prefs.setInt(_open, now().millisecondsSinceEpoch);
    return last != null && now().difference(DateTime.fromMillisecondsSinceEpoch(last)).inDays >= 2;
  }

  bool shouldAsk(ReviewTrigger t) {
    if (prefs.getBool(_done) == true) return false;
    final last = prefs.getInt(_last);
    if (last != null && now().difference(DateTime.fromMillisecondsSinceEpoch(last)) < const Duration(hours: 24)) return false;
    return t != ReviewTrigger.navigation || random.nextBool(); // ~50% while moving around the app
  }

  void asked() => prefs.setInt(_last, now().millisecondsSinceEpoch);
  void rated() => prefs.setBool(_done, true);
}

final reviewPrompterProvider = FutureProvider<ReviewPrompter>((_) async => ReviewPrompter(await SharedPreferences.getInstance()));

/// Shows "Enjoying StyleVault?" if the rules allow it and a review link is configured.
Future<void> maybeAskForReview(BuildContext context, WidgetRef ref, ReviewTrigger t) async {
  final url = '${(await ref.read(appConfigProvider.future))['review_url'] ?? ''}';
  final p = await ref.read(reviewPrompterProvider.future);
  if (!url.startsWith('https://') || !p.shouldAsk(t) || !context.mounted) return;
  p.asked();
  final rate = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.star_rounded, color: Color(0xFFD4A017), size: 40),
      title: const Text('Enjoying your AI Stylist?'),
      content: const Text('A quick Google review helps Shri Radha Krishna Jewellers a lot. It takes 30 seconds!'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Later')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Rate Now')),
      ],
    ),
  );
  if (rate == true) {
    p.rated();
    if (context.mounted) await openLink(context, url);
  }
}

// ───────────────────────── update check ─────────────────────────
/// The CI passes the GitHub run number as BUILD_NUMBER; app_config `latest_version` holds the newest one.
const appBuild = int.fromEnvironment('BUILD_NUMBER');

/// (show dialog?, forced?) for this build.
(bool, bool) updateNeeded(Map<String, dynamic> config, {int build = appBuild}) {
  final latest = int.tryParse('${config['latest_version'] ?? 0}') ?? 0;
  final url = '${config['apk_download_url'] ?? ''}';
  if (build <= 0 || latest <= build || !url.startsWith('https://')) return (false, false);
  return (true, config['force_update'] == true);
}

Future<void> maybeShowUpdate(BuildContext context, Map<String, dynamic> config) async {
  final (show, force) = updateNeeded(config);
  if (!show) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: !force,
    builder: (c) => PopScope(
      canPop: !force,
      child: AlertDialog(
        title: const Text('New version available'),
        content: Text(force ? 'Please update to keep using the app.' : 'A newer version of the app is ready with fixes and new looks.'),
        actions: [
          if (!force) TextButton(onPressed: () => Navigator.pop(c), child: const Text('Later')),
          FilledButton(onPressed: () => openLink(c, '${config['apk_download_url']}'), child: const Text('Download update')),
        ],
      ),
    ),
  );
}
