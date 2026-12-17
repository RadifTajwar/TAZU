import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  TazuMap.userAgentPackageName = 'app.tazu.rider_app';
  final services = TazuServices.create(UserRole.rider);
  services.settings.load();
  runApp(RiderApp(services: services));
}

class RiderApp extends StatelessWidget {
  const RiderApp({super.key, required this.services});

  final TazuServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) => MaterialApp(
        title: 'TAZU',
        debugShowCheckedModeBanner: false,
        theme: TazuTheme.light(),
        darkTheme: TazuTheme.dark(),
        themeMode: services.settings.themeMode,
        home: SessionGate(
          services: services,
          title: 'TAZU',
          home: (_) => HomeScreen(services: services),
        ),
      ),
    );
  }
}
