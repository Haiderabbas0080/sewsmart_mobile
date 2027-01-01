import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/support_service.dart';
import '../../../core/utils/app_refresh.dart';
import '../../support/screens/raise_dispute_screen.dart';
import '../../tailor/screens/tailor_chat_screen.dart';
import '../services/customer_service.dart';
import 'write_review_screen.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/network_picture.dart';
import 'payment_screen.dart';

class OrderTrackingScreen extends StatefulWidget {
  final OrderModel order;
  const OrderTrackingScreen({super.key, required this.order});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  // The order as shown. It changes when the customer confirms receiving it.
  late OrderModel _order = widget.order;
  bool _confirming = false;
  bool _cancelling = false;
  DateTime? _selectedDate;
  String? _selectedTimeSlot;
  bool _scheduleSaved = false;
  bool _savingSchedule = false;

  final List<DateTime> _futureDates = List.generate(7, (i) => DateTime.now().add(Duration(days: i + 1)));
  // The slots the API accepts (GET /api/delivery-slots, docs/API.md 3.26).
  List<String> _timeSlots = const [];
  bool _slotsLoaded = false;

  // The customer's review of this order and a dispute about it, if any.
  ReviewModel? _review;
  DisputeModel? _dispute;

  bool get _isFinished =>
      _order.status == OrderStatus.delivered || _order.status == OrderStatus.completed;

  @override
  void initState() {
    super.initState();
    // A delivery time the customer already chose comes with the order.
    if (_order.isScheduled) {
      _scheduleSaved = true;
      _selectedDate = _order.scheduledPickup;
      _selectedTimeSlot = _order.deliverySlot;
    }
    _loadReviewAndDispute();
    _loadTimeSlots();
  }

  Future<void> _loadTimeSlots() async {
    final slots = await CustomerService().getDeliverySlots();
    if (!mounted) return;
    setState(() {
      _timeSlots = slots;
      _slotsLoaded = true;
    });
  }

