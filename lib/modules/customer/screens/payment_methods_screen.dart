import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/input_formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../services/customer_service.dart';

class PaymentMethodsScreen extends StatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  // The customer's saved methods (GET /api/payment-methods), default first.
  List<_PayMethod> _methods = [];
  bool _loading = true;

  // The names this screen shows for the API's types.
  static const Map<String, String> _labels = {
    'jazzCash': 'JazzCash',
    'easyPaisa': 'Easypaisa',
    'bank': 'Bank Transfer',
    'card': 'Debit / Credit Card',
    'cashOnDelivery': 'Cash on Delivery',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await CustomerService().getPaymentMethods();
    if (!mounted) return;
    setState(() {
      _methods = saved.map(_fromApi).toList();
      _loading = false;
    });
  }

  _PayMethod _fromApi(SavedPaymentMethod m) {
    final label = _labels[m.type] ?? m.type;
    final look = _AddMethodSheet.lookFor(label);
    final expiry = m.expiry;
    return _PayMethod(
      id: m.id,
      apiType: m.type,
      type: label,
      accountName: m.accountName,
      expiry: expiry,
      detail: m.type == 'cashOnDelivery'
          ? 'Pay when received'
          : (expiry != null ? '${m.detail}  ·  Exp $expiry' : m.detail),
      icon: look.icon,
      color: look.color,
      isDefault: m.isDefault,
    );
  }

  void _show(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: GoogleFonts.poppins()),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // PUT /api/payment-methods/:id/default
  Future<void> _setDefault(int index) async {
    final method = _methods[index];
    final ok = await CustomerService().setDefaultPaymentMethod(method.id);
    if (!mounted) return;
    if (ok) {
      await _load();
      if (mounted) _show('${method.type} set as default', AppColors.success);
    } else {
      _show(CustomerService().lastError ?? 'Could not change the default', AppColors.error);
    }
  }

  void _removeMethod(int index) {
    if (_methods[index].isDefault && _methods.length > 1) {
      _show('Choose another default method before removing this one', AppColors.warning);
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove Method?',
            style: GoogleFonts.poppins(
                color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
        content: Text(
          'Remove "${_methods[index].type}" from your saved methods?',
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
              // DELETE /api/payment-methods/:id
              final ok = await CustomerService().removePaymentMethod(_methods[index].id);
              if (!mounted) return;
              if (ok) {
                await _load();
                if (mounted) _show('Payment method removed', AppColors.success);
              } else {
                _show(CustomerService().lastError ?? 'Could not remove the method', AppColors.error);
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

  void _openAddSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (ctx) => _AddMethodSheet(
        // POST /api/payment-methods with the full number. The server keeps
        // only the last four digits of a card.
        onSave: (label, number, name, expiry) async {
          final type = _labels.entries.firstWhere((e) => e.value == label).key;
          final saved = await CustomerService().addPaymentMethod(
            type: type,
            accountNumber: number,
            accountName: name,
            expiry: expiry,
          );
          if (!mounted) return null;
          if (saved == null) return CustomerService().lastError ?? 'Could not add $label';
          await _load();
          if (mounted) _show('$label added', AppColors.success);
          return null;
        },
      ),
    );
  }

  // PUT /api/payment-methods/:id. The type stays; a card's number may be left
  // blank to keep the saved one.
  void _openEditSheet(int index) {
    final method = _methods[index];
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (ctx) => _AddMethodSheet(
        editing: method,
        onSave: (label, number, name, expiry) async {
          final saved = await CustomerService().updatePaymentMethod(
            method.id,
            accountNumber: number,
            accountName: name,
            expiry: expiry,
          );
          if (!mounted) return null;
          if (saved == null) return CustomerService().lastError ?? 'Could not save the changes';
          await _load();
          if (mounted) _show('${method.type} updated', AppColors.success);
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.purpleOrb,
        orb2: AppColors.tealOrb,
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      _buildMethodsList(),
                      const SizedBox(height: 14),
                      _buildAddButton(),
                      const SizedBox(height: 24),
                      _buildAcceptedMethods(),
                      const SizedBox(height: 24),
                      _buildSecurityNote(),
                      const SizedBox(height: 30),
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

  // ── App Bar ──────────────────────────────────────────────────────────────────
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
          Icon(Icons.credit_card_rounded,
              color: AppColors.primaryLight, size: 22),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Payment Methods',
                style: GoogleFonts.poppins(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 17)),
            Text('Manage your payment options',
                style: GoogleFonts.poppins(
                    color: AppColors.textMuted, fontSize: 11)),
          ]),
        ],
      ),
    );
  }

  // ── Methods List ─────────────────────────────────────────────────────────────
  Widget _buildMethodsList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.account_balance_wallet_outlined,
              color: AppColors.textMuted, size: 14),
          const SizedBox(width: 6),
          Text('SAVED METHODS',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 10),
        if (_loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          ),
        ..._methods.asMap().entries.map((entry) {
          final i = entry.key;
          final m = entry.value;
          return GestureDetector(
            onTap: m.isDefault ? null : () => _setDefault(i),
            child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: m.isDefault
                    ? AppColors.primary.withValues(alpha: 0.5)
                    : AppColors.divider,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: m.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(m.icon, color: m.color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(child: Text(m.type,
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
                              color:
                                  AppColors.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('Default',
                                style: GoogleFonts.poppins(
                                    color: AppColors.primaryLight,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ]),
                      Text(m.detail,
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
                  tooltip: 'Options',
                  onSelected: (v) {
                    if (v == 'edit') _openEditSheet(i);
                    if (v == 'default') _setDefault(i);
                    if (v == 'remove') _removeMethod(i);
                  },
                  itemBuilder: (_) => [
                    if (m.apiType != 'cashOnDelivery')
                      PopupMenuItem(
                        value: 'edit',
                        child: Row(children: [
                          Icon(Icons.edit_outlined,
                              color: AppColors.textSecondary, size: 16),
                          const SizedBox(width: 8),
                          Text('Edit',
                              style: GoogleFonts.poppins(
                                  color: AppColors.textPrimary,
                                  fontSize: 13)),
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
                                  color: AppColors.textPrimary,
                                  fontSize: 13)),
                        ]),
                      ),
                    // The default can go only when it is the last method.
                    if (!m.isDefault || _methods.length == 1)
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
            ),
          );
        }),
      ],
    );
  }

  // ── Add Button ───────────────────────────────────────────────────────────────
  Widget _buildAddButton() {
    return GestureDetector(
      onTap: _openAddSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: [AppColors.primary, AppColors.primaryLight]),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_circle_rounded,
                color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text('Add Payment Method',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14)),
          ],
        ),
      ),
    );
  }

  // ── Accepted Methods ─────────────────────────────────────────────────────────
  Widget _buildAcceptedMethods() {
    final methods = [
      _AcceptedMethod('JazzCash', Icons.account_balance_wallet_rounded,
          AppColors.warning),
      _AcceptedMethod(
          'Easypaisa', Icons.mobile_friendly_rounded, AppColors.success),
      _AcceptedMethod(
          'Bank Transfer', Icons.account_balance_rounded, AppColors.info),
      _AcceptedMethod('Debit / Credit Card', Icons.credit_card_rounded, AppColors.primary),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.info_outline_rounded,
              color: AppColors.textMuted, size: 14),
          const SizedBox(width: 6),
          Text('ACCEPTED PAYMENTS',
              style: GoogleFonts.poppins(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8)),
        ]),
        const SizedBox(height: 12),
        Row(
          children: methods.asMap().entries.map((entry) {
            final i = entry.key;
            final m = entry.value;
            return Expanded(
              child: Container(
                margin: EdgeInsets.only(right: i < methods.length - 1 ? 8 : 0),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: m.color.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: m.color.withValues(alpha: 0.2)),
                ),
                child: Column(children: [
                  Icon(m.icon, color: m.color, size: 20),
                  const SizedBox(height: 4),
                  Text(m.name,
                      style: GoogleFonts.poppins(
                          color: AppColors.textSecondary,
                          fontSize: 9,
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

  // ── Security Note ────────────────────────────────────────────────────────────
  Widget _buildSecurityNote() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: AppColors.success.withValues(alpha: 0.2)),
      ),
      child: Row(children: [
        Icon(Icons.lock_outline_rounded,
            color: AppColors.success, size: 16),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Only the last four digits and the expiry of a card are saved. The CVV is never asked for or stored.',
            style: GoogleFonts.poppins(
                color: AppColors.textSecondary, fontSize: 11),
          ),
        ),
      ]),
    );
  }
}

