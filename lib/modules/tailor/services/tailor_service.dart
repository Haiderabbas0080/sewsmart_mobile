// ─── Tailor Service ───────────────────────────────────────────────────────────
// What the tailor app asks the SewSmart API (docs/API.md section 3). The API
// reads the tailor from the sign-in token. Routes that carry the tailor's ID,
// such as the earnings, use the signed-in tailor's, whatever ID a screen
// passes. A failed call returns null, false or an empty list, and lastError
// holds the server's message for the screen to show.

import 'dart:typed_data';

import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';

class TailorService {
  static final TailorService _i = TailorService._();
  factory TailorService() => _i;
  TailorService._();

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

  // The signed-in tailor's ID.
  String _me(String fallback) => AuthService().currentUser?.id ?? fallback;

  // ── Orders ──────────────────────────────────────────────────────────────────
  // GET /api/orders?status=
  Future<List<OrderModel>> getOrders(String tailorId, {OrderStatus? status}) => _try(
        () async => (await _api.getList('/orders', query: {'status': status?.name}))
            .map(OrderModel.fromJson)
            .toList(),
        const <OrderModel>[],
      );

  // GET /api/orders/:id — one of the tailor's own orders.
  Future<OrderModel?> getOrder(String orderId) => _try(
        () async => OrderModel.fromJson(ApiClient.asMap(await _api.get('/orders/$orderId'))),
        null,
      );

  // PUT /api/orders/:id/accept
  Future<bool> acceptOrder(String orderId) => _try(() async {
        await _api.put('/orders/$orderId/accept');
        return true;
      }, false);

  // PUT /api/orders/:id/reject. A paid order is refunded (decision 19).
  Future<bool> rejectOrder(String orderId, {String? reason}) => _try(() async {
        await _api.put('/orders/$orderId/reject', {
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        });
        return true;
      }, false);

  // PUT /api/orders/:id/status: inProgress, qualityCheck or delivered.
  Future<bool> updateOrderStatus(String orderId, OrderStatus status) => _try(() async {
        await _api.put('/orders/$orderId/status', {'status': status.name});
        return true;
      }, false);

  // POST /api/orders/:id/delivery-request. Marks the order ready and asks the
  // customer to choose a delivery time.
  Future<bool> sendDeliveryRequest(String orderId) => _try(() async {
        await _api.post('/orders/$orderId/delivery-request');
        return true;
      }, false);

  // ── Earnings ────────────────────────────────────────────────────────────────
  // GET /api/tailors/:id/earnings. Kept in the keys the screens read: total,
  // thisMonth, pending, withdrawn and monthly ({month, amount, orders}).
  Future<Map<String, dynamic>> getEarnings(String tailorId) => _try(() async {
        final data = ApiClient.asMap(await _api.get('/tailors/${_me(tailorId)}/earnings'));
        return <String, dynamic>{
          'total': toDouble(data['total']),
          'thisMonth': toDouble(data['this_month']),
          'pending': toDouble(data['pending']),
          'withdrawn': toDouble(data['withdrawn']),
          'requested': toDouble(data['requested']),
          'available': toDouble(data['available']),
          'commissionRate': toDouble(data['commission_rate']),
          'monthly': [
            for (final month in (data['monthly'] as List).cast<Map>())
              <String, dynamic>{
                'month': month['label'],
                'amount': toDouble(month['amount']),
                'orders': month['orders'] ?? 0,
              },
          ],
        };
      }, <String, dynamic>{
        'total': 0.0, 'thisMonth': 0.0, 'pending': 0.0, 'withdrawn': 0.0,
        'requested': 0.0, 'available': 0.0, 'commissionRate': 0.0,
        'monthly': <Map<String, dynamic>>[],
      });

  // ── Profile ─────────────────────────────────────────────────────────────────
  // GET /api/tailors/:id, the signed-in tailor's public profile.
  Future<TailorModel?> getMyProfile() {
    final me = AuthService().currentUser?.id;
    if (me == null) return Future.value(null);
    return _try(() async => TailorModel.fromJson(ApiClient.asMap(await _api.get('/tailors/$me'))), null);
  }

  // PUT /api/tailors/:id. name is the business name.
  Future<TailorModel?> updateProfile({
    required String tailorId, String? name, String? phone, String? city,
    int? experienceYears, String? bio,
  }) => _try(
        () async => TailorModel.fromJson(ApiClient.asMap(await _api.put('/tailors/${_me(tailorId)}', {
          if (name != null) 'name': name.trim(),
          if (phone != null) 'phone': phone.trim(),
          if (city != null) 'city': city.trim(),
          'experience_years': ?experienceYears,
          if (bio != null) 'bio': bio.trim(),
        }))),
        null,
      );

  // GET /api/tailors/:id/reviews, the signed-in tailor's own, newest first.
  Future<List<ReviewModel>> getMyReviews() => _try(
        () async => (await _api.getList('/tailors/${_me('')}/reviews')).map(ReviewModel.fromJson).toList(),
        const <ReviewModel>[],
      );

