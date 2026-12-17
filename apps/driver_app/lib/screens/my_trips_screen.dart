import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/trip_card.dart';
import 'driver_data.dart';

/// All the driver's trips: upcoming and running ones, and past ones.
class MyTripsScreen extends StatelessWidget {
  const MyTripsScreen({super.key, required this.data, required this.onOpen});

  final DriverData data;
  final ValueChanged<Trip> onOpen;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My trips'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: EdgeInsets.symmetric(horizontal: 8),
            tabs: [
              Tab(text: 'Upcoming'),
              Tab(text: 'Past'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: data,
          builder: (context, _) => TabBarView(
            children: [
              _list(
                data.upcoming,
                'No trips yet. Post where you are going and when, and riders on the way can bid to join you.',
              ),
              _list(data.past, 'Finished and cancelled trips show up here.'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(List<Trip>? trips, String empty) {
    if (data.error != null && trips == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(data.error!),
            TextButton(onPressed: data.load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (trips == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: data.load,
      child: trips.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [Text(empty, textAlign: TextAlign.center)],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              itemCount: trips.length,
              itemBuilder: (_, i) => TripCard(trip: trips[i], onTap: () => onOpen(trips[i])),
            ),
    );
  }
}
