import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/notification_service.dart';
import '../services/tailor_service.dart';
import 'order_detail_screen.dart';
import 'tailor_chat_screen.dart';
import 'tailor_payment_screen.dart';
import '../../auth/screens/verification_screen.dart';
import '../../../core/utils/notification_links.dart';
import '../../../navigation/app_router.dart';

class TailorNotificationsScreen extends StatefulWidget {
  const TailorNotificationsScreen({super.key});

  @override
  State<TailorNotificationsScreen> createState() =>
      _TailorNotificationsScreenState();
}

class _TailorNotificationsScreenState
    extends State<TailorNotificationsScreen> {
  List<NotificationModel> _notifications = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // GET /api/notifications, the signed-in tailor's own.
  Future<void> _load() async {
    final list = await NotificationService().getNotifications();
    if (mounted) setState(() { _notifications = list; _loading = false; });
  }

  Color _notifColor(String type) {
    switch (type) {
      case 'new_order':
        return AppColors.warning;
      case 'payment':
        return AppColors.success;
      case 'message':
        return AppColors.info;
      case 'verified':
        return AppColors.success;
      default:
        return AppColors.primary;
    }
  }

  IconData _notifIcon(String type) {
    switch (type) {
      case 'new_order':
        return Icons.inbox_rounded;
      case 'payment':
        return Icons.payments_rounded;
      case 'message':
        return Icons.chat_bubble_rounded;
      case 'verified':
        return Icons.verified_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // Marks the notification read and opens what it is about: a direct chat, an
  // order's chat or detail page, the Chat tab, payouts for a withdrawal, or
  // verification. A notice with nothing to open shows its full text.
  Future<void> _open(NotificationModel n, int i) async {
    if (!n.isRead) {
      NotificationService().markRead(n.id);
      setState(() => _notifications[i] = n.asRead());
    }
    final nav = Navigator.of(context);
    if (n.chatWith != null) {
      nav.push(MaterialPageRoute(builder: (_) => TailorChatScreen(contactName: chatContactOf(n), otherUserId: n.chatWith)));
      return;
    }
    final orderId = orderIdOf(n);
    if (isChatNotification(n)) {
      if (orderId != null) {
        nav.push(MaterialPageRoute(builder: (_) => TailorChatScreen(contactName: chatContactOf(n), orderId: orderId)));
      } else {
        nav.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainNavigationTailor(initialIndex: 2)),
          (route) => false,
        );
      }
      return;
    }
    if (orderId != null) {
      final order = await TailorService().getOrder(orderId);
      if (!mounted) return;
      if (order == null) {
        showOrderGone(context);
        return;
      }
      nav.push(MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)));
      return;
    }
    // Withdrawal paid or failed.
    if (n.type == 'payment') {
      nav.push(MaterialPageRoute(builder: (_) => const TailorPaymentScreen()));
      return;
    }
    // Verified, not approved, or more documents needed.
    final text = '${n.title} ${n.body}'.toLowerCase();
    if (n.type == 'verified' || text.contains('verif') || text.contains('documents')) {
      nav.push(MaterialPageRoute(builder: (_) => const VerificationScreen()));
      return;
    }
    showNotificationDetail(context, n);
  }

  // PUT /api/notifications/read-all. Each keeps where it leads.
  void _markAllRead() {
    NotificationService().markAllRead();
    setState(() => _notifications = _notifications.map((n) => n.asRead()).toList());
  }

  @override
  Widget build(BuildContext context) {
    final unread = _notifications.where((n) => !n.isRead).length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(unread),
              if (_loading)
                Expanded(
                  child: Center(
                    child: CircularProgressIndicator(
                      color: AppColors.tealLight,
                      strokeWidth: 2,
                    ),
                  ),
                )
              else if (_notifications.isEmpty)
                const Expanded(
                  child: EmptyState(
                    icon: Icons.notifications_none_rounded,
                    title: 'No notifications',
                    subtitle: 'You are all caught up!',
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    itemCount: _notifications.length,
                    itemBuilder: (_, i) {
                      final n = _notifications[i];
                      return _NotificationCard(
                        notification: n,
                        color: _notifColor(n.type),
                        icon: _notifIcon(n.type),
                        timeStr: _timeAgo(n.createdAt),
                        onTap: () => _open(n, i),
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

  Widget _buildAppBar(int unread) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 16, 0),
      child: Row(
        children: [
          if (Navigator.canPop(context))
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: Icon(Icons.arrow_back_ios_new, size: 18, color: AppColors.textPrimary),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifications',
                  style: GoogleFonts.poppins(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 18,
                  ),
                ),
                if (unread > 0)
                  Text(
                    '$unread unread',
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                  ),
              ],
            ),
          ),
          if (unread > 0)
            GestureDetector(
              onTap: _markAllRead,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.tealLight.withValues(alpha: 0.3)),
                ),
                child: Text(
                  'Mark all read',
                  style: GoogleFonts.poppins(color: AppColors.tealLight, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final NotificationModel notification;
  final Color color;
  final IconData icon;
  final String timeStr;
  final VoidCallback onTap;

  const _NotificationCard({
    required this.notification,
    required this.color,
    required this.icon,
    required this.timeStr,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: notification.isRead
              ? AppColors.card
              : color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: notification.isRead
                ? AppColors.divider
                : color.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          notification.title,
                          style: GoogleFonts.poppins(
                            color: AppColors.textPrimary,
                            fontWeight: notification.isRead ? FontWeight.w500 : FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (!notification.isRead)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    notification.body,
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    timeStr,
                    style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
