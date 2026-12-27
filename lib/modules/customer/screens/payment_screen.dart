import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/input_formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../navigation/app_router.dart';
import '../services/customer_service.dart';

class PaymentScreen extends StatefulWidget {
  final double amount;
  final String orderId;
  final String tailorId;
  const PaymentScreen({super.key, required this.amount, required this.orderId, required this.tailorId});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> with SingleTickerProviderStateMixin {
  PaymentMethod _selectedMethod = PaymentMethod.jazzCash;
  final _mobileCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();
  final _cardNameCtrl = TextEditingController();
  final _cardNumCtrl = TextEditingController();
  final _cardExpCtrl = TextEditingController();
  // The customer's saved methods that can pay (not cash on delivery), and the
  // one chosen. With a saved method chosen no details are typed again.
  List<SavedPaymentMethod> _saved = [];
  SavedPaymentMethod? _savedChoice;
  bool _loading = false;
  bool _success = false;
  PaymentModel? _paymentResult;
  late AnimationController _successCtrl;
  late Animation<double> _successScale;

  @override
  void initState() {
    super.initState();
    _successCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _successScale = CurvedAnimation(parent: _successCtrl, curve: Curves.elasticOut);
    _loadSaved();
  }

  // GET /api/payment-methods. The default is chosen first, unless it is a
  // card that has expired.
  Future<void> _loadSaved() async {
    final all = await CustomerService().getPaymentMethods();
    if (!mounted) return;
    final payable = all.where((m) => m.type != 'cashOnDelivery').toList();
    setState(() {
      _saved = payable;
      final usable = payable.where((m) => !(m.type == 'card' && Validators.isCardExpired(m.expiry ?? ''))).toList();
      final pick = usable.where((m) => m.isDefault).firstOrNull ?? usable.firstOrNull;
      if (pick != null) _chooseSaved(pick);
    });
  }

  void _chooseSaved(SavedPaymentMethod? method) {
    _savedChoice = method;
    if (method != null) _selectedMethod = PaymentMethod.values.byName(method.type);
  }

  @override
  void dispose() {
    _mobileCtrl.dispose();
    _accountCtrl.dispose();
    _cardNameCtrl.dispose();
    _cardNumCtrl.dispose();
    _cardExpCtrl.dispose();
    _successCtrl.dispose();
    super.dispose();
  }

  // Checks the boxes of the chosen method. Returns what to fix, or null. A
  // wallet PIN or a card CVV is never asked for: the wallet or the bank asks
  // the customer to approve the payment itself.
  String? _checkFields() {
    final saved = _savedChoice;
    if (saved != null) {
      if (saved.type == 'card' && Validators.isCardExpired(saved.expiry ?? '')) {
        return 'This saved card has expired. Choose another method.';
      }
      return null;
    }
    switch (_selectedMethod) {
      case PaymentMethod.jazzCash:
      case PaymentMethod.easyPaisa:
        if (!Validators.isMobile(_mobileCtrl.text)) {
          return 'Enter your wallet mobile number, e.g. 0300-1234567';
        }
        return null;
      case PaymentMethod.bank:
        if (_accountCtrl.text.trim().length < 4) {
          return 'Enter the transaction reference from your bank transfer';
        }
        return null;
      case PaymentMethod.card:
        if (_cardNameCtrl.text.trim().isEmpty) return "Enter the cardholder's name";
        final digits = Validators.digitsOnly(_cardNumCtrl.text).length;
        if (digits < 13 || digits > 19) return 'Enter the card number (13 to 19 digits)';
        return Validators.expiryProblem(_cardExpCtrl.text);
    }
  }

  Future<void> _pay() async {
    final user = AuthService().currentUser;
    if (user == null) return;
    final problem = _checkFields();
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(problem, style: GoogleFonts.poppins()), backgroundColor: AppColors.error),
      );
      return;
    }
    // Clear an earlier "fix this field" message once the details are fine.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() { _loading = true; });
    final payment = await CustomerService().makePayment(
      orderId: widget.orderId,
      customerId: user.id,
      tailorId: widget.tailorId,
      amount: widget.amount,
      method: _selectedMethod,
    );
    if (!mounted) return;
    setState(() { _loading = false; _success = payment != null; _paymentResult = payment; });
    if (_success) {
      AppRefresh.ordersChanged();
      _successCtrl.forward();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(CustomerService().lastError ?? 'Payment failed. Please try again.', style: GoogleFonts.poppins()), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    return PopScope(
      // Leaving without paying keeps the order, unpaid. Say so on the screen
      // the customer goes back to.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop || _success) return;
        messenger.showSnackBar(SnackBar(
          content: Text(
            'Order ${widget.orderId} is placed but not paid. Pay it from My Orders.',
            style: GoogleFonts.poppins(fontSize: 12),
          ),
          backgroundColor: AppColors.warning,
        ));
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: AuroraBackground(
          child: SafeArea(
            child: _success ? _buildSuccessView() : _buildPaymentView(),
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentView() {
    return Column(
      children: [
        const SewAppBar(title: 'Payment'),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAmountCard(),
                const SizedBox(height: 24),
                Text('Payment Method', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 12),
                if (_saved.isNotEmpty) ...[
                  _buildSavedMethods(),
                  const SizedBox(height: 16),
                ],
                if (_savedChoice == null) ...[
                  _buildMethodSelector(),
                  const SizedBox(height: 20),
                  _buildMethodFields(),
                ],
                const SizedBox(height: 28),
                GradientButton(
                  text: 'Pay Rs ${widget.amount.toInt()}',
                  onTap: _pay,
                  loading: _loading,
                  colors: [AppColors.success, Color(0xFF16A34A)],
                ),
                const SizedBox(height: 16),
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline, color: AppColors.textMuted, size: 14),
                      const SizedBox(width: 4),
                      Text('Payments are secured and encrypted', style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAmountCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, Color(0xFF6D28D9)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 6))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Amount Due', style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 4),
              Text('Rs ${widget.amount.toInt()}', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 28)),
              const SizedBox(height: 4),
              Text('Order ${widget.orderId}', style: GoogleFonts.poppins(color: Colors.white60, fontSize: 11)),
            ],
          ),
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: const Icon(Icons.payments_rounded, color: Colors.white, size: 28),
          ),
        ],
      ),
    );
  }

  static String _labelFor(String type) => const {
        'jazzCash': 'JazzCash',
        'easyPaisa': 'Easypaisa',
        'bank': 'Bank Transfer',
        'card': 'Debit / Credit Card',
      }[type] ?? type;

  // The saved methods, and "Use another method" to type new details.
  Widget _buildSavedMethods() {
    Widget tile({required bool selected, required IconData icon, required String title, String? subtitle, required VoidCallback onTap, bool disabled = false}) {
      return GestureDetector(
        onTap: disabled ? null : onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary.withValues(alpha: 0.1) : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? AppColors.primary : AppColors.divider, width: selected ? 1.5 : 1),
          ),
          child: Row(children: [
            Icon(icon, color: disabled ? AppColors.textMuted : AppColors.primaryLight, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: GoogleFonts.poppins(color: disabled ? AppColors.textMuted : AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                if (subtitle != null)
                  Text(subtitle, style: GoogleFonts.poppins(color: disabled ? AppColors.error : AppColors.textMuted, fontSize: 11)),
              ]),
            ),
            Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: selected ? AppColors.primary : AppColors.textMuted, size: 20),
          ]),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Saved Methods', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        ..._saved.map((m) {
          final expired = m.type == 'card' && Validators.isCardExpired(m.expiry ?? '');
          final detail = m.expiry != null ? '${m.detail}  ·  Exp ${m.expiry}' : m.detail;
          return tile(
            selected: _savedChoice?.id == m.id,
            icon: m.type == 'card' ? Icons.credit_card_rounded : (m.type == 'bank' ? Icons.account_balance_rounded : Icons.account_balance_wallet_rounded),
            title: '${_labelFor(m.type)}${m.isDefault ? '  (Default)' : ''}',
            subtitle: expired ? '$detail  ·  Expired' : detail,
            disabled: expired,
            onTap: () => setState(() => _chooseSaved(m)),
          );
        }),
        tile(
          selected: _savedChoice == null,
          icon: Icons.add_card_rounded,
          title: 'Use another method',
          onTap: () => setState(() => _chooseSaved(null)),
        ),
      ],
    );
  }

  Widget _buildMethodSelector() {
    final methods = [
      {'method': PaymentMethod.jazzCash, 'label': 'JazzCash', 'icon': Icons.phone_android_rounded, 'color': AppColors.error},
      {'method': PaymentMethod.easyPaisa, 'label': 'Easypaisa', 'icon': Icons.account_balance_wallet_rounded, 'color': AppColors.success},
      {'method': PaymentMethod.bank, 'label': 'Bank Transfer', 'icon': Icons.account_balance_rounded, 'color': AppColors.info},
      {'method': PaymentMethod.card, 'label': 'Debit / Credit Card', 'icon': Icons.credit_card_rounded, 'color': AppColors.primary},
    ];

    // A fixed tile height, so the tiles do not grow tall on a wide screen.
    return GridView(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        mainAxisExtent: 52,
      ),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: methods.map((m) {
        final method = m['method'] as PaymentMethod;
        final selected = _selectedMethod == method;
        final color = m['color'] as Color;
        return GestureDetector(
          onTap: () => setState(() => _selectedMethod = method),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.12) : AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? color : AppColors.divider, width: selected ? 1.5 : 1),
            ),
            child: Row(
              children: [
                Icon(m['icon'] as IconData, color: selected ? color : AppColors.textMuted, size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text(m['label'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(color: selected ? color : AppColors.textSecondary, fontWeight: selected ? FontWeight.w600 : FontWeight.normal, fontSize: 11))),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildMethodFields() {
    switch (_selectedMethod) {
      case PaymentMethod.jazzCash:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('JazzCash Details', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            AppTextField(ctrl: _mobileCtrl, hint: 'JazzCash mobile number', icon: Icons.phone_android_rounded, keyboard: TextInputType.phone),
            const SizedBox(height: 8),
            _approveNote('JazzCash'),
          ],
        );
      case PaymentMethod.easyPaisa:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Easypaisa Details', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            AppTextField(ctrl: _mobileCtrl, hint: 'Easypaisa mobile number', icon: Icons.phone_android_rounded, keyboard: TextInputType.phone),
            const SizedBox(height: 8),
            _approveNote('Easypaisa'),
          ],
        );
      case PaymentMethod.bank:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bank Transfer Details', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            GlassCard(
              padding: const EdgeInsets.all(14),
              borderColor: AppColors.info.withValues(alpha: 0.3),
              child: Column(
                children: [
                  _bankRow('Bank', 'HBL Pakistan'),
                  _bankRow('Account Title', 'SewSmart Pvt Ltd'),
                  _bankRow('Account #', '1234-5678-9012-3456'),
                  _bankRow('IBAN', 'PK36HABB0000123456789012'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AppTextField(ctrl: _accountCtrl, hint: 'Your transaction reference / screenshot no.', icon: Icons.receipt_long_outlined),
          ],
        );
      case PaymentMethod.card:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Card Details', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            AppTextField(ctrl: _cardNameCtrl, hint: 'Cardholder name', icon: Icons.person_outline),
            const SizedBox(height: 12),
            AppTextField(ctrl: _cardNumCtrl, hint: 'Card number', icon: Icons.credit_card_rounded, keyboard: TextInputType.number, inputFormatters: [CardNumberFormatter()]),
            const SizedBox(height: 12),
            AppTextField(ctrl: _cardExpCtrl, hint: 'Expiry (MM/YY)', icon: Icons.calendar_today_outlined, keyboard: TextInputType.number, inputFormatters: [ExpiryFormatter()]),
            const SizedBox(height: 8),
            Text('The CVV is never asked for here. Your bank may ask you to confirm the payment.',
                style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
          ],
        );
    }
  }

  Widget _approveNote(String wallet) => Text(
        'You approve the payment in your $wallet app. Never share your PIN.',
        style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
      );

  Widget _bankRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
        Text(value, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w500, fontSize: 11)),
      ],
    ),
  );

  Widget _buildSuccessView() {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const SizedBox(height: 30),
            ScaleTransition(
              scale: _successScale,
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [AppColors.success, AppColors.teal]),
                  boxShadow: [BoxShadow(color: AppColors.success.withValues(alpha: 0.45), blurRadius: 30)],
                ),
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 54),
              ),
            ),
            const SizedBox(height: 28),
            Text('Payment Successful!', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 24, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text('Rs ${widget.amount.toInt()} paid successfully', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 30),
            GlassCard(
              padding: const EdgeInsets.all(18),
              borderColor: AppColors.success.withValues(alpha: 0.3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Receipt', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 14)),
                      Icon(Icons.receipt_long_rounded, color: AppColors.success, size: 18),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(color: AppColors.divider),
                  const SizedBox(height: 8),
                  _receiptRow('Order ID', widget.orderId),
                  if (_paymentResult != null) _receiptRow('Transaction ID', _paymentResult!.transactionId ?? 'N/A'),
                  _receiptRow('Amount', 'Rs ${widget.amount.toInt()}'),
                  _receiptRow('Method', _methodLabel()),
                  _receiptRow('Status', 'Completed'),
                  _receiptRow('Date', _formattedDate()),
                ],
              ),
            ),
            const SizedBox(height: 28),
            GradientButton(
              text: 'Back to Orders',
              // Open the Orders tab, where the paid order now shows.
              onTap: () => Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const MainNavigationCustomer(initialIndex: 2)),
                (route) => false,
              ),
              colors: [AppColors.success, Color(0xFF16A34A)],
            ),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Text('Go Back', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _receiptRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 12)),
        Text(value, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w500, fontSize: 12)),
      ],
    ),
  );

  String _methodLabel() {
    final label = _labelFor(_selectedMethod.name);
    final saved = _savedChoice;
    return saved != null ? '$label ${saved.detail}' : label;
  }

  String _formattedDate() => formatDateTime(_paymentResult?.createdAt ?? DateTime.now());
}
