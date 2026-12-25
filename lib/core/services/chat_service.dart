// ─── Chat Service ─────────────────────────────────────────────────────────────
// A customer and a tailor have one conversation on the SewSmart API
// (docs/API.md 3.13), shared by the customer and tailor apps. It opens with
// either of two addresses, which show the same messages:
//   - the id of any of their orders (/orders/:id/messages). A message sent
//     there is about that order.
//   - the other user's id (/chats/:id/messages)
// The API reads the user from the sign-in token.

import '../models/app_models.dart';
import 'api_client.dart';

class ChatService {
  static final ChatService _instance = ChatService._();
  factory ChatService() => _instance;
  ChatService._();

  final ApiClient _api = ApiClient();

  // The message of the last send that failed.
  String? lastError;

  // GET /api/conversations, latest activity first, one per person.
  Future<List<ConversationModel>> getConversations() async {
    try {
      return (await _api.getList('/conversations')).map(ConversationModel.fromJson).toList();
    } on ApiException {
      return const <ConversationModel>[];
    }
  }

  // ── By an order's id ───────────────────────────────────────────────────────────────
  Future<List<MessageModel>> getMessages(String orderId) => _getMessages('/orders/$orderId/messages');
  Future<MessageModel?> sendMessage(String orderId, String text) => _sendText('/orders/$orderId/messages', text);
  Future<MessageModel?> sendFile(String orderId, UploadFile file, {String text = ''}) =>
      _sendFile('/orders/$orderId/messages', file, text: text);
  Future<bool> markMessagesRead(String orderId) => _markRead('/orders/$orderId/messages/read');

  // ── By the other user's id ─────────────────────
  Future<List<MessageModel>> getDirectMessages(String otherId) => _getMessages('/chats/$otherId/messages');
  Future<MessageModel?> sendDirectMessage(String otherId, String text) => _sendText('/chats/$otherId/messages', text);
  Future<MessageModel?> sendDirectFile(String otherId, UploadFile file, {String text = ''}) =>
      _sendFile('/chats/$otherId/messages', file, text: text);
  Future<bool> markDirectRead(String otherId) => _markRead('/chats/$otherId/messages/read');

  // ── Shared implementation ─────────────────────────────────────────────────────
  Future<List<MessageModel>> _getMessages(String path) async {
    try {
      return (await _api.getList(path)).map(MessageModel.fromJson).toList();
    } on ApiException {
      return const <MessageModel>[];
    }
  }

  Future<MessageModel?> _sendText(String path, String text) async {
    final body = text.trim();
    if (body.isEmpty) return null;
    lastError = null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(await _api.post(path, {'text': body, 'type': 'text'})));
    } on ApiException catch (e) {
      lastError = e.message;
      return null;
    }
  }

  // A picture or a PDF as the file field, as multipart form data. The message's
  // type becomes image or document.
  Future<MessageModel?> _sendFile(String path, UploadFile file, {String text = ''}) async {
    lastError = null;
    try {
      return MessageModel.fromJson(ApiClient.asMap(await _api.sendForm(
        'POST',
        path,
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

  Future<bool> _markRead(String path) async {
    try {
      await _api.put(path);
      return true;
    } on ApiException {
      return false;
    }
  }
}
