import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';

// Coupons: the discount codes customers type when they place an order
// (docs/API.md 4.14). The admin makes them, turns them off and on, and
// deletes them. Orders keep the code they used.
class CouponsScreen extends StatefulWidget {
  const CouponsScreen({super.key});

  @override
  State<CouponsScreen> createState() => _CouponsScreenState();
}

class _CouponsScreenState extends State<CouponsScreen> {
  final _service = AdminService();
  List<AdminCoupon> _coupons = [];
  bool _loading = true;
  String _filter = 'All';
  final Set<String> _busy = {};

  static const _filters = ['All', 'Active', 'Inactive', 'Expired'];
  static const _flex = [1.6, 1.2, 2.2, 1.4, 1.5, 0.9, 1.3, 1.6];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final coupons = await _service.getCoupons();
    if (mounted) {
      setState(() {
        _coupons = coupons;
        _loading = false;
      });
    }
  }

  List<AdminCoupon> get _shown => _filter == 'All' ? _coupons : _coupons.where((c) => c.status == _filter).toList();

  int _count(String status) => status == 'All' ? _coupons.length : _coupons.where((c) => c.status == status).length;

  void _showMessage(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: color),
    );
  }

  Future<void> _create() async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => const _NewCouponDialog(),
    );
    if (created == null || !mounted) return;
    _showMessage('Coupon $created is ready. Customers can use it now.', AdminColors.success);
    _load();
  }

  Future<void> _setActive(AdminCoupon coupon, bool active) async {
    setState(() => _busy.add(coupon.code));
    final ok = await _service.setCouponActive(coupon.code, active);
    if (!mounted) return;
    setState(() => _busy.remove(coupon.code));
    if (ok) _showMessage('${coupon.code} is ${active ? 'on' : 'off'}.', active ? AdminColors.success : AdminColors.warning);
    _load();
  }

  void _confirmDelete(AdminCoupon coupon) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Delete ${coupon.code}?', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Text(
          'Customers can no longer use this code. Orders that already used it keep their discount. '
          'To stop it for a while, turn it off instead.',
          style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await _service.deleteCoupon(coupon.code);
              if (!mounted) return;
              if (ok) _showMessage('${coupon.code} deleted.', AdminColors.error);
              _load();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Delete', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  // The last day a code works. expires_at is the end of that day, which
  // belongs to the next one, so the label steps back a moment.
  String _lastDay(DateTime? expiresAt) =>
      expiresAt == null ? 'Never' : dayLabel(expiresAt.subtract(const Duration(milliseconds: 1)));

  @override
  Widget build(BuildContext context) {
    final active = _coupons.where((c) => c.status == 'Active').length;
    final used = _coupons.fold<int>(0, (total, c) => total + c.timesUsed);
    final rows = _shown;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Coupons',
            subtitle: 'Discount codes customers type when they place an order',
            badge: AdminBadge(label: '${_coupons.length}', color: AdminColors.orange),
            action: AdminButton(
              label: 'New Coupon',
              icon: Icons.add_rounded,
              isSmall: true,
              onPressed: _create,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.local_offer_rounded,
                  iconColor: AdminColors.orange,
                  value: countLabel(active),
                  label: 'Active Coupons',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: StatCard(
                  icon: Icons.shopping_bag_rounded,
                  iconColor: AdminColors.primary,
                  value: countLabel(used),
                  label: 'Orders With a Coupon',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: StatCard(
                  icon: Icons.timer_off_rounded,
                  iconColor: AdminColors.textSecondary,
                  value: countLabel(_coupons.length - active),
                  label: 'Off or Expired',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              for (final filter in _filters) ...[
                ChoiceChip(
                  label: Text('$filter (${_count(filter)})', style: GoogleFonts.poppins(fontSize: 12)),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 16),
          AdminCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                TableHeader(
                  columns: const ['CODE', 'DISCOUNT', 'FOR', 'MIN. ORDER', 'LAST DAY', 'USED', 'STATUS', 'ON / DELETE'],
                  flexValues: _flex,
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: EmptyState(
                      icon: Icons.local_offer_outlined,
                      message: _coupons.isEmpty ? 'No coupons yet' : 'No coupons here',
                      subMessage: _coupons.isEmpty ? 'Make one with New Coupon.' : null,
                    ),
                  )
                else
                  ...rows.map(
                    (c) => Column(
                      children: [
                        AdminRow(
                          cells: [
                            SelectableText(c.code,
                                style: GoogleFonts.poppins(
                                    fontSize: 12, fontWeight: FontWeight.w700, color: AdminColors.primary)),
                            Text('${c.percent}% off',
                                style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                            Text(c.tailorName ?? 'All tailors',
                                style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: c.tailorName == null ? AdminColors.textSecondary : AdminColors.text),
                                overflow: TextOverflow.ellipsis),
                            Text(c.minAmount > 0 ? fullRs(c.minAmount) : 'Any amount',
                                style: GoogleFonts.poppins(fontSize: 12)),
                            Text(_lastDay(c.expiresAt),
                                style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                            Text(countLabel(c.timesUsed), style: GoogleFonts.poppins(fontSize: 12)),
                            statusBadge(c.status),
                            Row(
                              children: [
                                Tooltip(
                                  message: c.active ? 'Turn off' : 'Turn on',
                                  child: Switch(
                                    value: c.active,
                                    onChanged: _busy.contains(c.code) ? null : (value) => _setActive(c, value),
                                    activeThumbColor: AdminColors.success,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AdminColors.error),
                                  onPressed: () => _confirmDelete(c),
                                ),
                              ],
                            ),
                          ],
                          flexValues: _flex,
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

// New Coupon. Closes with the new code once the server has made it.
class _NewCouponDialog extends StatefulWidget {
  const _NewCouponDialog();

  @override
  State<_NewCouponDialog> createState() => _NewCouponDialogState();
}

class _NewCouponDialogState extends State<_NewCouponDialog> {
  final _service = AdminService();
  final _codeCtrl = TextEditingController();
  final _percentCtrl = TextEditingController(text: '10');
  final _minCtrl = TextEditingController();
  List<AdminTailor> _tailors = [];
  String? _tailorId;
  DateTime? _lastDay;
  bool _busy = false;
  String? _error;

  static final _codePattern = RegExp(r'^[A-Za-z0-9]{3,20}$');

  @override
  void initState() {
    super.initState();
    _loadTailors();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _percentCtrl.dispose();
    _minCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTailors() async {
    final tailors = await _service.getTailors(status: 'Active');
    if (mounted) setState(() => _tailors = tailors);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _lastDay ?? today.add(const Duration(days: 30)),
      firstDate: today,
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: 'Last day the code works',
    );
    if (picked != null && mounted) setState(() => _lastDay = picked);
  }

  Future<void> _save() async {
    if (_busy) return;
    final code = _codeCtrl.text.trim().toUpperCase();
    final percent = int.tryParse(_percentCtrl.text.trim());
    final minText = _minCtrl.text.trim().replaceAll(',', '');
    final minAmount = minText.isEmpty ? 0 : int.tryParse(minText);
    String? problem;
    if (!_codePattern.hasMatch(code)) {
      problem = 'The code needs 3 to 20 letters or digits, without spaces.';
    } else if (percent == null || percent < 1 || percent > 90) {
      problem = 'The discount is a whole number from 1 to 90.';
    } else if (minAmount == null || minAmount < 0) {
      problem = 'The smallest order is a whole number of rupees, or empty for any amount.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await _service.createCoupon(
      code: code,
      percent: percent!,
      tailorId: _tailorId,
      minAmount: minAmount!,
      expiresOn: _lastDay,
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, code);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text('New Coupon', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: AdminTextField(
                      label: 'Code',
                      hint: 'EID25',
                      controller: _codeCtrl,
                      prefixIcon: Icons.local_offer_outlined,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: AdminTextField(
                      label: 'Discount %',
                      hint: '10',
                      controller: _percentCtrl,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text('For',
                  style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500, color: AdminColors.text)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AdminColors.border),
                ),
                child: DropdownButton<String?>(
                  value: _tailorId,
                  isExpanded: true,
                  underline: const SizedBox(),
                  style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.text),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('All tailors')),
                    for (final t in _tailors)
                      DropdownMenuItem<String?>(value: t.id, child: Text('${t.name} (${t.city})')),
                  ],
                  onChanged: (value) => setState(() => _tailorId = value),
                ),
              ),
              const SizedBox(height: 14),
              AdminTextField(
                label: 'Smallest order (Rs), optional',
                hint: 'Any amount',
                controller: _minCtrl,
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 14),
              Text('Last day',
                  style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500, color: AdminColors.text)),
              const SizedBox(height: 6),
              Row(
                children: [
                  OutlineAdminButton(
                    label: _lastDay == null ? 'No end date' : dayLabel(_lastDay),
                    icon: Icons.event_rounded,
                    isSmall: true,
                    onPressed: _pickDay,
                  ),
                  if (_lastDay != null)
                    TextButton(
                      onPressed: () => setState(() => _lastDay = null),
                      child: Text('Clear', style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
        ),
        AdminButton(label: 'Create Coupon', icon: Icons.check_rounded, isLoading: _busy, onPressed: _save),
      ],
    );
  }
}
