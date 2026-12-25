import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/upload_picker.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/utils/validators.dart';
import '../services/customer_service.dart';
import 'payment_screen.dart';

class PlaceOrderScreen extends StatefulWidget {
  final TailorModel tailor;
  // A garment to select when the screen opens, such as the one a tailor
  // pinned in a live stream.
  final String? initialGarment;
  const PlaceOrderScreen({super.key, required this.tailor, this.initialGarment});

  @override
  State<PlaceOrderScreen> createState() => _PlaceOrderScreenState();
}

class _PlaceOrderScreenState extends State<PlaceOrderScreen> {
  int _currentStep = 1;
  GarmentPricing? _selectedGarment;
  // The tailor's own price list (decision 9). The server prices the order
  // from it.
  List<GarmentPricing> _garments = const [];
  bool _loadingGarments = true;

  // Step 2 – measurements
  final _chestCtrl = TextEditingController();
  final _waistCtrl = TextEditingController();
  final _hipCtrl = TextEditingController();
  final _lengthCtrl = TextEditingController();
  final _shoulderCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  // A picture or sketch of the design, sent with the order (optional).
  UploadFile? _designRef;
  bool get _hasDesignRef => _designRef != null;

  // Step 3 – summary
  final _couponCtrl = TextEditingController();
  bool _couponApplied = false;
  // Kept as a share of the price, so the discount follows the garment when the
  // customer goes back and picks another one after applying the coupon.
  double _discountRate = 0;

  bool _loading = false;
  String? _errorMsg;

  double get _discount => (_selectedGarment?.price ?? 0) * _discountRate;
  double get _total => (_selectedGarment?.price ?? 0) - _discount;

  @override
  void initState() {
    super.initState();
    _loadGarments();
    _prefillMeasurements();
  }

  // The measurements saved in Smart Measure fill the boxes the customer has
  // not typed in, in inches. Length is not part of the saved set.
  // Whether the boxes were filled from the customer's saved measurements.
  bool _prefilled = false;

  Future<void> _prefillMeasurements() async {
    final saved = await CustomerService().getMeasurements();
    if (saved == null || !mounted) return;
    String inches(double value) {
      final v = saved.unit == 'cm' ? value / 2.54 : value;
      final r = (v * 10).round() / 10;
      return r == r.roundToDouble() ? r.toInt().toString() : r.toStringAsFixed(1);
    }
    setState(() {
      _prefilled = true;
      if (_chestCtrl.text.isEmpty) _chestCtrl.text = inches(saved.chest);
      if (_waistCtrl.text.isEmpty) _waistCtrl.text = inches(saved.waist);
      if (_hipCtrl.text.isEmpty) _hipCtrl.text = inches(saved.hips);
      if (_shoulderCtrl.text.isEmpty) _shoulderCtrl.text = inches(saved.shoulder);
    });
  }

  Future<void> _loadGarments() async {
    final garments = await CustomerService().getTailorGarments(widget.tailor.id);
    if (!mounted) return;
    setState(() {
      _garments = garments;
      _loadingGarments = false;
      // The garment the customer came for, or the only one the tailor makes.
      _selectedGarment = garments.where((g) => g.garment == widget.initialGarment).firstOrNull ??
          (garments.length == 1 ? garments.first : null);
      if (garments.isEmpty) {
        _errorMsg = CustomerService().lastError ?? '${widget.tailor.name} has no price list yet';
      }
    });
  }

  @override
  void dispose() {
    _chestCtrl.dispose();
    _waistCtrl.dispose();
    _hipCtrl.dispose();
    _lengthCtrl.dispose();
    _shoulderCtrl.dispose();
    _notesCtrl.dispose();
    _couponCtrl.dispose();
    super.dispose();
  }

  void _next() {
    setState(() => _errorMsg = null);
    if (_currentStep == 1) {
      if (_selectedGarment == null) {
        setState(() => _errorMsg = 'Please select a garment type');
        return;
      }
      setState(() => _currentStep = 2);
    } else if (_currentStep == 2) {
      final fields = [_chestCtrl, _waistCtrl, _hipCtrl, _lengthCtrl, _shoulderCtrl];
      if (fields.any((c) => c.text.trim().isEmpty)) {
        setState(() => _errorMsg = 'Please fill in all measurements');
        return;
      }
      if (fields.any((c) => Validators.positiveNumber(c.text) == null)) {
        setState(() => _errorMsg = 'Enter each measurement as a number of inches, e.g. 36');
        return;
      }
      // Body measurements in inches fall between 5 and 100.
      const names = ['Chest', 'Waist', 'Hip', 'Length', 'Shoulder'];
      for (var i = 0; i < fields.length; i++) {
        final value = Validators.positiveNumber(fields[i].text)!;
        if (value < 5 || value > 100) {
          setState(() => _errorMsg = '${names[i]} must be between 5 and 100 inches');
          return;
        }
      }
      setState(() => _currentStep = 3);
    }
  }

