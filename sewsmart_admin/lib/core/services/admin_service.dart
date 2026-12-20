// ─── Admin Service ────────────────────────────────────────────────────────────
// Every screen of the admin panel gets its data through this service, and the
// service gets it from the SewSmart API. Request and response shapes are in
// docs/API.md section 4. The models' fromJson turn the API's values into the
// labels the screens show.
//
// When a call fails, its message goes to [errors] and the method returns an
// empty or false result, so a screen never waits forever. main.dart shows each
// message at the bottom of the screen and opens the sign-in screen again when
// the session has ended.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/admin_models.dart';
import 'api_client.dart';

class AdminService {
  static final AdminService _instance = AdminService._internal();
  factory AdminService() => _instance;
  AdminService._internal();

  final ApiClient _api = ApiClient();

  final StreamController<ApiException> _errors = StreamController<ApiException>.broadcast();
  Stream<ApiException> get errors => _errors.stream;

  // Runs one API call. A failure is reported on [errors] and gives [fallback].
  Future<T> _try<T>(Future<T> Function() call, T fallback) async {
    try {
      return await call();
    } on ApiException catch (e) {
      _errors.add(e);
      return fallback;
    } catch (_) {
      // An answer that does not have the expected shape.
      _errors.add(const ApiException(-1, 'The server sent an answer the panel cannot read.'));
      return fallback;
    }
  }

  // Runs a call that changes something. true when it worked.
  Future<bool> _do(Future<void> Function() call) => _try(() async {
        await call();
        return true;
      }, false);

  // Runs a call from a dialog that shows its own error: null when it worked,
  // otherwise the server's message. An ended session still goes to [errors],
  // so the sign-in screen opens.
  Future<String?> _ask(Future<void> Function() call) async {
    try {
      await call();
      return null;
    } on ApiException catch (e) {
      if (e.status == 401) _errors.add(e);
      return e.message;
    } catch (_) {
      return 'The server sent an answer the panel cannot read.';
    }
  }

  List<T> _listOf<T>(List<Map<String, dynamic>> rows, T Function(Map<String, dynamic>) fromJson) =>
      [for (final row in rows) fromJson(row)];

  String _path(String id) => Uri.encodeComponent(id);

  // ── Session ───────────────────────────────────────────────
  // Set by login and cleared by logout. The token goes in the Authorization
  // header of every request.
  AdminAuthResult? _session;
  bool get isLoggedIn => _session != null;
  String get adminName => _session?.name ?? 'Admin';
  String get adminEmail => _session?.email ?? '';

  // Minutes without a click, key press or scroll before the panel signs out
  // (the Session Timeout setting). The settings calls keep it up to date.
  final ValueNotifier<int> sessionTimeout = ValueNotifier<int>(30);

  // Forgets the session without telling the server, when the server has
  // already ended it.
  void clearSession() {
    _session = null;
    _api.token = null;
  }

  // ── Auth ──────────────────────────────────────────────────
  // POST /api/admin/auth/login
  // The sign-in screen shows its own error, so nothing goes to [errors]. With
  // two-factor sign-in on, the first answer asks for the code
  // (twoFactorRequired), and the screen calls again with [code].
  Future<AdminAuthResult> login(String email, String password, {String? code}) async {
    try {
      final data = await _api.post('/admin/auth/login', {
        'email': email.trim(),
        'password': password,
        if (code != null && code.trim().isNotEmpty) 'code': code.replaceAll(' ', ''),
      }) as Map;
      if (data['two_factor_required'] == true) {
        return const AdminAuthResult(success: false, twoFactorRequired: true);
      }
      final admin = Map<String, dynamic>.from(data['admin'] as Map);
      final result = AdminAuthResult(
        success: true,
        token: data['token'] as String,
        name: admin['name'] as String? ?? 'Admin',
        email: admin['email'] as String? ?? email.trim(),
      );
      _api.token = result.token;
      _session = result;
      return result;
    } on ApiException catch (e) {
      return AdminAuthResult(success: false, error: e.message);
    } catch (_) {
      return const AdminAuthResult(success: false, error: 'The server sent an answer the panel cannot read.');
    }
  }

