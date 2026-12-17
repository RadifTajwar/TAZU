import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'find_screen.dart';
import 'my_rides_screen.dart';

/// Two tabs: find a driver going your way, and the rides you have bid on.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          FindScreen(services: s, onBid: () => setState(() => _tab = 1)),
          MyRidesScreen(services: s, visible: _tab == 1),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.search), label: 'Find a ride'),
          NavigationDestination(icon: Icon(Icons.receipt_long), label: 'My rides'),
        ],
      ),
    );
  }
}
