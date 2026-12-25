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

  // The message of the last send that failed.
  String? lastError;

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

  // POST /api/orders/:id/messages with text.
  Future<MessageModel?> sendMessage(String orderId, String text) async {
    final body = text.trim();
    if (body.isEmpty) return null;
    lastError = null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(
        await _api.post('/orders/$orderId/messages', {'text': body, 'type': 'text'}),
      ));
    } on ApiException catch (e) {
      lastError = e.message;
      return null;
    }
  }

  // POST /api/orders/:id/messages with a picture or a PDF as the file field,
  // as multipart form data. The message's type becomes image or document.
  Future<MessageModel?> sendFile(String orderId, UploadFile file, {String text = ''}) async {
    lastError = null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(await _api.sendForm(
        'POST',
        '/orders/$orderId/messages',
        fields: {if (text.trim().isNotEmpty) 'text': text.trim()},
        files: {'file': file},
      )));
    } on ApiException catch (e) {
      lastError = e.message;
      return null;
    }
  }

  // POST /api/orders/:id/messages with a try-on preview. The API copies the
  // picture itself, and only the two people in the chat can open it.
  Future<MessageModel?> sendPreview(String orderId, String previewId, {String text = ''}) async {
    lastError = null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(
        await _api.post('/orders/$orderId/messages', {'try_on_id': previewId, 'text': text.trim()}),
      ));
    } on ApiException catch (e) {
      lastError = e.message;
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
