// ─── All App Models ───────────────────────────────────────────────────────────

export 'user_model.dart';

// ── Tailor Profile ────────────────────────────────────────────────────────────
class TailorModel {
  final String id, name, category, city, bio;
  final String userAvatar;
  final double rating, priceFrom;
  final int totalOrders;
  final List<String> specialties;
  final bool isVerified;
  final List<String> portfolio;
  final int experienceYears;

  const TailorModel({
    required this.id, required this.name, required this.category,
    required this.city, required this.bio, required this.userAvatar,
    required this.rating, required this.priceFrom, required this.totalOrders,
    required this.specialties, required this.isVerified, this.portfolio = const [],
    this.experienceYears = 0,
  });

  factory TailorModel.fromJson(Map<String, dynamic> j) => TailorModel(
    id: j['id'], name: j['name'], category: j['category'], city: j['city'],
    bio: j['bio'] ?? '', userAvatar: j['avatar'] ?? '',
    rating: (j['rating'] as num).toDouble(),
    priceFrom: (j['price_from'] as num).toDouble(),
    totalOrders: j['total_orders'] ?? 0,
    specialties: List<String>.from(j['specialties'] ?? []),
    isVerified: j['is_verified'] ?? false,
    portfolio: List<String>.from(j['portfolio'] ?? []),
    experienceYears: j['experience_years'] ?? 0,
  );
}

// ── Order ─────────────────────────────────────────────────────────────────────
enum OrderStatus { pending, accepted, rejected, inProgress, qualityCheck, readyForDelivery, delivered, completed, cancelled }

class OrderModel {
  final String id, customerId, tailorId, customerName, tailorName, garmentType;
  final OrderStatus status;
  final double amount;
  final String measurements;
  final bool hasDesignRef;
  // The link of the design picture the customer sent with the order, if any.
  final String? designRefUrl;
  final DateTime createdAt;
  final DateTime? scheduledPickup, scheduledDelivery;
  final String? notes;
  // From the order's delivery_schedule (docs/API.md 3.26): pending_reply,
  // confirmed or rescheduled, and the time slot the customer chose.
  final String? scheduleStatus, deliverySlot;
  // unpaid, paid or refunded (docs/API.md 3.5).
  final String paymentStatus;
  final double subtotal, discount;
  final String? couponCode;

  const OrderModel({
    required this.id, required this.customerId, required this.tailorId,
    required this.customerName, required this.tailorName,
    required this.garmentType, required this.status, required this.amount,
    required this.measurements, required this.createdAt,
    this.hasDesignRef = false, this.designRefUrl, this.scheduledPickup, this.scheduledDelivery,
    this.notes, this.scheduleStatus, this.deliverySlot,
    this.paymentStatus = 'paid', double? subtotal, this.discount = 0, this.couponCode,
  }) : subtotal = subtotal ?? amount;

  bool get isPaid => paymentStatus == 'paid';
  bool get isUnpaid => paymentStatus == 'unpaid';
  // A customer can still cancel while the tailor has not accepted.
  // The measurements by name, in inches. Orders placed in the app store them
  // as "C:36 W:30 H:38 L:42 S:15"; the sample orders as "36-30-38" (chest,
  // waist, hip). A value the order does not have is left out.
  Map<String, String> get measurementValues {
    const names = ['Chest', 'Waist', 'Hip', 'Length', 'Shoulder'];
    final raw = measurements.trim();
    final values = <String, String>{};
    if (raw.contains(':')) {
      const keys = {'C': 'Chest', 'W': 'Waist', 'H': 'Hip', 'L': 'Length', 'S': 'Shoulder'};
      for (final part in raw.split(RegExp(r'\s+'))) {
        final pair = part.split(':');
        final name = keys[pair.first];
        if (pair.length == 2 && name != null && pair[1].isNotEmpty) values[name] = pair[1];
      }
    } else {
      final parts = raw.split('-');
      for (var i = 0; i < parts.length && i < names.length; i++) {
        if (parts[i].trim().isNotEmpty) values[names[i]] = parts[i].trim();
      }
    }
    return {for (final name in names) if (values[name] != null) name: values[name]!};
  }

