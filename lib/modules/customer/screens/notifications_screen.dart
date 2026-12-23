import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../services/customer_service.dart';
import '../../../core/services/notification_service.dart';
import 'order_tracking_screen.dart';
import '../../tailor/screens/tailor_chat_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<NotificationModel> _notifications = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    final user = AuthService().currentUser;
    if (user == null) return;
    final list = await CustomerService().getNotifications(user.id);
    if (mounted) setState(() { _notifications = list; _loading = false; });
  }

  // PUT /api/notifications/read-all
  void _markAllRead() {
    NotificationService().markAllRead();
    setState(() {
      _notifications = _notifications.map((n) => NotificationModel(
        id: n.id, title: n.title, body: n.body,
        type: n.type, isRead: true, createdAt: n.createdAt,
      )).toList();
    });
  }

  // "New message from Sana's Couture" -> "Sana's Couture", for the chat header.
  String _contactName(NotificationModel n) {
    const prefix = 'New message from ';
    return n.title.startsWith(prefix) ? n.title.substring(prefix.length) : n.title;
  }

  void _markOneRead(NotificationModel n) {
    if (n.isRead) return;
    NotificationService().markRead(n.id);
    setState(() {
      _notifications = [
        for (final x in _notifications)
          if (x.id == n.id)
            NotificationModel(
              id: x.id, title: x.title, body: x.body, type: x.type,
              isRead: true, createdAt: x.createdAt, orderId: x.orderId, chatWith: x.chatWith,
            )
          else
            x,
      ];
    });
  }

  // Opens what the notification is about: a direct chat, an order's chat, or an
  // order's tracking page. Account notices (no order, no chat) just mark read.
  Future<void> _open(NotificationModel n) async {
    _markOneRead(n);
    final nav = Navigator.of(context);
    if (n.chatWith != null) {
      nav.push(MaterialPageRoute(builder: (_) => TailorChatScreen(contactName: _contactName(n), otherUserId: n.chatWith)));
      return;
    }
    final orderId = n.orderId;
    if (orderId == null) return;
    if (n.type == 'chat') {
      nav.push(MaterialPageRoute(builder: (_) => TailorChatScreen(contactName: _contactName(n), orderId: orderId)));
      return;
    }
    final order = await CustomerService().getOrder(orderId);
    if (!mounted || order == null) return;
    nav.push(MaterialPageRoute(builder: (_) => OrderTrackingScreen(order: order)));
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'order': return Icons.receipt_long_rounded;
      case 'payment': return Icons.check_circle_rounded;
      case 'chat': return Icons.chat_bubble_rounded;
      case 'delivery': return Icons.local_shipping_rounded;
      default: return Icons.notifications_rounded;
    }
  }

  Color _colorForType(String type) {
    switch (type) {
      case 'order': return AppColors.primary;
      case 'payment': return AppColors.success;
      case 'chat': return AppColors.teal;
      case 'delivery': return AppColors.warning;
      default: return AppColors.info;
    }
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _notifications.where((n) => !n.isRead).length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back_ios_new, color: AppColors.textPrimary, size: 18),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Notifications', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 17)),
                          if (unreadCount > 0)
                            Text('$unreadCount unread', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontSize: 11)),
                        ],
                      ),
                    ),
                    if (unreadCount > 0)
                      GestureDetector(
                        onTap: _markAllRead,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                          ),
                          child: Text('Mark all read', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontSize: 11, fontWeight: FontWeight.w500)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: AppColors.primaryLight, strokeWidth: 2))
                    : _notifications.isEmpty
                        ? const EmptyState(
                            icon: Icons.notifications_off_outlined,
                            title: 'No notifications yet',
                            subtitle: 'You will be notified about orders, payments and more',
                          )
                        : RefreshIndicator(
                            color: AppColors.primaryLight,
                            backgroundColor: AppColors.card,
                            onRefresh: _loadNotifications,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                              itemCount: _notifications.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 10),
                              itemBuilder: (context, i) {
                                final n = _notifications[i];
                                final color = _colorForType(n.type);
                                return GestureDetector(
                                  onTap: () => _open(n),
                                  child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  decoration: BoxDecoration(
                                    color: n.isRead ? AppColors.card : AppColors.primary.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: n.isRead ? AppColors.divider : AppColors.primary.withValues(alpha: 0.35),
                                      width: n.isRead ? 1 : 1.5,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: color.withValues(alpha: 0.12),
                                          ),
                                          child: Icon(_iconForType(n.type), color: color, size: 20),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      n.title,
                                                      style: GoogleFonts.poppins(
                                                        color: AppColors.textPrimary,
                                                        fontWeight: n.isRead ? FontWeight.w500 : FontWeight.w600,
                                                        fontSize: 13,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      if (!n.isRead)
                                                        Container(
                                                          width: 7,
                                                          height: 7,
                                                          margin: const EdgeInsets.only(right: 6),
                                                          decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                                                        ),
                                                      Text(_timeAgo(n.createdAt), style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(n.body, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                                              const SizedBox(height: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: color.withValues(alpha: 0.1),
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  n.type[0].toUpperCase() + n.type.substring(1),
                                                  style: GoogleFonts.poppins(color: color, fontSize: 9, fontWeight: FontWeight.w600),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ),
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
