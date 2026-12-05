import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../backend/retail.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'shop.dart' show openShopTab;

/// "Your AI Stylist is paused" + 6-digit unlock code (+ a friend's referral code on the first activation).
class PassScreen extends ConsumerStatefulWidget {
  const PassScreen({super.key});
  @override
  ConsumerState<PassScreen> createState() => _PassScreenState();
}

class _PassScreenState extends ConsumerState<PassScreen> {
  final code = TextEditingController(), referral = TextEditingController();
  bool busy = false;
  String? error, done;

  @override
  void dispose() { code.dispose(); referral.dispose(); super.dispose(); }

  Future<void> _redeem() async {
    if (!RegExp(r'^\d{6}$').hasMatch(code.text.trim())) { setState(() => error = 'Enter the 6-digit code from your bill'); return; }
    setState(() { busy = true; error = null; });
    try {
      final r = await ref.read(retailProvider).redeem(code.text, referral.text);
      if (r['ok'] != true) {
        setState(() => error = switch ('${r['error']}') {
              'LOCKED' => 'Too many wrong codes. Please try again in an hour.',
              'INVALID_CODE' => 'This code is not valid or was already used.',
              _ => 'Could not unlock: ${r['error']}',
            });
        return;
      }
      await ref.read(profileProvider.notifier).refresh();
      final until = DateTime.tryParse('${r['active_until']}')?.toLocal();
      setState(() => done = 'Unlocked! Your AI Stylist is active${until == null ? '' : ' until ${until.day}/${until.month}/${until.year}'}'
          '${r['referral_applied'] == true ? ' — including your friend\'s bonus days 🎁' : ''}.');
    } catch (e) {
      setState(() => error = 'Could not unlock — check your internet and try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(profileProvider).value;
    final now = DateTime.now(), active = p?.passActive(now) ?? false;
    return Scaffold(
      appBar: AppBar(title: Text('AI Stylist Pass', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: context.tint, borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(active ? Icons.verified : Icons.pause_circle_filled, color: context.onTint, size: 34),
            const SizedBox(height: 10),
            Text(active ? (p!.isOwner ? 'Shop owner — always active' : 'Active — ${p.passDaysLeft(now)} days left') : AiLimitException.renew,
                key: const Key('pass-status'), style: TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600, color: context.onTint)),
          ]),
        ),
        const SizedBox(height: 22),
        if (done != null)
          Text(done!, key: const Key('pass-done'), style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w700, fontSize: 15))
        else ...[
          Text(active ? 'Add 30 more days' : 'Enter your unlock code', style: heading(18)),
          const SizedBox(height: 8),
          TextField(key: const Key('unlock-code'), controller: code, enabled: !busy, keyboardType: TextInputType.number, maxLength: 6,
              style: const TextStyle(fontSize: 24, letterSpacing: 8), decoration: const InputDecoration(hintText: '000000', counterText: '')),
          if (p != null && !p.activatedOnce) ...[
            const SizedBox(height: 10),
            TextField(key: const Key('referral'), controller: referral, enabled: !busy, textCapitalization: TextCapitalization.characters, maxLength: 6,
                decoration: const InputDecoration(labelText: "Friend's referral code (optional)", helperText: 'You both get bonus days', counterText: '')),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
          const SizedBox(height: 16),
          PrimaryButton(busy ? 'Checking…' : 'Unlock', icon: Icons.lock_open, sparkle: false, onTap: busy ? null : _redeem),
          const SizedBox(height: 10),
          OutlinedButton.icon(key: const Key('pass-shop'), onPressed: () => openShopTab(context, ref), icon: const Icon(Icons.storefront),
              label: const Text('No code yet? Browse the Shop'), style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48))),
        ],
        if (p != null && p.referralCode.isNotEmpty) ...[
          const SizedBox(height: 30),
          const Divider(),
          const SizedBox(height: 12),
          Text('Invite friends, get free days', style: heading(18)),
          const SizedBox(height: 6),
          Text('When a friend unlocks their first pass with your code, you both get bonus days.', style: TextStyle(color: C.grey, fontSize: 13, height: 1.4)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: SelectableText(p.referralCode, key: const Key('my-referral'), style: const TextStyle(fontSize: 26, letterSpacing: 4, fontWeight: FontWeight.w700))),
            Pill('Share', icon: Icons.share, onTap: () => SharePlus.instance.share(ShareParams(text:
                'I use the free AI Stylist app from Shri Radha Krishna Jewellers, 6 Netaji Street, Tilak Road, Dehradun. '
                'Use my code ${p.referralCode} when you unlock it and we both get bonus days!'))),
          ]),
        ],
      ]),
    );
  }
}
