import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/models/admin_models.dart';

class VerificationsScreen extends StatefulWidget {
  const VerificationsScreen({super.key});

  @override
  State<VerificationsScreen> createState() => _VerificationsScreenState();
}

class _VerificationsScreenState extends State<VerificationsScreen> {
  final _service = AdminService();
  List<PendingVerification> _all = [];
  bool _loading = true;
  String _statusFilter = 'Pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final data = await _service.getAllVerifications();
    if (mounted) {
      setState(() {
        _all = data;
        _loading = false;
      });
    }
  }

  List<PendingVerification> _getItems(String role) {
    return _all.where((v) {
      final matchRole = v.role == role;
      final matchStatus = _statusFilter == 'All' || v.status == _statusFilter;
      return matchRole && matchStatus;
    }).toList();
  }

  Future<void> _approve(String id, String role, {bool isUpdate = false}) async {
    final ok = await _service.approveVerification(id);
    _load();
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isUpdate
                ? 'Document update approved.'
                : '${role[0].toUpperCase()}${role.substring(1)} account activated successfully!',
            style: GoogleFonts.poppins(),
          ),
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
        title: Text('Reject Application', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Please provide a reason:', style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
            const SizedBox(height: 12),
            AdminTextField(hint: 'Enter rejection reason...', controller: ctrl, maxLines: 3),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
          ),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Confirm Reject', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );
  }

  Future<void> _requestMoreDocs(String id) async {
    final idx = _all.indexWhere((v) => v.id == id);
    final name = idx == -1 ? 'the applicant' : _all[idx].name;
    final sent = await _service.requestMoreDocuments(id);
    if (!mounted || !sent) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Document request sent to $name.',
          style: GoogleFonts.poppins(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _all.where((v) => v.status == 'Pending').length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Verifications',
            subtitle: 'Review and approve tailor applications',
            badge: pendingCount > 0
                ? AdminBadge(label: '$pendingCount pending', color: AdminColors.warning)
                : null,
          ),
          const SizedBox(height: 20),

          // Status filter chips
          Row(
            children: ['Pending', 'Approved', 'Rejected', 'All'].map((s) {
              final active = _statusFilter == s;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _statusFilter = s),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: active ? AdminColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: active ? AdminColors.primary : AdminColors.border),
                    ),
                    child: Text(
                      s,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: active ? Colors.white : AdminColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          SizedBox(
            height: MediaQuery.sizeOf(context).height - 320,
            child: _VerificationList(
              items: _getItems('tailor'),
              loading: _loading,
              onApprove: (id) => _approve(id, 'tailor', isUpdate: _all.any((v) => v.id == id && v.isUpdate)),
              onReject: _showRejectDialog,
              onRequestDocs: _requestMoreDocs,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerificationList extends StatelessWidget {
  final List<PendingVerification> items;
  final bool loading;
  final Future<void> Function(String) onApprove;
  final void Function(String) onReject;
  final void Function(String) onRequestDocs;

  const _VerificationList({
    required this.items,
    required this.loading,
    required this.onApprove,
    required this.onReject,
    required this.onRequestDocs,
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.check_circle_outline_rounded,
        message: 'No applications in this category',
        subMessage: 'All applications have been reviewed.',
      );
    }
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final v = items[i];
        return _VerificationCard(
          verification: v,
          onApprove: () => onApprove(v.id),
          onReject: () => onReject(v.id),
          onRequestDocs: () => onRequestDocs(v.id),
        );
      },
    );
  }
}

class _VerificationCard extends StatelessWidget {
  final PendingVerification verification;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onRequestDocs;

  const _VerificationCard({
    required this.verification,
    required this.onApprove,
    required this.onReject,
    required this.onRequestDocs,
  });

  @override
  Widget build(BuildContext context) {
    final v = verification;
    final isPending = v.status == 'Pending';
    final isApproved = v.status == 'Approved';
    const color = AdminColors.tailorColor;

    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              AdminAvatar(name: v.name, size: 52, color: color),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.name,
                        style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('${v.phone}  •  ${v.city}',
                        style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
                    Text('Submitted: ${v.submittedDate}',
                        style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                  ],
                ),
              ),
              if (v.isUpdate) ...[
                const AdminBadge(label: 'Document update', color: AdminColors.info),
                const SizedBox(width: 8),
              ],
              statusBadge(v.status),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(color: AdminColors.border),
          const SizedBox(height: 12),

          // Documents
          Text('Submitted Documents',
              style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Row(
            children: [
              DocumentThumb(label: 'CNIC Front', document: v.document('cnicFront')),
              const SizedBox(width: 12),
              DocumentThumb(label: 'CNIC Back', document: v.document('cnicBack'), icon: Icons.badge_outlined),
              const SizedBox(width: 12),
              DocumentThumb(
                label: 'Business Proof',
                document: v.document('businessProof'),
                icon: Icons.storefront_rounded,
                color: color,
              ),
            ],
          ),
          if (v.cnicNumber.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('CNIC number: ${v.cnicNumber}',
                style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
          ],

          // Show resolution info if not pending
          if (!isPending) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isApproved
                    ? AdminColors.success.withOpacity(0.08)
                    : AdminColors.error.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isApproved
                      ? AdminColors.success.withOpacity(0.25)
                      : AdminColors.error.withOpacity(0.25),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isApproved ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    color: isApproved ? AdminColors.success : AdminColors.error,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isApproved ? 'Application approved and account activated.' : 'Application rejected.',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: isApproved ? AdminColors.success : AdminColors.error,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Action buttons (only for pending)
          if (isPending) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                // Approve. The Material puts the Ink above the white card;
                // without it the gradient is painted behind the card and the button is invisible.
                Material(
                  color: Colors.transparent,
                  child: Ink(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF22C55E), Color(0xFF16A34A)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: InkWell(
                      onTap: onApprove,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_rounded, color: Colors.white, size: 16),
                            const SizedBox(width: 6),
                            Text('Approve',
                                style: GoogleFonts.poppins(
                                    fontSize: 13, color: Colors.white, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                OutlineAdminButton(
                  label: 'Reject',
                  icon: Icons.close_rounded,
                  color: AdminColors.error,
                  onPressed: onReject,
                ),
                const SizedBox(width: 10),
                OutlineAdminButton(
                  label: 'Request More Docs',
                  icon: Icons.upload_file_rounded,
                  onPressed: onRequestDocs,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

