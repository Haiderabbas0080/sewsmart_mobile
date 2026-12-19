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

  PendingVerification({
    required this.id,
    required this.name,
    required this.phone,
    required this.city,
    required this.role,
    required this.submittedDate,
    required this.status,
    required this.documentsSubmitted,
  });

  factory PendingVerification.fromJson(Map<String, dynamic> j) => PendingVerification(
    id: j['id'],
    name: j['name'] ?? '',
    phone: j['phone'] ?? '',
    city: j['city'] ?? '',
    role: j['role'] ?? 'tailor',
    submittedDate: dateLabel(j['submitted_at']),
    status: titleCase(j['status'] ?? 'pending'),
    documentsSubmitted: j['documents_submitted'] ?? false,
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
  );
}

class AdminPayment {
  final String id;
  final String orderId;
  final String customerName;
  final String tailorName;
  final double amount;
  final String method;
  final String status;
  final String date;

  const AdminPayment({
    required this.id,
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

  ContentItem({
    required this.id,
    required this.creator,
    required this.title,
    required this.type,
    required this.status,
    required this.date,
  });

  factory ContentItem.fromJson(Map<String, dynamic> j) => ContentItem(
    id: j['id'],
    creator: j['creator_name'] ?? '',
    title: j['title'] ?? '',
    type: j['type'] ?? 'design',
    status: titleCase(j['status'] ?? 'active'),
    date: dateLabel(j['created_at']),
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

  const AdminAuthResult({
    required this.success,
    this.token,
    this.name,
    this.email,
    this.error,
  });
}

class PaymentSummary {
  final double totalRevenue;
  final double thisMonth;
  final double pending;
  final double refunded;

  const PaymentSummary({
    required this.totalRevenue,
    required this.thisMonth,
    required this.pending,
    required this.refunded,
  });

  factory PaymentSummary.fromJson(Map<String, dynamic> j) => PaymentSummary(
    totalRevenue: money(j['total_revenue']),
    thisMonth: money(j['this_month']),
    pending: money(j['pending']),
    refunded: money(j['refunded']),
  );
}

class AdminReport {
  final String range;
  final PlatformStats stats;
  final List<MonthlyRevenue> monthlyRevenue;
  final List<CategoryRevenue> revenueByCategory;
  final List<TopTailor> topTailors;
  final Map<String, int> orderStatusDistribution;

  const AdminReport({
    required this.range,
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

  // Categories are not sent: they change through their own two calls.
  Map<String, dynamic> toJson() => {
    'commission_rate': commissionRate,
    'notify_new_order': notifyNewOrder,
    'notify_order_complete': notifyOrderComplete,
    'notify_new_verification': notifyNewVerification,
    'notify_dispute': notifyDispute,
    'notify_payment': notifyPayment,
    'notify_marketing': notifyMarketing,
    'two_fa_enabled': twoFaEnabled,
    'session_timeout': sessionTimeout,
  };
}

// ── Values and labels ─────────────────────────────────────────────────────────

// A JSON number as a double. Whole numbers arrive as int.
double money(dynamic value) => value == null ? 0 : (value as num).toDouble();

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

const paymentMethodLabels = {'jazzCash': 'JazzCash', 'easyPaisa': 'EasyPaisa', 'bank': 'Bank', 'card': 'Card'};
const paymentStatusLabels = {'completed': 'Paid', 'pending': 'Processing', 'refunded': 'Refunded', 'failed': 'Failed'};

// The API value of a label, for filters: Paid -> completed.
String? valueOf(Map<String, String> labels, String? label) {
  if (label == null || label == 'All') return null;
  for (final entry in labels.entries) {
    if (entry.value == label) return entry.key;
  }
  return label;
}
