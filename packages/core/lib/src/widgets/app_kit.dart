import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../inbox/inbox.dart';
import '../models/earning.dart';
import '../settings/app_settings.dart';
import '../theme/tazu_theme.dart';
import 'mono.dart';

/// A tab page's huge heading ("Earnings", "Inbox"), with an optional pill button above it on the right.
class PageHeading extends StatelessWidget {
  const PageHeading(this.title, {super.key, this.action, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: Align(alignment: Alignment.centerRight, child: action),
          ),
          Text(title, style: text.displaySmall?.copyWith(fontSize: 40)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w400)),
          ],
        ],
      ),
    );
  }
}

/// A grey pill with an icon and a word, e.g. "Help".
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 44),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    ),
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}

/// A grey square with an icon over a word, three in a row (Help, Safety, Settings).
class ActionTile extends StatelessWidget {
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Icon(icon, size: 28),
              const SizedBox(height: 8),
              Text(label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// A settings-style row: outline icon, title, optional grey subtitle, chevron; the divider starts after the icon.
class MenuRow extends StatelessWidget {
  const MenuRow({super.key, required this.icon, required this.title, this.subtitle, this.onTap, this.trailing});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Row(
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 0), child: Icon(icon, size: 26)),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w500)),
                        if (subtitle != null)
                          Text(subtitle!, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  trailing ?? Icon(Icons.chevron_right, color: scheme.outline),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bold group heading in a menu ("Manage", "Money").
class MenuSection extends StatelessWidget {
  const MenuSection(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
  );
}

/// An icon, a bold line and a grey explanation, centered: an empty tab.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40),
          const SizedBox(height: 14),
          Text(
            title,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(body, style: text.bodyLarge, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

/// A label on the left and a value on the right, over a dashed line.
class StatLine extends StatelessWidget {
  const StatLine(this.label, this.value, {super.key, this.last = false});

  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w400);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Expanded(child: Text(label, style: text)),
              Text(value, style: text),
            ],
          ),
        ),
        if (!last) CustomPaint(size: const Size.fromHeight(1), painter: _Dashes(Theme.of(context).colorScheme.outline)),
      ],
    );
  }
}

