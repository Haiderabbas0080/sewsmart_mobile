// ─── Support Service ──────────────────────────────────────────────────────────
// Disputes about an order and reports about content (docs/API.md 3.22 and
// 3.23). Customers and tailors both use it, and the admin panel works through
// what it creates. The API reads the user from the sign-in token. lastError
// holds the server's message of the last call that failed.

import '../models/app_models.dart';
import 'api_client.dart';

class SupportService {
  static final SupportService _instance = SupportService._();
  factory SupportService() => _instance;
  SupportService._();

  final ApiClient _api = ApiClient();

  String? lastError;

  // ── Disputes ────────────────────────────────────────────────────────────────
  // POST /api/disputes. An order has at most one open dispute, so a second one
  // returns null.
  Future<DisputeModel?> raiseDispute({
    required String orderId, required String reason, required String details,
  }) async {
    lastError = null;
    try {
      return DisputeModel.fromJson(ApiClient.asMap(await _api.post('/disputes', {
        'order_id': orderId,
        'reason': reason,
        'details': details.trim(),
      })));
    } on ApiException catch (e) {
      lastError = e.message;
      return null;
    }
  }

  // GET /api/disputes, on the signed-in user's orders, whoever raised them.
  Future<List<DisputeModel>> getMyDisputes() async {
    try {
      return (await _api.getList('/disputes')).map(DisputeModel.fromJson).toList();
    } on ApiException {
      return const <DisputeModel>[];
    }
  }

  // ── Content reports ─────────────────────────────────────────────────────────
  // POST /api/content-reports. targetType is design, review or profile.
  Future<bool> reportContent({
    required String targetType, required String targetId,
    required String reason, String? details,
  }) async {
    lastError = null;
    if (targetId.isEmpty || reason.trim().isEmpty) return false;
    try {
      await _api.post('/content-reports', {
        'target_type': targetType,
        'target_id': targetId,
        'reason': reason.trim(),
        if (details != null && details.trim().isNotEmpty) 'details': details.trim(),
      });
      return true;
    } on ApiException catch (e) {
      lastError = e.message;
      return false;
    }
  }
}
