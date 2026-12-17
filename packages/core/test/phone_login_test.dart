import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  testWidgets('sign-in checks the phone number before calling the server, in plain words', (tester) async {
    final api = ApiClient(tokens: TokenStorage.memory(), baseUrl: 'http://127.0.0.1:9');
    final auth = AuthController(role: UserRole.driver, tokens: TokenStorage.memory(), api: api);
    await tester.pumpWidget(
      MaterialApp(
        home: PhoneLoginScreen(auth: auth, title: 'TAZU Driver'),
      ),
    );

    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Enter your phone number, like 01712345678.'), findsOneWidget);
    expect(find.textContaining('required'), findsNothing);
  });
}
