// ─── Customer Service ─────────────────────────────────────────────────────────
// What the customer app asks the SewSmart API (docs/API.md section 3). The API
// reads the user from the sign-in token, so the customer IDs some methods still
// take are not sent. A failed call returns null, false or an empty list, and
// lastError holds the server's message for the screen to show.

import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/notification_service.dart';

class CustomerService {
  static final CustomerService _i = CustomerService._();
  factory CustomerService() => _i;
  CustomerService._();

  final ApiClient _api = ApiClient();

  // The message of the last call that failed.
  String? lastError;

  Future<T> _try<T>(Future<T> Function() call, T fallback) async {
    lastError = null;
    try {
      return await call();
    } on ApiException catch (e) {
      lastError = e.message;
      return fallback;
    }
  }

  // ── Tailors ─────────────────────────────────────────────────────────────────
  // GET /api/tailors?category=&city=&rating=
  Future<List<TailorModel>> getTailors({String? category, String? city, double? minRating}) => _try(
        () async => (await _api.getList('/tailors', query: {
          'category': category == 'All' ? null : category,
          'city': city,
          'rating': minRating,
        }))
            .map(TailorModel.fromJson)
            .toList(),
        const <TailorModel>[],
      );

  // GET /api/tailors/:id
  Future<TailorModel?> getTailorById(String id) => _try(
        () async => TailorModel.fromJson(ApiClient.asMap(await _api.get('/tailors/$id'))),
        null,
      );

  // ── Orders ──────────────────────────────────────────────────────────────────
  // GET /api/orders. The API returns the signed-in customer's orders.
  Future<List<OrderModel>> getMyOrders(String customerId) => _try(
        () async => (await _api.getList('/orders')).map(OrderModel.fromJson).toList(),
        const <OrderModel>[],
      );

  // GET /api/orders/:id
  Future<OrderModel?> getOrder(String orderId) => _try(
        () async => OrderModel.fromJson(ApiClient.asMap(await _api.get('/orders/$orderId'))),
        null,
      );

  // POST /api/orders. The server takes the price from the tailor's own price
  // list and checks the coupon again, so amount is not sent. With a design
  // picture the order goes as multipart form data, the picture as designRef.
  Future<OrderModel?> placeOrder({
    required String customerId, required String tailorId,
    required String garmentType, required double amount,
    required String measurements, UploadFile? designRef, String? notes,
    String? couponCode,
  }) => _try(() async {
        final fields = <String, String>{
          'tailor_id': tailorId,
          'garment_type': garmentType,
          'measurements': measurements,
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          if (couponCode != null && couponCode.trim().isNotEmpty) 'coupon_code': couponCode.trim(),
        };
        final answer = designRef == null
            ? await _api.post('/orders', fields)
            : await _api.sendForm('POST', '/orders', fields: fields, files: {'designRef': designRef});
        return OrderModel.fromJson(ApiClient.asMap(answer));
      }, null);

  // PUT /api/orders/:id/status with completed: the customer confirms receiving
  // a delivered order.
  Future<bool> confirmReceived(String orderId) => _try(() async {
        await _api.put('/orders/$orderId/status', {'status': 'completed'});
        return true;
      }, false);

  // PUT /api/orders/:id/delivery-schedule
  Future<bool> setDeliverySchedule({
    required String orderId, required DateTime pickupDate,
    required DateTime deliveryDate, required String pickupSlot,
    required String deliverySlot, String? addressId,
  }) => _try(() async {
        await _api.put('/orders/$orderId/delivery-schedule', {
          'pickup_date': dateOnly(pickupDate),
          'delivery_date': dateOnly(deliveryDate),
          'pickup_slot': pickupSlot,
          'delivery_slot': deliverySlot,
          'address_id': ?addressId,
        });
        return true;
      }, false);

  // ── Payment ─────────────────────────────────────────────────────────────────
  // POST /api/payments. The amount is the order's.
  Future<PaymentModel?> makePayment({
    required String orderId, required String customerId,
    required String tailorId, required double amount,
    required PaymentMethod method,
  }) => _try(
        () async => PaymentModel.fromJson(ApiClient.asMap(
          await _api.post('/payments', {'order_id': orderId, 'method': method.name}),
        )),
        null,
      );

