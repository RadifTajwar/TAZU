import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'documents_screen.dart';
import 'driver_data.dart';
import 'my_trips_screen.dart';
import 'post_trip_screen.dart';
import 'tabs/discover_tab.dart';
import 'tabs/earnings_tab.dart';
import 'tabs/home_tab.dart';
import 'tabs/inbox_tab.dart';
import 'tabs/menu_tab.dart';
import 'trip_screen.dart';

/// Opens the driver's screens from any tab.
class DriverNav {
  DriverNav(this.context, this.s, this.data, this.goTab);

  final BuildContext context;
  final TazuServices s;
  final DriverData data;
  final ValueChanged<int> goTab;

  Future<void> openTrip(int tripId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripScreen(services: s, tripId: tripId),
      ),
    );
    data.load();
  }

  Future<void> postTrip() async {
    final trip = await Navigator.of(context).push<Trip>(MaterialPageRoute(builder: (_) => PostTripScreen(services: s)));
    await data.load();
    if (trip != null) await openTrip(trip.id);
  }

  Future<void> myTrips() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MyTripsScreen(data: data, onOpen: (t) => openTrip(t.id)),
    ),
  );

  Future<void> documents() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DocumentsScreen(services: s)));
    data.load();
  }
}

/// The approved driver's app: five tabs, like the big ride apps.
class DriverShell extends StatefulWidget {
  const DriverShell({super.key, required this.services});

  final TazuServices services;

  @override
  State<DriverShell> createState() => _DriverShellState();
}

class _DriverShellState extends State<DriverShell> {
  late final DriverData _data = DriverData(widget.services);
  var _tab = 0;

  static const earnings = 2, inbox = 3;

  void _go(int tab) {
    setState(() => _tab = tab);
    if (tab == inbox) widget.services.inbox.markAllRead();
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final nav = DriverNav(context, s, _data, _go);
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeTab(nav: nav),
          DiscoverTab(nav: nav),
          EarningsTab(nav: nav, visible: _tab == earnings),
          InboxTab(nav: nav),
          MenuTab(nav: nav),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: ListenableBuilder(
          listenable: s.inbox,
          builder: (context, _) => NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _go,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),
              const NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Discover',
              ),
              const NavigationDestination(
                icon: Icon(Icons.payments_outlined),
                selectedIcon: Icon(Icons.payments),
                label: 'Earnings',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: s.inbox.unread > 0,
                  label: Text('${s.inbox.unread}'),
                  child: const Icon(Icons.mail_outline),
                ),
                selectedIcon: const Icon(Icons.mail),
                label: 'Inbox',
              ),
              const NavigationDestination(icon: Icon(Icons.menu), label: 'Menu'),
            ],
          ),
        ),
      ),
    );
  }
}
