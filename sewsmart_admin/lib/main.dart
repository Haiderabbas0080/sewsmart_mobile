import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/services/admin_service.dart';
import 'core/theme/admin_theme.dart';
import 'modules/auth/admin_login_screen.dart';

final _navigator = GlobalKey<NavigatorState>();
final _messenger = GlobalKey<ScaffoldMessengerState>();

void main() {
  // A failed API call shows its message at the bottom of the screen. When
  // the session has ended (401), the sign-in screen opens again.
  AdminService().errors.listen((error) {
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(error.message, style: GoogleFonts.poppins()),
        backgroundColor: AdminColors.error,
      ));
    // Several calls can fail together. Only the first one moves the screen.
    if (error.status == 401 && AdminService().isLoggedIn) {
      AdminService().clearSession();
      _navigator.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
        (_) => false,
      );
    }
  });
  runApp(const SewSmartAdminApp());
}

class SewSmartAdminApp extends StatelessWidget {
  const SewSmartAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SewSmart Admin',
      debugShowCheckedModeBanner: false,
      theme: AdminTheme.light,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      home: const AdminLoginScreen(),
    );
  }
}
