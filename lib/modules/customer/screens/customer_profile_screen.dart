import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/models/app_models.dart';
import '../../../core/utils/validators.dart';
import '../../../core/utils/app_refresh.dart';
import '../../auth/screens/login_screen.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/upload_picker.dart';
import '../../../core/widgets/network_picture.dart';
import '../services/customer_service.dart';
import 'addresses_screen.dart';
import 'payment_methods_screen.dart';
import 'saved_designs_screen.dart';
import 'order_history_screen.dart';
// ignore_for_file: use_build_context_synchronously

class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({super.key});

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  bool _notifications = true;
  bool _signingOut = false;
  bool _uploadingAvatar = false;
  int _savedCount = 0;
  int _totalOrders = 0;
  int _reviewCount = 0;

  @override
  void initState() {
    super.initState();
    _loadNotificationPref();
    _loadSavedCount();
    _loadCounts();
    // The order count changes when an order is placed.
    AppRefresh.orders.addListener(_loadCounts);
    // The saved count changes when a design is saved or removed anywhere.
    AppRefresh.wishlist.addListener(_loadSavedCount);
  }

  // The Notifications switch is a setting on this device, kept between visits.
  static const _notifKey = 'pref_notifications_enabled';

  Future<void> _loadNotificationPref() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _notifications = prefs.getBool(_notifKey) ?? true);
  }

  Future<void> _setNotifications(bool on) async {
    setState(() => _notifications = on);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notifKey, on);
    _snack(on ? 'Notifications turned on' : 'Notifications turned off', AppColors.info);
  }

  Future<void> _loadSavedCount() async {
    final saved = await CustomerService().getWishlist();
    if (mounted) setState(() => _savedCount = saved.length);
  }

  void _openOrders() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderHistoryScreen()));
  }

  void _snack(String text, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: color),
    );
  }

  // Pick and upload a profile picture, or remove the current one.
  Future<void> _changeAvatar(UserModel user) async {
    if (_uploadingAvatar) return;
    if (user.avatar != null) {
      final action = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_library_rounded, color: AppColors.primaryLight),
                title: Text('Choose a new photo', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 14)),
                onTap: () => Navigator.pop(ctx, 'choose'),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: AppColors.error),
                title: Text('Remove photo', style: GoogleFonts.poppins(color: AppColors.error, fontSize: 14)),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
            ],
          ),
        ),
      );
      if (action == 'remove') {
        setState(() => _uploadingAvatar = true);
        final res = await AuthService().removeAvatar();
        if (!mounted) return;
        setState(() => _uploadingAvatar = false);
        if (!res.success) _snack(res.error ?? 'Could not remove the photo', AppColors.error);
        return;
      }
      if (action != 'choose') return;
    }
    final UploadFile? picture;
    try {
      picture = await UploadPicker.pickPicture();
    } on UploadProblem catch (problem) {
      _snack(problem.message, AppColors.error);
      return;
    }
    if (picture == null || !mounted) return;
    setState(() => _uploadingAvatar = true);
    final res = await AuthService().updateAvatar(picture);
    if (!mounted) return;
    setState(() => _uploadingAvatar = false);
    if (!res.success) _snack(res.error ?? 'Could not upload the photo', AppColors.error);
  }

  void _openSavedDesigns() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SavedDesignsScreen()));
  }

  // The customer's orders, and their reviews, found in the reviews of the
  // tailors they ordered from.
  Future<void> _loadCounts() async {
    final user = _user;
    if (user == null) return;
    final orders = await CustomerService().getMyOrders(user.id);
    final tailorIds = orders.map((o) => o.tailorId).toSet();
    final reviews = await Future.wait(tailorIds.map(CustomerService().getTailorReviews));
    if (!mounted) return;
    setState(() {
      _totalOrders = orders.length;
      _reviewCount = reviews.expand((list) => list).where((r) => r.customerId == user.id).length;
    });
  }

  @override
  void dispose() {
    AppRefresh.orders.removeListener(_loadCounts);
    AppRefresh.wishlist.removeListener(_loadSavedCount);
    super.dispose();
  }

  UserModel? get _user => AuthService().currentUser;


  Future<void> _signOut() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: Text('Sign Out?', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text('You will need to sign in again to use SewSmart.',
            style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Sign Out', style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _signingOut = true);
    await AuthService().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              children: [
                _buildHeader(user),
                _buildStatRow(),
                const SizedBox(height: 8),
                _buildAccountSection(user),
                _buildAppSection(),
                _buildSupportSection(),
                const SizedBox(height: 20),
                _buildSignOutButton(),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(UserModel user) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        children: [
          Stack(
            alignment: Alignment.bottomRight,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.primary, AppColors.primaryLight, AppColors.teal],
                  ),
                  boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 20)],
                ),
                child: ClipOval(
                  child: user.avatar != null && user.avatar!.isNotEmpty
                      ? NetworkPicture(
                          url: user.avatar,
                          radius: 45,
                          placeholder: Center(
                            child: Text(user.initials,
                                style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 30)),
                          ),
                        )
                      : Center(
                          child: Text(user.initials,
                              style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 30)),
                        ),
                ),
              ),
              // Tap to add, change or remove the profile picture.
              GestureDetector(
                onTap: _uploadingAvatar ? null : () => _changeAvatar(user),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.surface,
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: _uploadingAvatar
                      ? const Padding(
                          padding: EdgeInsets.all(7),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.camera_alt_rounded, color: AppColors.textSecondary, size: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(user.name, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(user.email, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13)),
          const SizedBox(height: 4),
          Text(user.phone, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.customerColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.customerColor.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.person_rounded, color: AppColors.customerColor, size: 14),
                const SizedBox(width: 5),
                Text('Customer', style: GoogleFonts.poppins(color: AppColors.customerColor, fontSize: 11, fontWeight: FontWeight.w600)),
                if (user.isVerified) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.verified_rounded, color: AppColors.info, size: 14),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Row(
        children: [
          _StatBox(label: 'Orders', value: '$_totalOrders', icon: Icons.receipt_long_rounded, color: AppColors.primary, onTap: _openOrders),
          const SizedBox(width: 10),
          _StatBox(label: 'Reviews', value: '$_reviewCount', icon: Icons.star_rounded, color: AppColors.gold),
          const SizedBox(width: 10),
          _StatBox(
            label: 'Saved',
            value: '$_savedCount',
            icon: Icons.bookmark_rounded,
            color: AppColors.teal,
            onTap: _openSavedDesigns,
          ),
        ],
      ),
    );
  }

  void _showInfoDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title,
            style: GoogleFonts.poppins(
                color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(message,
            style: GoogleFonts.poppins(
                color: AppColors.textSecondary, fontSize: 13, height: 1.6)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close',
                style: GoogleFonts.poppins(color: AppColors.primaryLight)),
          ),
        ],
      ),
    );
  }

  // PUT /api/users/me through AuthService.updateProfile. The dialog stays open
  // with the reason when the API refuses, and closes only after a real save.
  void _showEditProfileDialog(UserModel user) {
    final nameCtrl = TextEditingController(text: user.name);
    final phoneCtrl = TextEditingController(text: user.phone);
    String? error;
    bool saving = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          Future<void> save() async {
            final name = nameCtrl.text.trim();
            final phone = phoneCtrl.text.trim();
            if (name.length < 2) {
              setDialog(() => error = 'Please enter your full name');
              return;
            }
            if (!Validators.isMobile(phone)) {
              setDialog(() => error = 'Please enter a valid mobile number, e.g. 0300-1234567');
              return;
            }
            setDialog(() { saving = true; error = null; });
            final result = await AuthService().updateProfile(
              name: name == user.name ? null : name,
              phone: phone == user.phone ? null : phone,
            );
            if (!ctx.mounted) return;
            if (!result.success) {
              setDialog(() { saving = false; error = result.error ?? 'Your profile could not be saved'; });
              return;
            }
            Navigator.pop(ctx);
            if (!mounted) return;
            setState(() {});
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Profile updated', style: GoogleFonts.poppins()),
                backgroundColor: AppColors.success,
              ),
            );
          }

          return AlertDialog(
            backgroundColor: AppColors.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text('Edit Profile',
                style: GoogleFonts.poppins(
                    color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(hint: 'Full Name', label: 'Full Name', icon: Icons.person_rounded, ctrl: nameCtrl),
                const SizedBox(height: 10),
                AppTextField(
                    hint: 'Phone number',
                    label: 'Phone number',
                    icon: Icons.phone_rounded,
                    ctrl: phoneCtrl,
                    keyboard: TextInputType.phone),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12)),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: Text('Cancel',
                    style: GoogleFonts.poppins(color: AppColors.textMuted)),
              ),
              GestureDetector(
                onTap: saving ? null : save,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryLight]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(saving ? 'Saving...' : 'Save',
                      style: GoogleFonts.poppins(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAccountSection(UserModel user) {
    return _SettingsSection(
      title: 'Account',
      icon: Icons.person_outline_rounded,
      children: [
        _SettingsTile(
          icon: Icons.edit_outlined,
          label: 'Edit Profile',
          onTap: () => _showEditProfileDialog(user),
        ),
        _SettingsTile(
          icon: Icons.location_on_outlined,
          label: 'Addresses',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AddressesScreen()),
          ),
        ),
        _SettingsTile(
          icon: Icons.bookmark_border_rounded,
          label: 'Saved Designs',
          onTap: _openSavedDesigns,
        ),
        _SettingsTile(
          icon: Icons.credit_card_outlined,
          label: 'Payment Methods',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => const PaymentMethodsScreen()),
          ),
        ),
      ],
    );
  }

  Widget _buildAppSection() {
    return _SettingsSection(
      title: 'App Settings',
      icon: Icons.settings_outlined,
      children: [
        _SettingsTile(
          icon: Icons.notifications_outlined,
          label: 'Notifications',
          trailing: Switch(
            value: _notifications,
            onChanged: _setNotifications,
            activeThumbColor: AppColors.primaryLight,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onTap: null,
        ),
        _SettingsTile(
          icon: Icons.language_outlined,
          label: 'Language',
          trailing: 'English',
          onTap: () => _showInfoDialog(
              'Language', 'SewSmart is available in English for now. Urdu is planned for a later version.'),
        ),
        // Off switches the whole app to the light theme. The choice is saved.
        _SettingsTile(
          icon: AppColors.isLight ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          label: 'Dark Mode',
          trailing: Switch(
            value: !AppColors.isLight,
            onChanged: (dark) => ThemeController.setLight(!dark),
            activeThumbColor: AppColors.primaryLight,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onTap: ThemeController.toggle,
        ),
      ],
    );
  }

  Widget _buildSupportSection() {
    return _SettingsSection(
      title: 'Support',
      icon: Icons.help_outline_rounded,
      children: [
        _SettingsTile(
          icon: Icons.help_center_outlined,
          label: 'Help Center',
          onTap: () => _showInfoDialog('Help Center',
              'Frequently Asked Questions:\n\n• How do I place an order?\n  Open a tailor → Book Now → fill in the details\n\n• How do I track my order?\n  Orders tab → tap the order\n\n• Something wrong with an order?\n  Open the order → Report a problem with this order. Our team replies in the app.'),
        ),
        _SettingsTile(
          icon: Icons.privacy_tip_outlined,
          label: 'Privacy Policy',
          onTap: () => _showInfoDialog('Privacy Policy',
              'SewSmart collects only the data needed to provide tailoring services: your name, contact details, addresses, measurements and orders. Your personal information is never shared with third parties without your consent, and you can ask us to delete your account at any time through Report a problem.'),
        ),
        _SettingsTile(
          icon: Icons.info_outline_rounded,
          label: 'About SewSmart',
          trailing: 'v1.0.0',
          onTap: () => _showInfoDialog('About SewSmart',
              'SewSmart v1.0.0\n\nAI-powered digital tailoring marketplace connecting customers with skilled tailors across Pakistan.\n\nDeveloped as Final Year Project\nUniversity of Central Punjab\n\n© 2025 SewSmart'),
        ),
      ],
    );
  }

  Widget _buildSignOutButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GestureDetector(
        onTap: _signOut,
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            color: AppColors.error.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_signingOut)
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.error, strokeWidth: 2))
              else ...[
                Icon(Icons.logout_rounded, color: AppColors.error, size: 20),
                const SizedBox(width: 10),
                Text('Sign Out', style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600, fontSize: 14)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const _StatBox({required this.label, required this.value, required this.icon, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 4),
            Text(value, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
            Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
          ],
        ),
      ),
    ),
  );
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  const _SettingsSection({required this.title, required this.icon, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: AppColors.textMuted, size: 14),
            const SizedBox(width: 6),
            Text(title, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(children: children),
        ),
      ],
    ),
  );
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final dynamic trailing;
  final VoidCallback? onTap;
  const _SettingsTile({required this.icon, required this.label, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    Widget? trailingWidget;
    if (trailing is Widget) {
      trailingWidget = trailing as Widget;
    } else if (trailing is String) {
      trailingWidget = Text(trailing as String, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12));
    } else {
      trailingWidget = Icon(Icons.arrow_forward_ios_rounded, color: AppColors.textMuted, size: 14);
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: AppColors.textSecondary, size: 17),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 13))),
            trailingWidget,
          ],
        ),
      ),
    );
  }
}
