import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/config.dart';
import '../backend/retail.dart';
import '../data/sync.dart';
import '../services/engagement.dart';
import '../services/notify.dart';
import '../theme.dart';
import 'login.dart';
import 'onboarding.dart';
import 'shell.dart';

/// Overridable in tests.
final backendConfiguredProvider = Provider<bool>((_) => Env.configured);

/// signed out → Login · signed in without a profile → Onboarding · otherwise the app.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(backendConfiguredProvider)) return const _NotConfigured();
    return ref.watch(authUserProvider).when(
          loading: () => const _Splash(),
          error: (e, _) => _Problem('Could not read your session: $e', () => ref.invalidate(authUserProvider)),
          data: (user) {
            if (user == null) return const LoginScreen();
            return ref.watch(profileProvider).when(
                  loading: () => const _Splash(),
                  error: (e, _) => _Problem('Could not load your profile — check your internet.\n$e', () => ref.invalidate(profileProvider)),
                  data: (p) => p == null || !p.complete ? const OnboardingScreen() : const _Ready(),
                );
          },
        );
  }
}

/// The signed-in app. Starts background sync + the morning reminder, and syncs again whenever the app comes back to the front.
class _Ready extends ConsumerStatefulWidget {
  const _Ready();
  @override
  ConsumerState<_Ready> createState() => _ReadyState();
}

class _ReadyState extends ConsumerState<_Ready> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final p = ref.read(profileProvider).value;
    Future(() async {
      ref.read(syncProvider.notifier).start();
      scheduleMorningNotification(p?.timezone ?? '', p?.firstName ?? '');
      final config = await ref.read(appConfigProvider.future);
      if (!mounted) return;
      await maybeShowUpdate(context, config);
      final back = (await ref.read(reviewPrompterProvider.future)).markOpened();
      if (back && mounted) await maybeAskForReview(context, ref, ReviewTrigger.comeback);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(syncProvider.notifier).request(immediate: true, full: true);
  }

  @override
  Widget build(BuildContext context) => const Shell();
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.checkroom, size: 48, color: C.primary), SizedBox(height: 18), SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
      ])));
}

class _Problem extends StatelessWidget {
  final String message;
  final VoidCallback retry;
  const _Problem(this.message, this.retry);
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off, size: 44, color: C.grey), const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center, style: const TextStyle(color: C.grey)), const SizedBox(height: 18),
        FilledButton(onPressed: retry, child: const Text('Try again')),
      ]))));
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Padding(padding: EdgeInsets.all(28), child: Text(
        'This build is not connected to a backend.\n\nBuild it with SUPABASE_URL and SUPABASE_ANON_KEY (see supabase/SETUP.md).',
        textAlign: TextAlign.center, style: TextStyle(color: C.grey, height: 1.5)))));
}
