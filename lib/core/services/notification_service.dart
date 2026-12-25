// ─── Notification Service ─────────────────────────────────────────────────────
// The signed-in user's notifications (docs/API.md 3.14). Shared by the
// customer and tailor apps. The API reads the user from the sign-in token.

import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import 'api_client.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  final ApiClient _api = ApiClient();

  // How many are unread, for the number on the bell. It changes as soon as one
  // is read here, on whichever screen that happens.
  final ValueNotifier<int> unread = ValueNotifier<int>(0);

  // The last request that marked something read. The list waits for it, so it
  // never brings back a notification that was just read.
  Future<void> _marking = Future.value();

  // GET /api/notifications, newest first.
  Future<List<NotificationModel>> getNotifications() async {
    try {
      final marking = _marking;
      await marking;
      final list = (await _api.getList('/notifications')).map(NotificationModel.fromJson).toList();
      // Unless something was read while the list was loading.
      if (identical(marking, _marking)) unread.value = list.where((n) => !n.isRead).length;
      return list;
    } on ApiException {
      return const <NotificationModel>[];
    }
  }

  // PUT /api/notifications/:id/read
  Future<bool> markRead(String id) {
    if (unread.value > 0) unread.value--;
    return _mark('/notifications/$id/read');
  }

  // PUT /api/notifications/read-all
  Future<bool> markAllRead() {
    unread.value = 0;
    return _mark('/notifications/read-all');
  }

  Future<bool> _mark(String path) {
    final request = () async {
      try {
        await _api.put(path);
        return true;
      } on ApiException {
        return false;
      }
    }();
    _marking = Future.wait([_marking, request]);
    return request;
  }
}