  // PUT /api/orders/:id/status with completed (decision 20).
  Future<void> _confirmReceived() async {
    setState(() => _confirming = true);
    final done = await CustomerService().confirmReceived(_order.id);
    if (!mounted) return;
    setState(() {
      _confirming = false;
      if (done) _order = _order.copyWith(status: OrderStatus.completed);
    });
    if (done) AppRefresh.ordersChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done ? 'Thank you! The order is completed.' : (CustomerService().lastError ?? 'Could not confirm. Try again.'),
          style: GoogleFonts.poppins(fontSize: 12),
        ),
        backgroundColor: done ? AppColors.success : AppColors.error,
      ),
    );
  }

  Future<void> _loadReviewAndDispute() async {
    final reviews = await CustomerService().getTailorReviews(_order.tailorId);
    final disputes = await SupportService().getMyDisputes();
    if (!mounted) return;
    setState(() {
      _review = reviews.where((r) => r.orderId == _order.id).firstOrNull;
      _dispute = disputes.where((d) => d.orderId == _order.id).firstOrNull;
    });
  }

  Future<void> _openReview() async {
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => WriteReviewScreen(order: _order)),
    );
    if (sent != true || !mounted) return;
    await _loadReviewAndDispute();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Thanks for your review!', style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: AppColors.success),
    );
  }

  Future<void> _openDispute() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RaiseDisputeScreen(order: _order)),
    );
    if (mounted) _loadReviewAndDispute();
  }

  int get _currentStepIndex {
    switch (_order.status) {
      case OrderStatus.pending: return 0;
      case OrderStatus.accepted: return 1;
      case OrderStatus.inProgress: return 2;
      case OrderStatus.qualityCheck: return 3;
      case OrderStatus.readyForDelivery: return 4;
      case OrderStatus.delivered: return 5;
      case OrderStatus.completed: return 5;
      case OrderStatus.cancelled: return -1;
      case OrderStatus.rejected: return -1;
    }
  }

  Future<void> _confirmSchedule() async {
    if (_selectedDate == null || _selectedTimeSlot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Please select a date and time slot', style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: AppColors.error),
      );
      return;
    }
    setState(() => _savingSchedule = true);
    final success = await CustomerService().setDeliverySchedule(
      orderId: _order.id,
      pickupDate: _selectedDate!,
      deliveryDate: _selectedDate!.add(const Duration(days: 1)),
      pickupSlot: _selectedTimeSlot!,
      deliverySlot: _selectedTimeSlot!,
    );
    if (!mounted) return;
    setState(() { _savingSchedule = false; _scheduleSaved = success; });
    if (success) AppRefresh.ordersChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success ? 'Delivery scheduled!' : (CustomerService().lastError ?? 'Could not save the delivery time'),
          style: GoogleFonts.poppins(fontSize: 12),
        ),
        backgroundColor: success ? AppColors.success : AppColors.error,
      ),
    );
  }

  String _monthName(int month) {
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return months[month - 1];
  }

  String _dayName(DateTime d) {
    const days = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
    return days[d.weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(title: 'Track Order', subtitle: _order.id),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildOrderInfoCard(),
                      if (_order.canCancel || _canPay) ...[
                        const SizedBox(height: 14),
                        _buildPaymentActions(),
                      ],
                      const SizedBox(height: 20),
                      _buildDetailsCard(),
                      const SizedBox(height: 20),
                      _buildTimeline(),
                      if (_order.status == OrderStatus.readyForDelivery && !_scheduleSaved) ...[
                        const SizedBox(height: 24),
                        _buildScheduleSection(),
                      ],
                      if (_scheduleSaved && _order.status == OrderStatus.readyForDelivery) ...[
                        const SizedBox(height: 20),
                        _buildScheduleConfirmed(),
                      ],
                      if (_order.status == OrderStatus.delivered) ...[
                        const SizedBox(height: 24),
                        _buildConfirmReceived(),
                      ],
                      if (_isFinished) ...[
                        const SizedBox(height: 24),
                        _buildReviewSection(),
                      ],
                      const SizedBox(height: 24),
                      _buildContactButtons(),
                      const SizedBox(height: 20),
                      _buildProblemSection(),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderInfoCard() {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The badges move to a second line when a long status doesn't fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              Text(_order.id, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                PaymentBadge(status: _order.paymentStatus),
                const SizedBox(width: 6),
                StatusBadge(label: _order.statusLabel, color: _statusColor()),
              ]),
            ],
          ),
          const SizedBox(height: 10),
          Text(_order.garmentType, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.cut_rounded, color: AppColors.textMuted, size: 13),
              const SizedBox(width: 4),
              Expanded(child: Text(_order.tailorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12))),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Amount', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
                  Text('Rs ${_order.amount.toInt()}', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Ordered', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
                  Text(
                    formatDate(_order.createdAt),
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // GET /api/orders/:id, after paying or cancelling.
  Future<void> _reloadOrder() async {
    final fresh = await CustomerService().getOrder(_order.id);
    if (fresh != null && mounted) setState(() => _order = fresh);
  }

  // An order can be paid at any step, unless it was rejected or cancelled.
  bool get _canPay =>
      _order.isUnpaid && _order.status != OrderStatus.rejected && _order.status != OrderStatus.cancelled;

  // Pay Now for an unpaid order, and Cancel Order while the tailor has not
  // accepted it. A paid order that is cancelled is refunded.
  Widget _buildPaymentActions() {
    final unpaid = _canPay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unpaid) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
            ),
            child: Row(children: [
              Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text('This order is not paid yet. It can be delivered once you pay.',
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          GradientButton(
            text: 'Pay Now — Rs ${_order.amount.toInt()}',
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PaymentScreen(amount: _order.amount, orderId: _order.id, tailorId: _order.tailorId),
                ),
              );
              await _reloadOrder();
              AppRefresh.ordersChanged();
            },
          ),
          const SizedBox(height: 8),
        ],
        if (_order.canCancel) ...[
          TextButton.icon(
            onPressed: _cancelling ? null : _cancelOrder,
            icon: Icon(Icons.cancel_outlined, color: AppColors.error, size: 18),
            label: Text(_cancelling ? 'Cancelling...' : 'Cancel Order',
                style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          // The refund policy (docs/API.md, decisions 4 and 19).
          Text(
            'You can cancel until the tailor accepts, and a payment is refunded in full. After that, use '
            'Report a problem below and SewSmart support decides about the refund.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
          ),
        ],
      ],
    );
  }

  Future<void> _cancelOrder() async {
    final refund = _order.isPaid;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: Text('Cancel Order?', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(
          refund
              ? 'Order ${_order.id} will be cancelled and your Rs ${_order.amount.toInt()} refunded.'
              : 'Order ${_order.id} will be cancelled.',
          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Keep Order', style: GoogleFonts.poppins(color: AppColors.textMuted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Cancel Order', style: GoogleFonts.poppins(color: AppColors.error, fontWeight: FontWeight.w600))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _cancelling = true);
    final updated = await CustomerService().cancelOrder(_order.id);
    if (!mounted) return;
    setState(() {
      _cancelling = false;
      if (updated != null) _order = updated;
    });
    if (updated != null) AppRefresh.ordersChanged();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        updated != null
            ? (refund ? 'Order cancelled. Your payment will be refunded.' : 'Order cancelled')
            : (CustomerService().lastError ?? 'The order could not be cancelled'),
        style: GoogleFonts.poppins(fontSize: 12),
      ),
      backgroundColor: updated != null ? AppColors.success : AppColors.error,
    ));
  }

  // What was ordered: the price, the measurements, the notes and the design
  // picture the customer sent.
  Widget _buildDetailsCard() {
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12))),
            Expanded(child: Text(value, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 12))),
          ]),
        );
    final design = _order.designRefUrl;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Order Details', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 10),
          if (_order.discount > 0) ...[
            row('Price', 'Rs ${_order.subtotal.toInt()}'),
            row('Discount', '- Rs ${_order.discount.toInt()}${_order.couponCode != null ? ' (${_order.couponCode})' : ''}'),
          ],
          row('Total', 'Rs ${_order.amount.toInt()}'),
          row('Measurements', _order.measurements.trim().isEmpty ? '—' : _order.measurementsText),
          if ((_order.notes ?? '').isNotEmpty) row('Notes', _order.notes!),
          if (design != null) ...[
            const SizedBox(height: 6),
            Text('Design reference', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => showPictureViewer(context, design, title: 'Design reference'),
              child: SizedBox(height: 120, width: 120, child: NetworkPicture(url: design, radius: 10)),
            ),
          ],
        ],
      ),
    );
  }

  Color _statusColor() {
    switch (_order.status) {
      case OrderStatus.pending: return AppColors.warning;
      case OrderStatus.accepted: return AppColors.info;
      case OrderStatus.inProgress: return AppColors.primary;
      case OrderStatus.qualityCheck: return const Color(0xFF8B5CF6);
      case OrderStatus.readyForDelivery: return AppColors.success;
      case OrderStatus.delivered: return AppColors.teal;
      case OrderStatus.completed: return AppColors.success;
      case OrderStatus.cancelled: return AppColors.error;
      case OrderStatus.rejected: return AppColors.error;
    }
  }

  Widget _buildTimeline() {
    // A rejected or cancelled order has no progress to show, only how it ended.
    if (_order.status == OrderStatus.rejected || _order.status == OrderStatus.cancelled) {
      final rejected = _order.status == OrderStatus.rejected;
      final refund = _order.paymentStatus == 'refunded' ? ' Your payment is refunded in full.' : '';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(rejected ? Icons.block_rounded : Icons.cancel_outlined, color: AppColors.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              (rejected
                      ? '${_order.tailorName} could not take this order.'
                      : 'This order was cancelled.') +
                  refund,
              style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
            ),
          ),
        ]),
      );
    }
    final steps = [
      {'label': 'Order Placed', 'icon': Icons.add_shopping_cart_rounded, 'sub': 'Your order was placed'},
      {'label': 'Accepted', 'icon': Icons.thumb_up_rounded, 'sub': 'Tailor accepted your order'},
      {'label': 'In Progress', 'icon': Icons.cut_rounded, 'sub': 'Tailor is stitching'},
      {'label': 'Quality Check', 'icon': Icons.verified_rounded, 'sub': 'Final quality inspection'},
      {'label': 'Ready', 'icon': Icons.check_circle_rounded, 'sub': 'Ready for pickup/delivery'},
      {'label': 'Delivered', 'icon': Icons.local_shipping_rounded, 'sub': 'Delivered to you'},
    ];
    final current = _currentStepIndex;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Order Progress', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 16),
        ...steps.asMap().entries.map((entry) {
          final i = entry.key;
          final step = entry.value;
          final isDone = i <= current;
          final isActive = i == current;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: isDone
                          ? LinearGradient(colors: isActive ? [AppColors.primary, AppColors.primaryLight] : [AppColors.success, AppColors.teal])
                          : null,
                      color: isDone ? null : AppColors.card,
                      border: Border.all(color: isDone ? Colors.transparent : AppColors.divider, width: 1.5),
                      boxShadow: isActive ? [BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 10)] : [],
                    ),
                    child: Icon(step['icon'] as IconData, color: isDone ? Colors.white : AppColors.textMuted, size: 17),
                  ),
                  if (i < steps.length - 1)
                    Container(
                      width: 2,
                      height: 36,
                      color: isDone && i < current ? AppColors.success : AppColors.divider,
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(bottom: i < steps.length - 1 ? 20 : 0, top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step['label'] as String,
                        style: GoogleFonts.poppins(
                          color: isActive ? AppColors.textPrimary : (isDone ? AppColors.textSecondary : AppColors.textMuted),
                          fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                          fontSize: 13,
                        ),
                      ),
                      if (isDone)
                        Text(step['sub'] as String, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  Widget _buildScheduleSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Schedule Delivery', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 4),
        Text('Your order is ready! Choose a delivery date and time.', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 14),
        Text('Select Date', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        SizedBox(
          height: 68,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _futureDates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final date = _futureDates[i];
              final selected = _selectedDate?.day == date.day;
              return GestureDetector(
                onTap: () => setState(() => _selectedDate = date),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 56,
                  decoration: BoxDecoration(
                    gradient: selected ? LinearGradient(colors: [AppColors.primary, AppColors.primaryLight]) : null,
                    color: selected ? null : AppColors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: selected ? AppColors.primary : AppColors.divider),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_dayName(date), style: GoogleFonts.poppins(color: selected ? Colors.white70 : AppColors.textMuted, fontSize: 10)),
                      Text('${date.day}', style: GoogleFonts.poppins(color: selected ? Colors.white : AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(_monthName(date.month), style: GoogleFonts.poppins(color: selected ? Colors.white70 : AppColors.textMuted, fontSize: 10)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Text('Select Time Slot', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        if (_timeSlots.isEmpty)
          Row(
            children: [
              Expanded(
                child: Text(
                  _slotsLoaded ? 'The time slots could not be loaded.' : 'Loading the time slots...',
                  style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
              if (_slotsLoaded)
                TextButton(
                  onPressed: () {
                    setState(() => _slotsLoaded = false);
                    _loadTimeSlots();
                  },
                  child: Text('Try again', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontSize: 12)),
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _timeSlots.map((slot) {
            final selected = _selectedTimeSlot == slot;
            return GestureDetector(
              onTap: () => setState(() => _selectedTimeSlot = slot),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  gradient: selected ? LinearGradient(colors: [AppColors.primary, AppColors.primaryLight]) : null,
                  color: selected ? null : AppColors.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: selected ? AppColors.primary : AppColors.divider),
                ),
                child: Text(slot, style: GoogleFonts.poppins(color: selected ? Colors.white : AppColors.textSecondary, fontSize: 11, fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 20),
        GradientButton(
          text: 'Confirm Schedule',
          onTap: _confirmSchedule,
          loading: _savingSchedule,
          colors: [AppColors.success, Color(0xFF16A34A)],
        ),
      ],
    );
  }

  Widget _buildScheduleConfirmed() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.success.withValues(alpha: 0.15)),
            child: Icon(Icons.check_circle_rounded, color: AppColors.success, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Delivery Scheduled!', style: GoogleFonts.poppins(color: AppColors.success, fontWeight: FontWeight.w600, fontSize: 13)),
                Text(
                  '${_selectedDate?.day}/${_selectedDate?.month} — $_selectedTimeSlot',
                  style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmReceived() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.teal.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.inventory_2_rounded, color: AppColors.teal, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Did you receive your ${_order.garmentType}? Confirm it to complete the order.',
              style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: _confirming ? null : _confirmReceived,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.teal,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: _confirming
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text('Received', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildContactButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Contact Tailor', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TailorChatScreen(
                      contactName: _order.tailorName,
                      orderId: _order.id,
                    ),
                  ),
                ),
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
                      const SizedBox(width: 8),
                      Text('Chat', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.w600, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // A delivered or completed order can be rated once. After that the
  // customer's own rating shows here.
  Widget _buildReviewSection() {
    final review = _review;
    if (review != null) {
      return GlassCard(
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.gold.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Your Review', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14)),
                const Spacer(),
                StarRating(rating: review.rating),
              ],
            ),
            if (review.comment.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(review.comment, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
            ],
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.gold.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.gold.withValues(alpha: 0.15)),
            child: Icon(Icons.star_rounded, color: AppColors.gold, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('How was your order?', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                Text(
                  'Rate ${_order.tailorName} to help other customers.',
                  style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _openReview,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(10)),
              child: Text('Rate', style: GoogleFonts.poppins(color: AppColors.bg, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }

  // A link to raise a dispute, or the state of the one already raised.
  Widget _buildProblemSection() {
    final dispute = _dispute;
    if (dispute == null) {
      return Center(
        child: TextButton.icon(
          onPressed: _openDispute,
          icon: Icon(Icons.report_problem_outlined, color: AppColors.textMuted, size: 16),
          label: Text('Report a problem with this order', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12)),
        ),
      );
    }
    return DisputeStatusCard(dispute: dispute);
  }
}
