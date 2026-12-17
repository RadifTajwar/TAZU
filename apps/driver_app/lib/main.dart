import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'screens/driver_gate.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  TazuMap.userAgentPackageName = 'app.tazu.driver_app';
  final services = TazuServices.create(UserRole.driver);
  services.settings.load();
  runApp(DriverApp(services: services));
}

class DriverApp extends StatelessWidget {
  const DriverApp({super.key, required this.services});

  final TazuServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) => MaterialApp(
        title: 'TAZU Driver',
        debugShowCheckedModeBanner: false,
        theme: TazuTheme.light(),
        darkTheme: TazuTheme.dark(),
        themeMode: services.settings.themeMode,
        home: SessionGate(
          services: services,
          title: 'TAZU Driver',
          home: (_) => DriverGate(services: services),
        ),
      ),
    );
  }
}