class _Dashes extends CustomPainter {
  _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, 0), Offset(x + 5, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// Seven bars, Monday to Sunday, for a week of earnings. Today's letter is bold.
class WeekBars extends StatelessWidget {
  const WeekBars({super.key, required this.values, this.today, this.height = 96});

  final List<int> values;

  /// 0 = Monday; null when the week is not this week.
  final int? today;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final top = values.fold(0, (a, b) => a > b ? a : b);
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Column(
              children: [
                SizedBox(
                  height: height,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: 22,
                      height: top == 0 ? 3 : (values[i] / top * height).clamp(3, height),
                      decoration: BoxDecoration(
                        color: values[i] == 0 ? scheme.outlineVariant : scheme.primary,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  days[i],
                  style: text.labelLarge?.copyWith(
                    fontWeight: i == today ? FontWeight.w800 : FontWeight.w500,
                    color: i == today ? scheme.onSurface : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Dec 14 – Dec 20"
String weekLabel(DateTime monday) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final sunday = monday.add(const Duration(days: 6));
  return '${months[monday.month - 1]} ${monday.day} – ${months[sunday.month - 1]} ${sunday.day}';
}

/// "BDT 1,250" (money as the earnings screens show it).
String moneyBig(int minor, String currency) {
  final units = (minor / 100).round().toString();
  final grouped = units.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '$currency $grouped';
}

/// The black pill floating at the top of a full-screen map, e.g. today's earnings.
class MapPill extends StatelessWidget {
  const MapPill({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: TazuTheme.ink,
    shape: const StadiumBorder(),
    elevation: 4,
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// Notifications from [Inbox], newest first. [onOpen] opens the trip a notification is about.
class InboxList extends StatelessWidget {
  const InboxList({super.key, required this.inbox, this.onOpen, required this.empty});

  final Inbox inbox;
  final ValueChanged<InboxItem>? onOpen;
  final String empty;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: inbox,
    builder: (context, _) {
      final items = inbox.items;
      if (items.isEmpty) {
        return ListView(
          children: [EmptyState(icon: Icons.notifications_none, title: 'No notifications yet', body: empty)],
        );
      }
      final text = Theme.of(context).textTheme;
      final scheme = Theme.of(context).colorScheme;
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        itemBuilder: (_, i) {
          final it = items[i];
          return InkWell(
            onTap: onOpen == null || it.tripId == null ? null : () => onOpen!(it),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(it.body, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(timeAgo(it.at), style: text.bodyMedium),
                      const SizedBox(height: 8),
                      if (!it.read)
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// The Support tab of the Inbox (no chat with support yet).
class SupportPane extends StatelessWidget {
  const SupportPane({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      EmptyState(
        icon: Icons.chat_bubble_outline,
        title: 'No conversations',
        body: 'When you contact TAZU support, your conversations show up here.',
        action: OutlinedButton.icon(
          onPressed: () => showHelpSheet(context),
          icon: const Icon(Icons.help_outline),
          label: const Text('Get help'),
        ),
      ),
    ],
  );
}

/// Help options. Chat with support is not built yet; emergency numbers are real.
void showHelpSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: SheetTitle('Help')),
          const MenuRow(
            icon: Icons.chat_bubble_outline,
            title: 'Chat with support',
            subtitle: 'Coming soon',
            trailing: SizedBox.shrink(),
          ),
          const MenuRow(
            icon: Icons.local_police_outlined,
            title: 'Emergency: call 999',
            subtitle: 'Police, fire and ambulance in Bangladesh',
            trailing: SizedBox.shrink(),
          ),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
}

/// Safety tips sheet.
void showSafetySheet(BuildContext context, {required bool driver}) {
  final tips = driver
      ? [
          'Only accept riders once you have read their pickup and dropoff.',
          'Check the rider\'s name before they get on.',
          'Riders pay in cash at drop-off; keep small change ready.',
          'In an emergency call 999.',
        ]
      : [
          'Check the plate and the driver\'s name before you get on.',
          'Phone numbers are only shared after the driver accepts.',
          'Pay in cash when you get off, the amount you bid.',
          'In an emergency call 999.',
        ];
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetTitle('Safety'),
            for (final t in tips)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.verified_user_outlined, size: 22),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t, style: Theme.of(context).textTheme.bodyLarge)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// "Coming soon" note for menu rows that are not built yet.
void showComingSoon(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$what is coming soon.')));
}

/// The Settings page shared by both apps: night mode works, the rest are placeholders.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.phone});

  final AppSettings settings;
  final String phone;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListenableBuilder(
      listenable: settings,
      builder: (context, _) => ListView(
        children: [
          const MenuSection('Account'),
          MenuRow(
            icon: Icons.phone_outlined,
            title: 'Phone number',
            subtitle: phone,
            trailing: const SizedBox.shrink(),
          ),
          MenuRow(icon: Icons.lock_outline, title: 'Privacy', onTap: () => showComingSoon(context, 'Privacy settings')),
          const MenuSection('General'),
          MenuRow(
            icon: Icons.dark_mode_outlined,
            title: 'Night mode',
            subtitle: settings.themeMode.label,
            onTap: () => _pickTheme(context),
          ),
          MenuRow(
            icon: Icons.language,
            title: 'App language',
            subtitle: 'English',
            onTap: () => showComingSoon(context, 'বাংলা'),
          ),
          MenuRow(
            icon: Icons.volume_up_outlined,
            title: 'Sounds and voice',
            onTap: () => showComingSoon(context, 'Sound settings'),
          ),
          MenuRow(
            icon: Icons.info_outline,
            title: 'About',
            onTap: () => showLicensePage(context: context, applicationName: 'TAZU'),
          ),
        ],
      ),
    ),
  );

  Future<void> _pickTheme(BuildContext context) async {
    final mode = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: SheetTitle('Night mode')),
            for (final m in [ThemeMode.light, ThemeMode.dark, ThemeMode.system])
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: Text(m.label),
                trailing: m == settings.themeMode ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, m),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (mode != null) settings.setThemeMode(mode);
  }
}

/// "BDT 213" from an [EarningsWeek] total.
extension EarningsWeekLabels on EarningsWeek {
  String get totalLabel => moneyBig(total, currency);
  String get distanceLabel => formatDistance(distanceMeters);
}

/// "Jatrabari → Gulshan 1" on one line, with an arrow icon (no glyph needed in the font).
class RouteLine extends StatelessWidget {
  const RouteLine(this.from, this.to, {super.key, this.style});

  final String from;
  final String to;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final s = style ?? DefaultTextStyle.of(context).style;
    return Row(
      children: [
        Flexible(
          child: Text(from, style: s, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(Icons.arrow_forward, size: (s.fontSize ?? 14) * 0.95, color: s.color),
        ),
        Flexible(
          child: Text(to, style: s, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}