  // "Chest 36" · Waist 30" · ...", or the stored text if it cannot be read.
  String get measurementsText {
    final values = measurementValues;
    if (values.isEmpty) return measurements.trim();
    return values.entries.map((e) => '${e.key} ${e.value}"').join(' · ');
  }

  bool get canCancel => status == OrderStatus.pending;

  factory OrderModel.fromJson(Map<String, dynamic> j) {
    final schedule = j['delivery_schedule'] is Map
        ? Map<String, dynamic>.from(j['delivery_schedule'] as Map)
        : null;
    DateTime? day(String key) =>
        schedule?[key] == null ? null : DateTime.tryParse(schedule![key] as String);
    return OrderModel(
      id: j['id'], customerId: j['customer_id'], tailorId: j['tailor_id'],
      customerName: j['customer_name'], tailorName: j['tailor_name'],
      garmentType: j['garment_type'],
      status: OrderStatus.values.byName(j['status']),
      amount: (j['amount'] as num).toDouble(),
      measurements: j['measurements'] ?? '',
      createdAt: DateTime.parse(j['created_at']),
      hasDesignRef: j['has_design_ref'] ?? false,
      designRefUrl: j['design_ref_url'] as String?,
      notes: j['notes'],
      scheduledPickup: day('pickup_date'),
      scheduledDelivery: day('delivery_date'),
      scheduleStatus: schedule?['status'] as String?,
      deliverySlot: schedule?['delivery_slot'] as String?,
      paymentStatus: (j['payment_status'] as String?) ?? 'paid',
      subtotal: (j['subtotal'] as num?)?.toDouble(),
      discount: ((j['discount'] ?? 0) as num).toDouble(),
      couponCode: j['coupon_code'] as String?,
    );
  }

  // True once the customer has chosen a delivery time.
  bool get isScheduled => scheduleStatus == 'confirmed' || scheduleStatus == 'rescheduled';

  OrderModel copyWith({OrderStatus? status}) => OrderModel(
    id: id, customerId: customerId, tailorId: tailorId,
    customerName: customerName, tailorName: tailorName,
    garmentType: garmentType, status: status ?? this.status, amount: amount,
    measurements: measurements, createdAt: createdAt, hasDesignRef: hasDesignRef,
    designRefUrl: designRefUrl,
    scheduledPickup: scheduledPickup, scheduledDelivery: scheduledDelivery,
    notes: notes, scheduleStatus: scheduleStatus, deliverySlot: deliverySlot,
    paymentStatus: paymentStatus, subtotal: subtotal, discount: discount, couponCode: couponCode,
  );

  String get statusLabel {
    switch (status) {
      case OrderStatus.pending: return 'Pending';
      case OrderStatus.accepted: return 'Accepted';
      case OrderStatus.rejected: return 'Rejected';
      case OrderStatus.inProgress: return 'In Progress';
      case OrderStatus.qualityCheck: return 'Quality Check';
      case OrderStatus.readyForDelivery: return 'Ready';
      case OrderStatus.delivered: return 'Delivered';
      case OrderStatus.completed: return 'Completed';
      case OrderStatus.cancelled: return 'Cancelled';
    }
  }
}

// ── Payment ───────────────────────────────────────────────────────────────────
enum PaymentStatus { pending, completed, failed, refunded }
enum PaymentMethod { jazzCash, easyPaisa, bank, card }

class PaymentModel {
  final String id, orderId, customerId, tailorId;
  final double amount;
  final PaymentStatus status;
  final PaymentMethod method;
  final DateTime createdAt;
  final String? transactionId;

  const PaymentModel({
    required this.id, required this.orderId, required this.customerId,
    required this.tailorId, required this.amount, required this.status,
    required this.method, required this.createdAt, this.transactionId,
  });

  factory PaymentModel.fromJson(Map<String, dynamic> j) => PaymentModel(
    id: j['id'], orderId: j['order_id'], customerId: j['customer_id'],
    tailorId: j['tailor_id'], amount: (j['amount'] as num).toDouble(),
    status: PaymentStatus.values.byName(j['status']),
    method: PaymentMethod.values.byName(j['method']),
    createdAt: DateTime.parse(j['created_at']),
    transactionId: j['transaction_id'],
  );
}

// ── Message ───────────────────────────────────────────────────────────────────
enum MessageType { text, image, document }

