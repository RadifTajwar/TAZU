import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Inbox: what happened to your bids (accepted, picked up, arrived) and support.
class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key, required this.services, required this.onOpenRides});

  final TazuServices services;
  final VoidCallback onOpenRides;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeading(
            'Inbox',
            action: IconButton(
              icon: const Icon(Icons.done_all),
              tooltip: 'Mark all read',
              onPressed: services.inbox.markAllRead,
            ),
          ),
          ListenableBuilder(
            listenable: services.inbox,
            builder: (context, _) => TabBar(
              tabs: [
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Flexible(child: Text('Notifications', overflow: TextOverflow.ellipsis)),
                      if (services.inbox.unread > 0) ...[
                        const SizedBox(width: 8),
                        Badge(label: Text('${services.inbox.unread}'), largeSize: 22),
                      ],
                    ],
                  ),
                ),
                const Tab(text: 'Support'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                InboxList(
                  inbox: services.inbox,
                  empty: 'When a driver accepts your bid, picks you up or drops you off, you will see it here.',
                  onOpen: (_) => onOpenRides(),
                ),
                const SupportPane(),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
