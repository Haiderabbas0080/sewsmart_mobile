import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme/app_theme.dart';
import '../core/models/app_models.dart';
import '../core/services/chat_service.dart';
import '../core/utils/app_refresh.dart';
import '../core/widgets/shared_widgets.dart';
import '../modules/customer/screens/customer_home_screen.dart';
import '../modules/customer/screens/browse_tailors_screen.dart';
import '../modules/customer/screens/order_history_screen.dart';
import '../modules/customer/screens/customer_profile_screen.dart';
import '../modules/tailor/screens/tailor_dashboard_screen.dart';
import '../modules/tailor/screens/incoming_orders_screen.dart';
import '../modules/tailor/screens/tailor_earnings_screen.dart';
import '../modules/tailor/screens/tailor_profile_manage_screen.dart';
import '../modules/tailor/screens/tailor_chat_screen.dart';

// ─── Customer Navigation ───────────────────────────────────────────────────────
class MainNavigationCustomer extends StatefulWidget {
  // The tab to open first, e.g. 2 for Orders after a payment.
  final int initialIndex;
  const MainNavigationCustomer({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationCustomer> createState() => _MainNavigationCustomerState();
}

class _MainNavigationCustomerState extends State<MainNavigationCustomer> {
  late int _currentIndex = widget.initialIndex;

  final List<Widget> _screens = const [
    CustomerHomeScreen(),
    BrowseTailorsScreen(),
    OrderHistoryScreen(),
    _CustomerChatListScreen(),
    CustomerProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
        ),
        child: SafeArea(
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            // The Orders tab loads again when opened: the other side may have
            // changed an order since.
            onTap: (i) {
              setState(() => _currentIndex = i);
              if (i == 2) AppRefresh.ordersChanged();
            },
            backgroundColor: Colors.transparent,
            selectedItemColor: AppColors.primaryLight,
            unselectedItemColor: AppColors.textMuted,
            type: BottomNavigationBarType.fixed,
            elevation: 0,
            selectedLabelStyle: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 10),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
              BottomNavigationBarItem(icon: Icon(Icons.explore_rounded), label: 'Explore'),
              BottomNavigationBarItem(icon: Icon(Icons.receipt_long_rounded), label: 'Orders'),
              BottomNavigationBarItem(icon: Icon(Icons.chat_bubble_rounded), label: 'Chat'),
              BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Customer Chat List ────────────────────────────────────────────────────────
class _CustomerChatListScreen extends StatelessWidget {
  const _CustomerChatListScreen();

  // Rebuild when an order is placed, so its conversation appears in the list,
  // and when a chat is read or sent to, so its last message and count update.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppRefresh.orders, AppRefresh.chats]),
        builder: (context, _) => _buildList(context),
      );

  // GET /api/conversations: one per tailor.
  Widget _buildList(BuildContext context) => FutureBuilder<List<ConversationModel>>(
        future: ChatService().getConversations(),
        builder: (context, snapshot) => _buildScaffold(
          context,
          snapshot.data ?? const [],
          loading: snapshot.connectionState != ConnectionState.done,
        ),
      );

  Widget _buildScaffold(BuildContext context, List<ConversationModel> orders, {required bool loading}) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Text('Messages',
                    style: GoogleFonts.poppins(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
              ),
              Expanded(
                child: loading
                    ? Center(child: CircularProgressIndicator(color: AppColors.primary))
                    : orders.isEmpty
                    ? const EmptyState(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No conversations yet',
                        subtitle: 'Tap Chat on a tailor\'s profile, before or after you order',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: orders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (ctx, i) {
                          final o = orders[i];
                          return GlassCard(
                            padding: const EdgeInsets.all(14),
                            onTap: () => Navigator.push(
                              ctx,
                              MaterialPageRoute(
                                builder: (_) => o.isDirect
                                    ? TailorChatScreen(
                                        contactName: o.otherUserName,
                                        otherUserId: o.otherUserId,
                                      )
                                    : TailorChatScreen(
                                        contactName: o.otherUserName,
                                        orderId: o.orderId,
                                      ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                        colors: [AppColors.primary, AppColors.teal]),
                                  ),
                                  child: Center(
                                    child: Text(
                                      initialsOf(o.otherUserName, max: 1),
                                      style: GoogleFonts.poppins(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 18),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(o.otherUserName,
                                          style: GoogleFonts.poppins(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13)),
                                      Text(o.lastMessage.isNotEmpty ? o.lastMessage : (o.isDirect ? 'Chat' : 'Order: ${o.orderId} · ${o.garmentType}'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                              color: AppColors.textMuted, fontSize: 11)),
                                    ],
                                  ),
                                ),
                                if (o.unreadCount > 0)
                                  StatusBadge(
                                      label: '${o.unreadCount} new',
                                      color: AppColors.primary)
                                else
                                  Icon(Icons.arrow_forward_ios_rounded,
                                      color: AppColors.textMuted, size: 14),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Tailor Navigation ─────────────────────────────────────────────────────────
class MainNavigationTailor extends StatefulWidget {
  // The tab to open first: 0 Dashboard, 1 Orders, 2 Chat, 3 Earnings, 4 Profile.
  final int initialIndex;
  const MainNavigationTailor({super.key, this.initialIndex = 0});

  // Switches to another tab from a screen inside one, as the bottom bar does.
  static void openTab(BuildContext context, int index) =>
      context.findAncestorStateOfType<_MainNavigationTailorState>()?._openTab(index);

  @override
  State<MainNavigationTailor> createState() => _MainNavigationTailorState();
}

class _MainNavigationTailorState extends State<MainNavigationTailor> {
  late int _currentIndex = widget.initialIndex;

  final List<Widget> _screens = const [
    TailorDashboardScreen(),
    IncomingOrdersScreen(),
    _TailorChatListScreen(),
    TailorEarningsScreen(),
    TailorProfileManageScreen(),
  ];

  void _openTab(int index) => setState(() => _currentIndex = index);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
        ),
        child: SafeArea(
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            // The Orders tab loads again when opened: the other side may have
            // changed an order since.
            onTap: (i) {
              setState(() => _currentIndex = i);
              if (i == 1) AppRefresh.ordersChanged();
            },
            backgroundColor: Colors.transparent,
            selectedItemColor: AppColors.tealLight,
            unselectedItemColor: AppColors.textMuted,
            type: BottomNavigationBarType.fixed,
            elevation: 0,
            selectedLabelStyle: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 10),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.dashboard_rounded), label: 'Dashboard'),
              BottomNavigationBarItem(icon: Icon(Icons.receipt_long_rounded), label: 'Orders'),
              BottomNavigationBarItem(icon: Icon(Icons.chat_bubble_rounded), label: 'Chat'),
              BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet_rounded), label: 'Earnings'),
              BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
            ],
          ),
        ),
      ),
    );
  }
}


