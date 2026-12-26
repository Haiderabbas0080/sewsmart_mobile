// The app starts, and the splash screen hands over to sign-in.

import 'package:flutter_test/flutter_test.dart';
import 'package:sewsmart_mobile/main.dart';
import 'package:sewsmart_mobile/modules/auth/screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SewSmartApp());
    // The splash screen waits about 2.5 seconds, then moves on.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
