// ─── Global Search ────────────────────────────────────────────────────────────
// The search icon of the top bar. Looks through customers, tailors and orders
// at once. A result opens its screen with the text already in that screen's
// search box, so the row is the one left in the list.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/models/admin_models.dart';
import '../core/services/admin_service.dart';
import '../core/theme/admin_theme.dart';
import '../core/utils/formatting.dart';
import '../core/widgets/admin_widgets.dart';
import 'admin_nav.dart';

class GlobalSearchDialog extends StatefulWidget {
  const GlobalSearchDialog({super.key});

  @override
  State<GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<GlobalSearchDialog> {
  static const _perGroup = 5;

  final _service = AdminService();
  final _controller = TextEditingController();
  List<AdminUser> _customers = [];
  List<AdminTailor> _tailors = [];
  List<AdminOrder> _orders = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // The three lists load together when the dialog opens.
  Future<void> _load() async {
    final customersFuture = _service.getUsers();
    final tailorsFuture = _service.getTailors();
    final ordersFuture = _service.getAllOrders();
    final customers = await customersFuture;
    final tailors = await tailorsFuture;
    final orders = await ordersFuture;
    if (mounted) {
      setState(() {
        _customers = customers;
        _tailors = tailors;
        _orders = orders;
        _loading = false;
      });
    }
  }

  bool _matches(List<String> fields) {
    final query = _query.toLowerCase();
    return fields.any((field) => field.toLowerCase().contains(query));
  }

  void _open(AdminSection section, String search) {
    Navigator.pop(context);
    AdminNav.open(section, search: search);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.search_rounded, color: AdminColors.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      onChanged: (value) => setState(() => _query = value.trim()),
                      style: GoogleFonts.poppins(fontSize: 14, color: AdminColors.text),
                      decoration: InputDecoration(
                        hintText: 'Search customers, tailors and orders...',
                        hintStyle: GoogleFonts.poppins(fontSize: 14, color: AdminColors.textSecondary),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AdminColors.border),
            Flexible(child: _results()),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_query.length < 2) {
      return _hint('Type at least two letters: a name, email, phone, city or order ID.');
    }

    final customers = _customers
        .where((u) => _matches([u.name, u.email, u.phone, u.city]))
        .take(_perGroup)
        .toList();
    final tailors = _tailors
        .where((t) => _matches([t.name, t.email, t.phone, t.city, t.category]))
        .take(_perGroup)
        .toList();
    final orders = _orders
        .where((o) => _matches([o.id, o.customerName, o.tailorName, o.garment]))
        .take(_perGroup)
        .toList();

    if (customers.isEmpty && tailors.isEmpty && orders.isEmpty) {
      return _hint('Nothing matches "$_query".');
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (customers.isNotEmpty) ...[
          _groupTitle('Customers'),
          for (final u in customers)
            _result(
              leading: AdminAvatar(name: u.name, size: 34, color: AdminColors.customerColor),
              title: u.name,
              subtitle: [u.email, u.city].where((part) => part.isNotEmpty).join(' • '),
              trailing: statusBadge(u.status),
              // The email is unique, so the Customers list keeps only this row.
              onTap: () => _open(AdminSection.customers, u.email.isNotEmpty ? u.email : u.name),
            ),
        ],
        if (tailors.isNotEmpty) ...[
          _groupTitle('Tailors'),
          for (final t in tailors)
            _result(
              leading: AdminAvatar(name: t.name, size: 34, color: AdminColors.tailorColor),
              title: t.name,
              subtitle: [t.city, t.category].where((part) => part.isNotEmpty).join(' • '),
              trailing: statusBadge(t.status),
              onTap: () => _open(AdminSection.tailors, t.name),
            ),
        ],
        if (orders.isNotEmpty) ...[
          _groupTitle('Orders'),
          for (final o in orders)
            _result(
              leading: const CircleAvatar(
                radius: 17,
                backgroundColor: Color(0x1A3B82F6),
                child: Icon(Icons.receipt_long_rounded, size: 18, color: AdminColors.info),
              ),
              title: '${o.id}  ·  ${o.garment}',
              subtitle: '${o.customerName} → ${o.tailorName}  •  ${fullRs(o.amount)}',
              trailing: statusBadge(o.status),
              onTap: () => _open(AdminSection.orders, o.id),
            ),
        ],
      ],
    );
  }

  Widget _hint(String text) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
      ),
    );
  }

  Widget _groupTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: AdminColors.textSecondary,
        ),
      ),
    );
  }

  Widget _result({
    required Widget leading,
    required String title,
    required String subtitle,
    required Widget trailing,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: leading,
      title: Text(title, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
      subtitle: Text(
        subtitle,
        style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
    );
  }
}
