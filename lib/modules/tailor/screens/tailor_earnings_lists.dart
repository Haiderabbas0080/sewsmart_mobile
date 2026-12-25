import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/models/app_models.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import 'order_detail_screen.dart';
import 'tailor_chat_screen.dart';

// The lists behind the cards on the Earnings screen.

// A customer who ordered more than once, with their paid orders, newest first.
typedef RepeatCustomer = ({String id, String name, List<OrderModel> orders});

// Orders that bring money: paid ones that were not rejected or cancelled.
List<OrderModel> paidOrders(List<OrderModel> orders) => orders
    .where((o) => o.isPaid && o.status != OrderStatus.rejected && o.status != OrderStatus.cancelled)
    .toList();

// The most frequent customer first.
List<RepeatCustomer> repeatCustomers(List<OrderModel> orders) {
  final byCustomer = <String, List<OrderModel>>{};
  for (final order in paidOrders(orders)) {
    byCustomer.putIfAbsent(order.customerId, () => []).add(order);
  }
  return [
    for (final MapEntry(key: id, value: list) in byCustomer.entries)
      if (list.length > 1)
        (id: id, name: list.first.customerName, orders: list..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
  ]..sort((a, b) => b.orders.length.compareTo(a.orders.length));
}

class _ListPage extends StatelessWidget {
  final String title, subtitle;
  final List<Widget> children;
  final Widget empty;
  const _ListPage({required this.title, required this.subtitle, required this.children, required this.empty});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.bg,
        body: AuroraBackground(
          orb1: AppColors.tealOrb,
          orb2: AppColors.purpleOrb,
          child: SafeArea(
            child: Column(
              children: [
                SewAppBar(title: title, subtitle: subtitle),
                Expanded(
                  child: children.isEmpty
                      ? empty
                      : ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 24), children: children),
                ),
              ],
            ),
          ),
        ),
      );
}

class RepeatCustomersScreen extends StatelessWidget {
  final List<OrderModel> orders;
  const RepeatCustomersScreen({super.key, required this.orders});

  @override
  Widget build(BuildContext context) {
    final customers = repeatCustomers(orders);
    return _ListPage(
      title: 'Repeat Customers',
      subtitle: 'Customers with more than one paid order',
      empty: const EmptyState(
        icon: Icons.people_outline_rounded,
        title: 'No repeat customers yet',
        subtitle: 'A customer appears here after their second paid order',
      ),
      children: [
        for (final customer in customers) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 0, 6),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: AppColors.teal.withValues(alpha: 0.15),
                  child: Text(initialsOf(customer.name, max: 1),
                      style: GoogleFonts.poppins(color: AppColors.tealLight, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(customer.name,
                          style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14)),
                      Text(
                        '${customer.orders.length} orders  ·  Rs ${customer.orders.fold<double>(0, (sum, o) => sum + o.amount).toInt()}',
                        style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Chat with ${customer.name}',
                  icon: Icon(Icons.chat_bubble_outline_rounded, color: AppColors.tealLight, size: 20),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TailorChatScreen(contactName: customer.name, otherUserId: customer.id),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final order in customer.orders) TransactionRow(order: order, title: order.id),
        ],
      ],
    );
  }
}

// Paid orders whose money is not the tailor's yet.
class PendingPaymentsScreen extends StatelessWidget {
  final List<OrderModel> orders;
  final double pending, commissionRate;
  const PendingPaymentsScreen({super.key, required this.orders, required this.pending, required this.commissionRate});

  @override
  Widget build(BuildContext context) {
    final open = paidOrders(orders).where((o) => o.status != OrderStatus.completed).toList();
    final rate = commissionRate.toStringAsFixed(commissionRate == commissionRate.roundToDouble() ? 0 : 1);
    return _ListPage(
      title: 'Pending Payment',
      subtitle: 'Rs ${pending.toInt()} on its way to your balance',
      empty: const EmptyState(icon: Icons.pending_rounded, title: 'Nothing pending', subtitle: 'Paid orders you are working on appear here'),
      children: [
        if (open.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'The customer has paid for these orders. The money joins your balance when they confirm they received the order'
              '${commissionRate > 0 ? ', minus the $rate% SewSmart fee' : ''}.',
              style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
            ),
          ),
        for (final order in open) TransactionRow(order: order),
      ],
    );
  }
}

// One order with its price. It opens the order.
class TransactionRow extends StatelessWidget {
  final OrderModel order;
  // The second line, the customer's name unless something else is given.
  final String? title;
  const TransactionRow({super.key, required this.order, this.title});

  @override
  Widget build(BuildContext context) {
    final done = order.status == OrderStatus.completed;
    final color = done ? AppColors.success : AppColors.warning;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order))),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(done ? Icons.check_circle_rounded : Icons.pending_rounded, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(order.garmentType,
                      style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 12)),
                  Text('${title ?? order.customerName}  ·  ${order.statusLabel}',
                      style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                ],
              ),
            ),
            Text('Rs ${order.amount.toInt()}',
                style: GoogleFonts.poppins(
                    color: done ? AppColors.success : AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
