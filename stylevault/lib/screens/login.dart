import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../theme.dart';

/// Sign in / create account. Always dark ("quiet luxury" night look), whatever the phone's theme is.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  bool creating = false, busy = false, showPw = false;
  String? error, info;

  @override
  void dispose() { email.dispose(); password.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() f) async {
    setState(() { busy = true; error = null; info = null; });
    try {
      await f();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _submit() {
    final mail = email.text.trim(), pw = password.text;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) { setState(() => error = 'Enter a valid email address'); return; }
    if (pw.length < 6) { setState(() => error = 'Password must be at least 6 characters'); return; }
    final api = ref.read(authApiProvider);
    _run(() async {
      if (creating) {
        final signedIn = await api.signUp(mail, pw);
        if (!signedIn && mounted) setState(() { info = 'We sent a confirmation link to $mail. Open it, then come back and sign in.'; creating = false; });
      } else {
        await api.signInWithPassword(mail, pw);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: buildTheme(Brightness.dark),
        child: Builder(builder: (context) => Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Icon(Icons.checkroom, size: 56, color: C.accent),
                    const SizedBox(height: 14),
                    Text('StyleVault', textAlign: TextAlign.center, style: heading(38, w: FontWeight.w600)),
                    const SizedBox(height: 6),
                    const Text('Your wardrobe, styled by AI', textAlign: TextAlign.center, style: TextStyle(color: C.grey, fontSize: 15)),
                    const SizedBox(height: 36),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _run(() => ref.read(authApiProvider).signInWithGoogle()),
                      icon: const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                      label: const Text('Continue with Google', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: const StadiumBorder(), side: const BorderSide(color: C.accent)),
                    ),
                    const SizedBox(height: 22),
                    const Row(children: [Expanded(child: Divider()), Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or use email', style: TextStyle(color: C.grey, fontSize: 12))), Expanded(child: Divider())]),
                    const SizedBox(height: 18),
                    TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], enabled: !busy, decoration: const InputDecoration(labelText: 'Email')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password, obscureText: !showPw, enabled: !busy, onSubmitted: (_) => _submit(),
                      autofillHints: [creating ? AutofillHints.newPassword : AutofillHints.password],
                      decoration: InputDecoration(labelText: 'Password', suffixIcon: IconButton(tooltip: 'Show password', icon: Icon(showPw ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => showPw = !showPw))),
                    ),
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 13))),
                    if (info != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(info!, style: const TextStyle(color: C.accent, fontSize: 13))),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: const StadiumBorder()),
                      child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(creating ? 'Create account' : 'Sign in', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => setState(() { creating = !creating; error = null; info = null; }),
                      child: Text(creating ? 'Already have an account? Sign in' : 'New here? Create an account'),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        )),
      );
}