  // ── Reviews ─────────────────────────────────────────────────────────────────
  // POST /api/reviews. One review per delivered or completed order.
  Future<bool> submitReview({
    required String tailorId, required String customerId,
    required String customerName, required double rating, required String comment,
    String? orderId,
  }) async {
    if (orderId == null) {
      lastError = 'Choose the order to review';
      return false;
    }
    return _try(() async {
      await _api.post('/reviews', {
        'order_id': orderId,
        'tailor_id': tailorId,
        'rating': rating.round(),
        'comment': comment.trim(),
      });
      return true;
    }, false);
  }

  // GET /api/tailors/:id/reviews
  Future<List<ReviewModel>> getTailorReviews(String tailorId) => _try(
        () async => (await _api.getList('/tailors/$tailorId/reviews')).map(ReviewModel.fromJson).toList(),
        const <ReviewModel>[],
      );

  // GET /api/notifications
  Future<List<NotificationModel>> getNotifications(String userId) =>
      NotificationService().getNotifications();

  // ── Garments and categories ─────────────────────────────────────────────────
  // GET /api/garments/pricing
  Future<List<GarmentPricing>> getGarmentPricing() => _try(
        () async => (await _api.getList('/garments/pricing')).map(GarmentPricing.fromJson).toList(),
        const <GarmentPricing>[],
      );

  // GET /api/categories. The screen adds its own "All" chip.
  Future<List<String>> getCategories() => _try(
        () async => List<String>.from(await _api.get('/categories') as List),
        const <String>[],
      );

  // GET /api/tailors/:id/garments, the tailor's own price list.
  Future<List<GarmentPricing>> getTailorGarments(String tailorId) => _try(
        () async => (await _api.getList('/tailors/$tailorId/garments')).map(GarmentPricing.fromJson).toList(),
        const <GarmentPricing>[],
      );

  // GET /api/delivery-slots, the time slots a delivery can be scheduled in.
  Future<List<String>> getDeliverySlots() => _try(
        () async => List<String>.from(await _api.get('/delivery-slots') as List),
        const <String>[],
      );

  // GET /api/tailors/:id/portfolio, the tailor's design samples.
  Future<List<PortfolioItem>> getTailorPortfolio(String tailorId) => _try(
        () async => (await _api.getList('/tailors/$tailorId/portfolio')).map(PortfolioItem.fromJson).toList(),
        const <PortfolioItem>[],
      );

  // ── Coupons ─────────────────────────────────────────────────────────────────
  // POST /api/coupons/validate
  Future<CouponResult> validateCoupon({required String code, required double amount, String? tailorId}) async {
    lastError = null;
    try {
      return CouponResult.fromJson(ApiClient.asMap(await _api.post('/coupons/validate', {
        'code': code.trim(),
        'amount': amount,
        'tailor_id': ?tailorId,
      })));
    } on ApiException catch (e) {
      lastError = e.message;
      return CouponResult(code: code.trim().toUpperCase(), valid: false, message: e.message);
    }
  }

  // PUT /api/orders/:id/cancel — the customer cancels an order the tailor has
  // not accepted yet. A payment already made is refunded.
  Future<OrderModel?> cancelOrder(String orderId) => _try(
        () async => OrderModel.fromJson(ApiClient.asMap(await _api.put('/orders/$orderId/cancel'))),
        null,
      );

  // ── Saved measurements ──────────────────────────────────────────────────────
  // GET /api/measurements. Null until the customer saves a set.
  Future<MeasurementModel?> getMeasurements() => _try(
        () async => MeasurementModel.fromJson(ApiClient.asMap(await _api.get('/measurements'))),
        null,
      );

  // PUT /api/measurements
  Future<bool> saveMeasurements(MeasurementModel measurements) => _try(() async {
        await _api.put('/measurements', measurements.toJson());
        return true;
      }, false);

  // ── Saved payment methods ───────────────────────────────────────────────────
  // GET /api/payment-methods
  Future<List<SavedPaymentMethod>> getPaymentMethods() => _try(
        () async => (await _api.getList('/payment-methods')).map(SavedPaymentMethod.fromJson).toList(),
        const <SavedPaymentMethod>[],
      );

  // POST /api/payment-methods. type is jazzCash, easyPaisa, bank, card or
  // cashOnDelivery. A card keeps only its last four digits on the server.
  Future<SavedPaymentMethod?> addPaymentMethod({required String type, String? accountNumber, String? accountName, String? expiry}) => _try(
        () async => SavedPaymentMethod.fromJson(ApiClient.asMap(await _api.post('/payment-methods', {
          'type': type,
          if (accountNumber != null && accountNumber.isNotEmpty) 'account_number': accountNumber,
          if (accountName != null && accountName.isNotEmpty) 'account_name': accountName,
          if (expiry != null && expiry.isNotEmpty) 'expiry': expiry,
        }))),
        null,
      );

