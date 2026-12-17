import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/trip_card.dart';
import 'documents_screen.dart';
import 'post_trip_screen.dart';
import 'trip_screen.dart';

/// The driver's trips: upcoming and running ones, and past ones. Post a new one from here.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  TazuServices get s => widget.services;

  List<Trip>? _upcoming;
  List<Trip>? _past;
  DriverVerification? _docs;
  String? _error;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _load();
    // New bids and seat changes update the badges.
    for (final type in ['join.created', 'join.updated', 'trip.updated']) {
      _subs.add(s.realtime.on(type).listen((_) => _load()));
    }
  }

  Future<void> _load() async {
    _loadDocs();
    try {
      final results = await Future.wait([s.trips.mine(), s.trips.mine(past: true)]);
      if (!mounted) return;
      setState(() {
        _upcoming = results[0];
        _past = results[1];
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  // An expired paper (e.g. the tax token) stops new trips: say so at the top.
  Future<void> _loadDocs() async {
    try {
      final v = await s.documents.overview();
      if (mounted) setState(() => _docs = v);
    } on ApiException {
      // The trips list shows network errors.
    }
  }

  Future<void> _openDocuments() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DocumentsScreen(services: s)));
    _loadDocs();
  }

  Future<void> _open(Trip trip) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripScreen(services: s, tripId: trip.id),
      ),
    );
    _load();
  }

  Future<void> _post() async {
    final trip = await Navigator.of(context).push<Trip>(MaterialPageRoute(builder: (_) => PostTripScreen(services: s)));
    await _load();
    if (trip != null && mounted) _open(trip);
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = s.auth.user;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('My trips'),
              if (user != null)
                Text(
                  [user.name, user.vehicle?.label ?? ''].where((x) => x.isNotEmpty).join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          actions: [
            IconButton(icon: const Icon(Icons.badge_outlined), tooltip: 'Documents', onPressed: _openDocuments),
            IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out', onPressed: s.auth.signOut),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Past'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _post,
          icon: const Icon(Icons.add_road),
          label: const Text('Post a trip'),
        ),
        body: Column(
          children: [
            if (_docs != null && !_docs!.canDrive)
              MaterialBanner(
                leading: const Icon(Icons.warning_amber),
                content: Text(_docs!.blocked),
                actions: [TextButton(onPressed: _openDocuments, child: const Text('Update'))],
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _list(
                    _upcoming,
                    'No trips yet. Post where you are going and when, and riders on the way can bid to join you.',
                  ),
                  _list(_past, 'Finished and cancelled trips show up here.'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<Trip>? trips, String empty) {
    if (_error != null && trips == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (trips == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: trips.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [Text(empty, textAlign: TextAlign.center)],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: trips.length,
              itemBuilder: (_, i) => TripCard(trip: trips[i], onTap: () => _open(trips[i])),
            ),
    );
  }
}
