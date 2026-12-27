import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/network_picture.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/upload_picker.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/profile_photo.dart';
import '../../auth/screens/login_screen.dart';
import '../../auth/screens/verification_screen.dart';
import '../services/tailor_service.dart';
import 'tailor_reviews_screen.dart';

class TailorProfileManageScreen extends StatefulWidget {
  // The tab to open on: 0 Profile, 1 Portfolio, 2 Pricing.
  final int initialTab;
  const TailorProfileManageScreen({super.key, this.initialTab = 0});

  @override
  State<TailorProfileManageScreen> createState() =>
      _TailorProfileManageScreenState();
}

class _TailorProfileManageScreenState extends State<TailorProfileManageScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Filled from the API when the screen opens.
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();

  bool _saving = false;
  bool _uploadingPhoto = false;

  // The tailor's own price list (GET /api/tailors/:id/garments).
  final List<GarmentPricing> _pricing = [];
  // The tailor's design samples, newest first (GET /api/tailors/:id/portfolio).
  final List<PortfolioItem> _portfolio = [];
  bool _addingSample = false;

  String get _me => AuthService().currentUser?.id ?? '';
  // The shop as customers see it, for the header.
  TailorModel? _profile;

  Future<void> _loadProfile() async {
    final results = await Future.wait([
      TailorService().getMyProfile(),
      TailorService().getGarments(_me),
      TailorService().getPortfolio(_me),
    ]);
    if (!mounted) return;
    final profile = results[0] as TailorModel?;
    final garments = results[1] as List<GarmentPricing>;
    final samples = results[2] as List<PortfolioItem>;
    setState(() {
      _profile = profile;
      _nameCtrl.text = profile?.name ?? '';
      _cityCtrl.text = profile?.city ?? '';
      _bioCtrl.text = profile?.bio ?? '';
      _expCtrl.text = profile == null || profile.experienceYears == 0 ? '' : '${profile.experienceYears}';
      _phoneCtrl.text = AuthService().currentUser?.phone ?? '';
      _pricing
        ..clear()
        ..addAll(garments);
      _portfolio
        ..clear()
        ..addAll(samples);
    });
  }

  // POST /api/tailors/:id/portfolio: a picture, then an optional title.
  Future<void> _addSample() async {
    final UploadFile? picture;
    try {
      picture = await UploadPicker.pickPicture();
    } on UploadProblem catch (problem) {
      if (mounted) _showMessage(problem.message, ok: false);
      return;
    }
    if (picture == null || !mounted) return;
    final title = await _askSampleTitle(picture);
    if (title == null || !mounted) return;
    setState(() => _addingSample = true);
    final item = await TailorService().addPortfolioSample(tailorId: _me, image: picture, title: title);
    if (!mounted) return;
    setState(() {
      _addingSample = false;
      if (item != null) _portfolio.insert(0, item);
    });
    _showMessage(
      item != null ? 'Sample added to your portfolio' : (TailorService().lastError ?? 'Could not add the sample'),
      ok: item != null,
    );
  }

  // Shows the picked picture and asks for a title. null when cancelled.
  Future<String?> _askSampleTitle(UploadFile picture) {
    final titleCtrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Add Sample', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        // A dialog sizes itself to its content, so the content needs a finite
        // width: an infinitely wide picture broke the layout and the dialog
        // never showed.
        content: SizedBox(
          width: 320,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                picture.bytes,
                height: 160,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(height: 40),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              maxLength: 80,
              style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Title, such as Bridal Lehenga (optional)',
                hintStyle: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, titleCtrl.text.trim()),
            child: Text('Add', style: GoogleFonts.poppins(color: AppColors.tealLight, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // DELETE /api/tailors/:id/portfolio/:itemId, after asking.
  Future<void> _removeSample(PortfolioItem item) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove this sample?', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(
          'Customers will no longer see it on your profile.',
          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Keep', style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove', style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final ok = await TailorService().removePortfolioSample(_me, item.id);
    if (!mounted) return;
    if (ok) setState(() => _portfolio.removeWhere((sample) => sample.id == item.id));
    _showMessage(ok ? 'Sample removed' : (TailorService().lastError ?? 'Could not remove the sample'), ok: ok);
  }

  Future<void> _changePhoto() => changeProfilePhoto(
        context,
        busy: (uploading) {
          if (mounted) setState(() => _uploadingPhoto = uploading);
        },
      );

  Widget _initialLetter() => Center(
        child: Text(
          initialsOf(_profile?.name ?? AuthService().currentUser?.name ?? '', max: 1),
          style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 34),
        ),
      );

  void _showMessage(String text, {bool ok = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: GoogleFonts.poppins()),
        backgroundColor: ok ? AppColors.success : AppColors.error,
      ),
    );
  }

  // A getter, so the colours follow the theme when it changes on this screen.
  List<Color> get _portfolioColors => [
    AppColors.primary,
    AppColors.teal,
    AppColors.secondary,
    AppColors.warning,
    AppColors.info,
    AppColors.success,
    AppColors.orange,
    AppColors.gold,
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this, initialIndex: widget.initialTab);
    _loadProfile();
    AppRefresh.profile.addListener(_showProfile);
  }

  // The photo may have changed on the other copy of this screen.
  void _showProfile() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppRefresh.profile.removeListener(_showProfile);
    _tabController.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _expCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  // PUT /api/tailors/:id. The phone number is part of the account.
  Future<void> _handleSave() async {
    final name = _nameCtrl.text.trim();
    final years = _expCtrl.text.trim();
    if (name.length < 2) {
      _showMessage('Enter a business name of at least 2 characters', ok: false);
      return;
    }
    if (!Validators.isMobile(_phoneCtrl.text)) {
      _showMessage('Enter a valid mobile number, e.g. 03001234567', ok: false);
      return;
    }
    final parsedYears = years.isEmpty ? null : int.tryParse(years);
    if (years.isNotEmpty && (parsedYears == null || parsedYears < 0 || parsedYears > 60)) {
      _showMessage('Years of experience must be a whole number from 0 to 60', ok: false);
      return;
    }
    setState(() => _saving = true);
    final updated = await TailorService().updateProfile(
      tailorId: _me,
      name: name,
      phone: _phoneCtrl.text.trim(),
      city: _cityCtrl.text.trim(),
      bio: _bioCtrl.text.trim(),
      experienceYears: parsedYears,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      // The header shows the saved name.
      if (updated != null) _profile = updated;
    });
    if (updated != null) AppRefresh.profileChanged();
    _showMessage(updated != null ? 'Profile updated' : (TailorService().lastError ?? 'Could not save the profile'), ok: updated != null);
  }

  // Adds a garment, or edits the one at [index]. A name and a price above zero
  // are required; the dialog stays open and says what is missing.
  void _showGarmentDialog({int? index}) {
    final item = index == null ? null : _pricing[index];
    final garmentCtrl = TextEditingController(text: item?.garment ?? '');
    final priceCtrl = TextEditingController(text: item == null ? '' : item.price.toInt().toString());
    final timeCtrl = TextEditingController(text: item?.estimatedTime ?? '');
    String? error;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            item == null ? 'Add Garment' : 'Edit Garment',
            style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(hint: 'Garment name', ctrl: garmentCtrl, onChanged: (_) { if (error != null) setDialogState(() => error = null); }),
              const SizedBox(height: 10),
              AppTextField(hint: 'Price (Rs)', ctrl: priceCtrl, keyboard: TextInputType.number, onChanged: (_) { if (error != null) setDialogState(() => error = null); }),
              const SizedBox(height: 10),
              AppTextField(hint: 'Estimated time (e.g. 3-4 days)', ctrl: timeCtrl, onChanged: (_) { if (error != null) setDialogState(() => error = null); }),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            if (index != null)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _confirmDeleteGarment(index);
                },
                child: Text('Delete',
                    style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted)),
            ),
            GestureDetector(
              onTap: () {
                final name = garmentCtrl.text.trim();
                final price = Validators.positiveNumber(priceCtrl.text);
                if (name.isEmpty || price == null) {
                  setDialogState(() => error = name.isEmpty ? 'Enter the garment name' : 'Enter a price above zero');
                  return;
                }
                final time = timeCtrl.text.trim();
                // Customers see how long it takes, so a new garment needs it.
                if (time.isEmpty && (item?.estimatedTime ?? '').isEmpty) {
                  setDialogState(() => error = 'Enter the estimated time, e.g. 3-4 days');
                  return;
                }
                Navigator.pop(ctx);
                _saveGarment(
                  index: index,
                  name: name,
                  price: price,
                  time: time.isEmpty ? (item?.estimatedTime ?? '') : time,
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(item == null ? 'Add' : 'Save',
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // POST or PUT /api/tailors/:id/garments. The estimated time is required.
  Future<void> _saveGarment({int? index, required String name, required double price, required String time}) async {
    final saved = index == null
        ? await TailorService().addGarment(tailorId: _me, garment: name, price: price, estimatedTime: time)
        : await TailorService().updateGarment(
            tailorId: _me, garmentId: _pricing[index].id, garment: name, price: price, estimatedTime: time,
          );
    if (!mounted) return;
    if (saved == null) {
      _showMessage(TailorService().lastError ?? 'Could not save the garment', ok: false);
      return;
    }
    setState(() {
      if (index == null) {
        _pricing.add(saved);
      } else {
        _pricing[index] = saved;
      }
    });
  }

  // DELETE /api/tailors/:id/garments/:garmentId
  Future<void> _deleteGarment(int index) async {
    final ok = await TailorService().removeGarment(_me, _pricing[index].id);
    if (!mounted) return;
    if (ok) {
      setState(() => _pricing.removeAt(index));
    } else {
      _showMessage(TailorService().lastError ?? 'Could not delete the garment', ok: false);
    }
  }

  // Deleting a garment removes it from the price list customers see, so ask first.
  void _confirmDeleteGarment(int index) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete Garment?',
            style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(
          'Remove ${_pricing[index].garment} from your price list?',
          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _deleteGarment(index);
            },
            child: Text('Delete',
                style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              const SewAppBar(title: 'My Profile'),
              _buildProfileHeader(),
              _buildTabBar(),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildProfileTab(),
                    _buildPortfolioTab(),
                    _buildPricingTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomRight,
            children: [
              // Tap to add, change or remove the profile photo.
              GestureDetector(
                onTap: _uploadingPhoto ? null : _changePhoto,
                child: Container(
                width: 88,
                height: 88,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
                ),
                child: (AuthService().currentUser?.avatar ?? '').isNotEmpty
                    ? NetworkPicture(url: AuthService().currentUser!.avatar, radius: 44, placeholder: _initialLetter())
                    : _initialLetter(),
                ),
              ),
              // The verified mark is next to the name.
              Positioned(
                right: -4,
                bottom: -2,
                child: Tooltip(
                  message: 'Change profile photo',
                  child: GestureDetector(
                    onTap: _uploadingPhoto ? null : _changePhoto,
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: _uploadingPhoto
                          ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(Icons.camera_alt_rounded, color: AppColors.tealLight, size: 16),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  _profile?.name ?? AuthService().currentUser?.name ?? '',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ),
              if (_profile?.isVerified ?? false) ...[
                const SizedBox(width: 6),
                Icon(Icons.verified_rounded, color: AppColors.info, size: 18),
              ],
            ],
            ),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TailorReviewsScreen())),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: StarRating(rating: _profile?.rating ?? 0),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: TabBar(
        controller: _tabController,
        // Fill the whole tab, like the tab bars on the customer screens.
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
          borderRadius: BorderRadius.circular(10),
        ),
        labelColor: Colors.white,
        unselectedLabelColor: AppColors.textMuted,
        labelStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelStyle: GoogleFonts.poppins(fontSize: 12),
        dividerColor: Colors.transparent,
        tabs: const [
          Tab(text: 'Profile'),
          Tab(text: 'Portfolio'),
          Tab(text: 'Pricing'),
        ],
      ),
    );
  }

  Widget _buildProfileTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        children: [
          AppTextField(hint: 'Business Name', icon: Icons.storefront_rounded, ctrl: _nameCtrl, label: 'Business Name'),
          const SizedBox(height: 14),
          AppTextField(hint: 'Phone Number', icon: Icons.phone_rounded, ctrl: _phoneCtrl, keyboard: TextInputType.phone, label: 'Phone'),
          const SizedBox(height: 14),
          AppTextField(hint: 'City', icon: Icons.location_on_rounded, ctrl: _cityCtrl, label: 'City'),
          const SizedBox(height: 14),
          AppTextField(hint: 'Years of experience', icon: Icons.work_history_rounded, ctrl: _expCtrl, label: 'Experience'),
          const SizedBox(height: 14),
          AppTextField(hint: 'Bio / Description', icon: Icons.info_outline_rounded, ctrl: _bioCtrl, maxLines: 3, label: 'Bio'),
          const SizedBox(height: 24),
          GradientButton(
            text: 'Save Changes',
            colors: [AppColors.teal, AppColors.tealLight],
            loading: _saving,
            onTap: _handleSave,
          ),
          const SizedBox(height: 20),
          _LinkTile(
            icon: Icons.verified_user_rounded,
            label: 'Verification',
            subtitle: 'CNIC and business proof',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const VerificationScreen()),
            ),
          ),
          const SizedBox(height: 10),
          // Off switches the whole app to the light theme. The choice is saved.
          _LinkTile(
            icon: AppColors.isLight ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            label: 'Dark Mode',
            subtitle: AppColors.isLight ? 'The light theme is on' : 'The dark theme is on',
            onTap: ThemeController.toggle,
            trailing: Switch(
              value: !AppColors.isLight,
              onChanged: (dark) => ThemeController.setLight(!dark),
              activeThumbColor: AppColors.tealLight,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: AppColors.card,
                  title: Text('Sign Out?', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                  content: Text('You will need to sign in again to use SewSmart.', style: GoogleFonts.poppins(color: AppColors.textSecondary)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted))),
                    TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Sign Out', style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600))),
                  ],
                ),
              );
              if (confirm == true && mounted) {
                await AuthService().logout();
                if (mounted) {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  );
                }
              }
            },
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.error.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.logout_rounded, color: AppColors.error, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Sign Out',
                      style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildPortfolioTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        children: [
          GestureDetector(
            onTap: _addingSample ? null : _addSample,
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.tealLight.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(12),
                color: AppColors.teal.withValues(alpha: 0.08),
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_addingSample)
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.tealLight),
                      )
                    else
                      Icon(Icons.add_photo_alternate_rounded, color: AppColors.tealLight, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      _addingSample ? 'Uploading...' : 'Add Sample',
                      style: GoogleFonts.poppins(color: AppColors.tealLight, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'JPG, PNG or WebP photos of your work, up to 5 MB. Customers see them on your profile. Tap a sample to see it, or the cross to remove it.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 16),
          if (_portfolio.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Column(
                children: [
                  Icon(Icons.photo_library_outlined, color: AppColors.textMuted, size: 40),
                  const SizedBox(height: 10),
                  Text(
                    'No samples yet. Add photos of your best work.',
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _portfolio.length,
              itemBuilder: (_, i) => _buildSample(_portfolio[i], i),
            ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // One portfolio sample. Demo samples without a picture show a coloured tile.
  Widget _buildSample(PortfolioItem item, int i) {
    final placeholder = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _portfolioColors[i % _portfolioColors.length].withValues(alpha: 0.6),
            _portfolioColors[(i + 1) % _portfolioColors.length].withValues(alpha: 0.4),
          ],
        ),
      ),
      child: const Icon(Icons.checkroom_rounded, color: Colors.white54, size: 32),
    );
    return GestureDetector(
      onTap: item.imageUrl.isEmpty
          ? null
          : () => showPictureViewer(context, item.imageUrl, title: item.title.isEmpty ? null : item.title),
      child: Stack(
        children: [
          Positioned.fill(child: NetworkPicture(url: item.imageUrl, placeholder: placeholder)),
          if (item.title.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.65)],
                  ),
                ),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          // The admin hid it after a report (4.10), so customers do not see it.
          if (item.status == 'flagged')
            Positioned(
              left: 4,
              top: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(color: AppColors.error, borderRadius: BorderRadius.circular(6)),
                child: Text('Hidden', style: GoogleFonts.poppins(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w600)),
              ),
            ),
          Positioned(
            right: 4,
            top: 4,
            child: GestureDetector(
              onTap: () => _removeSample(item),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.close_rounded, color: Colors.white, size: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPricingTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        children: [
          ..._pricing.asMap().entries.map((entry) => _PricingItem(
            pricing: entry.value,
            onEdit: () => _showGarmentDialog(index: entry.key),
          )),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () => _showGarmentDialog(),
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.tealLight.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(12),
                color: AppColors.teal.withValues(alpha: 0.08),
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, color: AppColors.tealLight, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Add New Garment',
                      style: GoogleFonts.poppins(color: AppColors.tealLight, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

// A row that opens another screen, such as Verification, or holds a switch.
class _LinkTile extends StatelessWidget {
  final IconData icon;
  final String label, subtitle;
  final VoidCallback onTap;
  // Shown in place of the arrow, such as a switch.
  final Widget? trailing;
  const _LinkTile({required this.icon, required this.label, required this.subtitle, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: AppColors.tealLight, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(subtitle, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
              ],
            ),
          ),
          trailing ?? Icon(Icons.arrow_forward_ios_rounded, color: AppColors.textMuted, size: 14),
        ],
      ),
    );
  }
}

class _PricingItem extends StatelessWidget {
  final GarmentPricing pricing;
  final VoidCallback onEdit;
  const _PricingItem({required this.pricing, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(Icons.checkroom_rounded, color: AppColors.tealLight, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pricing.garment,
                  style: GoogleFonts.poppins(
                      color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  pricing.estimatedTime,
                  style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            'Rs ${pricing.price.toInt()}',
            style: GoogleFonts.poppins(
                color: AppColors.tealLight, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: onEdit,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.edit_rounded, color: AppColors.primaryLight, size: 14),
            ),
          ),
        ],
      ),
    );
  }
}
