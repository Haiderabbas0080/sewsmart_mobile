import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/models/app_models.dart';
import '../../../core/utils/validators.dart';
import '../../../navigation/app_router.dart';

class RegisterScreen extends StatefulWidget {
  // The role chosen on the sign-in screen, so it carries over.
  final UserRole initialRole;
  const RegisterScreen({super.key, this.initialRole = UserRole.customer});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  late UserRole _role = widget.initialRole;
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _experienceCtrl = TextEditingController();
  final _specialtiesCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  int _step = 1; // 1 = registration form, 2 = OTP (customers only)
  bool _loading = false;
  bool _obscurePass = true;
  bool _obscureConfirm = true;
  String? _errorMsg;
  String? _successMsg;

  // How the sign-up code is sent. 'email' uses Brevo; 'sms' shows it in the API
  // window for now. _otpEmailed/_otpDest record where the last code went.
  String _otpChannel = 'email';
  bool _otpEmailed = false;
  String _otpDest = '';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _passCtrl.dispose();
    _confirmPassCtrl.dispose();
    _experienceCtrl.dispose();
    _specialtiesCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _clearError(String _) {
    if (_errorMsg != null) setState(() => _errorMsg = null);
  }

  Future<void> _register() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    // Passwords are taken exactly as typed, spaces included.
    final pass = _passCtrl.text;
    final confirm = _confirmPassCtrl.text;

    if (name.isEmpty || email.isEmpty || phone.isEmpty || pass.isEmpty) {
      setState(() => _errorMsg = 'Please fill in all required fields');
      return;
    }
    if (!Validators.isEmail(email)) {
      setState(() => _errorMsg = 'Please enter a valid email address');
      return;
    }
    if (!Validators.isMobile(phone)) {
      setState(() => _errorMsg = 'Please enter a valid mobile number, e.g. 03001234567');
      return;
    }
    final experience = _experienceCtrl.text.trim();
    if (_role == UserRole.tailor && experience.isNotEmpty && int.tryParse(experience) == null) {
      setState(() => _errorMsg = 'Years of experience must be a whole number, e.g. 5');
      return;
    }
    if (pass.length < 8) {
      setState(() => _errorMsg = 'Password must be at least 8 characters');
      return;
    }
    if (pass != confirm) {
      setState(() => _errorMsg = 'Passwords do not match');
      return;
    }

    setState(() { _loading = true; _errorMsg = null; });

