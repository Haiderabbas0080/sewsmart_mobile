// ─── Chat Service ─────────────────────────────────────────────────────────────
// One conversation per order, between its customer and its tailor
// (docs/API.md 3.13). Shared by the customer and tailor apps. The API reads
// the user from the sign-in token.

import '../models/app_models.dart';
import 'api_client.dart';

class ChatService {
  static final ChatService _instance = ChatService._();
  factory ChatService() => _instance;
  ChatService._();

  final ApiClient _api = ApiClient();

  // GET /api/conversations, latest activity first.
  Future<List<ConversationModel>> getConversations() async {
    try {
      return (await _api.getList('/conversations')).map(ConversationModel.fromJson).toList();
    } on ApiException {
      return const <ConversationModel>[];
    }
  }

  // GET /api/orders/:id/messages, oldest first.
  Future<List<MessageModel>> getMessages(String orderId) async {
    try {
      return (await _api.getList('/orders/$orderId/messages')).map(MessageModel.fromJson).toList();
    } on ApiException {
      return const <MessageModel>[];
    }
  }

  // POST /api/orders/:id/messages. Pictures and PDFs need a file picker,
  // so the app sends text.
  Future<MessageModel?> sendMessage(String orderId, String text, {MessageType type = MessageType.text}) async {
    final body = text.trim();
    if (body.isEmpty) return null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(
        await _api.post('/orders/$orderId/messages', {'text': body, 'type': 'text'}),
      ));
    } on ApiException {
      return null;
    }
  }

  // PUT /api/orders/:id/messages/read
  Future<bool> markMessagesRead(String orderId) async {
    try {
      await _api.put('/orders/$orderId/messages/read');
      return true;
    } on ApiException {
      return false;
    }
  }
}