class MessageModel {
  final String id, senderId, receiverId, text;
  final MessageType type;
  // The order the message was sent from, or null for one sent from the
  // tailor's profile. One chat holds the messages of all its orders.
  final String? orderId;
  // The link of the picture or PDF, for image and document messages.
  final String? fileUrl;
  final DateTime time;
  final bool isRead;

  const MessageModel({
    required this.id, required this.senderId, required this.receiverId,
    required this.text, required this.type, required this.time,
    this.orderId, this.fileUrl, this.isRead = false,
  });

  factory MessageModel.fromJson(Map<String, dynamic> j) => MessageModel(
    id: j['id'], senderId: j['sender_id'], receiverId: j['receiver_id'],
    text: j['text'] ?? '',
    type: MessageType.values.byName(j['type'] ?? 'text'),
    orderId: j['order_id'] as String?,
    fileUrl: j['file_url'] as String?,
    time: DateTime.parse(j['created_at']),
    isRead: j['is_read'] ?? false,
  );
}

// ── Notification ──────────────────────────────────────────────────────────────
class NotificationModel {
  final String id, title, body, type;
  // Where tapping leads: orderId for an order (its chat or tracking), chatWith
  // for a direct chat (the other user's id). Both null for account notices.
  final String? orderId, chatWith;
  final bool isRead;
  final DateTime createdAt;

  const NotificationModel({
    required this.id, required this.title, required this.body,
    required this.type, required this.isRead, required this.createdAt,
    this.orderId, this.chatWith,
  });

  factory NotificationModel.fromJson(Map<String, dynamic> j) => NotificationModel(
    id: j['id'], title: j['title'], body: j['body'] ?? '',
    type: j['type'] ?? '',
    orderId: j['order_id'] as String?,
    chatWith: j['chat_with'] as String?,
    isRead: j['is_read'] ?? false,
    createdAt: DateTime.parse(j['created_at']),
  );

  // The same notification marked read, keeping where it leads.
  NotificationModel asRead() => NotificationModel(
    id: id, title: title, body: body, type: type, isRead: true,
    createdAt: createdAt, orderId: orderId, chatWith: chatWith,
  );
}

// ── Delivery Schedule ─────────────────────────────────────────────────────────
class DeliveryScheduleModel {
  final String id, orderId, customerId, tailorId;
  final DateTime? preferredPickupDate, preferredDeliveryDate;
  final String? pickupTimeSlot, deliveryTimeSlot;
  final String status; // pending_reply, confirmed, rescheduled

  const DeliveryScheduleModel({
    required this.id, required this.orderId, required this.customerId,
    required this.tailorId, required this.status,
    this.preferredPickupDate, this.preferredDeliveryDate,
    this.pickupTimeSlot, this.deliveryTimeSlot,
  });
}

// ── Review ────────────────────────────────────────────────────────────────────
// orderId is the order the review is about. A customer reviews each order once.
class ReviewModel {
  final String id, customerId, tailorId, customerName, comment;
  final double rating;
  final DateTime createdAt;
  final String? orderId;

  const ReviewModel({
    required this.id, required this.customerId, required this.tailorId,
    required this.customerName, required this.comment,
    required this.rating, required this.createdAt, this.orderId,
  });

  factory ReviewModel.fromJson(Map<String, dynamic> j) => ReviewModel(
    id: j['id'], customerId: j['customer_id'], tailorId: j['tailor_id'],
    customerName: j['customer_name'], comment: j['comment'] ?? '',
    rating: (j['rating'] as num).toDouble(),
    createdAt: DateTime.parse(j['created_at']),
    orderId: j['order_id'],
  );
}

// ── Garment Pricing ───────────────────────────────────────────────────────────
// id is empty in the shared default list and set in a tailor's own price list.
class GarmentPricing {
  final String id;
  final String garment, estimatedTime;
  final double price;
  const GarmentPricing({this.id = '', required this.garment, required this.price, required this.estimatedTime});

  factory GarmentPricing.fromJson(Map<String, dynamic> j) => GarmentPricing(
    id: j['id'] ?? '', garment: j['garment'],
    price: (j['price'] as num).toDouble(),
    estimatedTime: j['estimated_time'] ?? '',
  );
}

