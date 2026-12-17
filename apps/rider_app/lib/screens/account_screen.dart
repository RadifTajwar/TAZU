import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Account: profile, help, safety, settings, payment and sign out.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.services, required this.onMyRides});

  final TazuServices services;
  final VoidCallback onMyRides;

  @override
  Widget build(BuildContext context) {
    final s = services;
    final user = s.auth.user;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user?.name ?? '', style: text.displaySmall?.copyWith(fontSize: 34)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.star, size: 18),
                          const SizedBox(width: 4),
                          Text('New rider', style: text.titleSmall),
                          const SizedBox(width: 12),
                          Text(user?.phone ?? '', style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ],
                  ),
                ),
                InitialAvatar(user?.name ?? '?', size: 64),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Row(
              children: [
                Expanded(
                  child: ActionTile(icon: Icons.help_outline, label: 'Help', onTap: () => showHelpSheet(context)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ActionTile(icon: Icons.receipt_long_outlined, label: 'Rides', onTap: onMyRides),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ActionTile(
                    icon: Icons.shield_outlined,
                    label: 'Safety',
                    onTap: () => showSafetySheet(context, driver: false),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: GreyPanel(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Share the road', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        const Text('Bid for a seat with drivers already going your way. You pay in cash.'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.route, size: 40),
                ],
              ),
            ),
          ),
          const MenuSection('Account'),
          MenuRow(
            icon: Icons.settings_outlined,
            title: 'Settings',
            subtitle: 'Night mode, language',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(settings: s.settings, phone: user?.phone ?? ''),
              ),
            ),
          ),
          MenuRow(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Payment',
            subtitle: 'Cash',
            onTap: () => showComingSoon(context, 'bKash and Nagad'),
          ),
          MenuRow(
            icon: Icons.bookmark_border,
            title: 'Saved places',
            subtitle: 'Home, work',
            onTap: () => showComingSoon(context, 'Saved places'),
          ),
          MenuRow(
            icon: Icons.card_giftcard,
            title: 'Invite friends',
            onTap: () => showComingSoon(context, 'Referrals'),
          ),
          MenuRow(
            icon: Icons.info_outline,
            title: 'About',
            onTap: () => showLicensePage(context: context, applicationName: 'TAZU'),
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
