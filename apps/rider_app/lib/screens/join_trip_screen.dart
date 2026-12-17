import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/point_picker.dart';

/// A driver's trip: choose the part you want to ride, see the estimate
/// (22 BDT per km), and send the driver your bid.
class JoinTripScreen extends StatefulWidget {
  const JoinTripScreen({
    super.key,
    required this.services,
    required this.trip,
    this.pickup,
    this.dropoff,
    this.pickupAt,
  });

  final TazuServices services;
  final Trip trip;
  final Stop? pickup;
  final Stop? dropoff;

  /// The time the rider searched for, if any.
  final DateTime? pickupAt;

  @override
  State<JoinTripScreen> createState() => _JoinTripScreenState();
}

class _JoinTripScreenState extends State<JoinTripScreen> {
  TazuServices get s => widget.services;
  Trip get trip => widget.trip;

  late final PointPicker _points;
  late final TextEditingController _pickupName;
  late final TextEditingController _dropoffName;
  GeoPoint? get _pickup => _points.pickup;
  GeoPoint? get _dropoff => _points.dropoff;

  TripMatch? _quote;
  String? _quoteError;
  bool _quoting = false;
  int _quoteSeq = 0;

  /// Whole taka.
  final _bid = TextEditingController();
  DateTime? _pickupAt;
  final _message = TextEditingController();
  bool _sending = false;

  /// Why the bid can't be sent (the server's answer, or a check here), shown above the button.
  String? _sendError;

  /// The view the map opens on, fixed when the page opens so taps never make it jump.
  late final List<GeoPoint> _initialView;

  /// How far from the driver's estimated pickup time a rider may ask to be picked up.
  static const _pickupWindow = Duration(hours: 2);

  @override
  void initState() {
    super.initState();
    // Points from the search are kept only if they fall inside this trip's corridor.
    _points = PointPicker(
      pickup: widget.pickup != null && trip.inCorridor(widget.pickup!.point) ? widget.pickup!.point : null,
      dropoff: widget.dropoff != null && trip.inCorridor(widget.dropoff!.point) ? widget.dropoff!.point : null,
    )..addListener(_requote);
    _pickupName = TextEditingController(text: _points.pickup == null ? '' : widget.pickup!.address);
    _dropoffName = TextEditingController(text: _points.dropoff == null ? '' : widget.dropoff!.address);
    _pickupAt = widget.pickupAt;
    syncPlaceNames(_points, PlaceNames(s.trips), pickupName: _pickupName, dropoffName: _dropoffName);
    // Open on the rider's part of the route when we know it, so the band is wide enough to tap;
    // otherwise on the whole route.
    _initialView = _points.complete ? [_pickup!, _dropoff!] : trip.path;
    _bid.addListener(() {
      if (_sendError != null) setState(() => _sendError = null);
    });
    _bid.addListener(() => setState(() {}));
    // The search's estimate only holds if both searched points were kept.
    if (trip.match != null && _points.complete) {
      _setQuote(trip.match!);
    } else {
      _requote();
    }
  }

  @override
  void dispose() {
    _points.dispose();
    _pickupName.dispose();
    _dropoffName.dispose();
    _bid.dispose();
    _message.dispose();
    super.dispose();
  }

  void _setQuote(TripMatch m) {
    _quote = m;
    _quoteError = null;
    _sendError = null;
    _bid.text = (m.estimatedFare ~/ 100).toString();
    // A time picked for the old points may no longer fit the new ETA.
    if (_pickupAt != null && _pickupAt!.difference(m.pickupEta).abs() > _pickupWindow) _pickupAt = null;
  }

  /// The lowest bid, in whole taka: half the estimate, rounded up to 10 (at least 10).
  int get _minBid {
    final estimate = (_quote?.estimatedFare ?? 0) ~/ 100;
    return (((estimate / 2) / 10).ceil() * 10).clamp(10, 100000);
  }