// ── Portfolio Sample ──────────────────────────────────────────────────────────
class PortfolioItem {
  final String id, tailorId, title, imageUrl;
  final String status; // active, flagged
  final DateTime createdAt;

  const PortfolioItem({
    required this.id, required this.tailorId, required this.title,
    required this.imageUrl, required this.createdAt, this.status = 'active',
  });

  factory PortfolioItem.fromJson(Map<String, dynamic> j) => PortfolioItem(
    id: j['id'], tailorId: j['tailor_id'], title: j['title'] ?? '',
    imageUrl: j['image_url'] ?? '', status: j['status'] ?? 'active',
    createdAt: DateTime.parse(j['created_at']),
  );
}

// ── Coupon ────────────────────────────────────────────────────────────────────
class CouponResult {
  final String code, message;
  final bool valid;
  final double discountPercent, discountAmount;

  const CouponResult({
    required this.code, required this.valid, this.message = '',
    this.discountPercent = 0, this.discountAmount = 0,
  });

  factory CouponResult.fromJson(Map<String, dynamic> j) => CouponResult(
    code: j['code'] ?? '', valid: j['valid'] ?? false, message: j['message'] ?? '',
    discountPercent: ((j['discount_percent'] ?? 0) as num).toDouble(),
    discountAmount: ((j['discount_amount'] ?? 0) as num).toDouble(),
  );
}

// ── Saved Measurements ────────────────────────────────────────────────────────
class MeasurementModel {
  final String unit; // cm, in
  final double height, weight, chest, waist, hips, shoulder, armLength, inseam, neck, wrist;
  final DateTime? updatedAt;

  const MeasurementModel({
    required this.unit, required this.height, required this.weight,
    required this.chest, required this.waist, required this.hips,
    required this.shoulder, required this.armLength, required this.inseam,
    required this.neck, required this.wrist, this.updatedAt,
  });