  // ── Portfolio ───────────────────────────────────────────────────────────────
  // GET /api/tailors/:id/portfolio
  Future<List<PortfolioItem>> getPortfolio(String tailorId) => _try(
        () async => (await _api.getList('/tailors/${_me(tailorId)}/portfolio')).map(PortfolioItem.fromJson).toList(),
        const <PortfolioItem>[],
      );

  // POST /api/tailors/:id/portfolio, as multipart form data: the picture as
  // image and an optional title.
  Future<PortfolioItem?> addPortfolioSample({required String tailorId, required UploadFile image, String? title}) => _try(
        () async => PortfolioItem.fromJson(ApiClient.asMap(await _api.sendForm(
              'POST',
              '/tailors/${_me(tailorId)}/portfolio',
              fields: {if (title != null && title.trim().isNotEmpty) 'title': title.trim()},
              files: {'image': image},
            ))),
        null,
      );

  // DELETE /api/tailors/:id/portfolio/:itemId
  Future<bool> removePortfolioSample(String tailorId, String itemId) => _try(() async {
        await _api.delete('/tailors/${_me(tailorId)}/portfolio/$itemId');
        return true;
      }, false);

  // ── Price list ──────────────────────────────────────────────────────────────
  // GET /api/tailors/:id/garments
  Future<List<GarmentPricing>> getGarments(String tailorId) => _try(
        () async => (await _api.getList('/tailors/${_me(tailorId)}/garments')).map(GarmentPricing.fromJson).toList(),
        const <GarmentPricing>[],
      );

  // POST /api/tailors/:id/garments
  Future<GarmentPricing?> addGarment({
    required String tailorId, required String garment,
    required double price, required String estimatedTime,
  }) => _try(
        () async => GarmentPricing.fromJson(ApiClient.asMap(await _api.post('/tailors/${_me(tailorId)}/garments', {
          'garment': garment.trim(),
          'price': price,
          'estimated_time': estimatedTime.trim(),
        }))),
        null,
      );

  // PUT /api/tailors/:id/garments/:garmentId
  Future<GarmentPricing?> updateGarment({
    required String tailorId, required String garmentId,
    String? garment, double? price, String? estimatedTime,
  }) => _try(
        () async => GarmentPricing.fromJson(ApiClient.asMap(await _api.put('/tailors/${_me(tailorId)}/garments/$garmentId', {
          if (garment != null) 'garment': garment.trim(),
          'price': ?price,
          if (estimatedTime != null) 'estimated_time': estimatedTime.trim(),
        }))),
        null,
      );

  // DELETE /api/tailors/:id/garments/:garmentId
  Future<bool> removeGarment(String tailorId, String garmentId) => _try(() async {
        await _api.delete('/tailors/${_me(tailorId)}/garments/$garmentId');
        return true;
      }, false);

  // ── Live stream ─────────────────────────────────────────────────────────────
  // POST /api/streams
  Future<LiveStream?> startStream({
    required String tailorId, required String title,
    required String category, bool giftsEnabled = true,
  }) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.post('/streams', {
          'title': title.trim(),
          'category': category,
          'gifts_enabled': giftsEnabled,
        }))),
        null,
      );

  // GET /api/streams?status=live, the signed-in tailor's own stream if one is
  // still live, such as after the app was closed while streaming.
  Future<LiveStream?> getMyLiveStream() => _try(() async {
        final me = AuthService().currentUser?.id;
        final live = (await _api.getList('/streams', query: {'status': 'live'})).map(LiveStream.fromJson);
        return live.where((stream) => stream.tailorId == me).firstOrNull;
      }, null);

  // GET /api/streams/:id
  Future<LiveStream?> getStream(String streamId) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.get('/streams/$streamId'))),
        null,
      );

  // GET /api/streams/:id/messages
  Future<List<LiveMessage>> getStreamMessages(String streamId) => _try(
        () async => (await _api.getList('/streams/$streamId/messages')).map(LiveMessage.fromJson).toList(),
        const <LiveMessage>[],
      );

  // POST /api/streams/:id/messages. The host's lines show the business name.
  Future<LiveMessage?> sendStreamMessage(String streamId, String text) => _try(
        () async => LiveMessage.fromJson(ApiClient.asMap(await _api.post('/streams/$streamId/messages', {'text': text.trim()}))),
        null,
      );

  // PUT /api/streams/:id/pin. garmentIds are items from the tailor's
  // price list, the first on top. Returns the stream as it is now.
  Future<LiveStream?> pinStreamItems(String streamId, List<String> garmentIds) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.put('/streams/$streamId/pin', {'garment_ids': garmentIds}))),
        null,
      );

  // PUT /api/streams/:id/end
  Future<LiveStream?> endStream(String streamId) => _try(
        () async => LiveStream.fromJson(ApiClient.asMap(await _api.put('/streams/$streamId/end'))),
        null,
      );

  // POST /api/streams/:id/frame — the latest camera snapshot (JPEG), sent about
  // once a second while live. Failures are swallowed so a dropped frame never
  // interrupts the stream.
  Future<bool> sendStreamFrame(String streamId, Uint8List jpeg) => _try(() async {
        await _api.sendForm('POST', '/streams/$streamId/frame', files: {
          'frame': UploadFile(name: 'frame.jpg', bytes: jpeg, contentType: 'image/jpeg'),
        });
        return true;
      }, false);
}