  // PUT /api/payment-methods/:id. A blank number keeps the saved one.
  Future<SavedPaymentMethod?> updatePaymentMethod(String id, {String? accountNumber, String? accountName, String? expiry}) => _try(
        () async => SavedPaymentMethod.fromJson(ApiClient.asMap(await _api.put('/payment-methods/$id', {
          if (accountNumber != null && accountNumber.isNotEmpty) 'account_number': accountNumber,
          if (accountName != null) 'account_name': accountName,
          if (expiry != null && expiry.isNotEmpty) 'expiry': expiry,
        }))),
        null,
      );

  // PUT /api/payment-methods/:id/default
  Future<bool> setDefaultPaymentMethod(String id) => _try(() async {
        await _api.put('/payment-methods/$id/default');
        return true;
      }, false);

  // DELETE /api/payment-methods/:id. The default cannot go while others remain.
  Future<bool> removePaymentMethod(String id) => _try(() async {
        await _api.delete('/payment-methods/$id');
        return true;
      }, false);

  // ── Saved addresses ─────────────────────────────────────────────────────────
  // GET /api/addresses
  Future<List<AddressModel>> getAddresses() => _try(
        () async => (await _api.getList('/addresses')).map(AddressModel.fromJson).toList(),
        const <AddressModel>[],
      );

  Map<String, dynamic> _addressBody(String label, String street, String area, String city, String phone, String? landmark) => {
        'label': label,
        'street': street.trim(),
        'area': area.trim(),
        'city': city.trim(),
        'phone': phone.trim(),
        if (landmark != null && landmark.trim().isNotEmpty) 'landmark': landmark.trim(),
      };

  // POST /api/addresses. label is home, work or other. The first address
  // becomes the default.
  Future<AddressModel?> addAddress({
    required String label, required String street, required String area,
    required String city, required String phone, String? landmark,
  }) => _try(
        () async => AddressModel.fromJson(ApiClient.asMap(
          await _api.post('/addresses', _addressBody(label, street, area, city, phone, landmark)),
        )),
        null,
      );

  // PUT /api/addresses/:id
  Future<AddressModel?> updateAddress({
    required String id, required String label, required String street,
    required String area, required String city, required String phone,
    String? landmark,
  }) => _try(
        () async => AddressModel.fromJson(ApiClient.asMap(
          await _api.put('/addresses/$id', _addressBody(label, street, area, city, phone, landmark)),
        )),
        null,
      );

  // PUT /api/addresses/:id/default
  Future<bool> setDefaultAddress(String id) => _try(() async {
        await _api.put('/addresses/$id/default');
        return true;
      }, false);

  // DELETE /api/addresses/:id. The default can only go when it is the last one.
  Future<bool> removeAddress(String id) => _try(() async {
        await _api.delete('/addresses/$id');
        return true;
      }, false);

  // ── Wishlist ────────────────────────────────────────────────────────────────
  // GET /api/wishlist
  Future<List<DesignModel>> getWishlist() => _try(
        () async => (await _api.getList('/wishlist')).map(DesignModel.fromJson).toList(),
        const <DesignModel>[],
      );

  // POST /api/wishlist
  Future<bool> addToWishlist(String designId) => _try(() async {
        await _api.post('/wishlist', {'design_id': designId});
        return true;
      }, false);

  // DELETE /api/wishlist/:designId
  Future<bool> removeFromWishlist(String designId) => _try(() async {
        await _api.delete('/wishlist/$designId');
        return true;
      }, false);

  // ── Saved tailors ───────────────────────────────────────────────────────────
  // GET /api/saved-tailors, the latest saved first.
  Future<List<TailorModel>> getSavedTailors() => _try(
        () async => (await _api.getList('/saved-tailors')).map(TailorModel.fromJson).toList(),
        const <TailorModel>[],
      );

  // POST /api/saved-tailors
  Future<bool> saveTailor(String tailorId) => _try(() async {
        await _api.post('/saved-tailors', {'tailor_id': tailorId});
        return true;
      }, false);

  // DELETE /api/saved-tailors/:id
  Future<bool> unsaveTailor(String tailorId) => _try(() async {
        await _api.delete('/saved-tailors/$tailorId');
        return true;
      }, false);