  // POST /api/admin/auth/logout
  // The request starts with the token, then the session is cleared at once.
  Future<void> logout() async {
    final request = _api.post('/admin/auth/logout');
    clearSession();
    try {
      await request;
    } catch (_) {
      // The session is gone on this side either way.
    }
  }

  // PUT /api/admin/auth/password
  Future<bool> changePassword(String currentPassword, String newPassword) =>
      _do(() => _api.put('/admin/auth/password', {
            'current_password': currentPassword,
            'new_password': newPassword,
          }));

  // ── Two-factor sign-in ────────────────────────────────────
  // POST /api/admin/auth/2fa/setup: the QR code and the secret for the
  // authenticator app. null when it fails.
  Future<TwoFactorSetup?> startTwoFactor() => _try<TwoFactorSetup?>(
        () async => TwoFactorSetup.fromJson(
          Map<String, dynamic>.from(await _api.post('/admin/auth/2fa/setup') as Map),
        ),
        null,
      );

  // POST /api/admin/auth/2fa/enable. null when it worked, otherwise the
  // message to show, such as a wrong code.
  Future<String?> enableTwoFactor(String code) =>
      _ask(() => _api.post('/admin/auth/2fa/enable', {'code': code.replaceAll(' ', '')}));

  // POST /api/admin/auth/2fa/disable. null when it worked, otherwise the
  // message to show, such as a wrong password.
  Future<String?> disableTwoFactor(String password) =>
      _ask(() => _api.post('/admin/auth/2fa/disable', {'password': password}));

  // ── Dashboard ─────────────────────────────────────────────
  static const _noStats = PlatformStats(
    totalUsers: 0,
    totalOrders: 0,
    totalRevenue: 0,
    activeOrders: 0,
    pendingVerifications: 0,
    registeredTailors: 0,
    openDisputes: 0,
    thisMonthRevenue: 0,
    lastMonthRevenue: 0,
    averageTailorRating: 0,
  );

  // GET /api/admin/stats. Zeros when it fails.
  Future<PlatformStats> getStats() => _try(
        () async => PlatformStats.fromJson(await _api.getMap('/admin/stats')),
        _noStats,
      );

  // GET /api/admin/revenue/monthly?months=6
  Future<List<MonthlyRevenue>> getMonthlyRevenue({int months = 6}) => _try(
        () async => _listOf(
          await _api.getList('/admin/revenue/monthly', query: {'months': months}),
          MonthlyRevenue.fromJson,
        ),
        <MonthlyRevenue>[],
      );

  // GET /api/admin/tailors/top?limit=5
  Future<List<TopTailor>> getTopTailors({int limit = 5}) => _try(
        () async => _listOf(
          await _api.getList('/admin/tailors/top', query: {'limit': limit}),
          TopTailor.fromJson,
        ),
        <TopTailor>[],
      );

  // GET /api/admin/orders?limit=5
  Future<List<AdminOrder>> getRecentOrders({int limit = 5}) => _try(
        () async => _listOf(
          await _api.getList('/admin/orders', query: {'limit': limit}),
          AdminOrder.fromJson,
        ),
        <AdminOrder>[],
      );

