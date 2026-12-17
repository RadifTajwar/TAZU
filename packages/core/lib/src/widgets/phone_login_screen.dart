import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../models/user.dart';
import 'mono.dart';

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
    final text = theme.textTheme;
    final driver = widget.auth.role == UserRole.driver;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 40),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.title,
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 48),
                    Text(
                      _codeSent
                          ? 'Enter the 6-digit code'
                          : driver
                          ? 'Drive your route.\nShare the cost.'
                          : 'Share the road.\nSplit the cost.',
                      style: text.displaySmall?.copyWith(fontSize: 34, height: 1.1),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _codeSent
                          ? 'We sent it to ${_phone.text.trim()}.'
                          : 'Enter your phone number to sign in or create an account.',
                      style: text.bodyLarge?.copyWith(color: text.bodySmall?.color),
                    ),
                    const SizedBox(height: 32),
                    TextField(
                      controller: _phone,
                      enabled: !_codeSent,
                      keyboardType: TextInputType.phone,
                      style: text.titleMedium,
                      decoration: const InputDecoration(
                        labelText: 'Phone number',
                        hintText: '01712 345678',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    if (_codeSent) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _code,
                        autofocus: true, // ready to type as soon as the code is sent
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        style: text.headlineSmall?.copyWith(letterSpacing: 8),
                        decoration: const InputDecoration(labelText: 'Code', counterText: ''),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    const Spacer(),
                    const SizedBox(height: 24),
                    BusyButton(label: _codeSent ? 'Verify' : 'Send code', busy: _busy, onPressed: _submit),
                    const SizedBox(height: 8),
                    if (_codeSent)
                      TextButton(
                        onPressed: _busy ? null : () => setState(() => _codeSent = false),
                        child: const Text('Use a different number'),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'We will text you a 6-digit code.',
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