// ── Add / Edit Method Bottom Sheet ───────────────────────────────────────────
class _AddMethodSheet extends StatefulWidget {
  // Saves the method; returns the reason when the API refuses, else null.
  final Future<String?> Function(String label, String number, String name, String? expiry) onSave;
  // The method being edited, or null to add a new one.
  final _PayMethod? editing;
  const _AddMethodSheet({required this.onSave, this.editing});

  // The icon and colour of a method type, by its label.
  static _AcceptedMethod lookFor(String label) => _AddMethodSheetState._looks
      .firstWhere((t) => t.name == label, orElse: () => _AddMethodSheetState._looks.first);

  @override
  State<_AddMethodSheet> createState() => _AddMethodSheetState();
}

class _AddMethodSheetState extends State<_AddMethodSheet> {
  late String _selectedType = widget.editing?.type ?? 'JazzCash';
  final _numberCtrl = TextEditingController();
  late final _nameCtrl = TextEditingController(text: widget.editing?.accountName ?? '');
  // Shown only for a card. Only the last four digits and the expiry are
  // stored, never the CVV (docs/API.md 3.7).
  late final _expiryCtrl = TextEditingController(text: widget.editing?.expiry ?? '');
  String? _error;
  bool _saving = false;

  bool get _editing => widget.editing != null;
  bool get _isCard => _selectedType == 'Debit / Credit Card';
  bool get _isWallet => _selectedType == 'JazzCash' || _selectedType == 'Easypaisa';

