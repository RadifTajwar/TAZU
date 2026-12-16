import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';

/// Phone number + OTP sign-in, shared by both apps. New numbers continue to
/// [RegisterScreen] (see [SessionGate]).
/// In development the backend accepts DEV_OTP_CODE (123456 by default).
class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key, required this.auth, required this.title});

  final AuthController auth;
  final String title;

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    final phone = _phone.text.trim();
    final code = _code.text.trim();
    // Checked here, so people see a plain sentence instead of the server's wording.
    final problem = phone.replaceAll(RegExp(r'[^0-9]'), '').length < 10
        ? 'Enter your phone number, like 01712345678.'
        : _codeSent && !RegExp(r'^\d{6}$').hasMatch(code)
        ? 'Enter the 6-digit code we sent to $phone.'
        : null;
    if (problem != null) return setState(() => _error = problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_codeSent) {
        await widget.auth.verifyOtp(_phone.text.trim(), _code.text.trim());
      } else {
        await widget.auth.requestOtp(_phone.text.trim());
        setState(() => _codeSent = true);
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Text(widget.title, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(_codeSent ? 'Enter the 6-digit code we sent you.' : 'Sign in or sign up with your phone number.'),
              const SizedBox(height: 32),
              TextField(
                controller: _phone,
                enabled: !_codeSent,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number', prefixIcon: Icon(Icons.phone)),
              ),
              if (_codeSent) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  autofocus: true, // ready to type as soon as the code is sent
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(labelText: 'Code', prefixIcon: Icon(Icons.lock)),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_codeSent ? 'Verify' : 'Send code'),
              ),
              if (_codeSent)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _codeSent = false),
                  child: const Text('Use a different number'),
                ),
              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }
}
