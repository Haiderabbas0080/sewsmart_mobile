// ─── Admin Models ─────────────────────────────────────────────────────────────
// The API sends values such as inProgress, completed and jazzCash, and ISO
// dates (docs/API.md section 2). The admin screens show labels such as
// In Progress, Paid and JazzCash, and dates as 2026-12-19, so each fromJson
// converts them with the helpers at the end of this file.

class PlatformStats {
  final int totalUsers;
  final int totalOrders;
  final double totalRevenue;
  final int activeOrders;
  final int pendingVerifications;
  final int registeredTailors;
  final int openDisputes;
  final double thisMonthRevenue;
  final double lastMonthRevenue;
  final double averageTailorRating;
  // Withdrawals waiting to be paid, and content reports waiting for review.
  final int pendingWithdrawals;
  final int pendingReports;
  // The period: this month on the dashboard, the chosen range in a report.
  // newUsers, newTailors and newOrders joined or were placed in it.
  final int newUsers;
  final int newTailors;
  final int newOrders;
  // Percent against the same stretch of the period before. null when there is
  // nothing to compare with (docs/API.md 4.3).
  final double? ordersChange;
  final double? revenueChange;

  const PlatformStats({
    required this.totalUsers,
    required this.totalOrders,
    required this.totalRevenue,
    required this.activeOrders,
    required this.pendingVerifications,
    required this.registeredTailors,
    required this.openDisputes,
    required this.thisMonthRevenue,
    required this.lastMonthRevenue,
    required this.averageTailorRating,
    this.pendingWithdrawals = 0,
    this.pendingReports = 0,
    this.newUsers = 0,
    this.newTailors = 0,
    this.newOrders = 0,
    this.ordersChange,
    this.revenueChange,
  });

  factory PlatformStats.fromJson(Map<String, dynamic> j) => PlatformStats(
    totalUsers: j['total_users'] ?? 0,
    totalOrders: j['total_orders'] ?? 0,
    totalRevenue: money(j['total_revenue']),
    activeOrders: j['active_orders'] ?? 0,
    pendingVerifications: j['pending_verifications'] ?? 0,
    registeredTailors: j['registered_tailors'] ?? 0,
    openDisputes: j['open_disputes'] ?? 0,
    thisMonthRevenue: money(j['this_month_revenue']),
    lastMonthRevenue: money(j['last_month_revenue']),
    averageTailorRating: money(j['average_tailor_rating']),
    pendingWithdrawals: j['pending_withdrawals'] ?? 0,
    pendingReports: j['pending_reports'] ?? 0,
    newUsers: j['new_users'] ?? 0,
    newTailors: j['new_tailors'] ?? 0,
    newOrders: j['new_orders'] ?? 0,
    ordersChange: changeOf(j['orders_change']),
    revenueChange: changeOf(j['revenue_change']),
  );
}

class MonthlyRevenue {
  final String month;
  final double revenue;

  const MonthlyRevenue({required this.month, required this.revenue});

  // month comes as 2026-07 and is shown as Jul.
  factory MonthlyRevenue.fromJson(Map<String, dynamic> j) => MonthlyRevenue(
    month: monthLabel(j['month'] as String? ?? ''),
    revenue: money(j['revenue']),
  );
}

class CategoryRevenue {
  final String category;
  final double amount;
  final int color;

  const CategoryRevenue({
    required this.category,
    required this.amount,
    required this.color,
  });

  // The API has no colours, so each category takes the next one of these.
  static const palette = [0xFF7C3AED, 0xFF0D9488, 0xFF3B4FCC, 0xFFEA580C, 0xFFDB2777, 0xFF16A34A, 0xFFCA8A04];

  factory CategoryRevenue.fromJson(Map<String, dynamic> j, int index) => CategoryRevenue(
    category: j['category'] ?? '',
    amount: money(j['amount']),
    color: palette[index % palette.length],
  );
}

class AdminUser {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String city;
  final String role;
  String status;
  final String joinDate;
  final int totalOrders;
  final double totalSpent;

