import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../models/trip.dart';
import '../models/user.dart';
import '../theme/tazu_theme.dart';
import 'mono.dart';

/// Sign-up after the phone is verified. Riders give their name; drivers also
/// register the vehicle they ride (type, model, number plate).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _model = TextEditingController();
  final _plate = TextEditingController();
  VehicleType _vehicle = VehicleType.bike;
  bool _busy = false;
  String? _error;

  bool get _isDriver => widget.auth.role == UserRole.driver;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.register(
        name: _name.text.trim(),
        vehicleType: _isDriver ? _vehicle : null,
        vehicleModel: _isDriver ? _model.text.trim() : null,
        vehiclePlate: _isDriver ? _plate.text.trim() : null,
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _model.dispose();
    _plate.dispose();
    super.dispose();
  }

  static String? _required(String? v, String what) => (v == null || v.trim().length < 2) ? 'Enter $what' : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _busy ? null : widget.auth.cancelRegistration,
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  children: [
                    SheetTitle(
                      'Create your account',
                      large: true,
                      subtitle: _isDriver
                          ? 'Tell riders who you are and what you ride.'
                          : 'Tell drivers who you are. Your number ${widget.auth.pendingPhone ?? ''} is verified.',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      style: text.titleMedium,
                      decoration: const InputDecoration(labelText: 'Full name'),
                      validator: (v) => _required(v, 'your name'),
                    ),
                    if (_isDriver) ...[
                      const SectionLabel('Vehicle'),
                      Row(
                        children: [
                          for (final v in VehicleType.values) ...[
                            if (v != VehicleType.values.first) const SizedBox(width: 12),
                            Expanded(child: _vehicleChoice(v)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _model,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Model',
                          hintText: _vehicle == VehicleType.bike ? 'Honda CB Hornet' : 'Toyota Axio',
                        ),
                        validator: (v) => _required(v, 'the model'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _plate,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 30,
                        decoration: const InputDecoration(
                          labelText: 'Number plate',
                          hintText: 'DHAKA METRO-HA 12-3456',
                        ),
                        validator: (v) => _required(v, 'the number plate'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: BusyButton(label: 'Create account', busy: _busy, onPressed: _submit),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A big tappable tile for bike or car; the chosen one is black.
  Widget _vehicleChoice(VehicleType v) {
    final scheme = Theme.of(context).colorScheme;
    final on = _vehicle == v;
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? scheme.onSurface : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(TazuTheme.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(TazuTheme.radius),
          onTap: () => setState(() => _vehicle = v),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                Icon(
                  v == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car,
                  color: on ? scheme.surface : null,
                ),
                const SizedBox(height: 6),
                Text(
                  v == VehicleType.bike ? 'Bike' : 'Car',
                  style: TextStyle(fontWeight: FontWeight.w700, color: on ? scheme.surface : scheme.onSurface),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
