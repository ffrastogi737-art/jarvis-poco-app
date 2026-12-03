import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'backend/config.dart';
import 'screens/gate.dart';
import 'strings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Env.configured) {
    await Supabase.initialize(url: Env.supabaseUrl, publishableKey: Env.supabaseAnonKey);
  }
  runApp(ProviderScope(retry: noRetry, child: const StyleVaultApp()));
}

/// Riverpod 3 retries failed providers with a growing delay by default (minutes of spinner when offline).
/// We want errors to show at once, with a "Try again" button.
Duration? noRetry(int count, Object error) => null;

class StyleVaultApp extends StatelessWidget {
  const StyleVaultApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: S.app,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: const AuthGate(),
      );
}
