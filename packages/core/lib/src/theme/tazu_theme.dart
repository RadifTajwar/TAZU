import 'package:material_ui/material_ui.dart';

/// TAZU's "clean mono" look, shared by both apps: black and white with bold
/// headings, grey filled fields, black buttons, and green kept for the route
/// band and good news (accepted, approved).
class TazuTheme {
  const TazuTheme._();

  /// Brand green: the corridor band on maps and success states.
  static const brand = Color(0xFF0FA968);

  /// Darker green for green text on white (passes 4.5:1).
  static const brandDark = Color(0xFF0A7F4F);

  static const ink = Color(0xFF111111);
  static const grey = Color(0xFFF1F1F1);
  static const line = Color(0xFFE8E8E8);
  static const muted = Color(0xFF5F6368);

  /// Amber for "waiting" (pending bids, documents in review).
  static const waiting = Color(0xFF8A5A00);

  static const radius = 10.0;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final light = brightness == Brightness.light;
    final fg = light ? ink : Colors.white;
    final bg = light ? Colors.white : const Color(0xFF000000);
    final fill = light ? grey : const Color(0xFF1E1E1E);
    final divider = light ? line : const Color(0xFF2A2A2A);
    final scheme = ColorScheme.fromSeed(seedColor: brand, brightness: brightness).copyWith(
      primary: fg,
      onPrimary: bg,
      primaryContainer: fill,
      onPrimaryContainer: fg,
      secondary: light ? brandDark : brand,
      onSecondary: Colors.white,
      tertiary: light ? waiting : const Color(0xFFFFC857),
      surface: bg,
      onSurface: fg,
      onSurfaceVariant: light ? muted : const Color(0xFFB0B0B0),
      surfaceContainerLowest: bg,
      surfaceContainerLow: light ? const Color(0xFFF8F8F8) : const Color(0xFF121212),
      surfaceContainer: fill,
      surfaceContainerHigh: fill,
      surfaceContainerHighest: fill,
      outline: light ? const Color(0xFF9E9E9E) : const Color(0xFF6E6E6E),
      outlineVariant: divider,
      error: light ? const Color(0xFFC62828) : const Color(0xFFFF6B6B),
      errorContainer: light ? const Color(0xFFFDECEC) : const Color(0xFF3A1414),
      onErrorContainer: light ? const Color(0xFF8E1B1B) : const Color(0xFFFFDADA),
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: brightness);
    final t = base.textTheme;
    final text = t.copyWith(
      displaySmall: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1, color: fg),
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8, color: fg),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6, color: fg),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4, color: fg),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: fg),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: fg),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: fg),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    // From the text theme, so buttons keep the platform font family.
    final buttonText = t.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0);
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: bg,
      dividerColor: divider,
      dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: fg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: fg,
          foregroundColor: bg,
          disabledBackgroundColor: fill,
          disabledForegroundColor: scheme.outline,
          minimumSize: const Size.fromHeight(54),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: fg,
          side: BorderSide.none,
          minimumSize: const Size.fromHeight(50),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: fg,
          elevation: 0,
          minimumSize: const Size.fromHeight(50),
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: fg)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: fg,
        foregroundColor: bg,
        elevation: 2,
        shape: const StadiumBorder(),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: fg, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        floatingLabelStyle: t.bodyLarge?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: divider),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: fill,
        selectedColor: fg,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: t.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w600),
        iconTheme: IconThemeData(color: fg, size: 18),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fg : fill),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? bg : fg),
          side: WidgetStatePropertyAll(BorderSide(color: bg, width: 2)),
          shape: WidgetStatePropertyAll(shape),
          minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
          textStyle: WidgetStatePropertyAll(t.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        elevation: 0,
        height: 64,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? fg : scheme.outline),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => t.labelMedium?.copyWith(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? fg : scheme.outline,
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: fg,
        unselectedLabelColor: scheme.outline,
        indicatorColor: fg,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: divider,
        labelStyle: t.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
        unselectedLabelStyle: t.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      listTileTheme: ListTileThemeData(iconColor: fg, titleTextStyle: text.titleMedium),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: light ? ink : Colors.white,
        contentTextStyle: t.bodyMedium?.copyWith(color: light ? Colors.white : ink, fontSize: 14),
        actionTextColor: light ? Colors.white : ink,
        shape: shape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: fg, linearTrackColor: fill),
      badgeTheme: BadgeThemeData(backgroundColor: fg, textColor: bg),
      bannerTheme: MaterialBannerThemeData(backgroundColor: fill, surfaceTintColor: Colors.transparent),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fg : null),
        checkColor: WidgetStatePropertyAll(bg),
      ),
      timePickerTheme: TimePickerThemeData(backgroundColor: bg),
      datePickerTheme: DatePickerThemeData(backgroundColor: bg, surfaceTintColor: Colors.transparent),
    );
  }
}
