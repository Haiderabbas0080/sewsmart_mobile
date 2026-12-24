import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/services/file_saver.dart';
import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';

// Payments has two tabs: the customers' payments, and the payouts, where the
// admin pays the withdrawals tailors ask for (docs/API.md 4.7 and 4.12).
class PaymentsScreen extends StatefulWidget {
  // 0 opens Transactions, 1 opens Payouts.
  final int initialTab;

  const PaymentsScreen({super.key, this.initialTab = 0});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> with SingleTickerProviderStateMixin {
  final _service = AdminService();
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 1),
  );

  // Transactions
  List<AdminPayment> _payments = [];
  List<AdminPayment> _filtered = [];
  PaymentSummary? _summary;
  bool _loading = true;
  String _methodFilter = 'All';
  String _statusFilter = 'All';

  // Payouts
  List<AdminWithdrawal> _withdrawals = [];
  bool _loadingWithdrawals = true;
  String _payoutFilter = 'Pending';
  final Set<String> _busy = {};

  static const _payoutFilters = ['Pending', 'Paid', 'Failed', 'All'];

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
    _load();
    _loadWithdrawals();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final paymentsFuture = _service.getAllPayments();
    final summaryFuture = _service.getPaymentSummary();
    final data = await paymentsFuture;
    final summary = await summaryFuture;
    if (mounted) {
      setState(() {
        _payments = data;
        _summary = summary;
        _loading = false;
      });
      _applyFilters();
    }
  }

  // Every withdrawal loads once. The chips filter here, so their counts show.
  Future<void> _loadWithdrawals() async {
    setState(() => _loadingWithdrawals = true);
    final data = await _service.getWithdrawals();
    if (mounted) {
      setState(() {
        _withdrawals = data;
        _loadingWithdrawals = false;
      });
    }
  }

  void _applyFilters() {
    setState(() {
      _filtered = _payments.where((p) {
        final matchMethod = _methodFilter == 'All' || p.method == _methodFilter;
        final matchStatus = _statusFilter == 'All' || p.status == _statusFilter;
        return matchMethod && matchStatus;
      }).toList();
    });
  }

  List<AdminWithdrawal> get _shownWithdrawals => _payoutFilter == 'All'
      ? _withdrawals
      : _withdrawals.where((w) => w.status == _payoutFilter).toList();

  List<AdminWithdrawal> get _pendingWithdrawals => _withdrawals.where((w) => w.status == 'Pending').toList();

  void _showMessage(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: color),
    );
  }

  // ── Export ────────────────────────────────────────────────
  // A CSV of the rows on screen in the open tab, for Excel.
  void _export() {
    final bool saved;
    if (_tabs.index == 0) {
      saved = saveTextFile(
        toCsv(
          ['Payment ID', 'Transaction ID', 'Order ID', 'Customer', 'Tailor', 'Amount (Rs)', 'Method', 'Status', 'Date'],
          [
            for (final p in _filtered)
              [p.id, p.transactionId, p.orderId, p.customerName, p.tailorName, p.amount.round(), p.method, p.status, p.date],
          ],
        ),
        datedFileName('sewsmart-payments', 'csv'),
        'text/csv',
      );
    } else {
      saved = saveTextFile(
        toCsv(
          [
            'Withdrawal ID', 'Tailor', 'Owner', 'Phone', 'Amount (Rs)', 'Status', 'Requested', 'Paid', 'Failed',
            'Failure reason', 'Pay to', 'Account number', 'Account name', 'IBAN',
          ],
          [
            for (final w in _shownWithdrawals)
              [
                w.id, w.tailorName, w.ownerName, w.phone, w.amount.round(), w.status, dayTimeLabel(w.requestedAt),
                dayTimeLabel(w.paidAt), dayTimeLabel(w.failedAt), w.failureReason ?? '', w.account?.label ?? '',
                w.account?.accountNumber ?? '', w.account?.accountName ?? '', w.account?.iban ?? '',
              ],
          ],
        ),
        datedFileName('sewsmart-payouts', 'csv'),
        'text/csv',
      );
    }
    _showMessage(
      saved ? 'Saved as a CSV file in your Downloads folder.' : 'Files can only be saved from the browser.',
      saved ? AdminColors.success : AdminColors.error,
    );
  }

  // ── Payout actions ────────────────────────────────────────
  void _confirmPay(AdminWithdrawal w) {
    final account = w.account;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Mark ${w.id} as paid?', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Send ${fullRs(w.amount)} to ${w.tailorName} first. Mark it paid only after the money has gone. '
                'The tailor is told at once.',
                style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (account != null) _AccountBox(account: account),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _busy.add(w.id));
              final ok = await _service.payWithdrawal(w.id);
              if (!mounted) return;
              setState(() => _busy.remove(w.id));
              if (ok) _showMessage('${w.id} marked paid. ${w.tailorName} has been told.', AdminColors.success);
              _loadWithdrawals();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminColors.success,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Mark Paid', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  void _confirmFail(AdminWithdrawal w) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Mark ${w.id} as failed?', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${fullRs(w.amount)} goes back to the available balance of ${w.tailorName}, '
                'so they can fix their payout account and ask again.',
                style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
              ),
              const SizedBox(height: 14),
              AdminTextField(
                label: 'Reason (the tailor reads it)',
                hint: 'For example: The account number is wrong.',
                controller: reasonCtrl,
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              final reason = reasonCtrl.text;
              Navigator.pop(ctx);
              setState(() => _busy.add(w.id));
              final ok = await _service.failWithdrawal(w.id, reason);
              if (!mounted) return;
              setState(() => _busy.remove(w.id));
              if (ok) _showMessage('${w.id} marked failed. The amount is back in the tailor\'s balance.', AdminColors.error);
              _loadWithdrawals();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Mark Failed', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final change = summary?.thisMonthChange;
    final pending = _pendingWithdrawals;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Payments',
            subtitle: 'Monitor transactions and pay tailors',
            action: AdminButton(
              label: 'Export CSV',
              icon: Icons.download_rounded,
              isSmall: true,
              onPressed: _export,
            ),
          ),
          const SizedBox(height: 20),

          // Stat cards. The totals come from the server, not from the rows on screen.
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.account_balance_wallet_rounded,
                  iconColor: AdminColors.success,
                  value: compactRs(summary?.totalRevenue ?? 0),
                  label: 'Total Revenue',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: StatCard(
                  icon: Icons.calendar_today_rounded,
                  iconColor: AdminColors.primary,
                  value: compactRs(summary?.thisMonth ?? 0),
                  label: 'This Month',
                  changeText: change == null ? null : percentLabel(change),
                  isPositiveChange: change == null ? null : changeDirection(change),
                  changeTooltip: 'Against the same days of last month',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: StatCard(
                  icon: Icons.hourglass_empty_rounded,
                  iconColor: AdminColors.warning,
                  value: compactRs(summary?.pending ?? 0),
                  label: 'Pending',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: StatCard(
                  icon: Icons.outbox_rounded,
                  iconColor: AdminColors.tailorColor,
                  value: compactRs(pending.fold<double>(0, (total, w) => total + w.amount)),
                  label: 'To Pay Tailors',
                  changeText: pending.isEmpty ? null : '${pending.length} waiting',
                  isPositiveChange: null,
                  changeTooltip: 'Withdrawals tailors asked for. Pay them in the Payouts tab.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          TabBar(
            controller: _tabs,
            isScrollable: true,
            labelColor: AdminColors.primary,
            unselectedLabelColor: AdminColors.textSecondary,
            indicatorColor: AdminColors.primary,
            labelStyle: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w400),
            tabs: [
              const Tab(text: 'Transactions'),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Payouts'),
                    if (pending.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AdminColors.warning,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${pending.length}',
                          style: GoogleFonts.poppins(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_tabs.index == 0) _transactions() else _payouts(),
        ],
      ),
    );
  }

  // ── Transactions tab ──────────────────────────────────────
  Widget _transactions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _Dropdown(
              value: _methodFilter,
              items: const ['All', 'JazzCash', 'Easypaisa', 'Bank', 'Card'],
              onChanged: (v) {
                _methodFilter = v;
                _applyFilters();
              },
            ),
            const SizedBox(width: 12),
            _Dropdown(
              value: _statusFilter,
              items: const ['All', 'Paid', 'Processing', 'Refunded', 'Failed'],
              onChanged: (v) {
                _statusFilter = v;
                _applyFilters();
              },
            ),
            const Spacer(),
            Text(
              'Showing ${_filtered.length} transactions',
              style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AdminCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              TableHeader(
                columns: const ['TXN ID', 'CUSTOMER', 'TAILOR', 'AMOUNT', 'METHOD', 'STATUS', 'DATE'],
                flexValues: const [1.5, 2, 2.5, 1.5, 1.5, 1.5, 1.5],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: EmptyState(icon: Icons.payments_outlined, message: 'No transactions found'),
                )
              else
                ..._filtered.map(
                  (p) => Column(
                    children: [
                      AdminRow(
                        cells: [
                          Tooltip(
                            message: '${p.id} · order ${p.orderId}',
                            child: Text(p.transactionId.isEmpty ? p.id : p.transactionId,
                                style: GoogleFonts.poppins(
                                    fontSize: 12, fontWeight: FontWeight.w700, color: AdminColors.primary)),
                          ),
                          Text(p.customerName, style: GoogleFonts.poppins(fontSize: 12)),
                          Text(p.tailorName,
                              style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary),
                              overflow: TextOverflow.ellipsis),
                          Text(fullRs(p.amount), style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                          _MethodBadge(method: p.method),
                          statusBadge(p.status),
                          Text(p.date, style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
                        ],
                        flexValues: const [1.5, 2, 2.5, 1.5, 1.5, 1.5, 1.5],
                      ),
                      const Divider(height: 1, color: AdminColors.border),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Payouts tab ───────────────────────────────────────────
  Widget _payouts() {
    final rows = _shownWithdrawals;
    int countOf(String status) =>
        status == 'All' ? _withdrawals.length : _withdrawals.where((w) => w.status == status).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AdminColors.info.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AdminColors.info.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline, color: AdminColors.info, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tailors ask for their earnings from the app, and the app says payouts go out every Monday. '
                  'Send the money to the account shown, then mark it paid. Mark it failed if it could not be sent: '
                  'the amount goes back to the tailor\'s balance.',
                  style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.info),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final filter in _payoutFilters) ...[
              ChoiceChip(
                label: Text('$filter (${countOf(filter)})', style: GoogleFonts.poppins(fontSize: 12)),
                selected: _payoutFilter == filter,
                onSelected: (_) => setState(() => _payoutFilter = filter),
              ),
              const SizedBox(width: 8),
            ],
            const Spacer(),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded, color: AdminColors.textSecondary),
              onPressed: _loadWithdrawals,
            ),
          ],
        ),
        const SizedBox(height: 12),
        AdminCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              TableHeader(
                columns: const ['REQUEST', 'TAILOR', 'AMOUNT', 'PAY TO', 'STATUS', 'ACTIONS'],
                flexValues: const [2, 2.5, 1.5, 3, 2, 2.5],
              ),
              if (_loadingWithdrawals)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: EmptyState(
                    icon: Icons.outbox_rounded,
                    message: _payoutFilter == 'Pending' ? 'No withdrawals waiting' : 'No withdrawals here',
                    subMessage: _payoutFilter == 'Pending' ? 'Every request has been handled.' : null,
                  ),
                )
              else
                ...rows.map((w) => Column(
                      children: [
                        AdminRow(
                          cells: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(w.id,
                                    style: GoogleFonts.poppins(
                                        fontSize: 12, fontWeight: FontWeight.w700, color: AdminColors.primary)),
                                Text(dayTimeLabel(w.requestedAt),
                                    style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(w.tailorName,
                                    style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis),
                                Text([w.ownerName, w.phone].where((part) => part.isNotEmpty).join(' · '),
                                    style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
                                    overflow: TextOverflow.ellipsis),
                              ],
                            ),
                            Text(fullRs(w.amount),
                                style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700)),
                            w.account == null
                                ? Text('No account on file',
                                    style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary))
                                : _AccountCell(account: w.account!),
                            _PayoutStatus(withdrawal: w),
                            w.status == 'Pending'
                                ? Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      AdminButton(
                                        label: 'Mark Paid',
                                        icon: Icons.check_rounded,
                                        color: AdminColors.success,
                                        isSmall: true,
                                        isLoading: _busy.contains(w.id),
                                        onPressed: () => _confirmPay(w),
                                      ),
                                      OutlineAdminButton(
                                        label: 'Failed',
                                        color: AdminColors.error,
                                        isSmall: true,
                                        onPressed: _busy.contains(w.id) ? null : () => _confirmFail(w),
                                      ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ],
                          flexValues: const [2, 2.5, 1.5, 3, 2, 2.5],
                        ),
                        const Divider(height: 1, color: AdminColors.border),
                      ],
                    )),
            ],
          ),
        ),
      ],
    );
  }
}