  // ── Users ─────────────────────────────────────────────────
  // GET /api/admin/users?role=&status=
  // role and status are labels such as Customer and Active, or All.
  Future<List<AdminUser>> getUsers({String? role, String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/users', query: {
            'role': _lower(role),
            'status': _lower(status),
          }),
          AdminUser.fromJson,
        ),
        <AdminUser>[],
      );

  // PUT /api/admin/users/:id/status
  // suspend true suspends the account and false makes it active again.
  Future<bool> suspendUser(String id, {bool suspend = true}) => _do(() => _api.put(
        '/admin/users/${_path(id)}/status',
        {'status': suspend ? 'suspended' : 'active'},
      ));

  // DELETE /api/admin/users/:id
  Future<bool> deleteUser(String id) => _do(() => _api.delete('/admin/users/${_path(id)}'));

  // ── Tailors ───────────────────────────────────────────────
  // GET /api/admin/tailors?status=
  Future<List<AdminTailor>> getTailors({String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/tailors', query: {'status': _lower(status)}),
          AdminTailor.fromJson,
        ),
        <AdminTailor>[],
      );

  // PUT /api/admin/tailors/:id/status
  Future<bool> suspendTailor(String id, {bool suspend = true}) => _do(() => _api.put(
        '/admin/tailors/${_path(id)}/status',
        {'status': suspend ? 'suspended' : 'active'},
      ));

  // DELETE /api/admin/tailors/:id
  Future<bool> removeTailor(String id) => _do(() => _api.delete('/admin/tailors/${_path(id)}'));

  // ── Verifications ─────────────────────────────────────────
  // GET /api/admin/verifications?status=pending
  Future<List<PendingVerification>> getPendingVerifications() => _try(
        () async => _listOf(
          await _api.getList('/admin/verifications', query: {'status': 'pending'}),
          PendingVerification.fromJson,
        ),
        <PendingVerification>[],
      );

  // GET /api/admin/verifications
  Future<List<PendingVerification>> getAllVerifications() => _try(
        () async => _listOf(await _api.getList('/admin/verifications'), PendingVerification.fromJson),
        <PendingVerification>[],
      );

  // PUT /api/admin/verifications/:id/approve
  Future<bool> approveVerification(String id) =>
      _do(() => _api.put('/admin/verifications/${_path(id)}/approve'));

  // PUT /api/admin/verifications/:id/reject
  // The applicant reads the reason, so an empty box sends a general one.
  Future<bool> rejectVerification(String id, String reason) => _do(() => _api.put(
        '/admin/verifications/${_path(id)}/reject',
        {'reason': reason.trim().isEmpty ? 'Your documents could not be verified.' : reason.trim()},
      ));

  // POST /api/admin/verifications/:id/request-documents
  // Without a message the server sends "Please send your documents again."
  Future<bool> requestMoreDocuments(String id, {String? message}) => _do(() => _api.post(
        '/admin/verifications/${_path(id)}/request-documents',
        {if (message != null && message.trim().isNotEmpty) 'message': message.trim()},
      ));

  // ── Orders ────────────────────────────────────────────────
  // GET /api/admin/orders
  // status is a tab label. In Progress covers several API statuses, so the
  // filter runs here on the full list.
  Future<List<AdminOrder>> getAllOrders({String? status}) => _try(() async {
        final orders = _listOf(await _api.getList('/admin/orders'), AdminOrder.fromJson);
        if (status == null || status == 'All') return orders;
        return orders.where((o) => o.status == status).toList();
      }, <AdminOrder>[]);

  // PUT /api/admin/orders/:id/cancel
  Future<bool> cancelOrder(String id) => _do(() => _api.put('/admin/orders/${_path(id)}/cancel'));

  // ── Payments ──────────────────────────────────────────────
  // GET /api/admin/payments?method=&status=
  // method and status are labels such as JazzCash and Paid, or All.
  Future<List<AdminPayment>> getAllPayments({String? method, String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/payments', query: {
            'method': valueOf(paymentMethodLabels, method),
            'status': valueOf(paymentStatusLabels, status),
          }),
          AdminPayment.fromJson,
        ),
        <AdminPayment>[],
      );

  // ── Payouts ───────────────────────────────────────────────
  // GET /api/admin/withdrawals?status=
  // status is Pending, Paid, Failed or All.
  Future<List<AdminWithdrawal>> getWithdrawals({String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/withdrawals', query: {'status': _lower(status)}),
          AdminWithdrawal.fromJson,
        ),
        <AdminWithdrawal>[],
      );

  // PUT /api/admin/withdrawals/:id/pay, after the admin has sent the money.
  Future<bool> payWithdrawal(String id) => _do(() => _api.put('/admin/withdrawals/${_path(id)}/pay'));

  // PUT /api/admin/withdrawals/:id/fail. The tailor reads the reason. An
  // empty box sends none, and the server gives a general one.
  Future<bool> failWithdrawal(String id, String reason) => _do(() => _api.put(
        '/admin/withdrawals/${_path(id)}/fail',
        {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
      ));

  // GET /api/admin/payments/summary. Zeros when it fails.
  Future<PaymentSummary> getPaymentSummary() => _try(
        () async => PaymentSummary.fromJson(await _api.getMap('/admin/payments/summary')),
        const PaymentSummary(totalRevenue: 0, thisMonth: 0, pending: 0, refunded: 0),
      );

  // ── Disputes ──────────────────────────────────────────────
  // GET /api/admin/disputes?status=
  Future<List<AdminDispute>> getDisputes({String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/disputes', query: {'status': _lower(status)}),
          AdminDispute.fromJson,
        ),
        <AdminDispute>[],
      );

  // PUT /api/admin/disputes/:id/resolve
  // resolution is Refund, Warning or Dismiss.
  Future<bool> resolveDispute(String id, String resolution, String notes) => _do(() => _api.put(
        '/admin/disputes/${_path(id)}/resolve',
        {'resolution': resolution.toLowerCase(), 'notes': notes.trim()},
      ));

  // ── Reports ───────────────────────────────────────────────
  static const _rangeValues = {
    'Today': 'today',
    'This Week': 'thisWeek',
    'This Month': 'thisMonth',
    'Custom': 'custom',
  };

  // GET /api/admin/reports?range=
  // A Custom range also sends from and to, both days included. An empty
  // report when it fails.
  Future<AdminReport> getReports({String range = 'This Month', DateTime? from, DateTime? to}) {
    final value = _rangeValues[range] ?? 'thisMonth';
    return _try(
      () async => AdminReport.fromJson(
        await _api.getMap('/admin/reports', query: {
          'range': value,
          if (value == 'custom' && from != null) 'from': _day(from),
          if (value == 'custom' && to != null) 'to': _day(to),
        }),
        range,
      ),
      AdminReport(
        range: range,
        stats: _noStats,
        monthlyRevenue: const [],
        revenueByCategory: const [],
        topTailors: const [],
        orderStatusDistribution: const {},
      ),
    );
  }

  // ── Content moderation ────────────────────────────────────
  // GET /api/admin/content/designs
  Future<List<ContentItem>> getDesigns() => _try(
        () async => _listOf(await _api.getList('/admin/content/designs'), ContentItem.fromJson),
        <ContentItem>[],
      );

  // DELETE /api/admin/content/designs/:id
  Future<bool> removeDesign(String id) => _do(() => _api.delete('/admin/content/designs/${_path(id)}'));

  // GET /api/admin/content/reviews
  Future<List<ReviewItem>> getReviews() => _try(
        () async => _listOf(await _api.getList('/admin/content/reviews'), ReviewItem.fromJson),
        <ReviewItem>[],
      );

  // DELETE /api/admin/content/reviews/:id
  Future<bool> removeReview(String id) => _do(() => _api.delete('/admin/content/reviews/${_path(id)}'));

  // GET /api/admin/content/reports?status=
  Future<List<FlaggedItem>> getFlaggedContent({String? status}) => _try(
        () async => _listOf(
          await _api.getList('/admin/content/reports', query: {'status': _lower(status)}),
          FlaggedItem.fromJson,
        ),
        <FlaggedItem>[],
      );

  static const _actionValues = {
    'Remove Content': 'remove',
    'Issue Warning': 'warn',
    'Dismiss Report': 'dismiss',
  };

  // PUT /api/admin/content/reports/:id/resolve
  // action is "Remove Content", "Issue Warning" or "Dismiss Report".
  Future<bool> resolveFlaggedContent(String id, String action) => _do(() => _api.put(
        '/admin/content/reports/${_path(id)}/resolve',
        {'action': _actionValues[action] ?? action.toLowerCase()},
      ));

  // ── Coupons ───────────────────────────────────────────────
  // GET /api/admin/coupons
  Future<List<AdminCoupon>> getCoupons() => _try(
        () async => _listOf(await _api.getList('/admin/coupons'), AdminCoupon.fromJson),
        <AdminCoupon>[],
      );

  // POST /api/admin/coupons. null when it worked, otherwise the message for
  // the dialog, such as a code that already exists. [expiresOn] is the last
  // day the code works.
  Future<String?> createCoupon({
    required String code,
    required int percent,
    String? tailorId,
    int minAmount = 0,
    DateTime? expiresOn,
  }) =>
      _ask(() => _api.post('/admin/coupons', {
            'code': code.trim(),
            'percent': percent,
            if (tailorId != null) 'tailor_id': tailorId,
            'min_amount': minAmount,
            if (expiresOn != null) 'expires_on': _day(expiresOn),
          }));

  // PUT /api/admin/coupons/:code
  Future<bool> setCouponActive(String code, bool active) =>
      _do(() => _api.put('/admin/coupons/${_path(code)}', {'active': active}));

  // DELETE /api/admin/coupons/:code
  Future<bool> deleteCoupon(String code) => _do(() => _api.delete('/admin/coupons/${_path(code)}'));

  // ── Notification bell ─────────────────────────────────────
  // GET /api/admin/notifications. Nothing when it fails, without a message:
  // the other calls already report a server that cannot be reached, and the
  // bell asks again on the next move.
  Future<AdminNotifications> getNotifications() async {
    try {
      return AdminNotifications.fromJson(await _api.getMap('/admin/notifications'));
    } on ApiException catch (e) {
      if (e.status == 401) _errors.add(e);
      return AdminNotifications.empty;
    } catch (_) {
      return AdminNotifications.empty;
    }
  }

  // ── Server health ─────────────────────────────────────────
  // GET /api/health, for the About box. null when the server cannot be
  // reached, which the box shows itself.
  Future<ServerHealth?> getHealth() async {
    try {
      return ServerHealth.fromJson(await _api.getMap('/health'));
    } catch (_) {
      return null;
    }
  }

  // ── Settings ──────────────────────────────────────────────
  // GET /api/admin/settings. null when it fails, so the screen never shows
  // stand-in values that a change would then save.
  Future<AdminSettings?> getSettings() async {
    final settings = await _try<AdminSettings?>(
      () async => AdminSettings.fromJson(await _api.getMap('/admin/settings')),
      null,
    );
    if (settings != null) sessionTimeout.value = settings.sessionTimeout;
    return settings;
  }

  // PUT /api/admin/settings
  // Categories are not part of this call. They change through the two
  // category endpoints below.
  Future<bool> updateSettings(AdminSettings settings) async {
    final saved = await _do(() => _api.put('/admin/settings', settings.toJson()));
    if (saved) sessionTimeout.value = settings.sessionTimeout;
    return saved;
  }

  // POST /api/admin/settings/categories
  Future<bool> addCategory(String name) =>
      _do(() => _api.post('/admin/settings/categories', {'name': name.trim()}));

  // DELETE /api/admin/settings/categories/:name
  Future<bool> removeCategory(String name) =>
      _do(() => _api.delete('/admin/settings/categories/${_path(name)}'));

  // ── Helpers ───────────────────────────────────────────────
  // A filter label as the API value: Active -> active. All and null send nothing.
  static String? _lower(String? label) =>
      label == null || label == 'All' ? null : label.toLowerCase();

  // A date as YYYY-MM-DD.
  static String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
