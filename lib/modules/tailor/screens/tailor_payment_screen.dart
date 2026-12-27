// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/payout_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/tailor_service.dart';

// The tailor's payout accounts, earnings and payout history, all from the API
// (docs/API.md 3.12 and 3.28). The admin pays withdrawals from the Payouts
// tab of the admin panel, so a withdrawal shows as pending, paid or failed.
class TailorPaymentScreen extends StatefulWidget {
  const TailorPaymentScreen({super.key});
  @override
  State<TailorPaymentScreen> createState() => _TailorPaymentScreenState();
}

class _TailorPaymentScreenState extends State<TailorPaymentScreen> {
  final _payouts = PayoutService();
  List<PayoutAccount> _accounts = [];
  List<WithdrawalModel> _withdrawals = [];
  Map<String, dynamic>? _earnings;
  bool _loading = true;

  static final _money = NumberFormat('#,##0', 'en_US');
  static final _day = DateFormat('d MMM yyyy');

  static String _rs(num amount) => 'Rs ${_money.format(amount)}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final accountsFuture = _payouts.getPayoutAccounts();
    final withdrawalsFuture = _payouts.getWithdrawals();
    final earningsFuture = TailorService().getEarnings(AuthService().currentUser?.id ?? '');
    final accounts = await accountsFuture;
    final withdrawals = await withdrawalsFuture;
    final earnings = await earningsFuture;
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _withdrawals = withdrawals;
      _earnings = earnings;
      _loading = false;
    });
  }

  void _showMessage(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, style: GoogleFonts.poppins()),
      backgroundColor: color,
    ));
  }

  // ── Actions ───────────────────────────────────────────────────────────────
  Future<void> _setDefault(PayoutAccount account) async {
    final ok = await _payouts.setDefaultPayoutAccount(account.id);
    if (!mounted) return;
    if (ok) {
      _showMessage('${_typeName(account.type)} set as default payout', AppColors.success);
      _load();
    } else {
      _showMessage(_payouts.lastError ?? 'Could not change the default account', AppColors.error);
    }
  }

  void _removeAccount(PayoutAccount account) {
    if (account.isDefault && _accounts.length > 1) {
      _showMessage('Choose another default account before removing this one', AppColors.warning);
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove Account?',
            style: GoogleFonts.poppins(
                color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(
          'Remove "${_typeName(account.type)} ${account.accountNumber}" from your payout accounts?',
          style: GoogleFonts.poppins(
              color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await _payouts.removePayoutAccount(account.id);
              if (!mounted) return;
              if (ok) {
                _showMessage('Account removed', AppColors.error);
                _load();
              } else {
                _showMessage(_payouts.lastError ?? 'Could not remove the account', AppColors.error);
              }
            },
            child: Text('Remove',
                style: GoogleFonts.poppins(
                    color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // Edits a saved account in the same sheet, with its type fixed.
  Future<void> _openEditSheet(PayoutAccount account) async {
    final saved = await showModalBottomSheet<PayoutAccount>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (ctx) => _AddPayoutSheet(editing: account),
    );
    if (saved == null || !mounted) return;
    _showMessage('${_typeName(saved.type)} updated', AppColors.success);
    _load();
  }

  Future<void> _openAddSheet() async {
    final added = await showModalBottomSheet<PayoutAccount>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (ctx) => const _AddPayoutSheet(),
    );
    if (added == null || !mounted) return;
    _showMessage(
      added.isDefault
          ? '${_typeName(added.type)} added. Withdrawals are paid to it.'
          : '${_typeName(added.type)} added',
      AppColors.success,
    );
    _load();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 14),
                      _buildEarningsSummary(),
                      const SizedBox(height: 22),
                      _buildMethodsList(),
                      const SizedBox(height: 14),
                      _buildAddButton(),
                      const SizedBox(height: 26),
                      _buildSupportedMethods(),
                      const SizedBox(height: 26),
                      _buildPayoutHistory(),
                      const SizedBox(height: 26),
                      _buildScheduleNote(),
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

  // The platform's commission from the API, such as 8.5%.
  String _feeLabel() {
    final rate = (_earnings?['commissionRate'] as num?)?.toDouble() ?? 0;
    if (rate == 0) return 'a small fee';
    return '${rate == rate.roundToDouble() ? rate.toStringAsFixed(0) : rate.toStringAsFixed(1)}%';
  }

  // ── App bar ───────────────────────────────────────────────────────────────
  Widget _buildAppBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 20, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.arrow_back_ios_rounded,
                color: AppColors.textPrimary, size: 20),
          ),
          Icon(Icons.account_balance_wallet_rounded,
              color: AppColors.tealLight, size: 22),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Payout Accounts',
                style: GoogleFonts.poppins(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 17)),
            Text('Manage your payout accounts',
                style: GoogleFonts.poppins(
                    color: AppColors.textMuted, fontSize: 11)),
          ]),
        ],
      ),
    );
  }

  // ── Earnings summary ──────────────────────────────────────────────────────
  Widget _buildEarningsSummary() {
    final earnings = _earnings ?? const <String, dynamic>{};
    double figure(String key) => (earnings[key] as num?)?.toDouble() ?? 0;
    final lastPaid = _withdrawals.where((w) => w.status == 'paid').firstOrNull;
    final cards = [
      _EarnCard('Available Balance', _loading ? '...' : _rs(figure('available')), AppColors.success,
          Icons.payments_rounded),
      _EarnCard('Waiting for Payout', _loading ? '...' : _rs(figure('requested')), AppColors.warning,
          Icons.hourglass_top_rounded),
      _EarnCard('Last Payout', _loading ? '...' : (lastPaid == null ? 'None yet' : _rs(lastPaid.amount)),
          AppColors.info, Icons.check_circle_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.bar_chart_rounded,
              color: AppColors.tealLight, size: 15),
          const SizedBox(width: 6),
          Text('EARNINGS OVERVIEW',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 12),
        Row(
          children: cards.asMap().entries.map((e) {
            final i = e.key;
            final c = e.value;
            return Expanded(
              child: Container(
                margin: EdgeInsets.only(right: i < cards.length - 1 ? 10 : 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.color.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.color.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(c.icon, color: c.color, size: 18),
                    const SizedBox(height: 8),
                    Text(c.amount,
                        style: GoogleFonts.poppins(
                            color: c.color,
                            fontWeight: FontWeight.bold,
                            fontSize: 13)),
                    Text(c.label,
                        style: GoogleFonts.poppins(
                            color: AppColors.textMuted,
                            fontSize: 9,
                            height: 1.4)),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Methods list ──────────────────────────────────────────────────────────
  Widget _buildMethodsList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.account_balance_outlined,
              color: AppColors.textMuted, size: 14),
          const SizedBox(width: 6),
          Text('PAYOUT ACCOUNTS',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_accounts.isEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
            ),
            child: Text(
              'Add a payout account first. Withdrawals are sent to your default account.',
              style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12),
            ),
          ),
        ..._accounts.map((m) {
          final style = _typeStyle(m.type);
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: m.isDefault
                    ? AppColors.tealLight.withValues(alpha: 0.55)
                    : AppColors.divider,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 46, height: 46,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(style.icon, color: style.color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(child: Text(_typeName(m.type),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13))),
                        if (m.isDefault) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.teal.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('Default',
                                style: GoogleFonts.poppins(
                                    color: AppColors.tealLight,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ]),
                      Text(
                          m.type == 'bank'
                              ? '${m.bankName ?? 'Bank'} — ${m.accountNumber}  ·  ${m.accountName}'
                              : '${m.accountNumber}  ·  ${m.accountName}',
                          style: GoogleFonts.poppins(
                              color: AppColors.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  color: AppColors.cardAlt,
                  icon: Icon(Icons.more_vert_rounded,
                      color: AppColors.textMuted, size: 18),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  tooltip: 'Account options',
                  onSelected: (v) {
                    if (v == 'edit') _openEditSheet(m);
                    if (v == 'default') _setDefault(m);
                    if (v == 'remove') _removeAccount(m);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(children: [
                        Icon(Icons.edit_outlined, color: AppColors.info, size: 16),
                        const SizedBox(width: 8),
                        Text('Edit',
                            style: GoogleFonts.poppins(
                                color: AppColors.textPrimary, fontSize: 13)),
                      ]),
                    ),
                    if (!m.isDefault)
                      PopupMenuItem(
                        value: 'default',
                        child: Row(children: [
                          Icon(Icons.check_circle_outline_rounded,
                              color: AppColors.success, size: 16),
                          const SizedBox(width: 8),
                          Text('Set as Default',
                              style: GoogleFonts.poppins(
                                  color: AppColors.textPrimary, fontSize: 13)),
                        ]),
                      ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Row(children: [
                        Icon(Icons.delete_outline_rounded,
                            color: AppColors.error, size: 16),
                        const SizedBox(width: 8),
                        Text('Remove',
                            style: GoogleFonts.poppins(
                                color: AppColors.error, fontSize: 13)),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ── Add button ────────────────────────────────────────────────────────────
  Widget _buildAddButton() {
    return GestureDetector(
      onTap: _openAddSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: [AppColors.teal, AppColors.tealLight]),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: AppColors.teal.withValues(alpha: 0.4),
              blurRadius: 12, offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_circle_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text('Add Payout Account',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14)),
          ],
        ),
      ),
    );
  }

  // ── Supported methods ─────────────────────────────────────────────────────
  Widget _buildSupportedMethods() {
    final supported = [
      _SupportItem('JazzCash',     Icons.account_balance_wallet_rounded, AppColors.warning),
      _SupportItem('Easypaisa',    Icons.mobile_friendly_rounded,        AppColors.success),
      _SupportItem('Bank Account', Icons.account_balance_rounded,        AppColors.info),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.info_outline_rounded,
              color: AppColors.textMuted, size: 14),
          const SizedBox(width: 6),
          Text('SUPPORTED METHODS',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 12),
        Row(
          children: supported.asMap().entries.map((e) {
            final i = e.key;
            final s = e.value;
            return Expanded(
              child: Container(
                margin: EdgeInsets.only(right: i < supported.length - 1 ? 10 : 0),
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: s.color.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: s.color.withValues(alpha: 0.2)),
                ),
                child: Column(children: [
                  Icon(s.icon, color: s.color, size: 22),
                  const SizedBox(height: 6),
                  Text(s.name,
                      style: GoogleFonts.poppins(
                          color: AppColors.textSecondary,
                          fontSize: 10,
                          fontWeight: FontWeight.w500),
                      textAlign: TextAlign.center),
                ]),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ── Payout history ────────────────────────────────────────────────────────
  Widget _buildPayoutHistory() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.history_rounded,
              color: AppColors.textMuted, size: 14),
          const SizedBox(width: 6),
          Text('PAYOUT HISTORY',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 12),
        if (!_loading && _withdrawals.isEmpty)
          Text('No withdrawals yet. Use Withdraw on the Earnings screen.',
              style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12)),
        ..._withdrawals.map((w) {
          final paid = w.status == 'paid';
          final failed = w.status == 'failed';
          final color = paid ? AppColors.success : (failed ? AppColors.error : AppColors.warning);
          final icon = paid
              ? Icons.check_circle_rounded
              : (failed ? Icons.cancel_rounded : Icons.hourglass_top_rounded);
          final account = w.account;
          final to = account == null
              ? 'your default account'
              : (account.type == 'bank'
                  ? '${account.bankName ?? 'Bank'} ${account.accountNumber}'
                  : '${_typeName(account.type)} ${account.accountNumber}');
          final String detail;
          if (paid) {
            detail = 'Paid ${_day.format((w.paidAt ?? w.requestedAt).toLocal())} to $to';
          } else if (failed) {
            detail = 'Failed: ${w.failureReason ?? 'the payout could not be sent'}. The amount is back in your balance.';
          } else {
            detail = 'Asked ${_day.format(w.requestedAt.toLocal())}. Paid on Monday to $to';
          }
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(children: [
              Container(
                width: 38, height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(paid ? 'Paid' : (failed ? 'Failed' : 'Pending'),
                        style: GoogleFonts.poppins(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                    Text(detail,
                        style: GoogleFonts.poppins(
                            color: AppColors.textMuted, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(_rs(w.amount),
                  style: GoogleFonts.poppins(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 13)),
            ]),
          );
        }),
      ],
    );
  }

  // ── Schedule note ─────────────────────────────────────────────────────────
  Widget _buildScheduleNote() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.teal.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.teal.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.schedule_rounded,
                color: AppColors.tealLight, size: 15),
            const SizedBox(width: 8),
            Text('Payout Schedule',
                style: GoogleFonts.poppins(
                    color: AppColors.tealLight,
                    fontWeight: FontWeight.w600,
                    fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(
              '• Payouts are processed every Monday\n'
              '• Minimum payout amount: Rs ${PayoutService.minimumWithdrawal.toStringAsFixed(0)}\n'
              '• Platform fee: ${_feeLabel()} per completed order\n'
              '• Transfers take 1–2 business days',
              style: GoogleFonts.poppins(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Add payout sheet
// ═══════════════════════════════════════════════════════════════════════════
// Closes with the new account once the server has saved it. The first
// account becomes the default.
class _AddPayoutSheet extends StatefulWidget {
  // A saved account to edit, or null to add one.
  final PayoutAccount? editing;
  const _AddPayoutSheet({this.editing});
  @override
  State<_AddPayoutSheet> createState() => _AddPayoutSheetState();
}

class _AddPayoutSheetState extends State<_AddPayoutSheet> {
  late String _type = widget.editing == null ? 'JazzCash' : _typeName(widget.editing!.type);
  late final _numCtrl  = TextEditingController(text: widget.editing?.accountNumber ?? '');
  late final _nameCtrl = TextEditingController(text: widget.editing?.accountName ?? '');
  late final _bankCtrl = TextEditingController(text: widget.editing?.bankName ?? '');
  late final _ibanCtrl = TextEditingController(text: widget.editing?.iban ?? '');
  String? _error;

  // A typed fix clears the old message.
  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }
  bool _saving = false;

  static List<_SupportItem> get _types => <_SupportItem>[
    _SupportItem('JazzCash',     Icons.account_balance_wallet_rounded, AppColors.warning),
    _SupportItem('Easypaisa',    Icons.mobile_friendly_rounded,        AppColors.success),
    _SupportItem('Bank Account', Icons.account_balance_rounded,        AppColors.info),
  ];

  @override
  void dispose() {
    _numCtrl.dispose(); _nameCtrl.dispose();
    _bankCtrl.dispose(); _ibanCtrl.dispose();
    super.dispose();
  }

  // POST /api/payout-accounts. The server checks the number again.
  Future<void> _save(bool isBank) async {
    if (_saving) return;
    final problem = Validators.payoutAccountProblem(
      isBank: isBank,
      number: _numCtrl.text,
      holderName: _nameCtrl.text,
      bankName: _bankCtrl.text,
      iban: _ibanCtrl.text,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final service = PayoutService();
    final editing = widget.editing;
    final account = editing == null
        ? await service.addPayoutAccount(
            type: _apiType(_type),
            accountNumber: _numCtrl.text.trim(),
            accountName: _nameCtrl.text.trim(),
            bankName: isBank ? _bankCtrl.text.trim() : null,
            iban: isBank ? _ibanCtrl.text.trim() : null,
          )
        : await service.updatePayoutAccount(
            editing.id,
            type: editing.type,
            accountNumber: _numCtrl.text.trim(),
            accountName: _nameCtrl.text.trim(),
            bankName: isBank ? _bankCtrl.text.trim() : null,
            iban: isBank ? _ibanCtrl.text.trim() : null,
          );
    if (!mounted) return;
    if (account != null) {
      Navigator.pop(context, account);
      return;
    }
    setState(() {
      _saving = false;
      _error = service.lastError ?? 'The account could not be saved. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final isBank = _type == 'Bank Account';

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            // Title
            Row(children: [
              Container(
                width: 4, height: 24,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [AppColors.teal, AppColors.tealLight]),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Text(widget.editing == null ? 'Add Payout Account' : 'Edit Payout Account',
                  style: GoogleFonts.poppins(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 17)),
            ]),
            const SizedBox(height: 20),
            // The type of a saved account cannot change.
            if (widget.editing == null) ...[
            Text('ACCOUNT TYPE',
                style: GoogleFonts.poppins(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8)),
            const SizedBox(height: 10),
            // Type selector
            Row(
              children: _types.map((t) => Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _type = t.name;
                    _error = null;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: _type == t.name
                          ? t.color.withValues(alpha: 0.18)
                          : AppColors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: _type == t.name
                              ? t.color
                              : AppColors.divider),
                    ),
                    child: Column(children: [
                      Icon(t.icon, color: t.color, size: 20),
                      const SizedBox(height: 4),
                      Text(t.name,
                          style: GoogleFonts.poppins(
                              color: _type == t.name
                                  ? t.color
                                  : AppColors.textSecondary,
                              fontSize: 10,
                              fontWeight: _type == t.name
                                  ? FontWeight.w600
                                  : FontWeight.normal),
                          textAlign: TextAlign.center),
                    ]),
                  ),
                ),
              )).toList(),
            ),
            const SizedBox(height: 18),
            ],
            // Fields
            if (isBank) ...[
              AppTextField(
                hint: 'Bank Name (e.g. HBL, Meezan, MCB)',
                icon: Icons.account_balance_rounded,
                ctrl: _bankCtrl,
                onChanged: (_) => _clearError(),
              ),
              const SizedBox(height: 10),
              AppTextField(
                hint: 'Account Number',
                icon: Icons.tag_rounded,
                ctrl: _numCtrl,
                onChanged: (_) => _clearError(),
                keyboard: TextInputType.number,
              ),
              const SizedBox(height: 10),
              AppTextField(
                hint: 'IBAN (Optional)',
                icon: Icons.credit_score_rounded,
                ctrl: _ibanCtrl,
                onChanged: (_) => _clearError(),
              ),
            ] else ...[
              AppTextField(
                hint: 'Mobile Number (e.g. 0300-1234567)',
                icon: Icons.phone_android_rounded,
                ctrl: _numCtrl,
                onChanged: (_) => _clearError(),
                keyboard: TextInputType.phone,
              ),
            ],
            const SizedBox(height: 10),
            AppTextField(
              hint: 'Account Holder Name',
              icon: Icons.person_rounded,
              ctrl: _nameCtrl,
                onChanged: (_) => _clearError(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12)),
            ],
            const SizedBox(height: 22),
            GradientButton(
              text: widget.editing == null ? 'Add Account' : 'Save Changes',
              colors: [AppColors.teal, AppColors.tealLight],
              loading: _saving,
              onTap: () => _save(isBank),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Data models
// ─────────────────────────────────────────────────────────────────────────────

class _SupportItem {
  final String name;
  final IconData icon;
  final Color color;
  const _SupportItem(this.name, this.icon, this.color);
}

class _EarnCard {
  final String label, amount;
  final Color color;
  final IconData icon;
  const _EarnCard(this.label, this.amount, this.color, this.icon);
}

// ─────────────────────────────────────────────────────────────────────────────
// Account types: the API's values and the names and icons the screen shows
// ─────────────────────────────────────────────────────────────────────────────

String _typeName(String apiType) {
  switch (apiType) {
    case 'jazzCash':
      return 'JazzCash';
    case 'easyPaisa':
      return 'Easypaisa';
    default:
      return 'Bank Account';
  }
}

String _apiType(String name) {
  switch (name) {
    case 'JazzCash':
      return 'jazzCash';
    case 'Easypaisa':
      return 'easyPaisa';
    default:
      return 'bank';
  }
}

_SupportItem _typeStyle(String apiType) {
  switch (apiType) {
    case 'jazzCash':
      return _SupportItem('JazzCash', Icons.account_balance_wallet_rounded, AppColors.warning);
    case 'easyPaisa':
      return _SupportItem('Easypaisa', Icons.mobile_friendly_rounded, AppColors.success);
    default:
      return _SupportItem('Bank Account', Icons.account_balance_rounded, AppColors.info);
  }
}
