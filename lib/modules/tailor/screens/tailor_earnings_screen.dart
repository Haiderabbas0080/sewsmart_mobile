import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/payout_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/app_refresh.dart';
import '../services/tailor_service.dart';
import 'tailor_earnings_lists.dart';
import 'tailor_payment_screen.dart';
import 'tailor_reviews_screen.dart';

class TailorEarningsScreen extends StatefulWidget {
  const TailorEarningsScreen({super.key});

  @override
  State<TailorEarningsScreen> createState() => _TailorEarningsScreenState();
}

class _TailorEarningsScreenState extends State<TailorEarningsScreen> {
  Map<String, dynamic>? _earnings;
  List<OrderModel> _orders = [];
  // The shop's rating from GET /api/tailors/me.
  double _rating = 0;
  bool _loading = true;
  bool _withdrawing = false;

  @override
  void initState() {
    super.initState();
    _loadData();
    // This tab stays open, so it loads again when an order changes.
    AppRefresh.orders.addListener(_loadData);
  }

  @override
  void dispose() {
    AppRefresh.orders.removeListener(_loadData);
    super.dispose();
  }

  void _open(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen)).then((_) => _loadData());

  Future<void> _loadData() async {
    final earnings = await TailorService().getEarnings(AuthService().currentUser?.id ?? '');
    final orders = await TailorService().getOrders(AuthService().currentUser?.id ?? '');
    final profile = await TailorService().getMyProfile();
    if (mounted) {
      setState(() {
        _earnings = earnings;
        _orders = orders;
        _rating = profile?.rating ?? 0;
        _loading = false;
      });
    }
  }

  // POST /api/withdrawals: the whole available balance, paid to the default
  // payout account on the next Monday.
  Future<void> _handleWithdraw() async {
    final available = _earnings?['available'] as double? ?? 0;
    if (available <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('You have no earnings to withdraw yet', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.warning,
      ));
      return;
    }
    if (!await _confirmWithdraw(available) || !mounted) return;
    setState(() => _withdrawing = true);
    final withdrawal = await PayoutService().requestWithdrawal();
    if (!mounted) return;
    setState(() => _withdrawing = false);
    final error = PayoutService().lastError ?? 'Could not request the withdrawal';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          withdrawal != null
              ? 'Withdrawal of Rs ${withdrawal.amount.toInt()} requested. It is paid on Monday.'
              : error,
          style: GoogleFonts.poppins(),
        ),
        backgroundColor: withdrawal != null ? AppColors.success : AppColors.error,
        // Without a payout account, open the screen where one is added.
        action: withdrawal == null && error.toLowerCase().contains('payout account')
            ? SnackBarAction(
                label: 'Add Account',
                textColor: Colors.white,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TailorPaymentScreen()),
                ).then((_) => _loadData()),
              )
            : null,
      ),
    );
    if (withdrawal != null) _loadData();
  }

  Future<bool> _confirmWithdraw(double amount) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Withdraw Rs ${amount.toInt()}?',
              style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 17)),
          content: Text('It is paid to your default payout account on Monday.',
              style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancel', style: GoogleFonts.poppins(color: AppColors.textMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Withdraw', style: GoogleFonts.poppins(color: AppColors.tealLight, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(color: AppColors.tealLight, strokeWidth: 2))
              : Column(
                  children: [
                    const SewAppBar(title: 'Earnings'),
                    Expanded(
                      child: RefreshIndicator(
                        color: AppColors.tealLight,
                        backgroundColor: AppColors.card,
                        onRefresh: _loadData,
                        child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildHeaderCard(),
                            const SizedBox(height: 16),
                            _buildBalanceCard(),
                            const SizedBox(height: 16),
                            _buildMetricGrid(),
                            const SizedBox(height: 24),
                            _buildBarChart(),
                            const SizedBox(height: 24),
                            _buildTransactionList(),
                          ],
                        ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard() {
    final total = _earnings?['total'] as double? ?? 0;
    final thisMonth = _earnings?['thisMonth'] as double? ?? 0;
    // Earnings count completed orders, so the average does too.
    final totalOrders = _orders.where((o) => o.status == OrderStatus.completed).length;
    final avgPerOrder = totalOrders > 0 ? total / totalOrders : 0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D9488), Color(0xFF0F766E)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.teal.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Total Earnings',
            style: GoogleFonts.poppins(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            'Rs ${total.toInt()}',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 30,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _EarningsStatItem(label: 'Orders', value: '$totalOrders'),
              _EarningsDivider(),
              _EarningsStatItem(
                  label: 'Avg/Order', value: 'Rs ${avgPerOrder.toInt()}'),
              _EarningsDivider(),
              _EarningsStatItem(label: 'This Month', value: 'Rs ${thisMonth.toInt()}'),
            ],
          ),
        ],
      ),
    );
  }

  // What can be withdrawn now, and how it is worked out.
  Widget _buildBalanceCard() {
    double figure(String key) => _earnings?[key] as double? ?? 0;
    final available = figure('available');
    final requested = figure('requested');
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Available Balance', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
          Text('Rs ${available.toInt()}',
              style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 26)),
          const SizedBox(height: 2),
          Text(
            'Rs ${figure('total').toInt()} earned − Rs ${figure('withdrawn').toInt()} withdrawn'
            '${requested > 0 ? ' − Rs ${requested.toInt()} waiting to be paid' : ''}',
            style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 14),
          GradientButton(
            text: 'Withdraw',
            colors: [AppColors.teal, AppColors.tealLight],
            loading: _withdrawing,
            onTap: _handleWithdraw,
          ),
          const SizedBox(height: 8),
          Text('The minimum is Rs ${PayoutService.minimumWithdrawal.toInt()}. Withdrawals are paid on Mondays.',
              style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildMetricGrid() {
    final pending = _earnings?['pending'] as double? ?? 0;
    final withdrawn = _earnings?['withdrawn'] as double? ?? 0;
    // A fixed height (the phone size), so a wide screen does not stretch the cards.
    return GridView(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        mainAxisExtent: 104,
      ),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        MetricCard(
          label: 'Pending Payment',
          value: 'Rs ${pending.toInt()}',
          icon: Icons.pending_rounded,
          color: AppColors.warning,
          onTap: () => _open(PendingPaymentsScreen(
            orders: _orders,
            pending: pending,
            commissionRate: _earnings?['commissionRate'] as double? ?? 0,
          )),
        ),
        MetricCard(
          label: 'Withdrawn',
          value: 'Rs ${withdrawn.toInt()}',
          icon: Icons.account_balance_rounded,
          color: AppColors.success,
          onTap: () => _open(const TailorPaymentScreen()),
        ),
        MetricCard(
          label: 'Avg Rating',
          value: _rating > 0 ? _rating.toStringAsFixed(1) : 'New',
          icon: Icons.star_rounded,
          color: AppColors.gold,
          onTap: () => _open(const TailorReviewsScreen()),
        ),
        MetricCard(
          label: 'Repeat Customers',
          value: '${repeatCustomers(_orders).length}',
          icon: Icons.people_rounded,
          color: AppColors.primary,
          onTap: () => _open(RepeatCustomersScreen(orders: _orders)),
        ),
      ],
    );
  }

  Widget _buildBarChart() {
    final monthly = ((_earnings?['monthly'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final amounts = monthly.map((m) => m['amount'] as double);
    final highest = amounts.isEmpty ? 0.0 : amounts.reduce((a, b) => a > b ? a : b);
    // A chart with no earnings yet still needs a height.
    final maxAmt = highest > 0 ? highest : 1000.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Monthly Earnings',
          style: GoogleFonts.poppins(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
          child: SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxAmt * 1.2,
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppColors.card,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                        BarTooltipItem(
                      'Rs ${rod.toY.toInt()}',
                      GoogleFonts.poppins(color: AppColors.tealLight, fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                titlesData: FlTitlesData(
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, _) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= monthly.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            monthly[idx]['month'] as String,
                            style: GoogleFonts.poppins(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  leftTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: AppColors.divider,
                    strokeWidth: 0.5,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barGroups: monthly.asMap().entries.map((entry) {
                  final i = entry.key;
                  final m = entry.value;
                  final isLast = i == monthly.length - 1;
                  return BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: m['amount'] as double,
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: isLast
                              ? [AppColors.teal, AppColors.tealLight]
                              : [
                                  AppColors.teal.withValues(alpha: 0.4),
                                  AppColors.tealLight.withValues(alpha: 0.6),
                                ],
                        ),
                        width: 24,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTransactionList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Transactions',
          style: GoogleFonts.poppins(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 12),
        if (paidOrders(_orders).isEmpty)
          const EmptyState(icon: Icons.receipt_rounded, title: 'No transactions yet')
        else
          ...paidOrders(_orders).map((order) => TransactionRow(order: order)),
      ],
    );
  }
}

class _EarningsStatItem extends StatelessWidget {
  final String label, value;
  const _EarningsStatItem({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
            textAlign: TextAlign.center,
          ),
          Text(
            label,
            style: GoogleFonts.poppins(color: Colors.white.withValues(alpha: 0.7), fontSize: 10),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _EarningsDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      color: Colors.white.withValues(alpha: 0.25),
    );
  }
}