  @override
  void initState() {
    super.initState();
    // A wallet or bank number can be shown again; a card's cannot.
    final editing = widget.editing;
    if (editing != null && editing.apiType != 'card') {
      _numberCtrl.text = editing.detail;
    }
  }

  // The number field's label and icon change with the payment type.
  String get _numberHint {
    if (_isCard) return _editing ? 'New card number (leave blank to keep)' : 'Card number';
    if (_isWallet) return 'Wallet mobile number';
    return 'Account number / IBAN';
  }

  IconData get _numberIcon => _isCard ? Icons.credit_card_rounded : (_isWallet ? Icons.phone_iphone_rounded : Icons.tag_rounded);
  String get _nameHint => _isCard ? 'Cardholder name' : 'Account holder name';

  // Returns what to fix before the method can be saved, or null.
  String? _check() {
    final number = _numberCtrl.text.trim();
    if (_isWallet && !Validators.isMobile(number)) return 'Enter the wallet mobile number, e.g. 0300-1234567';
    if (_selectedType == 'Bank Transfer' && Validators.digitsOnly(number).length < 8) return 'Enter the full account number or IBAN';
    if (_isCard) {
      final digits = Validators.digitsOnly(number).length;
      final keepCard = _editing && digits == 0;
      if (!keepCard && (digits < 13 || digits > 19)) return 'Enter the card number (13 to 19 digits)';
      final expiryProblem = Validators.expiryProblem(_expiryCtrl.text.trim());
      if (expiryProblem != null) return expiryProblem;
    }
    if (_nameCtrl.text.trim().isEmpty) return _isCard ? 'Enter the cardholder name' : 'Enter the account holder name';
    return null;
  }

