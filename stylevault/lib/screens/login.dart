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
  final phone = TextEditingController(), pin = TextEditingController(), pin2 = TextEditingController(), name = TextEditingController();
  bool creating = false, busy = false, showPin = false;
  String? error;

  @override
  void dispose() { phone.dispose(); pin.dispose(); pin2.dispose(); name.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() f) async {
    setState(() { busy = true; error = null; });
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
    final digits = phone.text.replaceAll(RegExp(r'\D'), '');
    final number = digits.length == 12 && digits.startsWith('91') ? digits.substring(2) : digits;
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(number)) { setState(() => error = 'Enter your 10-digit mobile number'); return; }
    if (!RegExp(r'^\d{4}$').hasMatch(pin.text)) { setState(() => error = 'PIN must be 4 digits'); return; }
    if (creating && pin.text != pin2.text) { setState(() => error = 'The two PINs do not match'); return; }
    _run(() => ref.read(authApiProvider).signInWithPin(number, pin.text, create: creating, name: name.text.trim()));
  }

  InputDecoration _pinDeco(String label) => InputDecoration(
        labelText: label, counterText: '',
        suffixIcon: IconButton(tooltip: 'Show PIN', icon: Icon(showPin ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => showPin = !showPin)),
      );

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
                  child: AutofillGroup(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Icon(Icons.checkroom, size: 56, color: C.accent),
                    const SizedBox(height: 14),
                    Text('StyleVault', textAlign: TextAlign.center, style: heading(38, w: FontWeight.w600)),
                    const SizedBox(height: 6),
                    const Text('Your AI Stylist by Shri Radha Krishna Jewellers', textAlign: TextAlign.center, style: TextStyle(color: C.grey, fontSize: 14)),
                    const SizedBox(height: 30),
                    if (creating) ...[
                      TextField(controller: name, enabled: !busy, textCapitalization: TextCapitalization.words, autofillHints: const [AutofillHints.name], decoration: const InputDecoration(labelText: 'Your name')),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      key: const Key('phone'), controller: phone, enabled: !busy, keyboardType: TextInputType.phone, maxLength: 14,
                      autofillHints: const [AutofillHints.telephoneNumberNational],
                      decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91  ', counterText: ''),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('pin'), controller: pin, enabled: !busy, obscureText: !showPin, keyboardType: TextInputType.number, maxLength: 4,
                      onSubmitted: (_) => creating ? null : _submit(), decoration: _pinDeco(creating ? 'Choose a 4-digit PIN' : '4-digit PIN'),
                    ),
                    if (creating) ...[
                      const SizedBox(height: 12),
                      TextField(key: const Key('pin2'), controller: pin2, enabled: !busy, obscureText: !showPin, keyboardType: TextInputType.number, maxLength: 4, onSubmitted: (_) => _submit(), decoration: _pinDeco('Repeat PIN')),
                    ],
                    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 13))),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: const StadiumBorder()),
                      child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(creating ? 'Create account' : 'Log in', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => setState(() { creating = !creating; error = null; }),
                      child: Text(creating ? 'Already have an account? Log in' : 'New here? Create an account'),
                    ),
                    if (!creating) const Text('Forgot your PIN? Ask at the shop counter to reset it.', textAlign: TextAlign.center, style: TextStyle(color: C.grey, fontSize: 12)),
                    const SizedBox(height: 18),
                    const Row(children: [Expanded(child: Divider()), Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(color: C.grey, fontSize: 12))), Expanded(child: Divider())]),
                    const SizedBox(height: 18),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _run(() => ref.read(authApiProvider).signInWithGoogle()),
                      icon: const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                      label: const Text('Continue with Google', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: const StadiumBorder(), side: const BorderSide(color: C.accent)),
                    ),
                  ])),
                ),
              ),
            ),
          ),
        )),
      );
}