  AdminUser({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.city,
    required this.role,
    required this.status,
    required this.joinDate,
    required this.totalOrders,
    required this.totalSpent,
  });

  factory AdminUser.fromJson(Map<String, dynamic> j) => AdminUser(
    id: j['id'],
    name: j['name'] ?? '',
    email: j['email'] ?? '',
    phone: j['phone'] ?? '',
    city: j['city'] ?? '',
    role: j['role'] ?? 'customer',
    status: titleCase(j['status'] ?? 'active'),
    joinDate: dateLabel(j['created_at']),
    totalOrders: j['total_orders'] ?? 0,
    totalSpent: money(j['total_spent']),
  );
}

class AdminTailor {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String city;
  final String category;
  String status;
  final bool isVerified;
  final String joinDate;
  final int totalOrders;
  final double rating;
  final double revenue;

  AdminTailor({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.city,
    required this.category,
    required this.status,
    required this.isVerified,
    required this.joinDate,
    required this.totalOrders,
    required this.rating,
    required this.revenue,
  });

  // name is the shop name.
  factory AdminTailor.fromJson(Map<String, dynamic> j) => AdminTailor(
    id: j['id'],
    name: j['name'] ?? '',
    email: j['email'] ?? '',
    phone: j['phone'] ?? '',
    city: j['city'] ?? '',
    category: j['category'] ?? 'General',
    status: titleCase(j['status'] ?? 'active'),
    isVerified: j['is_verified'] ?? false,
    joinDate: dateLabel(j['created_at']),
    totalOrders: j['total_orders'] ?? 0,
    rating: money(j['rating']),
    revenue: money(j['revenue']),
  );
}

class PendingVerification {
  final String id;
  final String name;
  final String phone;
  final String city;
  final String role;
  final String submittedDate;
  String status;
  final bool documentsSubmitted;
  final String cnicNumber;
  final List<VerificationDocument> documents;
  // New documents of a tailor who is verified already.
  final bool isUpdate;

  PendingVerification({
    required this.id,
    required this.name,
    required this.phone,
    required this.city,
    required this.role,
    required this.submittedDate,
    required this.status,
    required this.documentsSubmitted,
    this.cnicNumber = '',
    this.documents = const [],
    this.isUpdate = false,
  });

  // The uploaded file of one document type, or null.
  VerificationDocument? document(String type) {
    for (final d in documents) {
      if (d.type == type && d.url.isNotEmpty) return d;
    }
    return null;
  }

  factory PendingVerification.fromJson(Map<String, dynamic> j) => PendingVerification(
    id: j['id'],
    name: j['name'] ?? '',
    phone: j['phone'] ?? '',
    city: j['city'] ?? '',
    role: j['role'] ?? 'tailor',
    submittedDate: dateLabel(j['submitted_at']),
    status: titleCase(j['status'] ?? 'pending'),
    documentsSubmitted: j['documents_submitted'] ?? false,
    cnicNumber: j['cnic_number'] ?? '',
    isUpdate: j['is_update'] ?? false,
    documents: [
      for (final d in (j['documents'] ?? const []) as List)
        VerificationDocument.fromJson(Map<String, dynamic>.from(d as Map)),
    ],
  );
}

// One verification document: cnicFront, cnicBack or businessProof, and the
// address of its file. The demo requests have no files, so url is empty.
class VerificationDocument {
  final String type;
  // Opens only with the admin's token (ApiClient.getFile).
  final String url;
  final bool isPdf;

  const VerificationDocument({required this.type, required this.url, this.isPdf = false});

  factory VerificationDocument.fromJson(Map<String, dynamic> j) => VerificationDocument(
        type: j['type'] ?? '',
        url: j['url'] ?? '',
        isPdf: j['content_type'] == 'application/pdf',
      );
}