  factory MeasurementModel.fromJson(Map<String, dynamic> j) => MeasurementModel(
    unit: j['unit'] ?? 'cm',
    height: (j['height'] as num).toDouble(), weight: (j['weight'] as num).toDouble(),
    chest: (j['chest'] as num).toDouble(), waist: (j['waist'] as num).toDouble(),
    hips: (j['hips'] as num).toDouble(), shoulder: (j['shoulder'] as num).toDouble(),
    armLength: (j['arm_length'] as num).toDouble(), inseam: (j['inseam'] as num).toDouble(),
    neck: (j['neck'] as num).toDouble(), wrist: (j['wrist'] as num).toDouble(),
    updatedAt: j['updated_at'] == null ? null : DateTime.parse(j['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'unit': unit, 'height': height, 'weight': weight, 'chest': chest,
    'waist': waist, 'hips': hips, 'shoulder': shoulder, 'arm_length': armLength,
    'inseam': inseam, 'neck': neck, 'wrist': wrist,
  };
}

// ── Saved Payment Method ──────────────────────────────────────────────────────
class SavedPaymentMethod {
  final String id;
  final String type; // jazzCash, easyPaisa, bank, card, cashOnDelivery
  final String detail, accountName;
  // A card's expiry as MM/YY, null for other types.
  final String? expiry;
  final bool isDefault;

  const SavedPaymentMethod({
    required this.id, required this.type, required this.detail,
    this.accountName = '', this.expiry, this.isDefault = false,
  });

  factory SavedPaymentMethod.fromJson(Map<String, dynamic> j) => SavedPaymentMethod(
    id: j['id'], type: j['type'], detail: j['detail'] ?? '',
    accountName: j['account_name'] ?? '', expiry: j['expiry'],
    isDefault: j['is_default'] ?? false,
  );

  SavedPaymentMethod copyWith({bool? isDefault}) => SavedPaymentMethod(
    id: id, type: type, detail: detail, accountName: accountName,
    expiry: expiry, isDefault: isDefault ?? this.isDefault,
  );
}

// ── Payout Account ────────────────────────────────────────────────────────────
class PayoutAccount {
  final String id;
  final String type; // jazzCash, easyPaisa, bank
  final String accountNumber, accountName;
  final String? bankName, iban;
  final bool isDefault;

  const PayoutAccount({
    required this.id, required this.type, required this.accountNumber,
    required this.accountName, this.bankName, this.iban, this.isDefault = false,
  });

  factory PayoutAccount.fromJson(Map<String, dynamic> j) => PayoutAccount(
    id: j['id'], type: j['type'], accountNumber: j['account_number'],
    accountName: j['account_name'] ?? '', bankName: j['bank_name'], iban: j['iban'],
    isDefault: j['is_default'] ?? false,
  );

  PayoutAccount copyWith({bool? isDefault}) => PayoutAccount(
    id: id, type: type, accountNumber: accountNumber, accountName: accountName,
    bankName: bankName, iban: iban, isDefault: isDefault ?? this.isDefault,
  );
}

// ── Withdrawal ────────────────────────────────────────────────────────────────
class WithdrawalModel {
  final String id;
  final String status; // pending, paid, failed
  final double amount;
  final DateTime requestedAt;
  final DateTime? paidAt;
  // Set when the admin could not send the money.
  final DateTime? failedAt;
  final String? failureReason;
  // Where the money goes, as the account was when the tailor asked.
  final PayoutAccount? account;

  const WithdrawalModel({
    required this.id, required this.amount, required this.status,
    required this.requestedAt, this.paidAt, this.failedAt, this.failureReason, this.account,
  });

  factory WithdrawalModel.fromJson(Map<String, dynamic> j) => WithdrawalModel(
    id: j['id'], amount: (j['amount'] as num).toDouble(), status: j['status'],
    requestedAt: DateTime.parse(j['requested_at']),
    paidAt: j['paid_at'] == null ? null : DateTime.parse(j['paid_at']),
    failedAt: j['failed_at'] == null ? null : DateTime.parse(j['failed_at']),
    failureReason: j['failure_reason'] as String?,
    account: j['account'] == null ? null : PayoutAccount.fromJson(Map<String, dynamic>.from(j['account'] as Map)),
  );
}

// ── Chat Conversation ─────────────────────────────────────────────────────────
// One conversation per order, between its customer and its tailor.
class ConversationModel {
  // One conversation per person. orderId and garmentType are those of the
  // latest order with them, null before the first.
  final String? orderId, garmentType;
  final String otherUserId, otherUserName, lastMessage;
  final DateTime? lastMessageAt;
  final int unreadCount;

  const ConversationModel({
    this.orderId, this.garmentType, required this.otherUserId,
    required this.otherUserName, this.lastMessage = '', this.lastMessageAt,
    this.unreadCount = 0,
  });

  // No order yet, so the chat opens by the other user's ID.
  bool get isDirect => orderId == null;

  factory ConversationModel.fromJson(Map<String, dynamic> j) => ConversationModel(
    orderId: j['order_id'] as String?, garmentType: j['garment_type'] as String?,
    otherUserId: j['other_user_id'], otherUserName: j['other_user_name'],
    lastMessage: j['last_message'] ?? '',
    lastMessageAt: j['last_message_at'] == null ? null : DateTime.parse(j['last_message_at']),
    unreadCount: j['unread_count'] ?? 0,
  );
}

// ── Design (recommendations and wishlist) ─────────────────────────────────────
class DesignModel {
  final String id, name, category;
  final double priceMin, priceMax;
  final String? imageUrl;

  const DesignModel({
    required this.id, required this.name, required this.category,
    required this.priceMin, required this.priceMax, this.imageUrl,
  });

  factory DesignModel.fromJson(Map<String, dynamic> j) => DesignModel(
    id: j['id'], name: j['name'], category: j['category'],
    priceMin: (j['price_min'] as num).toDouble(),
    priceMax: (j['price_max'] as num).toDouble(),
    imageUrl: j['image_url'],
  );
}

// ── Search History ────────────────────────────────────────────────────────────
class SearchEntry {
  final String query, category;
  final DateTime createdAt;

  const SearchEntry({required this.query, required this.category, required this.createdAt});

  factory SearchEntry.fromJson(Map<String, dynamic> j) => SearchEntry(
    query: j['query'], category: j['category'] ?? 'General',
    createdAt: DateTime.parse(j['created_at']),
  );
}

class TrendingSearch {
  final String query;
  final int count;

  const TrendingSearch({required this.query, required this.count});

  factory TrendingSearch.fromJson(Map<String, dynamic> j) => TrendingSearch(
    query: j['query'], count: j['count'] ?? 0,
  );
}

// ── Virtual Try-On ────────────────────────────────────────────────────────────
// The cuts a try-on can show, by the ids the API takes (docs/API.md 3.11).
enum TryOnStyle {
  shortKurti('short_kurti', 'Short Kurti', 'Straight, ends at the hip'),
  longKameez('long_kameez', 'Long Kameez', 'Straight, ends at mid-calf'),
  frock('frock', 'Anarkali Frock', 'Fitted top, long flared skirt'),
  shalwar('shalwar', 'Shalwar', 'Loose with pleats. Keeps your top.'),
  trousers('trousers', 'Straight Trousers', 'Slim and plain. Keeps your top.'),
  shararaSuit('sharara_suit', 'Sharara Suit', 'Short kurti with wide flared trousers');

  // The server makes this many at a time for one customer.
  static const maxAtOnce = 3;

  final String id, label, description;
  const TryOnStyle(this.id, this.label, this.description);

  static TryOnStyle? fromId(String id) {
    for (final style in values) {
      if (style.id == id) return style;
    }
    return null;
  }

  // The cuts that words such as a recommended design's name ask for. Empty when
  // none is clear, so the customer chooses. Children's and men's clothes are
  // left out because a try-on is for adult women's cuts only.
  static Set<TryOnStyle> matching(String text) {
    final words = text.toLowerCase();
    bool has(String pattern) => RegExp('\\b(?:$pattern)\\b').hasMatch(words);
    if (has('kids?|child|children|girls?|boys?|baby|mens?|sherwani|pajama')) return const {};
    final found = {
      if (has('kurtis?|(?:short|choti|chhoti) (?:shirt|kameez|qameez|kurta)')) shortKurti,
      if (has('(?:long|lambi) (?:shirt|kameez|qameez|kurta)')) longKameez,
      if (has('anarkali|frocks?')) frock,
    };
    if (has('shararas?')) return const {shararaSuit};
    if (found.isEmpty && has('kameez|qameez')) return const {longKameez};
    // Trousers only when no top is named, as in "shalwar kameez".
    if (found.isEmpty && has('shalwar|salwar')) return const {shalwar};
    if (found.isEmpty && !has('blazer|suit') && has('trousers?|pants?')) return const {trousers};
    return found;
  }
}

// One preview on the server: one cut, for one set of photos.
class TryOnPreview {
  final String id, status, sourceId;
  final TryOnStyle? style;
  final bool isMock;
  final String? message;

  const TryOnPreview({
    required this.id, required this.status, required this.style,
    this.sourceId = '', this.isMock = false, this.message,
  });

  bool get isActive => status == 'queued' || status == 'generating';

  factory TryOnPreview.fromJson(Map<String, dynamic> j) => TryOnPreview(
    id: j['id'], status: j['status'], style: TryOnStyle.fromId(j['style'] ?? ''),
    sourceId: j['source_id'] ?? '', isMock: j['is_mock'] ?? false, message: j['message'],
  );
}

// Whether previews can be made now, and what the customer has to agree to.
class TryOnOptions {
  final bool available, isMock;
  final String? message;
  final String disclosureVersion, disclosureText;
  final int remainingToday;

  const TryOnOptions({
    required this.available, required this.disclosureVersion, required this.disclosureText,
    this.isMock = false, this.message, this.remainingToday = 0,
  });

  factory TryOnOptions.fromJson(Map<String, dynamic> j) => TryOnOptions(
    available: j['available'] ?? false, isMock: j['is_mock'] ?? false, message: j['message'],
    disclosureVersion: j['disclosure']['version'], disclosureText: j['disclosure']['text'],
    remainingToday: j['remaining_today'] ?? 0,
  );
}

// ── Live Stream ───────────────────────────────────────────────────────────────
// The latest live-stream frame (docs/API.md 3.16): a camera snapshot URL and
// when it was taken. `at` is added to the URL so the newest frame loads instead
// of a cached one.
class StreamFrame {
  final String url;
  final String at;
  const StreamFrame({required this.url, required this.at});
}

class LiveGift {
  final String name;
  final int amount, count;

  const LiveGift({required this.name, required this.amount, this.count = 0});

  factory LiveGift.fromJson(Map<String, dynamic> j) => LiveGift(
    name: j['name'], amount: j['amount'] ?? 0, count: j['count'] ?? 0,
  );
}

// One gift as it arrived, for the gift pop-ups: who sent which gift.
class LiveGiftEvent {
  final String id, viewerName, gift;
  final int amount;
  // True for the signed-in viewer's own gifts.
  final bool mine;

  const LiveGiftEvent({required this.id, required this.viewerName, required this.gift, required this.amount, this.mine = false});

  factory LiveGiftEvent.fromJson(Map<String, dynamic> j) => LiveGiftEvent(
    id: j['id'], viewerName: j['viewer_name'] ?? 'A viewer', gift: j['gift'] ?? '',
    amount: (j['amount'] as num? ?? 0).toInt(),
    mine: j['mine'] == true,
  );
}

class LiveMessage {
  final String id, viewerName, text;
  // True for the signed-in user's own lines, shown as "You".
  final bool mine;
  final DateTime createdAt;

  const LiveMessage({
    required this.id, required this.viewerName, required this.text,
    this.mine = false, required this.createdAt,
  });

  factory LiveMessage.fromJson(Map<String, dynamic> j) => LiveMessage(
    id: j['id'], viewerName: j['viewer_name'], text: j['text'] ?? '',
    mine: j['mine'] == true,
    createdAt: DateTime.parse(j['created_at']),
  );
}

class LiveStream {
  final String id, tailorId, title, category;
  // The business name, so the customer app can list streams without
  // loading each tailor.
  final String tailorName;
  final String status; // live, ended
  final bool giftsEnabled;
  final int viewers, peakViewers, likes, durationSeconds;
  final double earnings;
  final String? pinnedGarmentId;
  // Every pinned item, the first on top.
  final List<GarmentPricing> pinned;
  final DateTime startedAt;
  final List<LiveGift> gifts;
  // The latest five gifts, oldest first.
  final List<LiveGiftEvent> recentGifts;

  const LiveStream({
    required this.id, required this.tailorId, required this.title,
    required this.category, required this.status, required this.startedAt,
    this.tailorName = '',
    this.giftsEnabled = true, this.viewers = 0, this.peakViewers = 0,
    this.likes = 0, this.durationSeconds = 0, this.earnings = 0,
    this.pinnedGarmentId, this.pinned = const [], this.gifts = const [], this.recentGifts = const [],
  });

  factory LiveStream.fromJson(Map<String, dynamic> j) => LiveStream(
    id: j['id'], tailorId: j['tailor_id'], title: j['title'],
    tailorName: j['tailor_name'] ?? '',
    category: j['category'], status: j['status'],
    startedAt: DateTime.parse(j['started_at']),
    giftsEnabled: j['gifts_enabled'] ?? true,
    viewers: j['viewers'] ?? 0, peakViewers: j['peak_viewers'] ?? 0,
    likes: j['likes'] ?? 0, durationSeconds: j['duration_seconds'] ?? 0,
    earnings: ((j['earnings'] ?? 0) as num).toDouble(),
    pinnedGarmentId: j['pinned_garment_id'],
    pinned: ((j['pinned_garments'] ?? [?j['pinned_garment']]) as List)
        .map((g) => GarmentPricing.fromJson(Map<String, dynamic>.from(g as Map)))
        .toList(),
    gifts: ((j['gifts'] ?? []) as List)
        .map((g) => LiveGift.fromJson(Map<String, dynamic>.from(g as Map)))
        .toList(),
    recentGifts: ((j['recent_gifts'] ?? []) as List)
        .map((g) => LiveGiftEvent.fromJson(Map<String, dynamic>.from(g as Map)))
        .toList(),
  );

  LiveStream copyWith({
    String? status, int? viewers, int? peakViewers, int? likes,
    int? durationSeconds, double? earnings, String? pinnedGarmentId,
    List<LiveGift>? gifts,
  }) => LiveStream(
    id: id, tailorId: tailorId, title: title, category: category,
    tailorName: tailorName,
    status: status ?? this.status, startedAt: startedAt,
    giftsEnabled: giftsEnabled,
    viewers: viewers ?? this.viewers, peakViewers: peakViewers ?? this.peakViewers,
    likes: likes ?? this.likes,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    earnings: earnings ?? this.earnings,
    pinnedGarmentId: pinnedGarmentId ?? this.pinnedGarmentId,
    pinned: pinned,
    gifts: gifts ?? this.gifts,
    recentGifts: recentGifts,
  );
}

// ── Delivery Address ──────────────────────────────────────────────────────────
class AddressModel {
  final String id;
  final String label; // home, work, other
  final String street, area, city, phone;
  final String? landmark;
  final bool isDefault;

  const AddressModel({
    required this.id, required this.label, required this.street,
    required this.area, required this.city, required this.phone,
    this.landmark, this.isDefault = false,
  });

  factory AddressModel.fromJson(Map<String, dynamic> j) => AddressModel(
    id: j['id'], label: j['label'] ?? 'other', street: j['street'] ?? '',
    area: j['area'] ?? '', city: j['city'] ?? '', phone: j['phone'] ?? '',
    landmark: j['landmark'], isDefault: j['is_default'] ?? false,
  );

  AddressModel copyWith({bool? isDefault}) => AddressModel(
    id: id, label: label, street: street, area: area, city: city,
    phone: phone, landmark: landmark, isDefault: isDefault ?? this.isDefault,
  );

  // One line for lists: "House 12, Street 5, Gulberg III, Lahore".
  String get summary =>
      [street, area, city].where((part) => part.trim().isNotEmpty).join(', ');
}

// ── Dispute ───────────────────────────────────────────────────────────────────
// A problem with one order, raised by its customer or its tailor and resolved
// by the admin.
class DisputeModel {
  final String id, orderId, reason, details;
  final String status; // open, resolved
  final String? resolution; // refund, warning, dismiss
  final String? resolutionNotes;
  final DateTime createdAt;

  const DisputeModel({
    required this.id, required this.orderId, required this.reason,
    required this.details, required this.status, required this.createdAt,
    this.resolution, this.resolutionNotes,
  });

  factory DisputeModel.fromJson(Map<String, dynamic> j) => DisputeModel(
    id: j['id'], orderId: j['order_id'], reason: j['reason'] ?? '',
    details: j['details'] ?? '', status: j['status'] ?? 'open',
    resolution: j['resolution'], resolutionNotes: j['resolution_notes'],
    createdAt: DateTime.parse(j['created_at']),
  );

  bool get isOpen => status == 'open';
}

// ── Verification ──────────────────────────────────────────────────────────────
// A document a tailor sends to be verified. type is cnicFront, cnicBack or
// businessProof.
class VerificationDocument {
  // url is empty for the demo requests, which have no files.
  final String type, url;
  const VerificationDocument({required this.type, this.url = ''});

  factory VerificationDocument.fromJson(Map<String, dynamic> j) =>
      VerificationDocument(type: j['type'], url: j['url'] ?? '');
}

class VerificationRequest {
  final String id;
  final String status; // pending, approved, rejected
  final String cnicNumber;
  final List<VerificationDocument> documents;
  final DateTime submittedAt;
  final String? rejectionReason;
  // Set when the admin asked for more documents. The request stays pending.
  final String? adminMessage;
  // The tailor has the verified badge. Also true while an update waits.
  final bool isVerified;

  const VerificationRequest({
    required this.id, required this.status, required this.cnicNumber,
    required this.documents, required this.submittedAt,
    this.rejectionReason, this.adminMessage, this.isVerified = false,
  });

  factory VerificationRequest.fromJson(Map<String, dynamic> j) => VerificationRequest(
    id: j['id'], status: j['status'], cnicNumber: j['cnic_number'] ?? '',
    documents: ((j['documents'] ?? []) as List)
        .map((d) => VerificationDocument.fromJson(Map<String, dynamic>.from(d as Map)))
        .toList(),
    submittedAt: DateTime.parse(j['submitted_at']),
    rejectionReason: j['rejection_reason'], adminMessage: j['admin_message'],
    isVerified: j['is_verified'] ?? j['status'] == 'approved',
  );

  bool has(String type) => documents.any((d) => d.type == type);
}
