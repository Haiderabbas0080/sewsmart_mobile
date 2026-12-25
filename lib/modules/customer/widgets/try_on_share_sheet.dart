import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/models/app_models.dart';
import '../../../core/services/chat_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/app_refresh.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/try_on_controller.dart';

// Sends one preview to a tailor through the order chat (docs/API.md 3.13). The
// customer picks the order first and confirms this exact picture after that.
// The photo of the customer and the photo of the fabric are never sent.
// Gives back the tailor's name, or null when nothing was sent.
Future<String?> showTryOnShareSheet(
  BuildContext context,
  TryOnCard card, {
  Future<List<ConversationModel>> Function()? loadChats,
  Future<String?> Function(String orderId, String previewId, String text)? send,
}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ShareSheet(card: card, loadChats: loadChats ?? ChatService().getConversations, send: send ?? _sendInChat),
    );

// null when it was sent, or why it was not.
Future<String?> _sendInChat(String orderId, String previewId, String text) async {
  final chat = ChatService();
  if (await chat.sendPreview(orderId, previewId, text: text) == null) {
    return chat.lastError ?? 'The preview was not sent. Try again.';
  }
  AppRefresh.chatsChanged();
  return null;
}

class _ShareSheet extends StatefulWidget {
  final TryOnCard card;
  final Future<List<ConversationModel>> Function() loadChats;
  final Future<String?> Function(String orderId, String previewId, String text) send;
  const _ShareSheet({required this.card, required this.loadChats, required this.send});

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  // Only order chats: a preview belongs to an order, and a chat started before
  // one has no order ID.
  late final Future<List<ConversationModel>> _chats =
      widget.loadChats().then((chats) => [for (final chat in chats) if (!chat.isDirect) chat]);
  ConversationModel? _chosen;
  bool _sending = false;
  String? _error;

  Future<void> _send(ConversationModel chat) async {
    final previewId = widget.card.previewId;
    final orderId = chat.orderId;
    if (previewId == null || orderId == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final style = widget.card.style;
    final error = await widget.send(
      orderId,
      previewId,
      widget.card.isMock
          ? '${style.label}: test placeholder, not an AI picture.'
          : '${style.label} in my fabric. This is an AI preview, so please check fit, print placement and stitching details.',
    );
    if (!mounted) return;
    if (error == null) return Navigator.pop(context, chat.otherUserName);
    setState(() {
      _sending = false;
      _error = error;
    });
  }

  TextStyle _text(double size, Color color, [FontWeight? weight]) =>
      GoogleFonts.poppins(fontSize: size, color: color, fontWeight: weight);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: _chosen == null ? _buildChats() : _buildConfirm(_chosen!),
          ),
        ),
      );

  Widget _buildChats() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Send the ${widget.card.style.label} preview to', style: _text(16, AppColors.textPrimary, FontWeight.w600)),
        const SizedBox(height: 12),
        Flexible(
          child: FutureBuilder<List<ConversationModel>>(
            future: _chats,
            builder: (context, snapshot) {
              final chats = snapshot.data;
              if (chats == null) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              }
              if (chats.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: EmptyState(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'No tailor chats found',
                    subtitle: 'A chat opens when you place an order with a tailor',
                  ),
                );
              }
              return ListView.separated(
                shrinkWrap: true,
                itemCount: chats.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => GlassCard(
                  onTap: () => setState(() => _chosen = chats[i]),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(chats[i].otherUserName, style: _text(14, AppColors.textPrimary, FontWeight.w600)),
                        Text('${chats[i].orderId} · ${chats[i].garmentType}', style: _text(12, AppColors.textSecondary)),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ]),
                ),
              );
            },
          ),
        ),
      ]);

  Widget _buildConfirm(ConversationModel chat) => SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Send this picture to ${chat.otherUserName}?', style: _text(16, AppColors.textPrimary, FontWeight.w600)),
          const SizedBox(height: 12),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(widget.card.image!, height: 240, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'It is a picture of you. It goes into the chat of order ${chat.orderId} and stays there. '
            'Only you and ${chat.otherUserName} can open it. '
            'Your original photos are not sent.',
            style: _text(12, AppColors.textSecondary),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: _text(12, AppColors.error)),
          ],
          const SizedBox(height: 16),
          GradientButton(
            text: 'Send to ${chat.otherUserName}',
            loading: _sending,
            colors: [AppColors.teal, AppColors.tealLight],
            onTap: () => _send(chat),
          ),
          Center(
            child: TextButton(
              onPressed: _sending ? null : () => setState(() => _chosen = null),
              child: const Text('Choose another tailor'),
            ),
          ),
        ]),
      );
}