class AdminOrder {
  final String id;
  final String customerId;
  final String customerName;
  final String tailorId;
  final String tailorName;
  final String garment;
  final double amount;
  String status;
  final String date;
  final String city;
  // The API status, such as qualityCheck, for the timeline.
  final String statusValue;
  final String measurements;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  // When each step happened. null for a step not reached or skipped.
  final DateTime? acceptedAt;
  final DateTime? startedAt;
  final DateTime? checkedAt;
  final DateTime? readyAt;
  final DateTime? deliveredAt;
  final DateTime? completedAt;
  final String? rejectionReason;
  final String? cancelledBy;

  AdminOrder({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.tailorId,
    required this.tailorName,
    required this.garment,
    required this.amount,
    required this.status,
    required this.date,
    required this.city,
    this.statusValue = '',
    this.measurements = '',
    this.notes,
    this.createdAt,
    this.updatedAt,
    this.acceptedAt,
    this.startedAt,
    this.checkedAt,
    this.readyAt,
    this.deliveredAt,
    this.completedAt,
    this.rejectionReason,
    this.cancelledBy,
  });

  factory AdminOrder.fromJson(Map<String, dynamic> j) => AdminOrder(
    id: j['id'],
    customerId: j['customer_id'] ?? '',
    customerName: j['customer_name'] ?? '',
    tailorId: j['tailor_id'] ?? '',
    tailorName: j['tailor_name'] ?? '',
    garment: j['garment_type'] ?? '',
    amount: money(j['amount']),
    status: orderStatusLabel(j['status'] ?? ''),
    date: dateLabel(j['created_at']),
    city: j['city'] ?? '',
    statusValue: j['status'] ?? '',
    measurements: j['measurements'] ?? '',
    notes: j['notes'] as String?,
    createdAt: parseDate(j['created_at']),
    updatedAt: parseDate(j['updated_at']),
    acceptedAt: parseDate(j['accepted_at']),
    startedAt: parseDate(j['started_at']),
    checkedAt: parseDate(j['checked_at']),
    readyAt: parseDate(j['ready_at']),
    deliveredAt: parseDate(j['delivered_at']),
    completedAt: parseDate(j['completed_at']),
    rejectionReason: j['rejection_reason'] as String?,
    cancelledBy: j['cancelled_by'] as String?,
  );
}

class AdminPayment {
  final String id;
  // The payment provider's reference, such as TXN-8001.
  final String transactionId;
  final String orderId;
  final String customerName;
  final String tailorName;
  final double amount;
  final String method;
  final String status;
  final String date;

  const AdminPayment({
    required this.id,
    this.transactionId = '',
    required this.orderId,
    required this.customerName,
    required this.tailorName,
    required this.amount,
    required this.method,
    required this.status,
    required this.date,
  });

  factory AdminPayment.fromJson(Map<String, dynamic> j) => AdminPayment(
    id: j['id'],
    transactionId: j['transaction_id'] ?? '',
    orderId: j['order_id'] ?? '',
    customerName: j['customer_name'] ?? '',
    tailorName: j['tailor_name'] ?? '',
    amount: money(j['amount']),
    method: paymentMethodLabels[j['method']] ?? (j['method'] ?? ''),
    status: paymentStatusLabels[j['status']] ?? titleCase(j['status'] ?? ''),
    date: dateLabel(j['created_at']),
  );
}

class AdminDispute {
  final String id;
  final String orderId;
  final String customerName;
  final String tailorName;
  final String issue;
  final double amount;
  final String dateRaised;
  String status;
  String? resolution;

  AdminDispute({
    required this.id,
    required this.orderId,
    required this.customerName,
    required this.tailorName,
    required this.issue,
    required this.amount,
    required this.dateRaised,
    required this.status,
    this.resolution,
  });

  // resolution is shown as "Refund: the notes".
  factory AdminDispute.fromJson(Map<String, dynamic> j) {
    final resolution = j['resolution'] as String?;
    final notes = (j['resolution_notes'] as String?) ?? '';
    return AdminDispute(
      id: j['id'],
      orderId: j['order_id'] ?? '',
      customerName: j['customer_name'] ?? '',
      tailorName: j['tailor_name'] ?? '',
      issue: j['issue'] ?? '',
      amount: money(j['amount']),
      dateRaised: dateLabel(j['created_at']),
      status: titleCase(j['status'] ?? 'open'),
      resolution: resolution == null ? null : (notes.isEmpty ? titleCase(resolution) : '${titleCase(resolution)}: $notes'),
    );
  }
}