class _Dropdown extends StatelessWidget {
  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;

  const _Dropdown({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AdminColors.border),
      ),
      child: DropdownButton<String>(
        value: value,
        underline: const SizedBox(),
        style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.text),
        items: items.map((item) => DropdownMenuItem(value: item, child: Text(item))).toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

// Where the money goes, in the payouts table.
class _AccountCell extends StatelessWidget {
  final PayoutAccountInfo account;
  const _AccountCell({required this.account});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: account.iban == null || account.iban!.isEmpty ? '' : 'IBAN ${account.iban}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _MethodBadge(method: account.label),
              const SizedBox(width: 6),
              Flexible(
                child: SelectableText(
                  account.accountNumber,
                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(account.accountName,
              style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

// The account in the Mark Paid dialog, with everything needed to send the money.
class _AccountBox extends StatelessWidget {
  final PayoutAccountInfo account;
  const _AccountBox({required this.account});

  @override
  Widget build(BuildContext context) {
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(
                width: 120,
                child: Text(label, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
              ),
              Expanded(
                child: SelectableText(value, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AdminColors.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AdminColors.border),
      ),
      child: Column(
        children: [
          line('Pay to', account.label),
          line('Account number', account.accountNumber),
          line('Account name', account.accountName),
          if (account.iban != null && account.iban!.isNotEmpty) line('IBAN', account.iban!),
        ],
      ),
    );
  }
}

class _PayoutStatus extends StatelessWidget {
  final AdminWithdrawal withdrawal;
  const _PayoutStatus({required this.withdrawal});

  @override
  Widget build(BuildContext context) {
    final w = withdrawal;
    final when = w.status == 'Paid' ? w.paidAt : (w.status == 'Failed' ? w.failedAt : null);
    return Tooltip(
      message: w.failureReason ?? '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          statusBadge(w.status),
          if (when != null) ...[
            const SizedBox(height: 4),
            Text(dayLabel(when), style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

class _MethodBadge extends StatelessWidget {
  final String method;
  const _MethodBadge({required this.method});

  Color get _color {
    switch (method) {
      case 'JazzCash': return const Color(0xFFCC0000);
      case 'Easypaisa': return const Color(0xFF00A651);
      case 'Bank': return AdminColors.primary;
      case 'Card': return AdminColors.info;
      default: return AdminColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _color.withValues(alpha: 0.3)),
      ),
      child: Text(
        method,
        style: GoogleFonts.poppins(fontSize: 11, color: _color, fontWeight: FontWeight.w500),
      ),
    );
  }
}
