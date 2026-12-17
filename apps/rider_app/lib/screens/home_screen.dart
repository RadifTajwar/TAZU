import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'account_screen.dart';
import 'find_screen.dart';
import 'inbox_screen.dart';
import 'my_rides_screen.dart';

/// The rider's app: find a ride on the map, your rides, inbox and account.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _rides = 1, _inbox = 2;

  void _go(int tab) {
    setState(() => _tab = tab);
    if (tab == _inbox) widget.services.inbox.markAllRead();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          FindScreen(services: s, onBid: () => _go(_rides)),
          MyRidesScreen(services: s, visible: _tab == _rides),
          InboxScreen(services: s, onOpenRides: () => _go(_rides)),
          AccountScreen(services: s, onMyRides: () => _go(_rides)),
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
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long),
                label: 'My rides',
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
              const NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'Account',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
