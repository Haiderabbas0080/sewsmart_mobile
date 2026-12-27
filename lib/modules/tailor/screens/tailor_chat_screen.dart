import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/services/upload_picker.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/widgets/network_picture.dart';
import '../../../core/widgets/shared_widgets.dart';

// The chat of a customer and a tailor (docs/API.md 3.13). They have one, with
// the messages of all their orders. Customers and tailors both open this screen, and a message is "mine" when the signed-in user sent it. New
// messages come from the API every 4 seconds while the chat is open.
class TailorChatScreen extends StatefulWidget {
  // The other person in the chat: the tailor for a customer, the customer for a tailor.
  final String contactName;
  // Exactly one is set: orderId when the chat is opened from an order, so new
  // messages are about it, or otherUserId when it is opened without one.
  final String? orderId;
  final String? otherUserId;
  const TailorChatScreen({
    super.key,
    required this.contactName,
    this.orderId,
    this.otherUserId,
  }) : assert((orderId == null) != (otherUserId == null), 'Pass an orderId or an otherUserId');

  @override
  State<TailorChatScreen> createState() => _TailorChatScreenState();
}

class _TailorChatScreenState extends State<TailorChatScreen> {
  final _chat = ChatService();
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<MessageModel> _messages = [];
  bool _loading = true;
  bool _sending = false;
  bool _sendingPhoto = false;
  bool _refreshing = false;
  Timer? _refreshTimer;

  final UserModel? _me = AuthService().currentUser;
  bool _isMine(MessageModel m) => m.senderId == _me?.id;

  // Opened without an order; the service calls route accordingly.
  bool get _direct => widget.orderId == null;
  Future<List<MessageModel>> _fetchMessages() =>
      _direct ? _chat.getDirectMessages(widget.otherUserId!) : _chat.getMessages(widget.orderId!);
  Future<MessageModel?> _sendText(String text) =>
      _direct ? _chat.sendDirectMessage(widget.otherUserId!, text) : _chat.sendMessage(widget.orderId!, text);
  Future<MessageModel?> _sendFileMsg(UploadFile file) =>
      _direct ? _chat.sendDirectFile(widget.otherUserId!, file) : _chat.sendFile(widget.orderId!, file);
  Future<bool> _markReadApi() =>
      _direct ? _chat.markDirectRead(widget.otherUserId!) : _chat.markMessagesRead(widget.orderId!);

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // GET /api/orders/:id/messages, oldest first.
  Future<void> _load() async {
    final messages = await _fetchMessages();
    if (!mounted) return;
    setState(() {
      _messages
        ..clear()
        ..addAll(messages);
      _loading = false;
    });
    _scrollToEnd(animate: false);
    _markRead(messages);
  }

  // Adds the messages that arrived since the last look.
  Future<void> _refresh() async {
    if (_loading || _refreshing) return;
    _refreshing = true;
    final messages = await _fetchMessages();
    _refreshing = false;
    if (!mounted) return;
    final known = _messages.map((m) => m.id).toSet();
    final fresh = messages.where((m) => !known.contains(m.id)).toList();
    if (fresh.isEmpty) return;
    setState(() => _messages.addAll(fresh));
    _scrollToEnd();
    _markRead(fresh);
  }

  // PUT /api/orders/:id/messages/read when the other side wrote something new,
  // so the chat list stops counting it as new.
  void _markRead(List<MessageModel> messages) {
    if (!messages.any((m) => m.receiverId == _me?.id && !m.isRead)) return;
    _markReadApi().then((ok) {
      if (ok) AppRefresh.chatsChanged();
    });
  }

  // A message this screen sent. A refresh may have shown it already.
  void _addSent(MessageModel message) {
    if (_messages.any((m) => m.id == message.id)) return;
    setState(() => _messages.add(message));
    _scrollToEnd();
    AppRefresh.chatsChanged();
  }