// ── Tailor Chat List ──────────────────────────────────────────────────────────
class _TailorChatListScreen extends StatelessWidget {
  const _TailorChatListScreen();

  // Rebuild when a customer places an order, so the new conversation appears,
  // and when a chat is read or sent to, so its last message and count update.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppRefresh.orders, AppRefresh.chats]),
        builder: (context, _) => _buildList(context),
      );

  // GET /api/conversations: one per customer.
  Widget _buildList(BuildContext context) => FutureBuilder<List<ConversationModel>>(
        future: ChatService().getConversations(),
        builder: (context, snapshot) => _buildScaffold(
          context,
          snapshot.data ?? const [],
          loading: snapshot.connectionState != ConnectionState.done,
        ),
      );

  Widget _buildScaffold(BuildContext context, List<ConversationModel> orders, {required bool loading}) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Text('Messages',
                    style: GoogleFonts.poppins(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
              ),
              Expanded(
                child: loading
                    ? Center(child: CircularProgressIndicator(color: AppColors.primary))
                    : orders.isEmpty
                    ? const EmptyState(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No conversations yet',
                        subtitle: 'Customers can message you before and after they order',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: orders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (ctx, i) {
                          final o = orders[i];
                          return GlassCard(
                            padding: const EdgeInsets.all(14),
                            onTap: () => Navigator.push(
                              ctx,
                              MaterialPageRoute(
                                builder: (_) => o.isDirect
                                    ? TailorChatScreen(
                                        contactName: o.otherUserName,
                                        otherUserId: o.otherUserId,
                                      )
                                    : TailorChatScreen(
                                        contactName: o.otherUserName,
                                        orderId: o.orderId,
                                      ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                        colors: [AppColors.teal, AppColors.tealLight]),
                                  ),
                                  child: Center(
                                    child: Text(
                                      initialsOf(o.otherUserName, max: 1),
                                      style: GoogleFonts.poppins(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 18),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(o.otherUserName,
                                          style: GoogleFonts.poppins(
                                              color: AppColors.textPrimary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13)),
                                      Text(o.lastMessage.isNotEmpty ? o.lastMessage : (o.isDirect ? 'Chat' : 'Order: ${o.orderId} · ${o.garmentType}'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                              color: AppColors.textMuted, fontSize: 11)),
                                    ],
                                  ),
                                ),
                                if (o.unreadCount > 0)
                                  StatusBadge(
                                      label: '${o.unreadCount} new',
                                      color: AppColors.teal),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