  /// Pickup and dropoff must be inside the corridor around the driver's route.
  void _onMapTap(GeoPoint p) {
    if (!trip.inCorridor(p)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'That is ${formatDistance(distanceToPathMeters(p, trip.path).round())} from the driver\'s route. '
              'Tap inside the green band (within ${trip.corridorMeters} m of the road).',
            ),
          ),
        );
      return;
    }
    if (_points.tap(p) == null) hintMove(context); // otherwise it quotes again through the listener
  }

  /// Quotes the current points. The old quote is dropped at once, so a bid is
  /// never sent against a price for points the rider has moved.
  Future<void> _requote() async {
    final seq = ++_quoteSeq;
    setState(() {
      _quote = null;
      _quoteError = null;
      _quoting = _points.complete;
    });
    if (!_points.complete) return;
    try {
      final m = await s.trips.quote(trip.id, _pickup!, _dropoff!);
      if (mounted && seq == _quoteSeq) setState(() => _setQuote(m));
    } on ApiException catch (e) {
      if (mounted && seq == _quoteSeq) setState(() => _quoteError = e.message);
    } finally {
      if (mounted && seq == _quoteSeq) setState(() => _quoting = false);
    }
  }

  void _stepBid(int delta) {
    final now = int.tryParse(_bid.text) ?? 0;
    final next = (now + delta).clamp(_minBid, 100000);
    setState(() => _bid.text = '$next');
  }

  Future<void> _pickTime() async {
    final eta = _quote?.pickupEta ?? trip.departureAt;
    final initial = _pickupAt ?? eta;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Driver passes around ${formatClock(eta)}',
    );
    if (time == null || !mounted) return;
    // The clock time nearest the driver's ETA (so 12:30 AM after an 11:50 PM ETA is the next day).
    final candidates = [
      for (final day in [-1, 0, 1]) DateTime(eta.year, eta.month, eta.day + day, time.hour, time.minute),
    ]..sort((a, b) => a.difference(eta).abs().compareTo(b.difference(eta).abs()));
    final at = candidates.first;
    if (at.difference(eta).abs() > _pickupWindow) {
      setState(
        () => _sendError =
            'The driver passes your pickup around ${formatClock(eta)}. '
            'Pick a time within ${_pickupWindow.inHours} hours of that.',
      );
      return;
    }
    setState(() {
      _pickupAt = at;
      _sendError = null;
    });
  }

  Future<void> _send() async {
    final quote = _quote;
    final bid = int.tryParse(_bid.text);
    if (quote == null || _pickup == null || _dropoff == null) return;
    if (bid == null || bid < _minBid) {
      return setState(() => _sendError = 'Bid at least $_minBid ${quote.currency} (half the estimate).');
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final join = await s.trips.join(
        trip.id,
        pickup: Stop(_pickup!, _pickupName.text.trim()),
        dropoff: Stop(_dropoff!, _dropoffName.text.trim()),
        pickupAt: _pickupAt ?? quote.pickupEta,
        bidAmount: bid * 100,
        message: _message.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bid of ${join.bidLabel} sent. We will tell you when the driver answers.')),
      );
      Navigator.of(context).pop(join);
    } on ApiException catch (e) {
      // Shown on the page, next to the button, not only in a passing message.
      if (mounted) setState(() => _sendError = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final driver = trip.driver;
    final quote = _quote;
    final route = trip.path;
    final mine = quote == null ? const <GeoPoint>[] : decodePolyline(quote.routePolyline);
    return Scaffold(
      body: MapSheetLayout(
        sheetFraction: 0.55,
        leading: const MapBackButton(),
        map: TazuMap(
          center: trip.origin.point,
          locate: s.location.current,
          onTap: _onMapTap,
          fit: _initialView,
          corridor: MapCorridor(route, trip.corridorMeters.toDouble()),
          lines: [
            MapLine('route', route),
            if (mine.length > 1)
              MapLine('mine', mine, highlight: true)
            else if (_pickup != null && _dropoff != null)
              MapLine('mine', [_pickup!, _dropoff!], highlight: true),
          ],
          pins: [
            for (var i = 0; i < trip.stops.length; i++)
              MapPin(
                'stop$i',
                trip.stops[i].point,
                i == 0
                    ? PinKind.origin
                    : i == trip.stops.length - 1
                    ? PinKind.destination
                    : PinKind.stop,
                title: trip.stops[i].label,
              ),
            if (_pickup != null) MapPin('pickup', _pickup!, PinKind.pickup, title: 'Your pickup'),
            if (_dropoff != null) MapPin('dropoff', _dropoff!, PinKind.dropoff, title: 'Your dropoff'),
          ],
        ),
        bottom: quote == null
            ? null
            : BusyButton(
                busy: _sending,
                onPressed: trip.seatsLeft <= 0 ? null : _send,
                label: trip.seatsLeft <= 0 ? 'Trip is full' : 'Send bid of ${_bid.text} ${quote.currency}',
              ),
        children: [
          Text('Leaves ${formatWhen(trip.departureAt)}', style: text.headlineSmall),
          const SizedBox(height: 4),
          if (driver != null)
            MonoRow(
              leading: InitialAvatar(driver.name),
              title: driver.name,
              subtitle: driver.vehicle?.label ?? trip.vehicleType.label,
              trailing: driver.rating == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star, size: 18),
                        const SizedBox(width: 2),
                        Text(driver.rating!.toStringAsFixed(1), style: text.titleSmall),
                      ],
                    ),
            ),
          const SizedBox(height: 10),
          RouteSummary(stops: trip.stops, dense: true),
          if (trip.note.isNotEmpty) ...[const SizedBox(height: 4), Text('“${trip.note}”', style: text.bodySmall)],
          const SectionLabel('Your part of the trip'),
          Text(
            'Tap the map inside the green band (${trip.corridorMeters} m either side of the driver\'s road) '
            'to place your pickup, then your dropoff further along the way. To move one, press its button below, then tap.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 12),
          PointFields(picker: _points, pickupName: _pickupName, dropoffName: _dropoffName),
          const SizedBox(height: 12),
          if (_quoting) const LinearProgressIndicator(minHeight: 2),
          if (_quoteError != null) ErrorPanel(_quoteError!),
          if (quote != null) ...[
            GreyPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Estimated fare ${formatMoney(quote.estimatedFare, quote.currency)}',
                    style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${formatDistance(quote.distanceMeters)}${quote.roadDistance ? ' by road' : ''} × '
                    '${formatMoney(quote.farePerKm, quote.currency)}/km',
                    style: text.bodyMedium,
                  ),
                  Text(
                    'The driver should reach your pickup around ${formatClock(quote.pickupEta)}.',
                    style: text.bodyMedium,
                  ),
                  if (!quote.roadDistance && (quote.dropoffDetourMeters > 300 || quote.pickupDetourMeters > 300))
                    Text(
                      'Includes a ${formatDistance(quote.pickupDetourMeters + quote.dropoffDetourMeters)} '
                      'detour off the driver\'s route.',
                      style: text.bodySmall,
                    ),
                ],
              ),
            ),
            const SectionLabel('Your bid'),
            GreyPanel(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  _stepButton(Icons.remove, '10 taka less', () => _stepBid(-10)),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('bid'),
                      controller: _bid,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.center,
                      style: text.headlineMedium,
                      decoration: InputDecoration(
                        suffixText: quote.currency,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  _stepButton(Icons.add, '10 taka more', () => _stepBid(10)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            MonoRow(
              icon: Icons.schedule,
              title: 'Pick me up at',
              subtitle: formatWhen(_pickupAt ?? quote.pickupEta),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickTime,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _message,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Message for the driver (optional)',
                hintText: 'I will wait in front of the mosque',
              ),
            ),
            if (_sendError != null) KeyedSubtree(key: const ValueKey('send-error'), child: ErrorPanel(_sendError!)),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _stepButton(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
    icon: Icon(icon),
    tooltip: tooltip,
    onPressed: onPressed,
    style: IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.surface, fixedSize: const Size(48, 48)),
  );
}