class TopTailor {
  final String id;
  final String name;
  final String city;
  final int orders;
  final double rating;
  final double revenue;
  final double completionRate;

  const TopTailor({
    required this.id,
    required this.name,
    required this.city,
    required this.orders,
    required this.rating,
    required this.revenue,
    required this.completionRate,
  });

  // completion_rate is a percentage, such as 75.
  factory TopTailor.fromJson(Map<String, dynamic> j) => TopTailor(
    id: j['id'],
    name: j['name'] ?? '',
    city: j['city'] ?? '',
    orders: j['total_orders'] ?? 0,
    rating: money(j['rating']),
    revenue: money(j['revenue']),
    completionRate: money(j['completion_rate']),
  );
}

class ContentItem {
  final String id;
  final String creator;
  final String title;
  final String type;
  String status;
  final String date;
  final String imageUrl;

  ContentItem({
    required this.id,
    required this.creator,
    required this.title,
    required this.type,
    required this.status,
    required this.date,
    this.imageUrl = '',
  });

  factory ContentItem.fromJson(Map<String, dynamic> j) => ContentItem(
    id: j['id'],
    creator: j['creator_name'] ?? '',
    title: j['title'] ?? '',
    type: j['type'] ?? 'design',
    status: titleCase(j['status'] ?? 'active'),
    date: dateLabel(j['created_at']),
    imageUrl: j['image_url'] ?? '',
  );
}

class ReviewItem {
  final String id;
  final String customer;
  final String tailor;
  final int rating;
  final String comment;
  final String date;
  String status;

  ReviewItem({
    required this.id,
    required this.customer,
    required this.tailor,
    required this.rating,
    required this.comment,
    required this.date,
    required this.status,
  });

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
    id: j['id'],
    customer: j['customer_name'] ?? '',
    tailor: j['tailor_name'] ?? '',
    rating: (j['rating'] as num? ?? 0).round(),
    comment: j['comment'] ?? '',
    date: dateLabel(j['created_at']),
    status: titleCase(j['status'] ?? 'published'),
  );
}

class FlaggedItem {
  final String id;
  final String reporter;
  final String reportedItem;
  final String reason;
  final String date;
  String status;

  FlaggedItem({
    required this.id,
    required this.reporter,
    required this.reportedItem,
    required this.reason,
    required this.date,
    required this.status,
  });

  factory FlaggedItem.fromJson(Map<String, dynamic> j) => FlaggedItem(
    id: j['id'],
    reporter: j['reporter_name'] ?? '',
    reportedItem: j['reported_item'] ?? '',
    reason: j['reason'] ?? '',
    date: dateLabel(j['created_at']),
    status: titleCase(j['status'] ?? 'pending'),
  );
}

class AdminAuthResult {
  final bool success;
  final String? token;
  final String? name;
  final String? email;
  final String? error;
  // The password was right and two-factor sign-in is on, so the code from
  // the authenticator app is needed too.
  final bool twoFactorRequired;

  const AdminAuthResult({
    required this.success,
    this.token,
    this.name,
    this.email,
    this.error,
    this.twoFactorRequired = false,
  });
}

class PaymentSummary {
  final double totalRevenue;
  final double thisMonth;
  final double pending;
  final double refunded;
  // This month against the same days of last month, in percent. null when
  // there is nothing to compare with.
  final double? thisMonthChange;

  const PaymentSummary({
    required this.totalRevenue,
    required this.thisMonth,
    required this.pending,
    required this.refunded,
    this.thisMonthChange,
  });

  factory PaymentSummary.fromJson(Map<String, dynamic> j) => PaymentSummary(
    totalRevenue: money(j['total_revenue']),
    thisMonth: money(j['this_month']),
    pending: money(j['pending']),
    refunded: money(j['refunded']),
    thisMonthChange: changeOf(j['this_month_change']),
  );
}

