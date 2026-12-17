import 'package:material_ui/material_ui.dart';

import '../theme/tazu_theme.dart';

/// The clean-mono screen layout: a map on top and a white sheet with rounded
/// top corners below it, like the big ride apps. The sheet scrolls on its own,
/// and its grab handle drags to give the map or the sheet more room.
///
/// The map is never covered by more than the sheet's rounded edge, so every
/// visible part of it can still be tapped.
class MapSheetLayout extends StatefulWidget {
  const MapSheetLayout({
    super.key,
    required this.map,
    required this.children,
    this.bottom,
    this.leading,
    this.trailing,
    this.overlay,
    this.sheetFraction = 0.55,
    this.controller,
    this.onRefresh,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 24),
  });

  final Widget map;

  /// What the sheet shows, top to bottom.
  final List<Widget> children;

  /// Pinned under the sheet's list, e.g. the screen's main button.
  final Widget? bottom;

  /// Floating at the map's top left, usually [MapBackButton].
  final Widget? leading;

  /// Floating at the map's top right.
  final Widget? trailing;

  /// Floating across the top of the map, under [leading] and [trailing] (e.g. a hint).
  final Widget? overlay;

  /// How much of the screen the sheet takes at first.
  final double sheetFraction;
  final ScrollController? controller;

  /// Pull-to-refresh on the sheet's list.
  final Future<void> Function()? onRefresh;
  final EdgeInsets padding;

  @override
  State<MapSheetLayout> createState() => _MapSheetLayoutState();
}

class _MapSheetLayoutState extends State<MapSheetLayout> {
  static const _overlap = 22.0;
  late double _fraction = widget.sheetFraction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final sheetHeight = (box.maxHeight * _fraction).clamp(160.0, box.maxHeight - 120);
        // One column rather than a lazy list: sheets are short, and everything in them
        // stays built (so finders and screen readers see all of it).
        Widget list = SingleChildScrollView(
          controller: widget.controller,
          padding: widget.padding,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
        );
        if (widget.onRefresh != null) list = RefreshIndicator(onRefresh: widget.onRefresh!, child: list);
        return Stack(
          children: [
            Positioned(left: 0, right: 0, top: 0, bottom: sheetHeight - _overlap, child: widget.map),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.leading != null || widget.trailing != null)
                        Row(children: [?widget.leading, const Spacer(), ?widget.trailing]),
                      if (widget.overlay != null) ...[const SizedBox(height: 8), widget.overlay!],
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: sheetHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                  boxShadow: const [BoxShadow(color: Color(0x24000000), blurRadius: 24, offset: Offset(0, -6))],
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (d) =>
                          setState(() => _fraction = (_fraction - d.delta.dy / box.maxHeight).clamp(0.25, 0.88)),
                      child: Semantics(
                        label: 'Drag to resize',
                        child: SizedBox(
                          height: 24,
                          child: Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: scheme.outlineVariant,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: list),
                    if (widget.bottom != null)
                      SafeArea(
                        top: false,
                        child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: widget.bottom),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A white circle floating over a map, holding an icon button.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _Round(
    child: IconButton(icon: Icon(icon), tooltip: tooltip, onPressed: onPressed),
  );
}

/// The back button, as a white circle over the map.
class MapBackButton extends StatelessWidget {
  const MapBackButton({super.key});

  @override
  Widget build(BuildContext context) => const _Round(child: BackButton());
}

class _Round extends StatelessWidget {
  const _Round({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      shape: BoxShape.circle,
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
    ),
    child: child,
  );
}

/// A screen's big bold heading, with an optional grey line under it.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.subtitle, this.trailing, this.large = false});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Page heading size (screens without a map), rather than sheet heading size.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: large ? text.headlineMedium : text.headlineSmall),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: text.bodyMedium?.copyWith(color: text.bodySmall?.color)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A small bold section label inside a sheet or page.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Row(
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
        ?trailing,
      ],
    ),
  );
}

/// A grey rounded panel, for grouped info such as a fare estimate.
class GreyPanel extends StatelessWidget {
  const GreyPanel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color});

  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color ?? Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

/// A message panel in the error colors, shown in place (not only as a passing snack bar).
class ErrorPanel extends StatelessWidget {
  const ErrorPanel(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GreyPanel(
      color: scheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text(message, style: TextStyle(color: scheme.onErrorContainer)),
    );
  }
}

/// A list row: a grey icon tile, a bold title, a grey subtitle, and a trailing
/// widget (price, status or chevron). Rows are split by thin lines.
class MonoRow extends StatelessWidget {
  const MonoRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.trailing,
    this.onTap,
    this.divider = true,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: divider
            ? BoxDecoration(
                border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
              )
            : null,
        child: Row(
          children: [
            if (leading != null) leading! else if (icon != null) IconTile(icon!),
            if (leading != null || icon != null) const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall?.copyWith(fontSize: 15)),
                  if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: text.bodySmall)],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

/// A rounded grey square holding an icon, the leading part of a [MonoRow].
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 44});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: size * 0.5),
  );
}

/// A person's initial in a grey circle.
class InitialAvatar extends StatelessWidget {
  const InitialAvatar(this.name, {super.key, this.size = 44});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainer, shape: BoxShape.circle),
    child: Text(
      name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
      style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.4),
    ),
  );
}

/// A small rounded label, e.g. a number plate or a status.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color, this.outlined = false});

  final String text;
  final Color? color;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: outlined ? null : c.withValues(alpha: 0.1),
        border: outlined ? Border.all(color: c, width: 2) : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
  }
}

/// Colors for good, waiting and bad states, readable on white.
class StatusColors {
  const StatusColors._();

  static Color good(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light ? TazuTheme.brandDark : TazuTheme.brand;
  static Color waiting(BuildContext context) => Theme.of(context).colorScheme.tertiary;
  static Color bad(BuildContext context) => Theme.of(context).colorScheme.error;
  static Color neutral(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;
}

/// A full-width button with a spinner while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label),
  );
}