  void _showError(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: AppColors.error));
  }

  // POST /api/orders/:id/messages. The text stays in the box until it is sent.
  Future<void> _sendMessage() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final sent = await _sendText(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent == null) {
      _showError(_chat.lastError ?? 'Your message was not sent. Try again.');
      return;
    }
    _msgCtrl.clear();
    _addSent(sent);
  }

  // A photo from the phone or the computer, sent as its own message.
  Future<void> _sendPhoto() async {
    if (_sendingPhoto) return;
    final UploadFile? photo;
    try {
      photo = await UploadPicker.pickPicture();
    } on UploadProblem catch (problem) {
      if (mounted) _showError(problem.message);
      return;
    }
    if (photo == null || !mounted) return;
    setState(() => _sendingPhoto = true);
    final sent = await _sendFileMsg(photo);
    if (!mounted) return;
    setState(() => _sendingPhoto = false);
    if (sent == null) {
      _showError(_chat.lastError ?? 'The photo was not sent. Try again.');
      return;
    }
    _addSent(sent);
  }

  // Shows a photo full screen. A PDF cannot be opened inside the app, so its
  // link is copied.
  void _openFile(MessageModel message) {
    final url = message.fileUrl;
    if (url == null) return;
    if (message.type == MessageType.document) {
      _copyLink(url);
    } else {
      showPictureViewer(context, url);
    }
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Link copied. Paste it in a browser to open the PDF.', style: GoogleFonts.poppins()),
        backgroundColor: AppColors.info,
      ));
  }

  void _scrollToEnd({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      final end = _scrollCtrl.position.maxScrollExtent;
      if (animate) {
        _scrollCtrl.animateTo(end, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      } else {
        _scrollCtrl.jumpTo(end);
      }
    });
  }

  // 4:05 PM today, 18/12 4:05 PM before that.
  String _formatTime(DateTime time) {
    final t = time.toLocal();
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    final period = t.hour >= 12 ? 'PM' : 'AM';
    final now = DateTime.now();
    final today = t.year == now.year && t.month == now.month && t.day == now.day;
    return today ? '$h:$m $period' : '${t.day}/${t.month} $h:$m $period';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        child: SafeArea(
          child: Column(
            children: [
              _buildAppBar(),
              Expanded(child: _buildMessageList()),
              _buildInputBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 16, 0),
      child: Row(
        children: [
          if (Navigator.canPop(context))
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: Icon(Icons.arrow_back_ios_new, size: 18, color: AppColors.textPrimary),
            ),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [AppColors.primary, AppColors.teal]),
            ),
            child: Center(
              child: Text(
                initialsOf(widget.contactName, max: 1),
                style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.contactName,
                  style: GoogleFonts.poppins(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                if (!_direct)
                  Text(
                    'Order: ${widget.orderId}',
                    style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 11),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text(
            _direct
                ? 'No messages yet. Say hello to ${widget.contactName}.'
                : 'No messages yet. Say hello to ${widget.contactName} about order ${widget.orderId}.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(color: AppColors.textSecondary, fontSize: 13),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      itemCount: _messages.length,
      itemBuilder: (_, i) {
        final message = _messages[i];
        final mine = _isMine(message);
        final bubble = _MessageBubble(
          message: message,
          isMe: mine,
          initial: mine ? initialsOf(_me?.name ?? '', max: 1) : initialsOf(widget.contactName, max: 1),
          timeStr: _formatTime(message.time),
          onOpenFile: message.fileUrl == null ? null : () => _openFile(message),
        );
        // Names the order where the talk moves on to it.
        final orderId = message.orderId;
        if (orderId == null || (i > 0 && _messages[i - 1].orderId == orderId)) return bubble;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Order $orderId',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 11, fontWeight: FontWeight.w500),
              ),
            ),
            bubble,
          ],
        );
      },
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.divider, width: 0.5)),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _sendingPhoto ? null : _sendPhoto,
            child: Container(
              width: 42,
              height: 42,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.divider),
              ),
              child: _sendingPhoto
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.tealLight),
                    )
                  : Icon(Icons.add_photo_alternate_outlined, color: AppColors.textMuted, size: 19),
            ),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppColors.divider),
              ),
              child: TextField(
                controller: _msgCtrl,
                style: GoogleFonts.poppins(color: AppColors.textPrimary, fontSize: 13),
                maxLines: null,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  // The rounded box around the field draws the background.
                  filled: false,
                  hintStyle: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 13),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _sending ? null : _sendMessage,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [AppColors.teal, AppColors.tealLight]),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.teal.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMe;
  // The avatar letter of whoever sent this message.
  final String initial;
  final String timeStr;
  // Opens the photo, or copies the PDF's link.
  final VoidCallback? onOpenFile;
  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.initial,
    required this.timeStr,
    this.onOpenFile,
  });

  Widget _avatar(List<Color> colors) => Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: colors)),
        child: Center(
          child: Text(initial, style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final textColor = isMe ? Colors.white : AppColors.textPrimary;
    final width = MediaQuery.of(context).size.width * 0.70;
    final hasText = message.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            _avatar([AppColors.primary, AppColors.teal]),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Container(
                  constraints: BoxConstraints(maxWidth: width),
                  padding: message.type == MessageType.image
                      ? const EdgeInsets.all(4)
                      : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    gradient: isMe
                        ? LinearGradient(colors: [AppColors.teal, AppColors.tealLight])
                        : null,
                    color: isMe ? null : AppColors.card,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: isMe ? const Radius.circular(16) : const Radius.circular(4),
                      bottomRight: isMe ? const Radius.circular(4) : const Radius.circular(16),
                    ),
                    border: isMe ? null : Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (message.type == MessageType.image)
                        GestureDetector(
                          onTap: onOpenFile,
                          child: SizedBox(
                            width: width,
                            height: 200,
                            child: NetworkPicture(url: message.fileUrl, radius: 13),
                          ),
                        )
                      else if (message.type == MessageType.document)
                        GestureDetector(
                          onTap: onOpenFile,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.picture_as_pdf_rounded, color: isMe ? Colors.white : AppColors.error, size: 22),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'PDF document. Tap to copy its link.',
                                  style: GoogleFonts.poppins(color: textColor, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (hasText)
                        Padding(
                          padding: message.type == MessageType.image
                              ? const EdgeInsets.fromLTRB(10, 6, 10, 4)
                              : message.type == MessageType.document
                                  ? const EdgeInsets.only(top: 6)
                                  : EdgeInsets.zero,
                          child: Text(message.text, style: GoogleFonts.poppins(color: textColor, fontSize: 13)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  timeStr,
                  style: GoogleFonts.poppins(color: AppColors.textMuted, fontSize: 9),
                ),
              ],
            ),
          ),
          if (isMe) ...[
            const SizedBox(width: 8),
            _avatar([AppColors.teal, AppColors.tealLight]),
          ],
        ],
      ),
    );
  }
}