class AdminReport {
  final String range;
  // The first moment of the range and the end, which is not included.
  final DateTime? from;
  final DateTime? to;
  final PlatformStats stats;
  final List<MonthlyRevenue> monthlyRevenue;
  final List<CategoryRevenue> revenueByCategory;
  final List<TopTailor> topTailors;
  final Map<String, int> orderStatusDistribution;

  const AdminReport({
    required this.range,
    this.from,
    this.to,
    required this.stats,
    required this.monthlyRevenue,
    required this.revenueByCategory,
    required this.topTailors,
    required this.orderStatusDistribution,
  });

  // The nine order statuses are grouped into the four bars of the report,
  // the same way as the four tabs of the Orders screen.
  factory AdminReport.fromJson(Map<String, dynamic> j, String rangeLabel) {
    final counts = <String, int>{};
    final raw = Map<String, dynamic>.from((j['order_status_distribution'] ?? {}) as Map);
    raw.forEach((status, count) {
      final label = orderStatusLabel(status);
      counts[label] = (counts[label] ?? 0) + ((count as num?)?.toInt() ?? 0);
    });
    final categories = (j['revenue_by_category'] ?? []) as List;
    return AdminReport(
      range: rangeLabel,
      from: parseDate(j['from']),
      to: parseDate(j['to']),
      stats: PlatformStats.fromJson(Map<String, dynamic>.from(j['stats'] as Map)),
      monthlyRevenue: [
        for (final m in (j['monthly_revenue'] ?? []) as List)
          MonthlyRevenue.fromJson(Map<String, dynamic>.from(m as Map)),
      ],
      revenueByCategory: [
        for (var i = 0; i < categories.length; i++)
          CategoryRevenue.fromJson(Map<String, dynamic>.from(categories[i] as Map), i),
      ],
      topTailors: [
        for (final t in (j['top_tailors'] ?? []) as List)
          TopTailor.fromJson(Map<String, dynamic>.from(t as Map)),
      ],
      orderStatusDistribution: counts,
    );
  }
}

class AdminSettings {
  double commissionRate;
  final List<String> categories;
  bool notifyNewOrder;
  bool notifyOrderComplete;
  bool notifyNewVerification;
  bool notifyDispute;
  bool notifyPayment;
  bool notifyMarketing;
  bool twoFaEnabled;
  int sessionTimeout;

  AdminSettings({
    required this.commissionRate,
    required this.categories,
    required this.notifyNewOrder,
    required this.notifyOrderComplete,
    required this.notifyNewVerification,
    required this.notifyDispute,
    required this.notifyPayment,
    required this.notifyMarketing,
    required this.twoFaEnabled,
    required this.sessionTimeout,
  });

  factory AdminSettings.fromJson(Map<String, dynamic> j) => AdminSettings(
    commissionRate: money(j['commission_rate']),
    categories: List<String>.from(j['categories'] ?? const []),
    notifyNewOrder: j['notify_new_order'] ?? false,
    notifyOrderComplete: j['notify_order_complete'] ?? false,
    notifyNewVerification: j['notify_new_verification'] ?? false,
    notifyDispute: j['notify_dispute'] ?? false,
    notifyPayment: j['notify_payment'] ?? false,
    notifyMarketing: j['notify_marketing'] ?? false,
    twoFaEnabled: j['two_fa_enabled'] ?? false,
    sessionTimeout: j['session_timeout'] ?? 30,
  );

  // Categories are not sent: they change through their own two calls. Nor
  // is two_fa_enabled, which changes through the two-factor calls.
  Map<String, dynamic> toJson() => {
    'commission_rate': commissionRate,
    'notify_new_order': notifyNewOrder,
    'notify_order_complete': notifyOrderComplete,
    'notify_new_verification': notifyNewVerification,
    'notify_dispute': notifyDispute,
    'notify_payment': notifyPayment,
    'notify_marketing': notifyMarketing,
    'session_timeout': sessionTimeout,
  };
}

// ── Payouts (docs/API.md 4.12) ────────────────────────────────────────────────

