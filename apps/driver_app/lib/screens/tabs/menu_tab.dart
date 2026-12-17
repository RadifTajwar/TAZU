import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../driver_shell.dart';

/// Menu: profile, help, safety, settings, vehicle, documents, money and sign out.
class MenuTab extends StatelessWidget {
  const MenuTab({super.key, required this.nav});

  final DriverNav nav;

  @override
  Widget build(BuildContext context) {
    final s = nav.s;
    final user = s.auth.user;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final vehicle = user?.vehicle;
    return SafeArea(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 14, offset: Offset(0, 3))],
              ),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user?.name ?? '', style: text.headlineMedium),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.star, size: 20),
                              const SizedBox(width: 4),
                              Text('New driver', style: text.titleMedium),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(user?.phone ?? '', style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    InitialAvatar(user?.name ?? '?', size: 72),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: ActionTile(icon: Icons.help_outline, label: 'Help', onTap: () => showHelpSheet(context)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ActionTile(
                    icon: Icons.shield_outlined,
                    label: 'Safety',
                    onTap: () => showSafetySheet(context, driver: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ActionTile(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsScreen(settings: s.settings, phone: user?.phone ?? ''),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const MenuSection('Manage'),
          MenuRow(
            icon: vehicle?.type == VehicleType.car ? Icons.directions_car_outlined : Icons.two_wheeler,
            title: 'Vehicle',
            subtitle: vehicle?.label,
            onTap: () => showComingSoon(context, 'Changing your vehicle'),
          ),
          ListenableBuilder(
            listenable: nav.data,
            builder: (context, _) {
              final docs = nav.data.docs;
              return MenuRow(
                icon: Icons.description_outlined,
                title: 'Documents',
                subtitle: docs == null
                    ? null
                    : docs.status == VerificationStatus.approved
                    ? 'Approved'
                    : !docs.required
                    ? 'Optional for now'
                    : null,
                onTap: nav.documents,
              );
            },
          ),
          MenuRow(icon: Icons.list_alt, title: 'My trips', onTap: nav.myTrips),
          const MenuSection('Money'),
          MenuRow(icon: Icons.payments_outlined, title: 'Earnings', onTap: () => nav.goTab(2)),
          MenuRow(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Payout methods',
            subtitle: 'Cash only for now',
            onTap: () => showComingSoon(context, 'bKash and Nagad payouts'),
          ),
          const MenuSection('Resources'),
          MenuRow(
            icon: Icons.menu_book_outlined,
            title: 'Tips and info',
            onTap: () => showSafetySheet(context, driver: true),
          ),
          MenuRow(
            icon: Icons.info_outline,
            title: 'About',
            onTap: () => showLicensePage(context: context, applicationName: 'TAZU Driver'),
          ),
          const SizedBox(height: 16),
          Divider(thickness: 6, color: scheme.surfaceContainer),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            title: Text('Sign out', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w500)),
            subtitle: Text(user?.phone ?? ''),
            onTap: s.auth.signOut,
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
