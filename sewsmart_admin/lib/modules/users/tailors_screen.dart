import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';
import '../../navigation/admin_nav.dart';

class TailorsScreen extends StatefulWidget {
  // Text for the search box, such as a shop name from the top bar search.
  final String initialSearch;

  const TailorsScreen({super.key, this.initialSearch = ''});

  @override
  State<TailorsScreen> createState() => _TailorsScreenState();
}

class _TailorsScreenState extends State<TailorsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _service = AdminService();
  List<AdminTailor> _tailors = [];
  List<AdminTailor> _filtered = [];
  List<PendingVerification> _pending = [];
  bool _loading = true;
  String _search = '';
  String _statusFilter = 'All';
  late final TextEditingController _searchCtrl = TextEditingController(text: widget.initialSearch);

  @override
  void initState() {
    super.initState();
    _search = widget.initialSearch;
    _tabController = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final tailors = await _service.getTailors();
    final pending = await _service.getPendingVerifications();
    if (mounted) {
      setState(() {
        _tailors = tailors;
        _pending = pending.where((v) => v.role == 'tailor').toList();
        _loading = false;
      });
      _applyFilters();
    }
  }

  void _showTailor(AdminTailor tailor) {
    showDialog(context: context, builder: (_) => _TailorDetailDialog(tailor: tailor));
  }

  void _applyFilters() {
    setState(() {
      _filtered = _tailors.where((t) {
        final matchSearch = _search.isEmpty ||
            t.name.toLowerCase().contains(_search.toLowerCase()) ||
            t.city.toLowerCase().contains(_search.toLowerCase()) ||
            t.category.toLowerCase().contains(_search.toLowerCase());
        final matchStatus = _statusFilter == 'All' || t.status == _statusFilter;
        return matchSearch && matchStatus;
      }).toList();
    });
  }

  Future<void> _approvePending(String id) async {
    final ok = await _service.approveVerification(id);
    _load();
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tailor account activated!', style: GoogleFonts.poppins()),
          backgroundColor: AdminColors.success,
        ),
      );
    }
  }

  void _showRejectDialog(String id) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Reject Application',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Please provide a reason for rejection:',
                style: GoogleFonts.poppins(
                    fontSize: 13, color: AdminColors.textSecondary)),
            const SizedBox(height: 12),
            AdminTextField(
              hint: 'Enter reason...',
              controller: ctrl,
              maxLines: 3,
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: GoogleFonts.poppins(color: AdminColors.textSecondary))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final ok = await _service.rejectVerification(id, ctrl.text);
              _load();
              if (ok && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Application rejected.', style: GoogleFonts.poppins()),
                    backgroundColor: AdminColors.error,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
                backgroundColor: AdminColors.error,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8))),
            child: Text('Reject', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  Future<void> _requestMoreDocs(String id) async {
    final sent = await _service.requestMoreDocuments(id);
    if (!mounted || !sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Request sent to applicant.',
          style: GoogleFonts.poppins(),
        ),
      ),
    );
  }

  void _confirmRemove(String id) {
    final idx = _tailors.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final tailor = _tailors[idx];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Remove Tailor',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Text(
            'Are you sure you want to permanently remove ${tailor.name}? This action cannot be undone.',
            style: GoogleFonts.poppins(
                fontSize: 14, color: AdminColors.textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: GoogleFonts.poppins(color: AdminColors.textSecondary))),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _service.removeTailor(tailor.id);
              if (mounted) _load();
            },
            style: ElevatedButton.styleFrom(
                backgroundColor: AdminColors.error,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8))),
            child: Text('Remove', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Tailors',
            subtitle: 'Manage registered tailor accounts',
            badge: AdminBadge(
              label: '${_tailors.length}',
              color: AdminColors.tailorColor,
            ),
          ),
          const SizedBox(height: 20),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: AdminColors.primary,
            unselectedLabelColor: AdminColors.textSecondary,
            indicatorColor: AdminColors.primary,
            labelStyle: GoogleFonts.poppins(
                fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle:
                GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w400),
            tabs: [
              const Tab(text: 'All Tailors'),
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Pending Approval'),
                    const SizedBox(width: 6),
                    if (_pending.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AdminColors.warning,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('${_pending.length}',
                            style: GoogleFonts.poppins(
                                fontSize: 10,
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: MediaQuery.sizeOf(context).height - 280,
            child: TabBarView(
              controller: _tabController,
              children: [
                _AllTailorsTab(
                  tailors: _filtered,
                  loading: _loading,
                  search: _search,
                  searchController: _searchCtrl,
                  onView: _showTailor,
                  statusFilter: _statusFilter,
                  onSearchChanged: (v) {
                    _search = v;
                    _applyFilters();
                  },
                  onFilterChanged: (v) {
                    _statusFilter = v;
                    _applyFilters();
                  },
                  onSuspend: (id) async {
                    final active = _tailors.any((t) => t.id == id && t.status == 'Active');
                    await _service.suspendTailor(id, suspend: active);
                    _load();
                  },
                  onRemove: _confirmRemove,
                ),
                _PendingTailorsTab(
                  pending: _pending,
                  onApprove: _approvePending,
                  onReject: _showRejectDialog,
                  onRequestDocs: _requestMoreDocs,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AllTailorsTab extends StatelessWidget {
  final List<AdminTailor> tailors;
  final bool loading;
  final String search;
  final String statusFilter;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onFilterChanged;
  final Future<void> Function(String) onSuspend;
  final void Function(String) onRemove;
  final void Function(AdminTailor) onView;

  const _AllTailorsTab({
    required this.tailors,
    required this.loading,
    required this.search,
    required this.searchController,
    required this.onView,
    required this.statusFilter,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.onSuspend,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: AdminTextField(
                hint: 'Search tailors...',
                prefixIcon: Icons.search_rounded,
                controller: searchController,
                onChanged: onSearchChanged,
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AdminColors.border),
              ),
              child: DropdownButton<String>(
                value: statusFilter,
                underline: const SizedBox(),
                style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.text),
                items: ['All', 'Active', 'Suspended']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) onFilterChanged(v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: AdminCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                TableHeader(
                  columns: const [
                    'NAME',
                    'CITY',
                    'CATEGORY',
                    'ORDERS',
                    'RATING',
                    'REVENUE',
                    'VERIFIED',
                    'STATUS',
                    'ACTIONS'
                  ],
                  flexValues: const [2.5, 1.2, 1.5, 1, 1, 1.5, 1, 1.2, 2],
                ),
                if (loading)
                  const Expanded(
                      child: Center(child: CircularProgressIndicator()))
                else if (tailors.isEmpty)
                  const Expanded(
                    child: EmptyState(
                      icon: Icons.design_services_outlined,
                      message: 'No tailors found',
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: tailors
                          .map(
                            (t) => Column(
                              children: [
                                AdminRow(
                                  cells: [
                                    Row(children: [
                                      AdminAvatar(
                                          name: t.name,
                                          size: 30,
                                          color: AdminColors.tailorColor),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(t.name,
                                            style: GoogleFonts.poppins(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600),
                                            overflow: TextOverflow.ellipsis),
                                      ),
                                    ]),
                                    Text(t.city,
                                        style: GoogleFonts.poppins(fontSize: 12)),
                                    AdminBadge(
                                        label: t.category,
                                        color: AdminColors.tailorColor),
                                    Text('${t.totalOrders}',
                                        style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    Row(children: [
                                      const Icon(Icons.star_rounded,
                                          size: 13, color: AdminColors.warning),
                                      const SizedBox(width: 2),
                                      Text(t.rating.toStringAsFixed(1),
                                          style: GoogleFonts.poppins(fontSize: 12)),
                                    ]),
                                    Text(
                                        compactRs(t.revenue),
                                        style: GoogleFonts.poppins(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    t.isVerified
                                        ? const Icon(Icons.verified_rounded,
                                            size: 18, color: AdminColors.success)
                                        : const Icon(Icons.pending_outlined,
                                            size: 18, color: AdminColors.warning),
                                    statusBadge(t.status),
                                    Row(children: [
                                      _ActionBtn(
                                        icon: Icons.visibility_rounded,
                                        color: AdminColors.info,
                                        tooltip: 'View',
                                        onTap: () => onView(t),
                                      ),
                                      const SizedBox(width: 4),
                                      _ActionBtn(
                                        icon: t.status == 'Active'
                                            ? Icons.block_rounded
                                            : Icons.check_circle_rounded,
                                        color: t.status == 'Active'
                                            ? AdminColors.warning
                                            : AdminColors.success,
                                        tooltip: t.status == 'Active'
                                            ? 'Suspend'
                                            : 'Activate',
                                        onTap: () => onSuspend(t.id),
                                      ),
                                      const SizedBox(width: 4),
                                      _ActionBtn(
                                        icon: Icons.delete_rounded,
                                        color: AdminColors.error,
                                        tooltip: 'Remove',
                                        onTap: () => onRemove(t.id),
                                      ),
                                    ]),
                                  ],
                                  flexValues: const [2.5, 1.2, 1.5, 1, 1, 1.5, 1, 1.2, 2],
                                ),
                                const Divider(height: 1, color: AdminColors.border),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PendingTailorsTab extends StatelessWidget {
  final List<PendingVerification> pending;
  final Future<void> Function(String) onApprove;
  final void Function(String) onReject;
  final void Function(String) onRequestDocs;

  const _PendingTailorsTab({
    required this.pending,
    required this.onApprove,
    required this.onReject,
    required this.onRequestDocs,
  });

  @override
  Widget build(BuildContext context) {
    if (pending.isEmpty) {
      return const EmptyState(
        icon: Icons.check_circle_outline_rounded,
        message: 'No pending tailor approvals',
        subMessage: 'All tailor applications have been reviewed.',
      );
    }
    return ListView(
      children: pending.map((v) => _PendingCard(
        verification: v,
        onApprove: () => onApprove(v.id),
        onReject: () => onReject(v.id),
        onRequestDocs: () => onRequestDocs(v.id),
      )).toList(),
    );
  }
}

class _PendingCard extends StatelessWidget {
  final PendingVerification verification;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onRequestDocs;

  const _PendingCard({
    required this.verification,
    required this.onApprove,
    required this.onReject,
    required this.onRequestDocs,
  });

  @override
  Widget build(BuildContext context) {
    final v = verification;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AdminCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AdminAvatar(name: v.name, size: 48, color: AdminColors.tailorColor),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.name,
                          style: GoogleFonts.poppins(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      Text(
                          '${v.phone} • ${v.city} • Submitted: ${v.submittedDate}',
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AdminColors.textSecondary)),
                    ],
                  ),
                ),
                AdminBadge(
                  label: v.documentsSubmitted ? 'Docs Submitted' : 'Docs Missing',
                  color: v.documentsSubmitted ? AdminColors.success : AdminColors.warning,
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Document placeholders
            Text('Submitted Documents',
                style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AdminColors.textSecondary)),
            const SizedBox(height: 8),
            Row(
              children: [
                DocumentThumb(label: 'CNIC Front', url: v.document('cnicFront')?.url ?? ''),
                const SizedBox(width: 12),
                DocumentThumb(label: 'CNIC Back', url: v.document('cnicBack')?.url ?? '', icon: Icons.badge_outlined),
                const SizedBox(width: 12),
                DocumentThumb(
                  label: 'Business Proof',
                  url: v.document('businessProof')?.url ?? '',
                  icon: Icons.storefront_rounded,
                  color: AdminColors.success,
                ),
              ],
            ),
            if (v.cnicNumber.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('CNIC number: ${v.cnicNumber}',
                  style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                AdminButton(
                  label: 'Approve',
                  icon: Icons.check_rounded,
                  color: AdminColors.success,
                  onPressed: onApprove,
                ),
                const SizedBox(width: 12),
                OutlineAdminButton(
                  label: 'Reject',
                  icon: Icons.close_rounded,
                  color: AdminColors.error,
                  onPressed: onReject,
                ),
                const SizedBox(width: 12),
                OutlineAdminButton(
                  label: 'Request More Docs',
                  icon: Icons.upload_file_rounded,
                  onPressed: onRequestDocs,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  const _ActionBtn(
      {required this.icon,
      required this.color,
      required this.tooltip,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
      ),
    );
  }
}

// The View button of a tailor: the profile, the payouts and the latest orders.
class _TailorDetailDialog extends StatefulWidget {
  final AdminTailor tailor;
  const _TailorDetailDialog({required this.tailor});

  @override
  State<_TailorDetailDialog> createState() => _TailorDetailDialogState();
}

class _TailorDetailDialogState extends State<_TailorDetailDialog> {
  final _service = AdminService();
  List<AdminOrder> _orders = [];
  List<AdminWithdrawal> _withdrawals = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ordersFuture = _service.getAllOrders();
    final withdrawalsFuture = _service.getWithdrawals();
    final orders = await ordersFuture;
    final withdrawals = await withdrawalsFuture;
    if (!mounted) return;
    setState(() {
      _orders = orders.where((o) => o.tailorId == widget.tailor.id).toList();
      _withdrawals = withdrawals.where((w) => w.tailorId == widget.tailor.id).toList();
      _loading = false;
    });
  }

  double _sum(String status) =>
      _withdrawals.where((w) => w.status == status).fold<double>(0, (total, w) => total + w.amount);

  @override
  Widget build(BuildContext context) {
    final t = widget.tailor;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AdminAvatar(name: t.name, size: 56, color: AdminColors.tailorColor),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(t.name,
                                  style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700),
                                  overflow: TextOverflow.ellipsis),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: t.isVerified ? 'Verified tailor' : 'Not verified yet',
                              child: Icon(
                                t.isVerified ? Icons.verified_rounded : Icons.pending_outlined,
                                size: 18,
                                color: t.isVerified ? AdminColors.success : AdminColors.warning,
                              ),
                            ),
                          ],
                        ),
                        Text('${t.category} tailor · ${t.city}',
                            style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
                      ],
                    ),
                  ),
                  statusBadge(t.status),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _Figure(label: 'Orders', value: countLabel(t.totalOrders)),
                  _Figure(label: 'Rating', value: t.rating.toStringAsFixed(1)),
                  _Figure(label: 'Revenue', value: compactRs(t.revenue)),
                  _Figure(label: 'Paid out', value: _loading ? '...' : compactRs(_sum('Paid'))),
                  _Figure(label: 'Waiting', value: _loading ? '...' : compactRs(_sum('Pending'))),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(color: AdminColors.border),
              const SizedBox(height: 8),
              _Line(label: 'Tailor ID', value: t.id),
              _Line(label: 'Email', value: t.email),
              _Line(label: 'Phone', value: t.phone),
              _Line(label: 'Joined', value: t.joinDate),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text('Latest Orders',
                        style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      AdminNav.open(AdminSection.orders, search: t.name);
                    },
                    child: Text('All orders of this tailor',
                        style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.primary)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_orders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('No orders yet.',
                      style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                )
              else
                ..._orders.take(5).map(
                      (o) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 90,
                              child: Text(o.id,
                                  style: GoogleFonts.poppins(
                                      fontSize: 12, fontWeight: FontWeight.w600, color: AdminColors.primary)),
                            ),
                            Expanded(
                              child: Text('${o.garment} · ${o.customerName}',
                                  style: GoogleFonts.poppins(fontSize: 12), overflow: TextOverflow.ellipsis),
                            ),
                            SizedBox(
                              width: 90,
                              child: Text(fullRs(o.amount),
                                  textAlign: TextAlign.right,
                                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(width: 100, child: statusBadge(o.status)),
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
}

class _Figure extends StatelessWidget {
  final String label;
  final String value;
  const _Figure({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(label, style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary)),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  const _Line({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
          ),
          Expanded(
            child: SelectableText(value.isEmpty ? '-' : value, style: GoogleFonts.poppins(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
