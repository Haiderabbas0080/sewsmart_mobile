import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/admin_theme.dart';
import '../../core/widgets/admin_widgets.dart';
import '../../core/services/admin_service.dart';
import '../../core/services/api_client.dart';
import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _service = AdminService();
  bool _loading = true;
  bool _loadFailed = false;

  // Platform settings state. The values below only stand in until _load finishes.
  double _commissionRate = 8.5;
  final List<String> _categories = ['Bridal', 'Eastern', 'Western', 'Casual', 'Children'];
  final _newCategoryCtrl = TextEditingController();

  // Notification toggles
  bool _notifyNewOrder = true;
  bool _notifyOrderComplete = true;
  bool _notifyNewVerification = true;
  bool _notifyDispute = true;
  bool _notifyPayment = false;
  bool _notifyMarketing = false;

  // Security. Two-factor sign-in belongs to the signed-in admin and changes
  // through its own dialogs, not through _save.
  bool _twoFaEnabled = false;
  bool _twoFaBusy = false;

  // About: what GET /api/health says. Checked when the screen opens.
  ServerHealth? _health;
  bool _healthChecked = false;
  int _sessionTimeout = 30;
  final _oldPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  @override
  void initState() {
    super.initState();
    _load();
    _checkHealth();
  }

  Future<void> _checkHealth() async {
    setState(() => _healthChecked = false);
    final health = await _service.getHealth();
    if (mounted) {
      setState(() {
        _health = health;
        _healthChecked = true;
      });
    }
  }

  // ── Two-factor sign-in ────────────────────────────────────
  Future<void> _setTwoFactor(bool on) async {
    if (_twoFaBusy) return;
    if (on) {
      setState(() => _twoFaBusy = true);
      final setup = await _service.startTwoFactor();
      if (!mounted) return;
      setState(() => _twoFaBusy = false);
      if (setup == null) return;
      final enabled = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _TwoFactorSetupDialog(setup: setup),
      );
      if (enabled == true && mounted) {
        setState(() => _twoFaEnabled = true);
        _showMessage('Two-factor sign-in is on. Sign-in now asks for a code from your app.', AdminColors.success);
      }
    } else {
      final disabled = await showDialog<bool>(
        context: context,
        builder: (_) => const _TwoFactorOffDialog(),
      );
      if (disabled == true && mounted) {
        setState(() => _twoFaEnabled = false);
        _showMessage('Two-factor sign-in is off.', AdminColors.warning);
      }
    }
  }

  @override
  void dispose() {
    _newCategoryCtrl.dispose();
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await _service.getSettings();
    if (!mounted) return;
    // Without the saved values the form stays hidden, so a change cannot save
    // the stand-in values above.
    if (settings == null) {
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
      return;
    }
    setState(() {
      _loadFailed = false;
      // The slider and the dropdown only accept values inside their own range.
      _commissionRate = settings.commissionRate.clamp(2, 20).toDouble();
      _categories
        ..clear()
        ..addAll(settings.categories);
      _notifyNewOrder = settings.notifyNewOrder;
      _notifyOrderComplete = settings.notifyOrderComplete;
      _notifyNewVerification = settings.notifyNewVerification;
      _notifyDispute = settings.notifyDispute;
      _notifyPayment = settings.notifyPayment;
      _notifyMarketing = settings.notifyMarketing;
      _twoFaEnabled = settings.twoFaEnabled;
      _sessionTimeout =
          const [15, 30, 60, 120].contains(settings.sessionTimeout) ? settings.sessionTimeout : 30;
      _loading = false;
    });
  }

  void _retry() {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    _load();
  }

  // Sends the current values after a change. The screen has no Save button.
  // When the change is refused, the saved values come back.
  Future<void> _save() async {
    final saved = await _service.updateSettings(AdminSettings(
      commissionRate: _commissionRate,
      categories: List<String>.from(_categories),
      notifyNewOrder: _notifyNewOrder,
      notifyOrderComplete: _notifyOrderComplete,
      notifyNewVerification: _notifyNewVerification,
      notifyDispute: _notifyDispute,
      notifyPayment: _notifyPayment,
      notifyMarketing: _notifyMarketing,
      twoFaEnabled: _twoFaEnabled,
      sessionTimeout: _sessionTimeout,
    ));
    if (!saved && mounted) _load();
  }

  void _showMessage(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: GoogleFonts.poppins()),
        backgroundColor: color,
      ),
    );
  }

  Future<void> _addCategory() async {
    final name = _newCategoryCtrl.text.trim();
    if (name.isEmpty || _categories.contains(name)) return;
    final added = await _service.addCategory(name);
    if (!mounted || !added) return;
    setState(() {
      _categories.add(name);
      _newCategoryCtrl.clear();
    });
  }

  Future<void> _removeCategory(String cat) async {
    final removed = await _service.removeCategory(cat);
    if (!mounted || !removed) return;
    setState(() => _categories.remove(cat));
  }

  Future<void> _savePassword() async {
    final current = _oldPassCtrl.text;
    final next = _newPassCtrl.text;
    if (current.isEmpty || next.isEmpty) {
      _showMessage('Enter your current and new password.', AdminColors.error);
      return;
    }
    if (next.length < 8) {
      _showMessage('The new password needs at least 8 characters.', AdminColors.error);
      return;
    }
    if (next != _confirmPassCtrl.text) {
      _showMessage('The new password and its confirmation do not match.', AdminColors.error);
      return;
    }
    final updated = await _service.changePassword(current, next);
    // A failure shows the server's message, such as a wrong current password.
    if (!mounted || !updated) return;
    _showMessage('Password updated successfully!', AdminColors.success);
    _oldPassCtrl.clear();
    _newPassCtrl.clear();
    _confirmPassCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('The settings could not be loaded.',
                style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
            const SizedBox(height: 12),
            AdminButton(
              label: 'Try Again',
              icon: Icons.refresh_rounded,
              isSmall: true,
              onPressed: _retry,
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageHeader(
            title: 'System Settings',
            subtitle: 'Configure platform preferences and security',
          ),
          const SizedBox(height: 24),

          // ── Platform Settings ─────────────────────────────
          _SettingsSection(
            icon: Icons.tune_rounded,
            title: 'Platform Settings',
            color: AdminColors.primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Commission rate
                Text('Commission Rate', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Slider(
                                  value: _commissionRate,
                                  min: 2,
                                  max: 20,
                                  divisions: 36,
                                  activeColor: AdminColors.primary,
                                  onChanged: (v) => setState(() => _commissionRate = v),
                                  onChangeEnd: (v) => _save(),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AdminColors.primary.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AdminColors.primary.withOpacity(0.3)),
                                ),
                                child: Text(
                                  '${_commissionRate.toStringAsFixed(1)}%',
                                  style: GoogleFonts.poppins(
                                      fontSize: 16, fontWeight: FontWeight.w700, color: AdminColors.primary),
                                ),
                              ),
                            ],
                          ),
                          Text('Platform takes ${_commissionRate.toStringAsFixed(1)}% from each transaction',
                              style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Garment categories
                Text('Garment Categories', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _categories.map((cat) => Chip(
                    label: Text(cat, style: GoogleFonts.poppins(fontSize: 12)),
                    deleteIcon: const Icon(Icons.close, size: 14),
                    onDeleted: () => _removeCategory(cat),
                    backgroundColor: AdminColors.primary.withOpacity(0.08),
                    side: const BorderSide(color: AdminColors.primary, width: 0.5),
                    labelStyle: GoogleFonts.poppins(fontSize: 12, color: AdminColors.primary),
                    deleteIconColor: AdminColors.primary,
                  )).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AdminTextField(
                        hint: 'Add new category...',
                        controller: _newCategoryCtrl,
                        prefixIcon: Icons.add_rounded,
                      ),
                    ),
                    const SizedBox(width: 10),
                    AdminButton(
                      label: 'Add',
                      icon: Icons.add_rounded,
                      isSmall: true,
                      onPressed: _addCategory,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ── Notifications ─────────────────────────────────
          _SettingsSection(
            icon: Icons.notifications_rounded,
            title: 'Notification Settings',
            color: AdminColors.info,
            child: Column(
              children: [
                _ToggleRow(
                  label: 'New Order Placed',
                  subtitle: 'Show the orders placed today in the notification bell',
                  value: _notifyNewOrder,
                  onChanged: (v) {
                    setState(() => _notifyNewOrder = v);
                    _save();
                  },
                ),
                _ToggleRow(
                  label: 'Order Completed',
                  subtitle: 'Show the orders completed today in the notification bell',
                  value: _notifyOrderComplete,
                  onChanged: (v) {
                    setState(() => _notifyOrderComplete = v);
                    _save();
                  },
                ),
                _ToggleRow(
                  label: 'New Verification Request',
                  subtitle: 'Show the tailors waiting for verification in the notification bell',
                  value: _notifyNewVerification,
                  onChanged: (v) {
                    setState(() => _notifyNewVerification = v);
                    _save();
                  },
                ),
                _ToggleRow(
                  label: 'Dispute Raised',
                  subtitle: 'Show the open disputes in the notification bell',
                  value: _notifyDispute,
                  onChanged: (v) {
                    setState(() => _notifyDispute = v);
                    _save();
                  },
                ),
                _ToggleRow(
                  label: 'Payment Received',
                  subtitle: 'Show the payments received today in the notification bell',
                  value: _notifyPayment,
                  onChanged: (v) {
                    setState(() => _notifyPayment = v);
                    _save();
                  },
                ),
                _ToggleRow(
                  label: 'Live Streams',
                  subtitle: 'Show the tailors who are live now in the notification bell',
                  value: _notifyMarketing,
                  onChanged: (v) {
                    setState(() => _notifyMarketing = v);
                    _save();
                  },
                  isLast: true,
                ),
                const SizedBox(height: 8),
                Text(
                  'Withdrawals to pay and content reports to review always show in the bell.',
                  style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ── Security ──────────────────────────────────────
          _SettingsSection(
            icon: Icons.security_rounded,
            title: 'Security',
            color: AdminColors.warning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 2FA
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Two-Factor Authentication',
                              style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                          Text(
                              _twoFaEnabled
                                  ? 'Sign-in asks for a 6-digit code from your authenticator app'
                                  : 'Ask for a code from Google Authenticator or a similar app at sign-in',
                              style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                        ],
                      ),
                    ),
                    Switch(
                      value: _twoFaEnabled,
                      onChanged: _twoFaBusy ? null : _setTwoFactor,
                      activeColor: AdminColors.primary,
                    ),
                    AdminBadge(
                      label: _twoFaEnabled ? 'Enabled' : 'Disabled',
                      color: _twoFaEnabled ? AdminColors.success : AdminColors.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(color: AdminColors.border),
                const SizedBox(height: 16),

                // Session timeout
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Session Timeout',
                              style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                          Text('Auto-logout after $_sessionTimeout minutes of inactivity',
                              style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AdminColors.border),
                      ),
                      child: DropdownButton<int>(
                        value: _sessionTimeout,
                        underline: const SizedBox(),
                        style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.text),
                        items: [15, 30, 60, 120]
                            .map((t) => DropdownMenuItem(value: t, child: Text('$t min')))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _sessionTimeout = v);
                          _save();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(color: AdminColors.border),
                const SizedBox(height: 16),

                // Password change
                Text('Change Password', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AdminTextField(
                        label: 'Current Password',
                        hint: '••••••••',
                        controller: _oldPassCtrl,
                        obscureText: _obscureOld,
                        suffixIcon: _obscureOld ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        onSuffixTap: () => setState(() => _obscureOld = !_obscureOld),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: AdminTextField(
                        label: 'New Password',
                        hint: '••••••••',
                        controller: _newPassCtrl,
                        obscureText: _obscureNew,
                        suffixIcon: _obscureNew ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        onSuffixTap: () => setState(() => _obscureNew = !_obscureNew),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: AdminTextField(
                        label: 'Confirm Password',
                        hint: '••••••••',
                        controller: _confirmPassCtrl,
                        obscureText: _obscureConfirm,
                        suffixIcon: _obscureConfirm ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        onSuffixTap: () => setState(() => _obscureConfirm = !_obscureConfirm),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AdminButton(
                  label: 'Update Password',
                  icon: Icons.lock_reset_rounded,
                  onPressed: _savePassword,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ── About ─────────────────────────────────────────
          _SettingsSection(
            icon: Icons.info_rounded,
            title: 'About',
            color: AdminColors.tailorColor,
            child: Column(
              children: [
                _AboutRow(label: 'App Name', value: 'SewSmart Admin Panel'),
                _AboutRow(label: 'Version', value: 'v1.0.0'),
                _AboutRow(label: 'Platform', value: 'Flutter Web'),
                _AboutRow(label: 'API Address', value: ApiClient.baseUrl),
                _AboutRow(
                  label: 'API Status',
                  value: !_healthChecked
                      ? 'Checking...'
                      : (_health == null ? 'Not reachable' : 'Online · API v${_health!.version}'),
                  statusColor: !_healthChecked
                      ? AdminColors.textSecondary
                      : (_health == null ? AdminColors.error : AdminColors.success),
                ),
                _AboutRow(
                  label: 'Database',
                  value: _health == null
                      ? '-'
                      : (_health!.usesMongo
                          ? 'MongoDB · ${_health!.databaseName ?? 'connected'}'
                          : 'In memory: demo data, gone when the server stops'),
                  statusColor: _health == null
                      ? AdminColors.textSecondary
                      : (_health!.usesMongo ? AdminColors.success : AdminColors.warning),
                ),
                _AboutRow(
                  label: 'Server Started',
                  value: _health?.startedAt == null ? '-' : dayTimeLabel(_health!.startedAt),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _SystemPill(health: _health, checked: _healthChecked),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Check again',
                      icon: const Icon(Icons.refresh_rounded, size: 18, color: AdminColors.textSecondary),
                      onPressed: _checkHealth,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color color;
  final Widget child;

  const _SettingsSection({
    required this.icon,
    required this.title,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Text(title, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(color: AdminColors.border),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isLast;

  const _ToggleRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w500)),
                    Text(subtitle, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeColor: AdminColors.primary,
              ),
            ],
          ),
        ),
        if (!isLast) const Divider(color: AdminColors.border, height: 1),
      ],
    );
  }
}

class _AboutRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? statusColor;

  const _AboutRow({required this.label, required this.value, this.statusColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 160,
            child: Text(label, style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary)),
          ),
          if (statusColor != null) ...[
            Icon(Icons.circle, size: 8, color: statusColor),
            const SizedBox(width: 6),
          ],
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: statusColor ?? AdminColors.text,
            ),
          ),
        ],
      ),
    );
  }
}

// The status line of the About box, from GET /api/health.
class _SystemPill extends StatelessWidget {
  final ServerHealth? health;
  final bool checked;
  const _SystemPill({required this.health, required this.checked});

  @override
  Widget build(BuildContext context) {
    final h = health;
    final String text;
    final Color color;
    if (!checked) {
      text = 'Checking the server...';
      color = AdminColors.textSecondary;
    } else if (h == null) {
      text = 'The API is not reachable';
      color = AdminColors.error;
    } else if (h.usesMongo) {
      text = 'All systems operational';
      color = AdminColors.success;
    } else {
      text = 'Running on demo data in memory';
      color = AdminColors.warning;
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: 6),
          Text(text, style: GoogleFonts.poppins(fontSize: 12, color: color, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// Turning two-factor sign-in on: scan the QR code with an authenticator app,
// then type the code it shows. Closes with true once it is on.
class _TwoFactorSetupDialog extends StatefulWidget {
  final TwoFactorSetup setup;
  const _TwoFactorSetupDialog({required this.setup});

  @override
  State<_TwoFactorSetupDialog> createState() => _TwoFactorSetupDialogState();
}

class _TwoFactorSetupDialogState extends State<_TwoFactorSetupDialog> {
  final _codeCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  // The key in groups of four, as authenticator apps show it.
  String get _groupedSecret {
    final secret = widget.setup.secret;
    final groups = <String>[];
    for (var i = 0; i < secret.length; i += 4) {
      groups.add(secret.substring(i, i + 4 > secret.length ? secret.length : i + 4));
    }
    return groups.join(' ');
  }

  Future<void> _turnOn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await AdminService().enableTwoFactor(_codeCtrl.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final qr = widget.setup.qrCode;
    final comma = qr.indexOf(',');
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text('Turn on two-factor sign-in', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1. Open Google Authenticator, Microsoft Authenticator or a similar app on your phone.\n'
                '2. Add an account and scan this QR code.\n'
                '3. Type the 6-digit code the app shows.',
                style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary, height: 1.6),
              ),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AdminColors.border),
                  ),
                  child: comma == -1
                      ? const SizedBox(width: 200, height: 200, child: Center(child: Icon(Icons.qr_code_2_rounded, size: 64)))
                      : Image.memory(
                          base64Decode(qr.substring(comma + 1)),
                          filterQuality: FilterQuality.none,
                          gaplessPlayback: true,
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Text('Cannot scan? Type this key in the app instead:',
                  style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.textSecondary)),
              const SizedBox(height: 4),
              SelectableText(
                _groupedSecret,
                style: GoogleFonts.robotoMono(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 1),
              ),
              const SizedBox(height: 16),
              AdminTextField(
                label: 'Code from the app',
                hint: '123456',
                controller: _codeCtrl,
                prefixIcon: Icons.pin_rounded,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _turnOn(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.error)),
              ],
              const SizedBox(height: 10),
              Text(
                'Keep the phone safe. If it is lost, npm run seed in the backend resets the demo admin.',
                style: GoogleFonts.poppins(fontSize: 11, color: AdminColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
        ),
        AdminButton(label: 'Turn On', icon: Icons.lock_rounded, isLoading: _busy, onPressed: _turnOn),
      ],
    );
  }
}

