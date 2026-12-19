// ─── Notification Service ─────────────────────────────────────────────────────
// The signed-in user's notifications (docs/API.md 3.14). Shared by the
// customer and tailor apps. The API reads the user from the sign-in token.

import '../models/app_models.dart';
import 'api_client.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  final ApiClient _api = ApiClient();

  // GET /api/notifications, newest first.
  Future<List<NotificationModel>> getNotifications() async {
    try {
      return (await _api.getList('/notifications')).map(NotificationModel.fromJson).toList();
    } on ApiException {
      return const <NotificationModel>[];
    }
  }

  // PUT /api/notifications/:id/read
  Future<bool> markRead(String id) async {
    try {
      await _api.put('/notifications/$id/read');
      return true;
    } on ApiException {
      return false;
    }
  }

  // PUT /api/notifications/read-all
  Future<bool> markAllRead() async {
    try {
      await _api.put('/notifications/read-all');
      return true;
    } on ApiException {
      return false;
    }
  }
}
