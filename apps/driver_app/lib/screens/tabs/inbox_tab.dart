import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../driver_shell.dart';

/// Inbox: notifications about bids and documents, and support conversations.
class InboxTab extends StatelessWidget {
  const InboxTab({super.key, required this.nav});

  final DriverNav nav;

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
              onPressed: nav.s.inbox.markAllRead,
            ),
          ),
          ListenableBuilder(
            listenable: nav.s.inbox,
            builder: (context, _) => TabBar(
              tabs: [
                Tab(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Flexible(child: Text('Notifications', overflow: TextOverflow.ellipsis)),
                      if (nav.s.inbox.unread > 0) ...[
                        const SizedBox(width: 8),
                        Badge(label: Text('${nav.s.inbox.unread}'), largeSize: 22),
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
                  inbox: nav.s.inbox,
                  empty: 'New bids, riders who withdraw and document reviews show up here.',
                  onOpen: (it) => nav.openTrip(it.tripId!),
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