// Where a tailor wants the money: a JazzCash or Easypaisa wallet, or a bank account.
class PayoutAccountInfo {
  final String type;
  final String accountNumber;
  final String accountName;
  final String? bankName;
  final String? iban;

  const PayoutAccountInfo({
    required this.type,
    required this.accountNumber,
    required this.accountName,
    this.bankName,
    this.iban,
  });

  factory PayoutAccountInfo.fromJson(Map<String, dynamic> j) => PayoutAccountInfo(
    type: j['type'] ?? '',
    accountNumber: j['account_number'] ?? '',
    accountName: j['account_name'] ?? '',
    bankName: j['bank_name'] as String?,
    iban: j['iban'] as String?,
  );

  // JazzCash, Easypaisa, or the bank's name.
  String get label => type == 'bank' ? (bankName ?? 'Bank') : (paymentMethodLabels[type] ?? titleCase(type));
}

class AdminWithdrawal {
  final String id;
  final String tailorId;
  final String tailorName;
  final String ownerName;
  final String phone;
  final double amount;
  // Pending, Paid or Failed.
  String status;
  final DateTime? requestedAt;
  final DateTime? paidAt;
  final DateTime? failedAt;
  final String? failureReason;
  final PayoutAccountInfo? account;

  AdminWithdrawal({
    required this.id,
    required this.tailorId,
    required this.tailorName,
    required this.ownerName,
    required this.phone,
    required this.amount,
    required this.status,
    this.requestedAt,
    this.paidAt,
    this.failedAt,
    this.failureReason,
    this.account,
  });

  factory AdminWithdrawal.fromJson(Map<String, dynamic> j) => AdminWithdrawal(
    id: j['id'],
    tailorId: j['tailor_id'] ?? '',
    tailorName: j['tailor_name'] ?? '',
    ownerName: j['owner_name'] ?? '',
    phone: j['phone'] ?? '',
    amount: money(j['amount']),
    status: titleCase(j['status'] ?? 'pending'),
    requestedAt: parseDate(j['requested_at']),
    paidAt: parseDate(j['paid_at']),
    failedAt: parseDate(j['failed_at']),
    failureReason: j['failure_reason'] as String?,
    account: j['account'] == null ? null : PayoutAccountInfo.fromJson(Map<String, dynamic>.from(j['account'] as Map)),
  );
}

// ── Notification bell (docs/API.md 4.13) ──────────────────────────────────────

class AdminNotificationItem {
  // verifications, disputes, withdrawals, content_reports, new_orders,
  // completed_orders, payments or live_streams.
  final String type;
  final int count;
  final double? amount;

  const AdminNotificationItem({required this.type, required this.count, this.amount});

  factory AdminNotificationItem.fromJson(Map<String, dynamic> j) => AdminNotificationItem(
    type: j['type'] ?? '',
    count: (j['count'] as num? ?? 0).toInt(),
    amount: j['amount'] == null ? null : money(j['amount']),
  );
}

class AdminNotifications {
  final int total;
  final List<AdminNotificationItem> items;

  const AdminNotifications({required this.total, required this.items});

  static const empty = AdminNotifications(total: 0, items: []);

  factory AdminNotifications.fromJson(Map<String, dynamic> j) => AdminNotifications(
    total: (j['total'] as num? ?? 0).toInt(),
    items: [
      for (final item in (j['items'] ?? const []) as List)
        AdminNotificationItem.fromJson(Map<String, dynamic>.from(item as Map)),
    ],
  );
}

// ── Coupons (docs/API.md 4.14) ────────────────────────────────────────────────

class AdminCoupon {
  final String code;
  final int percent;
  final String? tailorId;
  final String? tailorName;
  final double minAmount;
  final DateTime? expiresAt;
  bool active;
  // Active, Inactive or Expired.
  String status;
  final int timesUsed;

  AdminCoupon({
    required this.code,
    required this.percent,
    this.tailorId,
    this.tailorName,
    required this.minAmount,
    this.expiresAt,
    required this.active,
    required this.status,
    required this.timesUsed,
  });

