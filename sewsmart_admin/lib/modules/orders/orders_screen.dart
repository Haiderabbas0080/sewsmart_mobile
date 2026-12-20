import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';

class OrdersScreen extends StatefulWidget {
  // Text for the search box, such as an order ID from the top bar search.
  final String initialSearch;

  const OrdersScreen({super.key, this.initialSearch = ''});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _service = AdminService();
  List<AdminOrder> _orders = [];
  List<AdminOrder> _filtered = [];
  bool _loading = true;
  String _search = '';
  // Today, This Week or This Month. null shows every date.
  String? _dateFilter;
  late final TextEditingController _searchCtrl = TextEditingController(text: widget.initialSearch);

  final _tabs = const ['All', 'Pending', 'In Progress', 'Completed', 'Cancelled'];

  @override
  void initState() {
    super.initState();
    _search = widget.initialSearch;
    _tabController = TabController(length: _tabs.length, vsync: this);
    _tabController.addListener(_applyFilter);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  // The first moment of the chosen date filter, in the computer's time zone.
  DateTime? get _since {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_dateFilter) {
      case 'Today':
        return today;
      case 'This Week':
        // Weeks start on Monday, as in the reports.
        return today.subtract(Duration(days: today.weekday - DateTime.monday));
      case 'This Month':
        return DateTime(now.year, now.month);
      default:
        return null;
    }
  }

  void _toggleDate(String filter) {
    _dateFilter = _dateFilter == filter ? null : filter;
    _applyFilter();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final data = await _service.getAllOrders();
    if (mounted) {
      setState(() {
        _orders = data;
        _loading = false;
      });
      _applyFilter();
    }
  }

  void _applyFilter() {
    if (!mounted) return;
    final statusFilter = _tabs[_tabController.index];
    final since = _since;
    setState(() {
      _filtered = _orders.where((o) {
        final created = o.createdAt;
        final matchDate = since == null || (created != null && !created.isBefore(since));
        final matchStatus = statusFilter == 'All' ||
            o.status.toLowerCase() == statusFilter.toLowerCase();
        final matchSearch = _search.isEmpty ||
            o.id.toLowerCase().contains(_search.toLowerCase()) ||
            o.customerName.toLowerCase().contains(_search.toLowerCase()) ||
            o.tailorName.toLowerCase().contains(_search.toLowerCase());
        return matchStatus && matchSearch && matchDate;
      }).toList();
    });
  }

