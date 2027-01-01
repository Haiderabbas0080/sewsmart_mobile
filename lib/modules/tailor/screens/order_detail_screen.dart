import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/network_picture.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/support_service.dart';
import '../../../core/utils/app_refresh.dart';
import '../../support/screens/raise_dispute_screen.dart';
import '../services/tailor_service.dart';
import 'tailor_chat_screen.dart';
import '../../../core/utils/date_format.dart';

class OrderDetailScreen extends StatefulWidget {
  final OrderModel order;
  const OrderDetailScreen({super.key, required this.order});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  OrderStatus? _selectedStatus;
  bool _updatingStatus = false;
  bool _sendingRequest = false;
  // A dispute about this order, raised by the tailor or the customer.
  DisputeModel? _dispute;

  OrderStatus get _status => _selectedStatus ?? widget.order.status;

  Future<void> _loadDispute() async {
    final disputes = await SupportService().getMyDisputes();
    if (!mounted) return;
    setState(() => _dispute = disputes.where((d) => d.orderId == widget.order.id).firstOrNull);
  }

  Future<void> _reportProblem() async {
    // The status may have changed on this screen since it opened.
    final order = widget.order.copyWith(status: _status);
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RaiseDisputeScreen(order: order, byTailor: true)),
    );
    if (mounted) _loadDispute();
  }

  // The tailor delivers the order, so Delivered is the last step here. The
  // customer then confirms receiving it, which completes the order.
  final List<OrderStatus> _statusChips = [
    OrderStatus.accepted,
    OrderStatus.inProgress,
    OrderStatus.qualityCheck,
    OrderStatus.readyForDelivery,
    OrderStatus.delivered,
  ];

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.order.status;
    _loadDispute();
  }

  Color _statusColor(OrderStatus s) {
    switch (s) {
      case OrderStatus.accepted:
        return AppColors.info;
      case OrderStatus.inProgress:
        return AppColors.primary;
      case OrderStatus.qualityCheck:
        return AppColors.secondary;
      case OrderStatus.readyForDelivery:
        return AppColors.teal;
      case OrderStatus.delivered:
        return AppColors.success;
      default:
        return AppColors.textMuted;
    }
  }

  String _statusLabel(OrderStatus s) {
    switch (s) {
      case OrderStatus.accepted:
        return 'Accepted';
      case OrderStatus.inProgress:
        return 'In Progress';
      case OrderStatus.qualityCheck:
        return 'Quality Check';
      case OrderStatus.readyForDelivery:
        return 'Ready';
      case OrderStatus.delivered:
        return 'Delivered';
      default:
        return s.name;
    }
  }

  Future<void> _updateStatus(OrderStatus status) async {
    if (status == OrderStatus.readyForDelivery) {
      _showDeliveryRequestDialog();
      return;
    }
    final previous = _selectedStatus;
    setState(() {
      _selectedStatus = status;
      _updatingStatus = true;
    });
    final ok = await TailorService().updateOrderStatus(widget.order.id, status);
    if (ok) AppRefresh.ordersChanged();
    if (mounted) {
      setState(() {
        _updatingStatus = false;
        if (!ok) _selectedStatus = previous;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Status updated to ${_statusLabel(status)}' : (TailorService().lastError ?? 'Could not update the status'),
            style: GoogleFonts.poppins(),
          ),
          backgroundColor: ok ? AppColors.teal : AppColors.error,
        ),
      );
    }
  }

  void _showDeliveryRequestDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Send Delivery Request?',
          style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 16),
        ),
        content: Text(
          'This will notify ${widget.order.customerName} to schedule pickup/delivery for their order.',
          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          GestureDetector(
            onTap: () async {
              Navigator.pop(ctx);
              final previous = _selectedStatus;
              setState(() {
                _selectedStatus = OrderStatus.readyForDelivery;
                _sendingRequest = true;
              });
              final ok = await TailorService().sendDeliveryRequest(widget.order.id);
              if (ok) AppRefresh.ordersChanged();
              if (mounted) {
                setState(() {
                  _sendingRequest = false;
                  if (!ok) _selectedStatus = previous;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok ? 'Delivery request sent!' : (TailorService().lastError ?? 'Could not send the request'),
                      style: GoogleFonts.poppins(),
                    ),
                    backgroundColor: ok ? AppColors.success : AppColors.error,
                  ),
                );
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Send Request',
                style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Orders placed in the app store measurements as "C:36 W:30 H:38 L:42 S:15".
  // The sample orders use "36-30-38" (chest, waist, hip). A value the order does
  // not have shows as '-'.
  Map<String, String> get _measurements {
    const names = ['Chest', 'Waist', 'Hip', 'Length', 'Shoulder'];
    final values = widget.order.measurementValues;
    return {for (final name in names) name: values[name] == null ? '-' : '${values[name]}"'};
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(
                title: 'Order Details',
                subtitle: order.id,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildOrderHeader(order),
                      const SizedBox(height: 20),
                      Divider(color: AppColors.divider),
                      const SizedBox(height: 16),
                      _buildMeasurements(),
                      // What the customer asked for in words (colour, fabric, style).
                      if ((order.notes ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text('Customer Notes', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
                        const SizedBox(height: 10),
                        GlassCard(
                          padding: const EdgeInsets.all(14),
                          child: SizedBox(
                            width: double.infinity,
                            child: Text(order.notes!.trim(),
                                style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13, height: 1.5)),
                          ),
                        ),
                      ],
                      if (order.hasDesignRef) ...[
                        const SizedBox(height: 20),
                        _buildDesignRef(order),
                      ],
                      const SizedBox(height: 20),
                      _buildStatusUpdate(),
                      const SizedBox(height: 30),
                      _buildChatButton(context, order),
                      const SizedBox(height: 12),
                      if (_dispute case final dispute?)
                        DisputeStatusCard(dispute: dispute)
                      else
                        Center(
                          child: TextButton.icon(
                            onPressed: _reportProblem,
                            icon: Icon(Icons.report_problem_outlined, color: AppColors.textMuted, size: 16),
                            label: Text(
                              'Report a problem with this order',
                              style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12),
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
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

  Widget _buildOrderHeader(OrderModel order) {
    return GlassCard(
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.checkroom_rounded, color: AppColors.tealLight, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.garmentType,
                      style: GoogleFonts.poppins(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      order.customerName,
                      style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // The status set on this screen, not the one it opened with.
                  StatusBadge(
                    label: order.copyWith(status: _selectedStatus ?? order.status).statusLabel,
                    color: _statusColor(_selectedStatus ?? order.status),
                  ),
                  const SizedBox(height: 4),
                  PaymentBadge(status: order.paymentStatus),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(color: AppColors.divider, height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              _InfoItem(label: 'Order ID', value: order.id),
              _InfoItem(label: 'Amount', value: 'Rs ${order.amount.toInt()}'),
              _InfoItem(
                label: 'Date',
                value: formatDate(order.createdAt),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMeasurements() {
    final m = _measurements;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Measurements',
          style: GoogleFonts.poppins(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: Column(
            children: m.entries.toList().asMap().entries.map((entry) {
              final idx = entry.key;
              final kv = entry.value;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.teal.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Icon(Icons.straighten_rounded, color: AppColors.tealLight, size: 14),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          kv.key,
                          style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
                        ),
                        const Spacer(),
                        Text(
                          kv.value,
                          style: GoogleFonts.poppins(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (idx < m.length - 1) Divider(color: AppColors.divider, height: 1),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // The picture the customer sent with the order. Tap it to see it closely.
  Widget _buildDesignRef(OrderModel order) {
    final url = order.designRefUrl;
    final placeholder = Container(
      color: AppColors.card,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.image_rounded, color: AppColors.primaryLight, size: 28),
          ),
          const SizedBox(height: 10),
          Text(
            url == null ? 'The customer has a design picture. Ask for it in the chat.' : 'Design Reference Image',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Design Reference',
          style: GoogleFonts.poppins(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: url == null ? null : () => showPictureViewer(context, url, title: 'Design for ${order.id}'),
          child: Container(
            height: 200,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.divider),
            ),
            child: NetworkPicture(url: url, radius: 14, placeholder: placeholder),
          ),
        ),
        if (url != null) ...[
          const SizedBox(height: 6),
          Text('Tap the picture to see it full size.', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
        ],
      ],
    );
  }

  Widget _buildStatusUpdate() {
    // A status only moves forward. A pending order is accepted or rejected on
    // the Orders list first, and a finished order cannot change any more.
    final current = _statusChips.indexOf(_selectedStatus ?? widget.order.status);
    if (current == -1) {
      final status = _selectedStatus ?? widget.order.status;
      final note = status == OrderStatus.pending
          ? 'Accept this order on the Orders screen before updating its status.'
          // The other statuses here are rejected, cancelled and completed.
          : 'This order is ${status.name}. Its status can no longer be changed.'
              '${widget.order.paymentStatus == 'refunded' ? ' The customer\'s payment is refunded in full, so it is not in your earnings.' : ''}';
      return GlassCard(
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: AppColors.textMuted, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(note, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
            ),
          ],
        ),
      );
    }
    final busy = _updatingStatus || _sendingRequest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Update Status',
              style: GoogleFonts.poppins(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            const SizedBox(width: 8),
            if (_updatingStatus || _sendingRequest)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(color: AppColors.tealLight, strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _statusChips.map((status) {
            final isSelected = _selectedStatus == status;
            final color = _statusColor(status);
            // Delivered only follows Ready, as the API allows.
            final canPick = !busy &&
                _statusChips.indexOf(status) > current &&
                (status != OrderStatus.delivered || _status == OrderStatus.readyForDelivery);
            return GestureDetector(
              onTap: canPick ? () => _updateStatus(status) : null,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: canPick || isSelected ? 1 : 0.4,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected ? color.withValues(alpha: 0.2) : AppColors.card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? color : AppColors.divider,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Text(
                    _statusLabel(status),
                    style: GoogleFonts.poppins(
                      color: isSelected ? color : AppColors.textSecondary,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (widget.order.isUnpaid) ...[
          const SizedBox(height: 10),
          Text('The customer has not paid yet. The order can be marked Delivered once they pay.',
              style: GoogleFonts.poppins(color: AppColors.warning, fontSize: 11)),
        ],
      ],
    );
  }

  Widget _buildChatButton(BuildContext context, OrderModel order) {
    return GradientButton(
      text: 'Chat with Customer',
      colors: [AppColors.teal, AppColors.tealLight],
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TailorChatScreen(
            contactName: order.customerName,
            orderId: order.id,
          ),
        ),
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final String label, value;
  const _InfoItem({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 10)),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.poppins(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
