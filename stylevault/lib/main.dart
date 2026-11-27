import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screens/shell.dart';
import 'services/notify.dart';
import 'strings.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  scheduleMorningNotification(); // fire-and-forget; failures are swallowed
  runApp(const ProviderScope(child: StyleVaultApp()));
}

class StyleVaultApp extends StatelessWidget {
  const StyleVaultApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: S.app,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: const Shell(),
      );
}
