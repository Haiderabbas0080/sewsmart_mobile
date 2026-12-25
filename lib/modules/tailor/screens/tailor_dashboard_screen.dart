import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/verification_service.dart';
import '../../../core/widgets/network_picture.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../navigation/app_router.dart';
import '../../auth/screens/verification_screen.dart';
import '../services/tailor_service.dart';
import 'incoming_orders_screen.dart';
import 'order_detail_screen.dart';
import 'tailor_notifications_screen.dart';
import 'tailor_profile_manage_screen.dart';
import 'tailor_live_screen.dart';
import 'tailor_payment_screen.dart';
import 'tailor_reviews_screen.dart';

class TailorDashboardScreen extends StatefulWidget {
  const TailorDashboardScreen({super.key});

  @override
  State<TailorDashboardScreen> createState() => _TailorDashboardScreenState();
}

class _TailorDashboardScreenState extends State<TailorDashboardScreen> {
  List<OrderModel> _orders = [];
  bool _loading = true;
  // The tailor's verification request, for the banner shown until the admin
  // approves it.
  VerificationRequest? _verification;
  // The shop's public profile and this month's earnings, from the API.
  TailorModel? _profile;
  double _thisMonthEarnings = 0;
  // Looks for new notifications, so the bell shows them without a refresh.
  Timer? _bellTimer;
  int _unreadNotifications = NotificationService().unread.value;

  @override
  void initState() {
    super.initState();
    _loadData();
    // The counts change when an order is accepted, rejected or updated elsewhere.
    AppRefresh.orders.addListener(_loadData);
    AppRefresh.profile.addListener(_loadData);
    // Reading a chat also reads its notifications.
    AppRefresh.chats.addListener(NotificationService().getNotifications);
    NotificationService().unread.addListener(_showUnread);
    _bellTimer = Timer.periodic(const Duration(seconds: 30), (_) => NotificationService().getNotifications());
  }

  void _showUnread() {
    if (mounted) setState(() => _unreadNotifications = NotificationService().unread.value);
  }

  @override
  void dispose() {
    AppRefresh.orders.removeListener(_loadData);
    AppRefresh.profile.removeListener(_loadData);
    AppRefresh.chats.removeListener(NotificationService().getNotifications);
    NotificationService().unread.removeListener(_showUnread);
    _bellTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final me = AuthService().currentUser?.id ?? '';
    final results = await Future.wait([
      TailorService().getOrders(me),
      VerificationService().getMyVerification(),
      TailorService().getMyProfile(),
      TailorService().getEarnings(me),
      // Sets the number on the bell.
      NotificationService().getNotifications(),
    ]);
    if (mounted) {
      setState(() {
        _orders = results[0] as List<OrderModel>;
        _verification = results[1] as VerificationRequest?;
        _profile = results[2] as TailorModel?;
        _thisMonthEarnings = (results[3] as Map<String, dynamic>)['thisMonth'] as double;
        _loading = false;
      });
    }
  }