  // ── Searches and AI recommendations ─────────────────────────────────────────
  // POST /api/searches. customerName is not sent: the API reads the token.
  Future<void> recordSearch(String query, {String customerName = 'Customer'}) async {
    if (query.trim().length < 3) return;
    await _try(() async {
      await _api.post('/searches', {'query': query.trim()});
      return true;
    }, false);
  }

  // GET /api/searches, the customer's own searches, newest first.
  Future<List<SearchEntry>> getMySearches({String customerName = 'Customer'}) => _try(
        () async => (await _api.getList('/searches')).map(SearchEntry.fromJson).toList(),
        const <SearchEntry>[],
      );

  // GET /api/searches/trending?limit=10
  Future<List<TrendingSearch>> getTrendingSearches({int limit = 10}) => _try(
        () async => (await _api.getList('/searches/trending', query: {'limit': limit}))
            .map(TrendingSearch.fromJson)
            .toList(),
        const <TrendingSearch>[],
      );

  // GET /api/ai/recommendations?query=&limit=. Without a query the API picks
  // designs from the customer's own searches. With `like`, the designs closest
  // to that one.
  // A server that has not been updated yet takes at most 24, so a refused
  // larger limit is asked again with 24.
  Future<List<DesignModel>> getRecommendations({String? query, String? like, int limit = 6}) => _try(
        () async {
          Future<List<Map<String, dynamic>>> ask(int count) => _api.getList('/ai/recommendations', query: {
                'query': (query ?? '').trim(),
                'like': ?like,
                'limit': count,
              });
          List<Map<String, dynamic>> found;
          try {
            found = await ask(limit);
          } on ApiException catch (e) {
            if (e.status != 400 || limit <= 24) rethrow;
            found = await ask(24);
          }
          return found.map(DesignModel.fromJson).toList();
        },
        const <DesignModel>[],
      );

  // ── Live streams (watching) ─────────────────────────────────────────────────
  // The video itself needs a streaming service (docs/API.md, decision 12).
  // These calls carry the list, the viewer count, the chat, likes and gifts.

  // GET /api/streams?status=live
  Future<List<LiveStream>> getLiveStreams() => _try(
        () async => (await _api.getList('/streams', query: {'status': 'live'})).map(LiveStream.fromJson).toList(),
        const <LiveStream>[],
      );

  // POST /api/streams/:id/join. A stream that has ended comes back with
  // status ended.
  Future<LiveStream?> joinStream(String streamId) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.post('/streams/$streamId/join'))),
        null,
      );

  // POST /api/streams/:id/leave
  Future<void> leaveStream(String streamId) async {
    await _try(() async {
      await _api.post('/streams/$streamId/leave');
      return true;
    }, false);
  }

  // GET /api/streams/:id, the current numbers while watching.
  Future<LiveStream?> getStream(String streamId) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.get('/streams/$streamId'))),
        null,
      );

  // GET /api/streams/:id/frame — the latest camera snapshot, or null before the
  // first frame or once the stream has ended. Polled about once a second.
  Future<StreamFrame?> getStreamFrame(String streamId) => _try(() async {
        final j = ApiClient.asMap(await _api.get('/streams/$streamId/frame'));
        final url = j['frame_url'] as String?;
        if (url == null || url.isEmpty) return null;
        return StreamFrame(url: url, at: (j['frame_at'] as String?) ?? '');
      }, null);

  // GET /api/streams/:id/messages
  Future<List<LiveMessage>> getStreamMessages(String streamId) => _try(
        () async => (await _api.getList('/streams/$streamId/messages')).map(LiveMessage.fromJson).toList(),
        const <LiveMessage>[],
      );

  // POST /api/streams/:id/messages. The API names the viewer from the token.
  Future<LiveMessage?> sendStreamMessage(String streamId, String text, {String viewerName = 'You'}) async {
    final body = text.trim();
    if (body.isEmpty) return null;
    return _try(
      () async => LiveMessage.fromJson(ApiClient.asMap(await _api.post('/streams/$streamId/messages', {'text': body}))),
      null,
    );
  }

  // POST /api/streams/:id/like
  Future<bool> likeStream(String streamId) => _try(() async {
        await _api.post('/streams/$streamId/like');
        return true;
      }, false);

  // POST /api/streams/:id/gifts. giftName is Star, Rose, Diamond or Crown,
  // charged to the viewer's default payment method.
  Future<bool> sendGift(String streamId, String giftName) => _try(() async {
        await _api.post('/streams/$streamId/gifts', {'gift': giftName});
        return true;
      }, false);
}