  Future<void> _save() async {
    final problem = _check();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() { _saving = true; _error = null; });
    final number = _isCard ? Validators.digitsOnly(_numberCtrl.text) : _numberCtrl.text.trim();
    final refused = await widget.onSave(
      _selectedType,
      number,
      _nameCtrl.text.trim(),
      _isCard ? _expiryCtrl.text.trim() : null,
    );
    if (!mounted) return;
    if (refused != null) {
      setState(() { _saving = false; _error = refused; });
      return;
    }
    Navigator.pop(context);
  }

  // Every type the app knows, for the icons of saved methods.
  static List<_AcceptedMethod> get _looks => [
    ..._types,
    _AcceptedMethod('Cash on Delivery', Icons.payments_rounded, AppColors.teal),
  ];

  // The types that can be added. Cash on delivery cannot be paid with yet
  // (decision 8), so it is not offered.
  static List<_AcceptedMethod> get _types => [
    _AcceptedMethod('JazzCash', Icons.account_balance_wallet_rounded,
        AppColors.warning),
    _AcceptedMethod(
        'Easypaisa', Icons.mobile_friendly_rounded, AppColors.success),
    _AcceptedMethod(
        'Bank Transfer', Icons.account_balance_rounded, AppColors.info),
    _AcceptedMethod(
        'Debit / Credit Card', Icons.credit_card_rounded, AppColors.primary),
  ];

  @override
  void dispose() {
    _numberCtrl.dispose();
    _nameCtrl.dispose();
    _expiryCtrl.dispose();
    super.dispose();
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final types = _editing ? _types.where((t) => t.name == _selectedType).toList() : _types;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(children: [
              Container(
                width: 4,
                height: 24,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [AppColors.primary, AppColors.teal]),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Text(_editing ? 'Edit Payment Method' : 'Add Payment Method',
                  style: GoogleFonts.poppins(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 17)),
            ]),
            const SizedBox(height: 20),
            Text('PAYMENT TYPE',
                style: GoogleFonts.poppins(
                    color: AppColors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: types
                  .map((t) => GestureDetector(
                        onTap: _editing
                            ? null
                            : () => setState(() {
                                  _selectedType = t.name;
                                  _numberCtrl.clear();
                                  _expiryCtrl.clear();
                                  _error = null;
                                }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: _selectedType == t.name
                                ? t.color.withValues(alpha: 0.18)
                                : AppColors.card,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _selectedType == t.name
                                  ? t.color
                                  : AppColors.divider,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(t.icon, color: t.color, size: 14),
                              const SizedBox(width: 6),
                              Text(t.name,
                                  style: GoogleFonts.poppins(
                                      color: _selectedType == t.name
                                          ? t.color
                                          : AppColors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: _selectedType == t.name
                                          ? FontWeight.w600
                                          : FontWeight.normal)),
                            ],
                          ),
                        ),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 18),
            AppTextField(
              hint: _numberHint,
              label: _numberHint,
              icon: _numberIcon,
              ctrl: _numberCtrl,
              keyboard: _isWallet ? TextInputType.phone : TextInputType.number,
              inputFormatters: _isCard ? [CardNumberFormatter()] : null,
              onChanged: _clearError,
            ),
            if (_isCard) ...[
              const SizedBox(height: 10),
              AppTextField(
                hint: 'Expiry (MM/YY)',
                label: 'Expiry (MM/YY)',
                icon: Icons.calendar_month_rounded,
                ctrl: _expiryCtrl,
                keyboard: TextInputType.number,
                inputFormatters: [ExpiryFormatter()],
                onChanged: _clearError,
              ),
            ],
            const SizedBox(height: 10),
            AppTextField(
              hint: _nameHint,
              label: _nameHint,
              icon: Icons.person_rounded,
              ctrl: _nameCtrl,
              onChanged: _clearError,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12)),
            ],
            const SizedBox(height: 22),
            GradientButton(
              text: _editing ? 'Save Changes' : 'Add Payment Method',
              loading: _saving,
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Data models ────────────────────────────────────────────────────────────────

class _PayMethod {
  final String id;
  // The API's type (jazzCash, card...) and the label shown for it.
  final String apiType;
  final String type;
  final String accountName;
  final String? expiry;
  final String detail;
  final IconData icon;
  final Color color;
  final bool isDefault;

  const _PayMethod({
    required this.id,
    required this.apiType,
    required this.type,
    this.accountName = '',
    this.expiry,
    required this.detail,
    required this.icon,
    required this.color,
    required this.isDefault,
  });

  _PayMethod copyWith({bool? isDefault}) => _PayMethod(
        id: id,
        apiType: apiType,
        type: type,
        accountName: accountName,
        expiry: expiry,
        detail: detail,
        icon: icon,
        color: color,
        isDefault: isDefault ?? this.isDefault,
      );
}

class _AcceptedMethod {
  final String name;
  final IconData icon;
  final Color color;
  const _AcceptedMethod(this.name, this.icon, this.color);
}
