import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../data/session.dart';
import '../data/sync.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'owner.dart';
import 'pass.dart';

/// Account, AI Stylist pass, sync, logout and "Delete account & all data" (required by Google Play).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool busy = false;

  void say(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<bool> _confirm(String title, String body, String action, {bool danger = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title), content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(action, style: TextStyle(color: danger ? Colors.redAccent : null))),
          ],
        ),
      ) ??
      false;

  Future<void> _syncNow() async {
    setState(() => busy = true);
    final ok = await ref.read(syncProvider.notifier).syncNow(full: true);
    if (mounted) setState(() => busy = false);
    say(ok ? 'Everything is backed up ✓' : 'Could not sync: ${ref.read(syncProvider).error ?? 'check your internet'}');
  }

  Future<void> _logout() async {
    setState(() => busy = true);
    try {
      final sync = ref.read(syncProvider.notifier);
      if (await sync.pending() > 0) await sync.syncNow(); // last attempt to upload edits made offline
      final left = await sync.pending();
      if (left > 0 && !await _confirm('Unsynced changes', '$left change${left == 1 ? '' : 's'} could not be uploaded yet (no internet?). Logging out now will lose them.', 'Log out anyway', danger: true)) {
        return;
      }
      if (!mounted) return;
      await ref.read(sessionProvider).end();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      say('Could not log out: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => const _DeleteDialog());
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await ref.read(backendProvider).deleteAccount();
      await ref.read(sessionProvider).end();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      say('Could not delete your account: $e. Nothing was lost — please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _syncText(SyncStatus s) => switch (s.phase) {
        SyncPhase.syncing => 'Syncing…',
        SyncPhase.error => 'Last sync failed — will retry automatically',
        SyncPhase.idle => s.lastSync == null ? 'Waiting for first sync' : 'Backed up to your account ✓',
      };

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider).value, profile = ref.watch(profileProvider).value;
    final sync = ref.watch(syncProvider), now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text('Settings', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Account', style: heading(18)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14), decoration: cardDeco(context),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(backgroundColor: C.primary, child: Text(profile?.initial ?? '?', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(profile?.displayName ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(profile != null && profile.phone.isNotEmpty ? '+${profile.phone}' : user?.email ?? 'Signed in', key: const Key('account-email'), style: const TextStyle(color: C.grey, fontSize: 13)),
              ])),
            ]),
            const Divider(height: 26),
            InkWell(
              onTap: () => go(context, const PassScreen()),
              child: Row(children: [
                Icon(Icons.workspace_premium, color: context.onTint, size: 20), const SizedBox(width: 8),
                Expanded(child: Text(
                  profile == null ? 'AI Stylist pass' : profile.isOwner ? 'Shop owner — AI always on'
                      : profile.passActive(now) ? 'AI Stylist pass — ${profile.passDaysLeft(now)} days left' : 'AI Stylist paused — enter an unlock code',
                  key: const Key('plan-label'), style: const TextStyle(fontWeight: FontWeight.w600))),
                const Icon(Icons.chevron_right, color: C.grey),
              ]),
            ),
            if (profile != null && profile.referralCode.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text('Your referral code: ${profile.referralCode} — share it for bonus days', style: const TextStyle(color: C.grey, fontSize: 12))),
            if (profile != null) ...[
              const Divider(height: 26),
              Text('${profile.city.isEmpty ? 'No city' : profile.city} · ${profile.gender == 'men' ? 'Men' : profile.gender == 'women' ? 'Women' : 'Other'} wardrobe · ${profile.styleIdentity}', style: const TextStyle(color: C.grey, fontSize: 13)),
            ],
          ]),
        ),
        const SizedBox(height: 22),
        Text('Your data', style: heading(18)),
        const SizedBox(height: 4),
        ListTile(
          contentPadding: EdgeInsets.zero, leading: Icon(Icons.cloud_done_outlined, color: context.onTint),
          title: Text(_syncText(sync)), subtitle: const Text('Your wardrobe and photos are saved privately to your account and work offline.'),
          trailing: TextButton(onPressed: busy ? null : _syncNow, child: const Text('Sync now')),
        ),
        if (profile?.isOwner == true)
          ListTile(
            key: const Key('owner-panel'), contentPadding: EdgeInsets.zero, leading: Icon(Icons.storefront, color: context.onTint),
            title: const Text('Shop owner panel'), subtitle: const Text('Unlock codes · Jewellery catalogue · Leads'),
            trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const OwnerPanel())),
          ),
        const SizedBox(height: 22),
        PrimaryButton('Log out', icon: Icons.logout, sparkle: false, onTap: busy ? null : _logout),
        const SizedBox(height: 28),
        Text('Danger zone', style: heading(18, color: Colors.redAccent)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy ? null : _deleteAccount,
          icon: const Icon(Icons.delete_forever_outlined),
          label: const Text('Delete Account & All Data'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent, side: const BorderSide(color: Colors.redAccent), minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
        ),
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Deletes your login, wardrobe, photos, looks and plans from this phone and our servers.', style: TextStyle(color: C.grey, fontSize: 12))),
        const SizedBox(height: 24),
        const Text('Theme follows your phone (light / dark).', style: TextStyle(color: C.grey, fontSize: 12)),
      ]),
    );
  }
}

/// Owns its text controller, so it is disposed only after the dialog has fully gone.
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();
  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final controller = TextEditingController();

  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Delete account & all data?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('This permanently deletes your login, your wardrobe, all photos, saved looks and plans — from this phone AND from our servers. It cannot be undone.'),
          const SizedBox(height: 14),
          const Text('Type DELETE to confirm:', style: TextStyle(fontWeight: FontWeight.w600)),
          TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.characters, onChanged: (_) => setState(() {})),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: controller.text.trim().toUpperCase() == 'DELETE' ? () => Navigator.pop(context, true) : null,
            child: const Text('Delete everything', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      );
}
