import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../models/trip.dart';
import '../models/user.dart';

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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create your account'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _busy ? null : widget.auth.cancelRegistration,
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                _isDriver
                    ? 'Tell riders who you are and what you ride.'
                    : 'Tell drivers who you are. Your number ${widget.auth.pendingPhone ?? ''} is verified.',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.person)),
                validator: (v) => _required(v, 'your name'),
              ),
              if (_isDriver) ...[
                const SizedBox(height: 24),
                Text('Vehicle', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<VehicleType>(
                  segments: const [
                    ButtonSegment(value: VehicleType.bike, label: Text('Bike'), icon: Icon(Icons.two_wheeler)),
                    ButtonSegment(value: VehicleType.car, label: Text('Car'), icon: Icon(Icons.directions_car)),
                  ],
                  selected: {_vehicle},
                  onSelectionChanged: (s) => setState(() => _vehicle = s.first),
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
                const SizedBox(height: 16),
                TextFormField(
                  controller: _plate,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 30,
                  decoration: const InputDecoration(labelText: 'Number plate', hintText: 'DHAKA METRO-HA 12-3456'),
                  validator: (v) => _required(v, 'the number plate'),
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
                    : const Text('Create account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
