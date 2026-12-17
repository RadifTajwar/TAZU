import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

/// Preferences the person sets in the app (night mode for now), kept on the device.
class AppSettings extends ChangeNotifier {
  AppSettings({FlutterSecureStorage? storage, this.prefix = 'tazu'})
    : _storage = storage ?? const FlutterSecureStorage();

  /// Nothing is saved (tests).
  AppSettings.memory({this.prefix = 'tazu'}) : _storage = null;

  final FlutterSecureStorage? _storage;
  final String prefix;

  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;

  String get _themeKey => '$prefix.theme';

  /// Reads saved settings. Safe to skip: the defaults apply until it finishes.
  Future<void> load() async {
    try {
      final saved = await _storage?.read(key: _themeKey);
      final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
      if (mode != null && mode != _themeMode) {
        _themeMode = mode;
        notifyListeners();
      }
    } catch (_) {
      // No keystore (tests, some emulators): keep the defaults.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      await _storage?.write(key: _themeKey, value: mode.name);
    } catch (_) {}
  }
}

extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
    ThemeMode.light => 'Always off',
    ThemeMode.dark => 'Always on',
    ThemeMode.system => 'Same as phone',
  };
}