  factory AdminCoupon.fromJson(Map<String, dynamic> j) => AdminCoupon(
    code: j['code'] ?? '',
    percent: (j['percent'] as num? ?? 0).toInt(),
    tailorId: j['tailor_id'] as String?,
    tailorName: j['tailor_name'] as String?,
    minAmount: money(j['min_amount']),
    expiresAt: parseDate(j['expires_at']),
    active: j['active'] ?? false,
    status: titleCase(j['status'] ?? 'active'),
    timesUsed: (j['times_used'] as num? ?? 0).toInt(),
  );
}

// ── Server health (GET /api/health) ───────────────────────────────────────────

class ServerHealth {
  final String version;
  // mongodb or memory.
  final String database;
  final String? databaseName;
  final DateTime? startedAt;

  const ServerHealth({required this.version, required this.database, this.databaseName, this.startedAt});

  bool get usesMongo => database == 'mongodb';

  factory ServerHealth.fromJson(Map<String, dynamic> j) => ServerHealth(
    version: j['version'] ?? '',
    database: j['database'] ?? 'memory',
    databaseName: j['database_name'] as String?,
    startedAt: parseDate(j['started_at']),
  );
}

// ── Two-factor sign-in (docs/API.md 4.2) ──────────────────────────────────────

class TwoFactorSetup {
  // For typing into the authenticator app by hand.
  final String secret;
  final String otpauthUrl;
  // The QR code as a data: URL of a GIF image.
  final String qrCode;

  const TwoFactorSetup({required this.secret, required this.otpauthUrl, required this.qrCode});

  factory TwoFactorSetup.fromJson(Map<String, dynamic> j) => TwoFactorSetup(
    secret: j['secret'] ?? '',
    otpauthUrl: j['otpauth_url'] ?? '',
    qrCode: j['qr_code'] ?? '',
  );
}

// ── Values and labels ─────────────────────────────────────────────────────────

// A JSON number as a double. Whole numbers arrive as int.
double money(dynamic value) => value == null ? 0 : (value as num).toDouble();

// A change in percent, or null when the API has nothing to compare with.
double? changeOf(dynamic value) => value == null ? null : (value as num).toDouble();

// An ISO date as a DateTime in the computer's time zone, or null.
DateTime? parseDate(dynamic iso) => iso is String && iso.isNotEmpty ? DateTime.tryParse(iso)?.toLocal() : null;

// active -> Active
String titleCase(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

// An ISO date as 2026-12-19, in the computer's time zone.
String dateLabel(dynamic iso) {
  if (iso is! String || iso.isEmpty) return '';
  final date = DateTime.tryParse(iso)?.toLocal();
  if (date == null) return '';
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// 2026-07 -> Jul
String monthLabel(String yearMonth) {
  final month = int.tryParse(yearMonth.split('-').last);
  return month == null || month < 1 || month > 12 ? yearMonth : _monthNames[month - 1];
}

// The Orders screen has four tabs for the nine API statuses
// (docs/API.md section 2): Pending, In Progress, Completed and Cancelled.
String orderStatusLabel(String value) {
  switch (value) {
    case 'pending':
      return 'Pending';
    case 'accepted':
    case 'inProgress':
    case 'qualityCheck':
    case 'readyForDelivery':
      return 'In Progress';
    case 'delivered':
    case 'completed':
      return 'Completed';
    case 'rejected':
    case 'cancelled':
      return 'Cancelled';
    default:
      return titleCase(value);
  }
}

const paymentMethodLabels = {'jazzCash': 'JazzCash', 'easyPaisa': 'Easypaisa', 'bank': 'Bank', 'card': 'Card'};
const paymentStatusLabels = {'completed': 'Paid', 'pending': 'Processing', 'refunded': 'Refunded', 'failed': 'Failed'};

// The API value of a label, for filters: Paid -> completed.
String? valueOf(Map<String, String> labels, String? label) {
  if (label == null || label == 'All') return null;
  for (final entry in labels.entries) {
    if (entry.value == label) return entry.key;
  }
  return label;
}