// Turning two-factor sign-in off needs the password. Closes with true once it is off.
class _TwoFactorOffDialog extends StatefulWidget {
  const _TwoFactorOffDialog();

  @override
  State<_TwoFactorOffDialog> createState() => _TwoFactorOffDialogState();
}

class _TwoFactorOffDialogState extends State<_TwoFactorOffDialog> {
  final _passCtrl = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _turnOff() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await AdminService().disableTwoFactor(_passCtrl.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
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
      title: Text('Turn off two-factor sign-in?', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sign-in will need only the email and password. Enter your password to confirm.',
              style: GoogleFonts.poppins(fontSize: 13, color: AdminColors.textSecondary),
            ),
            const SizedBox(height: 14),
            AdminTextField(
              label: 'Password',
              hint: '••••••••',
              controller: _passCtrl,
              obscureText: _obscure,
              suffixIcon: _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
              onSuffixTap: () => setState(() => _obscure = !_obscure),
              onSubmitted: (_) => _turnOff(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: GoogleFonts.poppins(fontSize: 12, color: AdminColors.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text('Cancel', style: GoogleFonts.poppins(color: AdminColors.textSecondary)),
        ),
        AdminButton(
          label: 'Turn Off',
          color: AdminColors.error,
          isLoading: _busy,
          onPressed: _turnOff,
        ),
      ],
    );
  }
}
