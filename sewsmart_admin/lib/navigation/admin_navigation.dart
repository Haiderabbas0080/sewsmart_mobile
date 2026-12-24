import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme/admin_theme.dart';
import '../core/utils/formatting.dart';
import '../core/widgets/admin_widgets.dart';
import '../core/models/admin_models.dart';
import '../core/services/admin_service.dart';
import '../modules/dashboard/dashboard_screen.dart';
import '../modules/users/customers_screen.dart';
import '../modules/users/tailors_screen.dart';
import '../modules/orders/orders_screen.dart';
import '../modules/payments/payments_screen.dart';
import '../modules/coupons/coupons_screen.dart';
import '../modules/verifications/verifications_screen.dart';
import '../modules/reports/reports_screen.dart';
import '../modules/disputes/disputes_screen.dart';
import '../modules/content/content_screen.dart';
import '../modules/settings/settings_screen.dart';
import '../modules/auth/admin_login_screen.dart';
import 'admin_nav.dart';
import 'global_search_dialog.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  AdminSection _section = AdminSection.dashboard;
  // A section opened by a link or a search result gets a new key, so it
  // starts again with the search text and the tab of the request.
  int _visit = 0;
  String _search = '';
  int _tab = 0;

  // Sidebar badges use the same counts as the dashboard. The bell has its own.
  PlatformStats? _stats;
  AdminNotifications _notifications = AdminNotifications.empty;

  // Auto sign-out after the Session Timeout setting without a click, key or
  // scroll anywhere in the panel, dialogs included.
  DateTime _lastActivity = DateTime.now();
  Timer? _idleCheck;

  @override
  void initState() {
    super.initState();
    _refreshCounts();
    AdminNav.requests.addListener(_onNavRequest);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    // Loads the saved Session Timeout into AdminService().sessionTimeout.
    AdminService().getSettings();
    _idleCheck = Timer.periodic(const Duration(seconds: 15), (_) => _checkIdle());
  }

  @override
  void dispose() {
    _idleCheck?.cancel();
    AdminNav.requests.removeListener(_onNavRequest);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  // ── Counts ────────────────────────────────────────────────
  Future<void> _refreshCounts() async {
    final statsFuture = AdminService().getStats();
    final bellFuture = AdminService().getNotifications();
    final stats = await statsFuture;
    final bell = await bellFuture;
    if (mounted) {
      setState(() {
        _stats = stats;
        _notifications = bell;
      });
    }
  }

  int? _badgeFor(AdminSection section) {
    switch (section) {
      case AdminSection.payments:
        return _stats?.pendingWithdrawals;
      case AdminSection.verifications:
        return _stats?.pendingVerifications;
      case AdminSection.disputes:
        return _stats?.openDisputes;
      case AdminSection.content:
        return _stats?.pendingReports;
      default:
        return null;
    }
  }

  // ── Moving between sections ───────────────────────────────
  void _select(AdminSection section) {
    setState(() {
      if (section != _section) {
        _search = '';
        _tab = 0;
      }
      _section = section;
    });
    // The counts change while the admin works, so they reload on every move.
    _refreshCounts();
  }

  void _onNavRequest() {
    final request = AdminNav.requests.value;
    if (request == null || !mounted) return;
    setState(() {
      _section = request.section;
      _search = request.search;
      _tab = request.tab;
      _visit++;
    });
    _refreshCounts();
  }

  // ── Session timeout ───────────────────────────────────────
  void _onPointer(PointerEvent event) => _lastActivity = DateTime.now();

  bool _onKey(KeyEvent event) {
    _lastActivity = DateTime.now();
    return false;
  }

  void _checkIdle() {
    final minutes = AdminService().sessionTimeout.value;
    if (!mounted || DateTime.now().difference(_lastActivity) < Duration(minutes: minutes)) return;
    _idleCheck?.cancel();
    // The session is cleared at once. The server call finishes on its own.
    AdminService().logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => AdminLoginScreen(
          notice: 'You were signed out after $minutes minutes without activity. Sign in again to continue.',
        ),
      ),
      (route) => false,
    );
  }

  bool get _isNarrow {
    final w = MediaQuery.sizeOf(context).width;
    return w < 1100;
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = _isNarrow;
    final sidebarWidth = collapsed ? 64.0 : 240.0;

    return Scaffold(
      backgroundColor: AdminColors.bg,
      body: Row(
        children: [
          // ── Sidebar ────────────────────────────────────────
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: sidebarWidth,
            decoration: const BoxDecoration(
              color: AdminColors.sidebar,
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 16,
                  offset: Offset(4, 0),
                ),
              ],
            ),
            child: Column(
              children: [
                // Logo area
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFF2E3353)),
                    ),
                  ),
                  child: collapsed
                      ? Center(
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AdminColors.sidebarActive,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.content_cut_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AdminColors.sidebarActive,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.content_cut_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'SewSmart',
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  'Admin Panel',
                                  style: GoogleFonts.poppins(
                                    fontSize: 10,
                                    color: AdminColors.sidebarText,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                ),

                // Nav items
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      for (final section in AdminSection.values)
                        SidebarItem(
                          icon: section.icon,
                          label: section.label,
                          isActive: _section == section,
                          isCollapsed: collapsed,
                          badgeCount: _badgeFor(section),
                          onTap: () => _select(section),
                        ),
                    ],
                  ),
                ),

                // Sign out
                const Divider(color: Color(0xFF2E3353), height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SidebarItem(
                    icon: Icons.logout_rounded,
                    label: 'Sign Out',
                    isActive: false,
                    isCollapsed: collapsed,
                    onTap: () => _confirmLogout(context),
                  ),
                ),
              ],
            ),
          ),

          // ── Content area ───────────────────────────────────
          Expanded(
            child: Column(
              children: [
                _TopBar(
                  title: _section.label,
                  notifications: _notifications,
                  onSearch: () => showDialog(
                    context: context,
                    builder: (_) => const GlobalSearchDialog(),
                  ),
                ),
                // Screen content — only the selected screen is in the tree
                Expanded(child: _screen()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _screen() {
    final key = ValueKey('${_section.name}-$_visit');
    return switch (_section) {
      AdminSection.dashboard => DashboardScreen(key: key),
      AdminSection.customers => CustomersScreen(key: key, initialSearch: _search),
      AdminSection.tailors => TailorsScreen(key: key, initialSearch: _search),
      AdminSection.orders => OrdersScreen(key: key, initialSearch: _search),
      AdminSection.payments => PaymentsScreen(key: key, initialTab: _tab),
      AdminSection.coupons => CouponsScreen(key: key),
      AdminSection.verifications => VerificationsScreen(key: key),
      AdminSection.reports => ReportsScreen(key: key),
      AdminSection.disputes => DisputesScreen(key: key),
      AdminSection.content => ContentScreen(key: key, initialTab: _tab),
      AdminSection.settings => SettingsScreen(key: key),
    };
  }

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Sign Out?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Are you sure you want to sign out of the admin panel?',
          style: GoogleFonts.poppins(fontSize: 14, color: AdminColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(color: AdminColors.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              // The session is cleared at once. The server call finishes on its own.
              AdminService().logout();
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Sign Out', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }
}

// One line of the notification bell, and where a click on it goes.
class _BellEntry {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final AdminSection? section;
  final int tab;

  const _BellEntry({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.section,
    this.tab = 0,
  });
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

_BellEntry _bellEntry(AdminNotificationItem item) {
  final n = item.count;
  final amount = item.amount;
  switch (item.type) {
    case 'verifications':
      return _BellEntry(
        icon: Icons.verified_user_rounded,
        color: AdminColors.warning,
        title: '${_plural(n, 'tailor is', 'tailors are')} waiting for verification',
        section: AdminSection.verifications,
      );
    case 'disputes':
      return _BellEntry(
        icon: Icons.gavel_rounded,
        color: AdminColors.error,
        title: '${_plural(n, 'dispute is', 'disputes are')} open',
        section: AdminSection.disputes,
      );
    case 'withdrawals':
      return _BellEntry(
        icon: Icons.account_balance_wallet_rounded,
        color: AdminColors.success,
        title: '${_plural(n, 'withdrawal', 'withdrawals')} to pay',
        subtitle: amount == null ? null : '${fullRs(amount)} in total',
        section: AdminSection.payments,
        tab: 1,
      );
    case 'content_reports':
      return _BellEntry(
        icon: Icons.flag_rounded,
        color: AdminColors.error,
        title: '${_plural(n, 'content report', 'content reports')} to review',
        section: AdminSection.content,
        tab: 2,
      );
    case 'new_orders':
      return _BellEntry(
        icon: Icons.receipt_long_rounded,
        color: AdminColors.info,
        title: '${_plural(n, 'new order', 'new orders')} today',
        section: AdminSection.orders,
      );
    case 'completed_orders':
      return _BellEntry(
        icon: Icons.check_circle_rounded,
        color: AdminColors.success,
        title: '${_plural(n, 'order', 'orders')} completed today',
        section: AdminSection.orders,
      );
    case 'payments':
      return _BellEntry(
        icon: Icons.payments_rounded,
        color: AdminColors.primary,
        title: '${_plural(n, 'payment', 'payments')} received today',
        subtitle: amount == null ? null : fullRs(amount),
        section: AdminSection.payments,
      );
    case 'live_streams':
      return _BellEntry(
        icon: Icons.live_tv_rounded,
        color: AdminColors.error,
        title: '${_plural(n, 'tailor is', 'tailors are')} live now',
        subtitle: 'Watch in the SewSmart app',
        section: AdminSection.tailors,
      );
    default:
      return _BellEntry(icon: Icons.notifications_rounded, color: AdminColors.textSecondary, title: '$n ${item.type}');
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final AdminNotifications notifications;
  final VoidCallback onSearch;

  const _TopBar({required this.title, required this.notifications, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AdminColors.border)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AdminColors.text,
            ),
          ),
          const Spacer(),
          // Search customers, tailors and orders
          IconButton(
            icon: const Icon(Icons.search_rounded, color: AdminColors.textSecondary),
            onPressed: onSearch,
            tooltip: 'Search customers, tailors and orders',
          ),
          // Notifications
          _bell(),
          const SizedBox(width: 8),
          // Admin avatar
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AdminColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.person, color: AdminColors.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AdminService().adminName,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AdminColors.text,
                ),
              ),
              Text(
                AdminService().adminEmail,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: AdminColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bell() {
    final total = notifications.total;
    final entries = notifications.items.map(_bellEntry).toList();
    return PopupMenuButton<_BellEntry>(
      tooltip: 'Notifications',
      offset: const Offset(0, 48),
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 360),
      onSelected: (entry) {
        final section = entry.section;
        if (section != null) AdminNav.open(section, tab: entry.tab);
      },
      itemBuilder: (context) => [
        PopupMenuItem<_BellEntry>(
          enabled: false,
          child: Text(
            'Notifications',
            style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: AdminColors.text),
          ),
        ),
        if (entries.isEmpty)
          PopupMenuItem<_BellEntry>(
            enabled: false,
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline_rounded, color: AdminColors.success, size: 20),
                const SizedBox(width: 10),
                Text('You are all caught up', style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
              ],
            ),
          ),
        for (final entry in entries)
          PopupMenuItem<_BellEntry>(
            value: entry,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: entry.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(entry.icon, color: entry.color, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(entry.title, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500, color: AdminColors.text)),
                      if (entry.subtitle != null)
                        Text(entry.subtitle!, style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<_BellEntry>(
          value: const _BellEntry(
            icon: Icons.tune_rounded,
            color: AdminColors.textSecondary,
            title: 'Notification settings',
            section: AdminSection.settings,
          ),
          child: Row(
            children: [
              const Icon(Icons.tune_rounded, color: AdminColors.textSecondary, size: 18),
              const SizedBox(width: 10),
              Text('Choose what shows here', style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.notifications_outlined, color: AdminColors.textSecondary),
            if (total > 0)
              Positioned(
                top: -6,
                right: -8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 18),
                  decoration: BoxDecoration(
                    color: AdminColors.error,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    total > 99 ? '99+' : '$total',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
