import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Vehicle choice, fare estimate and the "Request ride" button.
class RequestPanel extends StatefulWidget {
  const RequestPanel({
    super.key,
    required this.rides,
    required this.pickup,
    required this.dropoff,
    required this.onRequested,
    required this.onError,
  });

  final RidesApi rides;
  final GeoPoint? pickup;
  final GeoPoint? dropoff;
  final ValueChanged<Ride> onRequested;
  final ValueChanged<String> onError;

  @override
  State<RequestPanel> createState() => _RequestPanelState();
}

class _RequestPanelState extends State<RequestPanel> {
  VehicleType _vehicle = VehicleType.bike;
  FareEstimate? _estimate;
  bool _busy = false;

  @override
  void didUpdateWidget(RequestPanel old) {
    super.didUpdateWidget(old);
    if (old.dropoff != widget.dropoff || old.pickup != widget.pickup) _estimateFare();
  }

  Future<void> _estimateFare() async {
    final pickup = widget.pickup, dropoff = widget.dropoff;
    if (pickup == null || dropoff == null) return;
    try {
      final est = await widget.rides.estimate(_vehicle, pickup, dropoff);
      if (mounted) setState(() => _estimate = est);
    } on ApiException catch (e) {
      widget.onError(e.message);
    }
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    try {
      // TODO: reverse-geocode pickup/dropoff into addresses (Places / Geocoding API).
      final ride = await widget.rides.request(
        _vehicle,
        widget.pickup!,
        widget.dropoff!,
        pickupAddress: widget.pickup.toString(),
        dropoffAddress: widget.dropoff.toString(),
      );
      widget.onRequested(ride);
    } on ApiException catch (e) {
      widget.onError(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.pickup != null && widget.dropoff != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ready ? 'Where to?' : 'Tap the map to set your dropoff',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SegmentedButton<VehicleType>(
              segments: const [
                ButtonSegment(value: VehicleType.bike, icon: Icon(Icons.two_wheeler), label: Text('Bike')),
                ButtonSegment(value: VehicleType.car, icon: Icon(Icons.directions_car), label: Text('Car')),
              ],
              selected: {_vehicle},
              onSelectionChanged: (v) {
                setState(() => _vehicle = v.first);
                _estimateFare();
              },
            ),
            if (_estimate != null) ...[
              const SizedBox(height: 12),
              Text('${(_estimate!.distanceMeters / 1000).toStringAsFixed(1)} km · about ${_estimate!.fareLabel}'),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: ready && !_busy ? _request : null,
              child: Text(_busy ? 'Requesting…' : 'Request ride'),
            ),
          ],
        ),
      ),
    );
  }
}