    if (_role == UserRole.customer) {
      final res = await AuthService().sendOtp(phone, email: email, name: name, channel: _otpChannel);
      if (!mounted) return;
      setState(() => _loading = false);
      if (res.ok) {
        setState(() {
          _step = 2;
          _otpEmailed = res.emailed;
          _otpDest = res.destination;
          _successMsg = res.emailed ? 'Code sent to ${res.destination}' : 'Code sent to $phone';
        });
      } else {
        setState(() => _errorMsg = 'The code could not be sent. Please try again.');
      }
    } else {
      await _completeRegistration();
    }
  }

  // Sends the code again on the chosen channel from the OTP step. A channel
  // change (Email/SMS) and the Resend link both come here.
  Future<void> _resendOtp(String channel) async {
    setState(() { _loading = true; _errorMsg = null; _successMsg = null; _otpChannel = channel; });
    final res = await AuthService().sendOtp(
      _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      name: _nameCtrl.text.trim(),
      channel: channel,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (res.ok) {
        _otpEmailed = res.emailed;
        _otpDest = res.destination;
        _successMsg = res.emailed ? 'Code sent to ${res.destination}' : 'Code shown in the API window';
      } else {
        _errorMsg = 'Could not send the code';
      }
    });
  }

  Future<void> _verifyOtp() async {
    final otp = _otpCtrl.text.trim();
    if (otp.isEmpty) {
      setState(() { _errorMsg = 'Please enter the 4-digit code'; _successMsg = null; });
      return;
    }
    setState(() { _loading = true; _errorMsg = null; });
    final verified = await AuthService().verifyOtp(_phoneCtrl.text.trim(), otp);
    if (!mounted) return;
    if (verified) {
      await _completeRegistration();
    } else {
      setState(() { _loading = false; _errorMsg = 'The code is wrong or has expired.'; _successMsg = null; });
    }
  }

  Future<void> _completeRegistration() async {
    final specialties = _specialtiesCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final result = await AuthService().register(
      name: _nameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      password: _passCtrl.text,
      role: _role,
      city: _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
      experienceYears: int.tryParse(_experienceCtrl.text.trim()),
      specialties: specialties,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.success && result.user != null) {
      Widget destination;
      switch (result.user!.role) {
        case UserRole.customer:
          destination = const MainNavigationCustomer();
        case UserRole.tailor:
          destination = const MainNavigationTailor();
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => destination),
        (route) => false,
      );
    } else {
      setState(() => _errorMsg = result.error ?? 'Sign up failed. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      icon: Icon(Icons.arrow_back_ios_new, color: AppColors.textPrimary, size: 18),
                      onPressed: () {
                        if (_step == 2) {
                          setState(() { _step = 1; _errorMsg = null; });
                        } else {
                          Navigator.pop(context);
                        }
                      },
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _step == 2 ? 'Verify Your Account' : 'Sign Up',
                      style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    _step == 2 ? 'Enter the code we sent you' : 'Fill in your details to get started',
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 24),
                if (_step == 1) _buildRegistrationForm(),
                if (_step == 2) _buildOtpStep(),
                if (_errorMsg != null) ...[
                  const SizedBox(height: 14),
                  _buildErrorBanner(_errorMsg!),
                ],
                if (_successMsg != null && _step == 2) ...[
                  const SizedBox(height: 14),
                  _buildSuccessBanner(_successMsg!),
                ],
                const SizedBox(height: 24),
                GradientButton(
                  text: _step == 2 ? 'Verify & Sign Up' : (_role == UserRole.customer ? 'Send Code' : 'Sign Up'),
                  onTap: _step == 2 ? _verifyOtp : _register,
                  loading: _loading,
                ),
                const SizedBox(height: 20),
                Center(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: RichText(
                      text: TextSpan(
                        style: GoogleFonts.poppins(fontSize: 13),
                        children: [
                          TextSpan(text: 'Already have an account? ', style: TextStyle(color: AppColors.textSecondary)),
                          TextSpan(text: 'Sign In', style: TextStyle(color: AppColors.primaryLight, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRegistrationForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('I am a', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 10),
        Row(
          children: [
            RoleChip(label: 'Customer', icon: Icons.person_rounded, selected: _role == UserRole.customer, onTap: () => setState(() => _role = UserRole.customer), color: AppColors.customerColor),
            const SizedBox(width: 10),
            RoleChip(label: 'Tailor', icon: Icons.cut_rounded, selected: _role == UserRole.tailor, onTap: () => setState(() => _role = UserRole.tailor), color: AppColors.tailorColor),
          ],
        ),
        const SizedBox(height: 22),
        AppTextField(onChanged: _clearError, ctrl: _nameCtrl, hint: 'Full Name', icon: Icons.person_outline),
        const SizedBox(height: 14),
        AppTextField(onChanged: _clearError, ctrl: _emailCtrl, hint: 'Email address', icon: Icons.email_outlined, keyboard: TextInputType.emailAddress),
        const SizedBox(height: 14),
        AppTextField(onChanged: _clearError, ctrl: _phoneCtrl, hint: 'Phone number (e.g. 03001234567)', icon: Icons.phone_outlined, keyboard: TextInputType.phone),
        const SizedBox(height: 14),
        AppTextField(onChanged: _clearError, ctrl: _cityCtrl, hint: 'City (optional)', icon: Icons.location_city_outlined),
        if (_role == UserRole.tailor) ...[
          const SizedBox(height: 14),
          AppTextField(onChanged: _clearError, ctrl: _experienceCtrl, hint: 'Years of experience (e.g. 5)', icon: Icons.workspace_premium_outlined, keyboard: TextInputType.number),
          const SizedBox(height: 14),
          AppTextField(onChanged: _clearError, ctrl: _specialtiesCtrl, hint: 'Specialties (e.g. Bridal, Formal)', icon: Icons.star_outline_rounded),
        ],
        const SizedBox(height: 14),
        AppTextField(onChanged: _clearError, 
          ctrl: _passCtrl,
          hint: 'Password (at least 8 characters)',
          icon: Icons.lock_outline_rounded,
          obscure: _obscurePass,
          suffix: IconButton(
            tooltip: _obscurePass ? 'Show password' : 'Hide password',
            icon: Icon(_obscurePass ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: AppColors.textMuted, size: 18),
            onPressed: () => setState(() => _obscurePass = !_obscurePass),
          ),
        ),
        const SizedBox(height: 14),
        AppTextField(onChanged: _clearError, 
          ctrl: _confirmPassCtrl,
          hint: 'Confirm Password',
          icon: Icons.lock_outline_rounded,
          obscure: _obscureConfirm,
          suffix: IconButton(
            tooltip: _obscureConfirm ? 'Show password' : 'Hide password',
            icon: Icon(_obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: AppColors.textMuted, size: 18),
            onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
          ),
        ),
      ],
    );
  }

  Widget _buildOtpStep() {
    final dest = _otpDest.isNotEmpty ? _otpDest : _phoneCtrl.text.trim();
    return Column(
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.primary.withValues(alpha: 0.15),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
          ),
          child: Icon(_otpEmailed ? Icons.mark_email_unread_outlined : Icons.sms_outlined, color: AppColors.primaryLight, size: 36),
        ),
        const SizedBox(height: 20),
        Text(
          'We sent a 4-digit code to',
          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        ),
        Text(
          dest,
          style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 18),
        // Choose where the code is sent. Email uses the address above; SMS
        // falls back to the API window until a text service is connected.
        Row(
          children: [
            _channelChip('Email', Icons.email_outlined, 'email'),
            const SizedBox(width: 10),
            _channelChip('SMS', Icons.sms_outlined, 'sms'),
          ],
        ),
        const SizedBox(height: 20),
        AppTextField(onChanged: _clearError, 
          ctrl: _otpCtrl,
          hint: 'Enter 4-digit code',
          icon: Icons.pin_outlined,
          keyboard: TextInputType.number,
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: _loading ? null : () => _resendOtp(_otpChannel),
          child: Text(
            'Resend code',
            style: GoogleFonts.poppins(color: AppColors.primaryLight, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _otpEmailed
              ? 'Check your inbox (and the spam folder).'
              : 'Until SMS is set up, the code is shown in the API window.',
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
        ),
      ],
    );
  }

  Widget _channelChip(String label, IconData icon, String channel) {
    final selected = _otpChannel == channel;
    return Expanded(
      child: GestureDetector(
        onTap: _loading || selected ? null : () => _resendOtp(channel),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.primary.withValues(alpha: 0.5) : AppColors.textMuted.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: selected ? AppColors.primaryLight : AppColors.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.poppins(
                  color: selected ? AppColors.primaryLight : AppColors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String msg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.error.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
    ),
    child: Row(
      children: [
        Icon(Icons.error_outline, color: AppColors.error, size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text(msg, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12))),
      ],
    ),
  );

  Widget _buildSuccessBanner(String msg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.success.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
    ),
    child: Row(
      children: [
        Icon(Icons.check_circle_outline, color: AppColors.success, size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text(msg, style: GoogleFonts.poppins(color: AppColors.success, fontSize: 12))),
      ],
    ),
  );
}