  // POST /api/coupons/validate. The server checks the code again when the
  // order is placed.
  Future<void> _applyCoupon() async {
    final code = _couponCtrl.text.trim();
    final garment = _selectedGarment;
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Enter a coupon code', style: GoogleFonts.poppins(fontSize: 12)), backgroundColor: AppColors.warning),
      );
      return;
    }
    if (garment == null) return;
    final result = await CustomerService().validateCoupon(
      code: code, amount: garment.price, tailorId: widget.tailor.id,
    );
    if (!mounted) return;
    setState(() {
      _couponApplied = result.valid;
      _discountRate = result.valid ? result.discountPercent / 100 : 0;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: result.valid ? AppColors.success : AppColors.error,
      ),
    );
  }

  // Picks the design picture, or removes the one picked.
  Future<void> _pickDesignRef() async {
    if (_designRef != null) {
      setState(() => _designRef = null);
      return;
    }
    try {
      final file = await UploadPicker.pickPicture();
      if (file == null || !mounted) return;
      setState(() => _designRef = file);
    } on UploadProblem catch (problem) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(problem.message, style: GoogleFonts.poppins()),
        backgroundColor: AppColors.error,
      ));
    }
  }

  Future<void> _proceedToPayment() async {
    final user = AuthService().currentUser;
    if (user == null) return;
    setState(() { _loading = true; _errorMsg = null; });
    final order = await CustomerService().placeOrder(
      customerId: user.id,
      tailorId: widget.tailor.id,
      garmentType: _selectedGarment!.garment,
      amount: _total,
      measurements: 'C:${_chestCtrl.text.trim()} W:${_waistCtrl.text.trim()} H:${_hipCtrl.text.trim()} '
          'L:${_lengthCtrl.text.trim()} S:${_shoulderCtrl.text.trim()}',
      designRef: _designRef,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      couponCode: _couponApplied ? _couponCtrl.text.trim() : null,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (order != null) {
      // The new order shows on the Orders tab and in the chat list.
      AppRefresh.ordersChanged();
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => PaymentScreen(amount: order.amount, orderId: order.id, tailorId: widget.tailor.id)),
      );
    } else {
      setState(() => _errorMsg = CustomerService().lastError ?? 'Failed to place order. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        child: SafeArea(
          child: Column(
            children: [
              SewAppBar(title: 'Place Order', subtitle: widget.tailor.name),
              _buildProgressBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_currentStep == 1) _buildStep1(),
                      if (_currentStep == 2) _buildStep2(),
                      if (_currentStep == 3) _buildStep3(),
                      if (_errorMsg != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline, color: AppColors.error, size: 16),
                              const SizedBox(width: 8),
                              Expanded(child: Text(_errorMsg!, style: GoogleFonts.poppins(color: AppColors.error, fontSize: 12))),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (_currentStep < 3)
                        GradientButton(text: 'Continue', onTap: _next)
                      else
                        GradientButton(text: 'Proceed to Payment', onTap: _proceedToPayment, loading: _loading),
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

  Widget _buildProgressBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(
        children: List.generate(3, (i) {
          final step = i + 1;
          final isActive = step == _currentStep;
          final isDone = step < _currentStep;
          return Expanded(
            child: Row(
              children: [
                GestureDetector(
                  onTap: isDone ? () => setState(() => _currentStep = step) : null,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: isActive || isDone
                          ? LinearGradient(colors: [AppColors.primary, AppColors.primaryLight])
                          : null,
                      color: isActive || isDone ? null : AppColors.card,
                      border: Border.all(color: isActive || isDone ? AppColors.primary : AppColors.divider, width: 1.5),
                    ),
                    child: Center(
                      child: isDone
                          ? const Icon(Icons.check_rounded, color: Colors.white, size: 14)
                          : Text('$step', style: GoogleFonts.poppins(color: isActive ? Colors.white : AppColors.textMuted, fontWeight: FontWeight.w600, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(const ['Garment', 'Measurements', 'Review'][i],
                      style: GoogleFonts.poppins(
                          color: isActive || isDone ? AppColors.primaryLight : AppColors.textMuted,
                          fontSize: 10,
                          fontWeight: isActive ? FontWeight.w600 : FontWeight.normal)),
                  ]),
                ),
                if (i < 2) Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 16), child: Container(height: 2, color: isDone ? AppColors.primary : AppColors.divider))),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Select Garment', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(height: 4),
        Text('Choose the garment type to stitch', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 16),
        if (_loadingGarments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          ),
        ..._garments.map((g) {
          final selected = _selectedGarment?.garment == g.garment;
          return GestureDetector(
            onTap: () => setState(() {
              _selectedGarment = g;
              _errorMsg = null; // the "select a garment" message is answered
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: selected ? AppColors.primary.withValues(alpha: 0.12) : AppColors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selected ? AppColors.primary : AppColors.divider, width: selected ? 1.5 : 1),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: selected ? AppColors.primary.withValues(alpha: 0.2) : AppColors.cardAlt,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.checkroom_outlined, color: selected ? AppColors.primaryLight : AppColors.textMuted, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.garment, style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                        Row(
                          children: [
                            Icon(Icons.schedule_outlined, color: AppColors.textMuted, size: 12),
                            const SizedBox(width: 4),
                            Text(g.estimatedTime, style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Rs ${g.price.toInt()}', style: GoogleFonts.poppins(color: selected ? AppColors.primaryLight : AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 14)),
                      if (selected) Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 18),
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

  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Measurements', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(height: 4),
        Text(_prefilled ? 'In inches, filled in from your saved measurements. Add the length.' : 'Enter your measurements in inches', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: _measureField(_chestCtrl, 'Chest', Icons.straighten_rounded)),
            const SizedBox(width: 12),
            Expanded(child: _measureField(_waistCtrl, 'Waist', Icons.straighten_rounded)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _measureField(_hipCtrl, 'Hip', Icons.straighten_rounded)),
            const SizedBox(width: 12),
            Expanded(child: _measureField(_lengthCtrl, 'Length', Icons.height_rounded)),
          ],
        ),
        const SizedBox(height: 12),
        _measureField(_shoulderCtrl, 'Shoulder', Icons.straighten_rounded),
        const SizedBox(height: 16),
        AppTextField(ctrl: _notesCtrl, hint: 'Fabric notes (optional)', icon: Icons.notes_rounded, maxLines: 3),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: _pickDesignRef,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _hasDesignRef ? AppColors.primary.withValues(alpha: 0.1) : AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _hasDesignRef ? AppColors.primary : AppColors.divider),
            ),
            child: Row(
              children: [
                Icon(
                  _hasDesignRef ? Icons.add_photo_alternate_rounded : Icons.add_photo_alternate_outlined,
                  color: _hasDesignRef ? AppColors.primaryLight : AppColors.textMuted,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Upload Design Reference', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.w500, fontSize: 13)),
                      Text(
                        _designRef == null
                            ? 'A JPG, PNG or WebP picture or sketch of your design, up to 5 MB (optional)'
                            : '${_designRef!.name}. Tap to remove.',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                if (_designRef case final picture?)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      picture.bytes,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 20),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _measureField(TextEditingController ctrl, String label, IconData icon) {
    return AppTextField(
      ctrl: ctrl, hint: label, label: label, icon: icon,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) {
        if (_errorMsg != null) setState(() => _errorMsg = null);
      },
    );
  }

  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Order Summary', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _summaryRow('Tailor', widget.tailor.name),
              _summaryRow('Garment', _selectedGarment!.garment),
              _summaryRow('Est. Time', _selectedGarment!.estimatedTime),
              _summaryRow('Chest', '${_chestCtrl.text}"'),
              _summaryRow('Waist', '${_waistCtrl.text}"'),
              _summaryRow('Hip', '${_hipCtrl.text}"'),
              _summaryRow('Length', '${_lengthCtrl.text}"'),
              _summaryRow('Shoulder', '${_shoulderCtrl.text}"'),
              if (_notesCtrl.text.isNotEmpty) _summaryRow('Notes', _notesCtrl.text),
              if (_hasDesignRef) _summaryRow('Design Ref', 'Attached'),
              Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(color: AppColors.divider)),
              _summaryRow('Subtotal', 'Rs ${_selectedGarment!.price.toInt()}'),
              if (_couponApplied) _summaryRow('Discount', '- Rs ${_discount.toInt()}', color: AppColors.success),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Total', style: GoogleFonts.poppins(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
                  Text('Rs ${_total.toInt()}', style: GoogleFonts.poppins(color: AppColors.primaryLight, fontWeight: FontWeight.bold, fontSize: 18)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Have a coupon?', style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AppTextField(ctrl: _couponCtrl, hint: 'Coupon code (try EID20)', icon: Icons.local_offer_outlined),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: _applyCoupon,
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [AppColors.primary, AppColors.primaryLight]),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(child: Text('Apply', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13))),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 12)),
          Text(value, style: GoogleFonts.poppins(color: color ?? AppColors.textPrimary, fontWeight: FontWeight.w500, fontSize: 12)),
        ],
      ),
    );
  }
}
