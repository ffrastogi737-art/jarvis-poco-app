import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../data/db.dart';
import '../services/ai.dart';
import '../services/backup.dart';
import '../services/gemini.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final key = TextEditingController();
  bool hasKey = false;

  @override
  void initState() {
    super.initState();
    readAiKey().then((k) { if (mounted) setState(() => hasKey = k != null && k.isNotEmpty); });
  }

  @override
  void dispose() { key.dispose(); super.dispose(); }

  void say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> run(String fail, Future<void> Function() f) async {
    try { await f(); } catch (e) { say('$fail: $e'); }
  }

  Future<void> backup() => run('Backup failed', () async {
        final db = await ref.read(dbProvider.future);
        final d = DateTime.now();
        final f = File(p.join((await getTemporaryDirectory()).path, 'stylevault_backup_${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}.zip'));
        await f.writeAsBytes(await buildBackupZip(db));
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'StyleVault backup'));
      });

  Future<void> restore() => run('Restore failed', () async {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['zip']);
        if (r.isEmpty || r.first.path == null) return;
        if (!mounted) return;
        final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
              title: const Text('Replace wardrobe?'), content: const Text('This replaces your current wardrobe and saved looks with the backup.'),
              actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restore'))]));
        if (ok != true) return;
        final db = await ref.read(dbProvider.future);
        final n = await restoreBackupZip(db, await File(r.first.path!).readAsBytes(), p.join((await getApplicationDocumentsDirectory()).path, 'clothes'));
        ref.invalidate(wardrobeProvider);
        ref.invalidate(looksProvider);
        ref.invalidate(planProvider);
        say('Restored $n items');
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Settings', style: heading(22))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Gemini AI', style: heading(18)),
          const SizedBox(height: 4),
          Text(hasKey ? 'Using the Gemini key saved on this phone.' : geminiEnvKey.isNotEmpty ? 'Using the Gemini key built into this APK (GEMINI_API_KEY).' : 'No Gemini key: photo tagging and outfits run on-device.', style: const TextStyle(color: C.primary, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          const Text('Gemini tags new photos and builds Today\'s Look and chat outfits from your own wardrobe. A key saved here overrides the built-in one and is stored encrypted on this phone.', style: TextStyle(color: C.grey, fontSize: 12)),
          const SizedBox(height: 8),
          TextField(controller: key, obscureText: true, decoration: InputDecoration(labelText: hasKey ? 'Key saved — enter a new one to replace' : 'Gemini API key')),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Pill('Save key', icon: Icons.lock_outline, onTap: () => run('Could not save', () async {
                  if (key.text.trim().isEmpty) return;
                  await writeAiKey(key.text.trim());
                  ref.invalidate(geminiProvider);
                  key.clear();
                  setState(() => hasKey = true);
                  say('Key saved');
                }))),
            const SizedBox(width: 8),
            Expanded(child: Pill('Remove key', onTap: () => run('Could not remove', () async {
                  await writeAiKey(null);
                  ref.invalidate(geminiProvider);
                  setState(() => hasKey = false);
                }))),
          ]),
          const SizedBox(height: 8),
          Pill('Test Gemini', icon: Icons.wifi_tethering, onTap: () async {
            final g = await ref.read(geminiProvider.future);
            if (g == null) { say('No Gemini key set — paste one above or build with GEMINI_API_KEY.'); return; }
            try { await g.ping(); say('Gemini works ✓ (model ${g.modelInUse})'); } catch (e) { say('$e'); }
          }),
          const SizedBox(height: 24),
          Text('Your data', style: heading(18)),
          const SizedBox(height: 8),
          ListTile(leading: const Icon(Icons.upload_file, color: C.primary), title: const Text('Back up wardrobe'), subtitle: const Text('Zip of all items, photos and saved looks'), onTap: backup),
          ListTile(leading: const Icon(Icons.download, color: C.primary), title: const Text('Restore from backup'), onTap: restore),
          ListTile(leading: const Icon(Icons.cleaning_services_outlined, color: C.primary), title: const Text('Clear demo data'), onTap: () async { await ref.read(wardrobeProvider.notifier).clearDemo(); say('Demo items removed'); }),
          const SizedBox(height: 16),
          const Text('Theme follows your phone (light / dark).', style: TextStyle(color: C.grey, fontSize: 12)),
        ]),
      );
}
