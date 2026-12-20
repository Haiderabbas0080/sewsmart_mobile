import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../navigation/admin_navigation.dart';

class AdminLoginScreen extends StatefulWidget {
  // A message above the form, such as why the admin was signed out.
  final String? notice;

  const AdminLoginScreen({super.key, this.notice});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _emailCtrl = TextEditingController(text: 'admin@sewsmart.com');
  final _passCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  bool _obscurePass = true;
  bool _isLoading = false;
  String? _error;
  // Two-factor sign-in is on for this admin: the second step asks for the
  // code from the authenticator app (docs/API.md 4.2).
  bool _needsCode = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final result = await AdminService().login(
      _emailCtrl.text,
      _passCtrl.text,
      code: _needsCode ? _codeCtrl.text : null,
    );
    if (!mounted) return;

    if (result.twoFactorRequired) {
      setState(() {
        _needsCode = true;
        _isLoading = false;
        _error = _codeCtrl.text.trim().isEmpty ? null : 'Enter the 6-digit code from your authenticator app.';
      });
      return;
    }
    if (result.success) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AdminShell()),
      );
    } else {
      setState(() {
        _error = result.error ?? 'Invalid credentials. Please try again.';
        _isLoading = false;
      });
    }
  }

  // Back to the email and password, such as to sign in as another admin.
  void _startOver() {
    setState(() {
      _needsCode = false;
      _codeCtrl.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFEEF2FF),
              Color(0xFFE0E7FF),
              Color(0xFFF0F9FF),
            ],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AdminCard(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Logo
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: AdminColors.primary,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: AdminColors.primary.withOpacity(0.3),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.content_cut_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'SewSmart',
                        style: GoogleFonts.poppins(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: AdminColors.text,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        'Admin Panel',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: AdminColors.textSecondary,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),

                    if (widget.notice != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AdminColors.warning.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AdminColors.warning.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.lock_clock_rounded, color: AdminColors.warning, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.notice!,
                                style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Hint box
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AdminColors.info.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AdminColors.info.withOpacity(0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline,
                              color: AdminColors.info, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Demo: admin@sewsmart.com, password from SEED_ADMIN_PASSWORD',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: AdminColors.info,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Email
                    AdminTextField(
                      label: 'Email Address',
                      hint: 'admin@sewsmart.com',
                      controller: _emailCtrl,
                      prefixIcon: Icons.email_outlined,
                      keyboardType: TextInputType.emailAddress,
                      enabled: !_needsCode,
                      onSubmitted: (_) => _signIn(),
                    ),
                    const SizedBox(height: 16),

                    // Password
                    AdminTextField(
                      label: 'Password',
                      hint: '••••••••',
                      controller: _passCtrl,
                      prefixIcon: Icons.lock_outline,
                      obscureText: _obscurePass,
                      suffixIcon: _obscurePass
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      onSuffixTap: () =>
                          setState(() => _obscurePass = !_obscurePass),
                      enabled: !_needsCode,
                      onSubmitted: (_) => _signIn(),
                    ),
                    if (_needsCode) ...[
                      const SizedBox(height: 16),
                      AdminTextField(
                        label: 'Verification Code',
                        hint: '123456',
                        controller: _codeCtrl,
                        prefixIcon: Icons.verified_user_outlined,
                        keyboardType: TextInputType.number,
                        onSubmitted: (_) => _signIn(),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Two-factor sign-in is on. Open your authenticator app and enter the 6-digit code for SewSmart Admin.',
                        style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _isLoading ? null : _startOver,
                          child: Text(
                            'Use a different account',
                            style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.primary),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),

                    // Error
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AdminColors.error.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: AdminColors.error.withOpacity(0.25)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline,
                                color: AdminColors.error, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!,
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  color: AdminColors.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),

                    // Sign In button
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _signIn,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AdminColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation(Colors.white),
                                ),
                              )
                            : Text(
                                _needsCode ? 'Verify and Sign In' : 'Sign In',
                                style: GoogleFonts.poppins(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'SewSmart Admin v1.0.0',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: AdminColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
