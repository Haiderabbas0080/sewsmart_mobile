import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/network_picture.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../../support/screens/report_content_sheet.dart';
import '../../tailor/screens/tailor_chat_screen.dart';
import '../services/customer_service.dart';
import 'place_order_screen.dart';
import 'write_review_screen.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/utils/date_format.dart';

class TailorProfileScreen extends StatefulWidget {
  final TailorModel tailor;
  const TailorProfileScreen({super.key, required this.tailor});

  @override
  State<TailorProfileScreen> createState() => _TailorProfileScreenState();
}

class _TailorProfileScreenState extends State<TailorProfileScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // The tailor as the list gave them, then as the API has them now: a review
  // changes the rating.
  late TailorModel _tailor = widget.tailor;
  // This tailor's own price list and reviews, loaded from the API.
  List<GarmentPricing> _pricing = const [];
  List<ReviewModel> _reviews = const [];
  // The tailor's design samples (GET /api/tailors/:id/portfolio).
  List<PortfolioItem> _portfolio = const [];
  bool _portfolioLoaded = false;
  // Whether the customer saved this tailor. Null until it is known.
  bool? _saved;
  bool _saving = false;
  // The customer's newest order with this tailor that they can review.
  OrderModel? _toReview;

  Future<void> _loadSaved() async {
    final saved = await CustomerService().getSavedTailors();
    if (mounted) setState(() => _saved = saved.any((t) => t.id == widget.tailor.id));
  }

  Future<void> _toggleSaved() async {
    if (_saving || _saved == null) return;
    final save = !_saved!;
    setState(() => _saving = true);
    final service = CustomerService();
    final ok = save ? await service.saveTailor(widget.tailor.id) : await service.unsaveTailor(widget.tailor.id);
    if (ok) AppRefresh.wishlistChanged();
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _saved = save;
    });
    _snack(
      !ok
          ? (service.lastError ?? 'Could not save ${widget.tailor.name}')
          : save
              ? 'Saved. Find ${widget.tailor.name} in Profile, under Saved.'
              : '${widget.tailor.name} removed from your saved tailors',
      ok ? AppColors.success : AppColors.error,
    );
  }

  void _snack(String text, Color color) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text, style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: color));
  }

  // Opens the phone's share sheet. There is no public web page of a tailor, so
  // the text says where to find them. An iPad needs the button's position.
  Future<void> _share(BuildContext button) async {
    final t = _tailor;
    final box = button.findRenderObject() as RenderBox?;
    final details = [
      if (t.city.isNotEmpty) t.city,
      if (t.rating > 0) 'rated ${t.rating.toStringAsFixed(1)}',
      if (t.priceFrom > 0) 'from Rs ${t.priceFrom.toInt()}',
    ];
    try {
      await SharePlus.instance.share(ShareParams(
        subject: '${t.name} on SewSmart',
        text: '${t.name}${details.isEmpty ? '' : ' (${details.join(', ')})'}\n'
            '${t.specialties.isEmpty ? '' : '${t.specialties.join(', ')}\n'}'
            'Search for "${t.name}" in the SewSmart app to see their work and order.',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (_) {
      if (mounted) _snack('Sharing is not available on this device', AppColors.error);
    }
  }

  Future<void> _writeReview(OrderModel order) async {
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => WriteReviewScreen(order: order)),
    );
    if (sent != true || !mounted) return;
    AppRefresh.ordersChanged();
    _snack('Thanks for your review!', AppColors.success);
    await _loadDetails();
  }

  Future<void> _loadDetails() async {
    final results = await Future.wait([
      CustomerService().getTailorGarments(widget.tailor.id),
      CustomerService().getTailorReviews(widget.tailor.id),
      CustomerService().getTailorPortfolio(widget.tailor.id),
      CustomerService().getMyOrders(AuthService().currentUser?.id ?? ''),
      CustomerService().getTailorById(widget.tailor.id),
    ]);
    if (!mounted) return;
    setState(() {
      _pricing = results[0] as List<GarmentPricing>;
      _reviews = results[1] as List<ReviewModel>;
      _portfolio = results[2] as List<PortfolioItem>;
      _portfolioLoaded = true;
      _tailor = results[4] as TailorModel? ?? _tailor;
      final reviewed = _reviews.map((r) => r.orderId).toSet();
      final done = (results[3] as List<OrderModel>)
          .where((o) => o.tailorId == widget.tailor.id)
          .where((o) => o.status == OrderStatus.delivered || o.status == OrderStatus.completed)
          .where((o) => !reviewed.contains(o.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _toReview = done.firstOrNull;
    });
  }

  // The one chat with this tailor, before and after ordering.
  void _openChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TailorChatScreen(contactName: widget.tailor.name, otherUserId: widget.tailor.id),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadDetails();
    _loadSaved();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _tailor;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(t),
              _buildStatRow(t),
              _buildTabBar(),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildPortfolio(),
                    _buildPricingTab(),
                    _buildReviewsTab(),
                  ],
                ),
              ),
              _buildBottomBar(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(TailorModel t) {
    return Stack(
      children: [
        Container(
          height: 120,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primary.withValues(alpha: 0.3), AppColors.teal.withValues(alpha: 0.2)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back_ios_new, color: AppColors.textPrimary, size: 18),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                  Builder(
                    builder: (button) => IconButton(
                      tooltip: 'Share',
                      icon: Icon(Icons.share_outlined, color: AppColors.textPrimary, size: 20),
                      onPressed: () => _share(button),
                    ),
                  ),
                  IconButton(
                    tooltip: _saved == true ? 'Remove from saved' : 'Save',
                    icon: Icon(
                      _saved == true ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                      color: _saved == true ? AppColors.primaryLight : AppColors.textPrimary,
                      size: 22,
                    ),
                    onPressed: _saved == null || _saving ? null : _toggleSaved,
                  ),
                  PopupMenuButton<String>(
                    color: AppColors.cardAlt,
                    icon: Icon(Icons.more_vert_rounded, color: AppColors.textPrimary, size: 20),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onSelected: (_) => showReportContentSheet(
                      context,
                      targetType: 'profile',
                      targetId: t.id,
                      itemLabel: t.name,
                    ),
                    itemBuilder: (_) => [
                      PopupMenuItem<String>(
                        value: 'report',
                        child: Row(
                          children: [
                            Icon(Icons.flag_outlined, color: AppColors.error, size: 16),
                            const SizedBox(width: 8),
                            Text('Report profile', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [AppColors.primary, AppColors.teal],
                      ),
                      border: Border.all(color: AppColors.bg, width: 3),
                      boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 16)],
                    ),
                    clipBehavior: Clip.antiAlias,
                    // avatar is the tailor's photo URL; without one, the initial.
                    child: t.userAvatar.startsWith('http')
                        ? NetworkPicture(url: t.userAvatar, radius: 0)
                        : Center(
                            child: Text(initialsOf(t.name, max: 1), style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 30)),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(t.name, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 17), overflow: TextOverflow.ellipsis),
                            ),
                            if (t.isVerified) ...[
                              const SizedBox(width: 5),
                              Icon(Icons.verified_rounded, color: AppColors.info, size: 16),
                            ],
                          ],
                        ),
                        Row(
                          children: [
                            Icon(Icons.location_on_outlined, color: AppColors.textMuted, size: 13),
                            const SizedBox(width: 2),
                            Text(t.city, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        StarRating(rating: t.rating, size: 12),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(t.bio, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: t.specialties.map((s) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.teal.withValues(alpha: 0.3)),
                  ),
                  child: Text(s, style: GoogleFonts.poppins(color: AppColors.tealLight, fontSize: 10)),
                )).toList(),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatRow(TailorModel t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          _StatBox(label: 'Orders', value: '${t.totalOrders}', icon: Icons.receipt_long_rounded, color: AppColors.primary),
          const SizedBox(width: 10),
          _StatBox(label: 'Rating', value: t.rating > 0 ? t.rating.toStringAsFixed(1) : 'New', icon: Icons.star_rounded, color: AppColors.gold),
          const SizedBox(width: 10),
          _StatBox(label: 'From', value: 'Rs ${t.priceFrom.toInt()}', icon: Icons.payments_outlined, color: AppColors.teal),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          gradient: LinearGradient(colors: [AppColors.primary, AppColors.primaryLight]),
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: AppColors.textSecondary,
        labelStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelStyle: GoogleFonts.poppins(fontSize: 12),
        tabs: const [
          Tab(text: 'Portfolio'),
          Tab(text: 'Pricing'),
          Tab(text: 'Reviews'),
        ],
      ),
    );
  }

  Widget _buildPortfolio() {
    final colors = [
      [AppColors.primary, AppColors.primaryLight],
      [AppColors.teal, AppColors.tealLight],
      [AppColors.secondary, const Color(0xFFEC4899)],
      [AppColors.warning, AppColors.gold],
      [const Color(0xFF8B5CF6), const Color(0xFFA78BFA)],
      [AppColors.info, const Color(0xFF60A5FA)],
    ];
    if (_portfolio.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text(
            _portfolioLoaded ? '${widget.tailor.name} has not added design samples yet.' : 'Loading the samples...',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.0,
      ),
      itemCount: _portfolio.length,
      itemBuilder: (context, i) {
        final item = _portfolio[i];
        final name = item.title.isEmpty ? 'Design ${i + 1}' : item.title;
        // Demo samples without a picture show a coloured tile with the name.
        final placeholder = Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors[i % colors.length],
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.photo_camera_outlined, color: Colors.white.withValues(alpha: 0.7), size: 32),
              const SizedBox(height: 8),
              Text(name, style: GoogleFonts.poppins(color: Colors.white.withValues(alpha: 0.8), fontSize: 12, fontWeight: FontWeight.w500)),
            ],
          ),
        );
        return GestureDetector(
          onTap: item.imageUrl.isEmpty ? null : () => showPictureViewer(context, item.imageUrl, title: name),
          child: NetworkPicture(url: item.imageUrl, radius: 14, placeholder: placeholder),
        );
      },
    );
  }

  Widget _buildPricingTab() {
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: _pricing.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final p = _pricing[i];
        return GlassCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.checkroom_outlined, color: AppColors.primaryLight, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.garment, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                    Row(
                      children: [
                        Icon(Icons.schedule_outlined, color: AppColors.textMuted, size: 12),
                        const SizedBox(width: 4),
                        Text(p.estimatedTime, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                      ],
                    ),
                  ],
                ),
              ),
              Text('Rs ${p.price.toInt()}', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.bold, fontSize: 14)),
            ],
          ),
        );
      },
    );
  }

  // Only a delivered order can be reviewed, once (docs/API.md 3.20).
  Widget _buildReviewEntry() {
    final order = _toReview;
    if (order != null) {
      return GradientButton(text: 'Write a Review', onTap: () => _writeReview(order));
    }
    final reviewed = _reviews.any((r) => r.customerId == AuthService().currentUser?.id);
    return Row(
      children: [
        Icon(Icons.info_outline_rounded, color: AppColors.textMuted, size: 15),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            reviewed
                ? 'You reviewed this tailor. You can review again after your next order is delivered.'
                : 'You can write a review after ${widget.tailor.name} delivers your order.',
            style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewsTab() {
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: _reviews.isEmpty ? 2 : _reviews.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        if (i == 0) return _portfolioLoaded ? _buildReviewEntry() : const SizedBox.shrink();
        if (_reviews.isEmpty) {
          return const EmptyState(
            icon: Icons.rate_review_outlined,
            title: 'No reviews yet',
            subtitle: 'Reviews appear here after customers get their orders',
          );
        }
        final r = _reviews[i - 1];
        return GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withValues(alpha: 0.15),
                    ),
                    child: Center(child: Text(initialsOf(r.customerName, max: 1), style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.bold))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.customerName, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                        Text(
                          formatDate(r.createdAt),
                          style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  StarRating(rating: r.rating),
                  // Other customers' reviews can be reported to the admin.
                  if (r.customerId != AuthService().currentUser?.id)
                    GestureDetector(
                      onTap: () => showReportContentSheet(
                        context,
                        targetType: 'review',
                        targetId: r.id,
                        itemLabel: 'Review by ${r.customerName}: "${r.comment}"',
                      ),
                      child: Padding(
                        padding: EdgeInsets.only(left: 8, top: 4, bottom: 4),
                        child: Icon(Icons.flag_outlined, color: AppColors.textMuted, size: 16),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(r.comment, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBottomBar(TailorModel t) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 1,
            child: GestureDetector(
              onTap: _openChat,
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.chat_bubble_outline_rounded, color: AppColors.primaryLight, size: 18),
                    const SizedBox(width: 6),
                    Text('Chat', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.w600, fontSize: 13)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: GradientButton(
              text: 'Book Now',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceOrderScreen(tailor: t))),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  const _StatBox({required this.label, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Expanded(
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
          Text(value, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
          Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
        ],
      ),
    ),
  );
}