  void _showOrderDetail(AdminOrder order) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Order ${order.id}',
                          style: GoogleFonts.poppins(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    statusBadge(order.status),
                    const SizedBox(width: 12),
                    IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20)),
                  ],
                ),
                const SizedBox(height: 20),
                const Divider(color: AdminColors.border),
                const SizedBox(height: 16),
                _DetailSection(title: 'Customer', value: order.customerName),
                _DetailSection(title: 'Tailor', value: order.tailorName),
                _DetailSection(title: 'Garment', value: order.garment),
                _DetailSection(title: 'Amount', value: fullRs(order.amount)),
                _DetailSection(title: 'Placed', value: dayTimeLabel(order.createdAt)),
                _DetailSection(title: 'City', value: order.city),
                if (order.measurements.isNotEmpty)
                  _DetailSection(title: 'Measurements', value: order.measurements),
                if (order.notes != null && order.notes!.isNotEmpty)
                  _DetailSection(title: 'Notes', value: order.notes!),
                const SizedBox(height: 20),
                // Timeline: each step with the time it happened, when known.
                Text('Order Timeline',
                    style: GoogleFonts.poppins(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                ..._timeline(order),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (order.status != 'Cancelled' && order.status != 'Completed')
                      OutlineAdminButton(
                        label: 'Cancel Order',
                        color: AdminColors.error,
                        icon: Icons.cancel_outlined,
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmCancel(order);
                        },
                      ),
                    const SizedBox(width: 12),
                    AdminButton(label: 'Close', onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The steps of an order (docs/API.md 4.6), each with the time it happened
  // when the server knows it. A tailor may skip a working step, so a later
  // step can be done while an earlier one has no time.
  List<Widget> _timeline(AdminOrder order) {
    const flow = ['pending', 'accepted', 'inProgress', 'qualityCheck', 'readyForDelivery', 'delivered', 'completed'];
    final steps = <(String, DateTime?)>[
      ('Order placed', order.createdAt),
      ('Accepted by the tailor', order.acceptedAt),
      ('Stitching', order.startedAt),
      ('Quality check', order.checkedAt),
      ('Ready for delivery', order.readyAt),
      ('Delivered', order.deliveredAt),
      ('Completed by the customer', order.completedAt),
    ];
    final stopped = order.statusValue == 'rejected' || order.statusValue == 'cancelled';
    final reached = flow.indexOf(order.statusValue);
    final items = <Widget>[];
    for (var i = 0; i < steps.length; i++) {
      final (label, time) = steps[i];
      final done = i == 0 || time != null || (!stopped && reached >= i);
      // A stopped order shows only the steps it reached.
      if (stopped && !done) continue;
      items.add(_TimelineItem(label: label, time: time, isDone: done));
    }
    if (stopped) {
      final rejected = order.statusValue == 'rejected';
      final reason = order.rejectionReason;
      items.add(_TimelineItem(
        label: rejected
            ? 'Rejected by the tailor${reason == null || reason.isEmpty ? '' : ': $reason'}'
            : (order.cancelledBy == 'admin' ? 'Cancelled by SewSmart support' : 'Cancelled'),
        time: order.updatedAt,
        isDone: false,
        isStopped: true,
      ));
    }
    return items;
  }

  void _confirmCancel(AdminOrder order) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Cancel order ${order.id}?', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Text(
          'The customer and the tailor are told at once. A paid order is not refunded by this; '
          'use a dispute refund for that.',
          style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Keep Order', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await _service.cancelOrder(order.id);
              _load();
              if (ok && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Order ${order.id} cancelled.', style: GoogleFonts.poppins()),
                    backgroundColor: AdminColors.error,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Cancel Order', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Orders',
            subtitle: 'Manage all platform orders',
            badge: AdminBadge(label: '${_orders.length} total', color: AdminColors.info),
          ),
          const SizedBox(height: 20),
          // Tabs
          TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: AdminColors.primary,
            unselectedLabelColor: AdminColors.textSecondary,
            indicatorColor: AdminColors.primary,
            labelStyle: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 13),
            tabs: _tabs.map((t) {
              final count = _orders.where((o) => t == 'All' || o.status.toLowerCase() == t.toLowerCase()).length;
              return Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(t),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AdminColors.border,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('$count',
                          style: GoogleFonts.poppins(
                              fontSize: 10,
                              color: AdminColors.textSecondary,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          // Search and filters
          Row(
            children: [
              Expanded(
                child: AdminTextField(
                  hint: 'Search by order ID, customer or tailor...',
                  prefixIcon: Icons.search_rounded,
                  controller: _searchCtrl,
                  onChanged: (v) {
                    _search = v;
                    _applyFilter();
                  },
                ),
              ),
              const SizedBox(width: 12),
              for (final filter in const ['Today', 'This Week', 'This Month']) ...[
                _DateChip(
                  label: filter,
                  active: _dateFilter == filter,
                  onTap: () => _toggleDate(filter),
                ),
                if (filter != 'This Month') const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 16),
          // Table
          AdminCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                TableHeader(
                  columns: const ['ORDER ID', 'CUSTOMER', 'TAILOR', 'GARMENT', 'AMOUNT', 'STATUS', 'DATE', 'ACTIONS'],
                  flexValues: const [1.5, 2, 2.5, 2, 1.5, 1.5, 1.5, 2],
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: EmptyState(icon: Icons.receipt_long_outlined, message: 'No orders found'),
                  )
                else
                  ..._filtered.map(
                    (o) => Column(
                      children: [
                        AdminRow(
                          cells: [
                            Text(o.id,
                                style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AdminColors.primary)),
                            Row(children: [
                              AdminAvatar(name: o.customerName, size: 26, color: AdminColors.customerColor),
                              const SizedBox(width: 6),
                              Expanded(child: Text(o.customerName,
                                  style: GoogleFonts.poppins(fontSize: 12),
                                  overflow: TextOverflow.ellipsis)),
                            ]),
                            Text(o.tailorName,
                                style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary),
                                overflow: TextOverflow.ellipsis),
                            Text(o.garment, style: GoogleFonts.poppins(fontSize: 12), overflow: TextOverflow.ellipsis),
                            Text(fullRs(o.amount),
                                style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                            statusBadge(o.status),
                            Text(o.date, style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
                            Row(children: [
                              _ActionBtn(icon: Icons.visibility_rounded, color: AdminColors.info, tooltip: 'View', onTap: () => _showOrderDetail(o)),
                              const SizedBox(width: 4),
                              if (o.status != 'Cancelled' && o.status != 'Completed')
                                _ActionBtn(
                                  icon: Icons.cancel_outlined,
                                  color: AdminColors.error,
                                  tooltip: 'Cancel',
                                  onTap: () => _confirmCancel(o),
                                ),
                            ]),
                          ],
                          flexValues: const [1.5, 2, 2.5, 2, 1.5, 1.5, 1.5, 2],
                        ),
                        const Divider(height: 1, color: AdminColors.border),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// A date filter of the orders list. A second tap on the active one turns it off.
class _DateChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _DateChip({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AdminColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? AdminColors.primary : AdminColors.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: active ? Colors.white : AdminColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  final String title;
  final String value;
  const _DetailSection({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(title,
                style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}

// One step of the order timeline. A stopped step is the rejection or the
// cancellation that ended the order.
class _TimelineItem extends StatelessWidget {
  final String label;
  final DateTime? time;
  final bool isDone;
  final bool isStopped;
  const _TimelineItem({required this.label, this.time, required this.isDone, this.isStopped = false});

  @override
  Widget build(BuildContext context) {
    final color = isStopped ? AdminColors.error : (isDone ? AdminColors.success : AdminColors.border);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: isStopped
                ? const Icon(Icons.close_rounded, size: 12, color: Colors.white)
                : (isDone ? const Icon(Icons.check_rounded, size: 12, color: Colors.white) : null),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: isDone || isStopped ? AdminColors.text : AdminColors.textSecondary,
                    fontWeight: isDone || isStopped ? FontWeight.w500 : FontWeight.w400)),
          ),
          if (time != null)
            Text(dayTimeLabel(time),
                style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
        ],
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, required this.color, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(6)),
          child: Icon(icon, size: 14, color: color),
        ),
      ),
    );
  }
}