  Future<void> _openVerification() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const VerificationScreen()));
    _loadData();
  }

  // Shown to a tailor the admin has not verified yet.
  Widget _buildVerifyBanner() {
    final pending = _verification?.status == 'pending';
    final color = pending ? AppColors.info : AppColors.tealLight;
    return GestureDetector(
      onTap: _openVerification,
      child: Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(pending ? Icons.hourglass_top_rounded : Icons.verified_user_outlined, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                pending
                    ? 'Your documents are under review'
                    : 'Verify your business to get the verified badge',
                style: GoogleFonts.poppins(color: color, fontWeight: FontWeight.w600, fontSize: 12),
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, color: color, size: 14),
          ],
        ),
      ),
    );
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  int get _pendingCount => _orders.where((o) => o.status == OrderStatus.pending).length;
  // The same orders as the In Progress tab, which the card opens.
  int get _inProgressCount => _orders
      .where((o) => const {
            OrderStatus.accepted,
            OrderStatus.inProgress,
            OrderStatus.qualityCheck,
            OrderStatus.readyForDelivery,
          }.contains(o.status))
      .length;

  void _openOrders(int tab) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => IncomingOrdersScreen(initialTab: tab)));

  Color _statusColor(OrderStatus s) {
    switch (s) {
      case OrderStatus.pending: return AppColors.warning;
      case OrderStatus.accepted: return AppColors.info;
      case OrderStatus.inProgress: return AppColors.info;
      case OrderStatus.qualityCheck: return AppColors.primary;
      case OrderStatus.readyForDelivery: return AppColors.teal;
      case OrderStatus.completed: return AppColors.success;
      default: return AppColors.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService().currentUser;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: RefreshIndicator(
            color: AppColors.tealLight,
            backgroundColor: AppColors.card,
            onRefresh: _loadData,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 16),
                  _buildHeader(user),
                  if (!_loading && user != null && !user.isVerified) _buildVerifyBanner(),
                  const SizedBox(height: 16),
                  if (!_loading && _pendingCount > 0) _buildPendingBanner(),
                  const SizedBox(height: 20),
                  if (_loading)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(color: AppColors.tealLight, strokeWidth: 2),
                      ),
                    )
                  else ...[
                    _buildMetricGrid(),
                    const SizedBox(height: 24),
                    _buildQuickActions(context),
                    const SizedBox(height: 24),
                    _buildRecentOrders(context),
                    const SizedBox(height: 30),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(UserModel? user) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_greeting,',
                style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
              ),
              Text(
                _profile?.name ?? user?.name ?? '',
                style: GoogleFonts.poppins(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        GestureDetector(
          // The unread count is loaded again on return, as some were read.
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TailorNotificationsScreen()),
          ).then((_) => _loadData()),
          child: Stack(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.card,
                  border: Border.all(color: AppColors.divider),
                ),
                child: Icon(Icons.notifications_outlined, color: AppColors.textPrimary, size: 20),
              ),
              // The unread count, hidden when everything is read.
              if (_unreadNotifications > 0)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.bg, width: 2),
                  ),
                  child: Center(
                    child: Text(
                      _unreadNotifications > 9 ? '9+' : '$_unreadNotifications',
                      style: GoogleFonts.poppins(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        // The signed-in tailor's photo, or their initial without one. It opens
        // the Profile tab.
        GestureDetector(
          onTap: () => MainNavigationTailor.openTab(context, 4),
          child: Container(
          width: 42,
          height: 42,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
          ),
          child: (user?.avatar ?? '').isNotEmpty
              ? NetworkPicture(url: user!.avatar, radius: 21)
              : Center(
                  child: Text(
                    initialsOf(_profile?.name ?? user?.name ?? '', max: 1),
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
          ),
        ),
      ],
    );
  }

  Widget _buildPendingBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$_pendingCount new order${_pendingCount > 1 ? 's' : ''} waiting!',
              style: GoogleFonts.poppins(color: AppColors.warning, fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const IncomingOrdersScreen()),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.warning,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'View',
                style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricGrid() {
    final metrics = [
      {
        'label': 'New Orders',
        'value': '$_pendingCount',
        'icon': Icons.inbox_rounded,
        'color': AppColors.warning,
        'onTap': () => _openOrders(0),
      },
      {
        'label': 'In Progress',
        'value': '$_inProgressCount',
        'icon': Icons.pending_actions_rounded,
        'color': AppColors.info,
        'onTap': () => _openOrders(1),
      },
      {
        'label': 'This Month',
        'value': 'Rs ${_thisMonthEarnings.toInt()}',
        'icon': Icons.payments_rounded,
        'color': AppColors.success,
        'onTap': () => MainNavigationTailor.openTab(context, 3),
      },
      {
        'label': 'Rating',
        // A tailor with no reviews yet shows New, not a made-up number.
        'value': (_profile?.rating ?? 0) > 0 ? _profile!.rating.toStringAsFixed(1) : 'New',
        'icon': Icons.star_rounded,
        'color': AppColors.gold,
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TailorReviewsScreen())),
      },
    ];

    // A fixed height (the phone size), so a wide screen does not stretch the cards.
    return GridView(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        mainAxisExtent: 108,
      ),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: metrics.map((m) => MetricCard(
        label: m['label'] as String,
        value: m['value'] as String,
        icon: m['icon'] as IconData,
        color: m['color'] as Color,
        onTap: m['onTap'] as VoidCallback,
      )).toList(),
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    final actions = [
      {
        'icon': Icons.photo_library_rounded,
        'label': 'Samples',
        'gradient': [AppColors.primary, AppColors.primaryLight],
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const TailorProfileManageScreen(initialTab: 1)),
            ),
      },
      {
        'icon': Icons.live_tv_rounded,
        'label': 'Live',
        'gradient': [AppColors.error, Color(0xFFF87171)],
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const TailorLiveScreen()),
            ),
      },
      {
        'icon': Icons.account_balance_wallet_rounded,
        'label': 'Payouts',
        'gradient': [AppColors.teal, AppColors.tealLight],
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const TailorPaymentScreen()),
            ),
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quick Actions',
          style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15),
        ),
        const SizedBox(height: 12),
        Row(
          children: actions.asMap().entries.map((entry) {
            final i = entry.key;
            final a = entry.value;
            final gradient = a['gradient'] as List<Color>;
            return Expanded(
              child: GestureDetector(
                onTap: a['onTap'] as VoidCallback,
                child: Container(
                  margin: EdgeInsets.only(right: i < actions.length - 1 ? 10 : 0),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: gradient.map((c) => c.withValues(alpha: 0.18)).toList(),
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gradient.first.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    children: [
                      Icon(a['icon'] as IconData, color: gradient.first, size: 24),
                      const SizedBox(height: 6),
                      Text(
                        a['label'] as String,
                        style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 10, fontWeight: FontWeight.w500),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildRecentOrders(BuildContext context) {
    final recent = _orders.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Recent Orders',
          action: 'View All',
          onAction: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const IncomingOrdersScreen()),
          ),
        ),
        const SizedBox(height: 12),
        if (recent.isEmpty)
          const EmptyState(icon: Icons.receipt_long_rounded, title: 'No orders yet')
        else
          ...recent.map((order) => _OrderCard(
            order: order,
            statusColor: _statusColor(order.status),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)),
            ),
          )),
      ],
    );
  }
}

class _OrderCard extends StatelessWidget {
  final OrderModel order;
  final Color statusColor;
  final VoidCallback onTap;
  const _OrderCard({required this.order, required this.statusColor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.checkroom_rounded, color: AppColors.tealLight, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.garmentType,
                  style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  order.customerName,
                  style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                ),
                Text(
                  'Rs ${order.amount.toInt()}',
                  style: GoogleFonts.poppins(color: AppColors.tealLight, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          StatusBadge(label: order.statusLabel, color: statusColor),
        ],
      ),
    );
  }
}
