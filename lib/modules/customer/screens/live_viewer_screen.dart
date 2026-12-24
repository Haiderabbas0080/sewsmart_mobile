import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/models/app_models.dart';
import '../../support/screens/report_content_sheet.dart';
import '../services/customer_service.dart';
import 'live_streams_screen.dart';
import 'place_order_screen.dart';

// A customer watching a tailor's live stream: chat, likes, gifts and the
// garment the tailor pinned. The video needs a streaming service (docs/API.md,
// decision 12), so the tailor's avatar stands in for it, as on the tailor's own
// live screen.
class LiveViewerScreen extends StatefulWidget {
  final LiveStream stream;
  const LiveViewerScreen({super.key, required this.stream});

  @override
  State<LiveViewerScreen> createState() => _LiveViewerScreenState();
}

class _LiveViewerScreenState extends State<LiveViewerScreen> with SingleTickerProviderStateMixin {
  static const _gifts = <_Gift>[
    _Gift('⭐', 'Star', 10, DarkColors.gold),
    _Gift('🌹', 'Rose', 50, DarkColors.error),
    _Gift('💎', 'Diamond', 100, DarkColors.info),
    _Gift('👑', 'Crown', 500, DarkColors.secondary),
  ];
  static const _nameColors = [
    DarkColors.tealLight,
    DarkColors.primaryLight,
    DarkColors.info,
    DarkColors.success,
    Color(0xFFF472B6),
  ];
  late LiveStream _stream = widget.stream;
  late int _viewers = widget.stream.viewers;
  late int _likes = widget.stream.likes;
  final List<_ChatLine> _chat = [];
  final List<_GiftPop> _giftPops = [];
  // Chat lines and gifts already shown, by ID, so each shows once.
  final Set<String> _seenLines = {};
  final Set<String> _seenGifts = {};
  // The tailor's price list, for the pinned item.
  List<GarmentPricing> _garments = [];
  // The ID the host pinned last, found in the price list or not.
  String? _pinnedId;
  final List<int> _hearts = [];
  final _chatCtrl = TextEditingController();
  final _chatScroll = ScrollController();
  GarmentPricing? _pinned;
  TailorModel? _tailor;
  bool _joined = false;
  bool _ended = false;
  bool _sendingGift = false;
  bool _sendingMessage = false;
  bool _polling = false;
  int _nextHeart = 0;
  // The clock ticks every second; the numbers, the chat and the gifts come
  // from the API every 3 seconds (docs/API.md 3.16).
  Timer? _clock, _pollTimer;
  // The live picture: the tailor's camera snapshots, refreshed about once a
  // second. Null until the first frame arrives (then the avatar shows).
  StreamFrame? _frame;
  Timer? _frameTimer;
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulse;

  String get _tailorName {
    if (_stream.tailorName.isNotEmpty) return _stream.tailorName;
    return _tailor?.name ?? 'Tailor';
  }

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _pulse = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
    _ended = widget.stream.status != 'live';
    // Gifts sent before the viewer came do not pop up again.
    _seenGifts.addAll(widget.stream.recentGifts.map((gift) => gift.id));
    if (!_ended) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && !_ended) setState(() {});
      });
    }
    _join();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _pollTimer?.cancel();
    _frameTimer?.cancel();
    _pulseCtrl.dispose();
    _chatCtrl.dispose();
    _chatScroll.dispose();
    if (_joined) CustomerService().leaveStream(_stream.id);
    super.dispose();
  }

  Future<void> _join() async {
    final service = CustomerService();
    final joined = await service.joinStream(widget.stream.id);
    final messages = await service.getStreamMessages(widget.stream.id);
    final garments = await service.getTailorGarments(widget.stream.tailorId);
    final tailor = await service.getTailorById(widget.stream.tailorId);
    if (!mounted) {
      // Left before the join finished, so the viewer count goes back down.
      if (joined != null) service.leaveStream(widget.stream.id);
      return;
    }
    setState(() {
      if (joined != null) {
        _joined = true;
        _applyStream(joined);
        _seenGifts.addAll(joined.recentGifts.map((gift) => gift.id));
      }
      _chat.insertAll(0, messages.where((m) => _seenLines.add(m.id)).map(_lineFor));
      _garments = garments;
      _pinnedId = _stream.pinnedGarmentId;
      _pinned = garments.where((g) => g.id == _pinnedId).firstOrNull;
      _tailor = tailor;
    });
    if (_stream.status != 'live') {
      _endLocally();
    } else {
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
      _frameTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) => _pollFrame());
      _pollFrame();
    }
    _scrollChatToEnd();
  }

  // The latest camera snapshot for the stage. A null answer (before the first
  // frame or a dropped poll) keeps the last picture rather than flickering.
  Future<void> _pollFrame() async {
    if (_ended) return;
    final frame = await CustomerService().getStreamFrame(_stream.id);
    if (mounted && !_ended && frame != null) setState(() => _frame = frame);
  }

  void _applyStream(LiveStream stream) {
    _stream = stream;
    _viewers = stream.viewers;
    _likes = stream.likes;
  }

  // The viewer's own lines show as "You".
  _ChatLine _lineFor(LiveMessage line) =>
      _ChatLine(line.mine ? 'You' : line.viewerName, line.text, mine: line.mine);

  _Gift? _giftNamed(String name) => _gifts.where((gift) => gift.name == name).firstOrNull;

  // GET /api/streams/:id and its messages: the numbers, the new chat lines,
  // other viewers' gifts and the pinned item.
  Future<void> _poll() async {
    if (_polling || _ended) return;
    _polling = true;
    final service = CustomerService();
    final fresh = await service.getStream(_stream.id);
    final lines = await service.getStreamMessages(_stream.id);
    _polling = false;
    if (!mounted || _ended) return;
    final newLines = lines.where((line) => _seenLines.add(line.id)).map(_lineFor).toList();
    // The viewer's own gifts already popped up when they sent them.
    final newGifts = (fresh?.recentGifts ?? const <LiveGiftEvent>[])
        .where((gift) => _seenGifts.add(gift.id) && !gift.mine)
        .toList();
    setState(() {
      if (fresh != null) _applyStream(fresh);
      _chat.addAll(newLines);
      for (final event in newGifts) {
        final gift = _giftNamed(event.gift);
        if (gift == null) continue;
        _chat.add(_ChatLine(event.viewerName, 'sent a ${gift.name} ${gift.emoji}', gift: true));
        _giftPops.add(_GiftPop(event.viewerName, gift));
      }
      while (_chat.length > 60) {
        _chat.removeAt(0);
      }
      while (_giftPops.length > 3) {
        _giftPops.removeAt(0);
      }
    });
    for (var i = 0; i < newGifts.length; i++) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && _giftPops.isNotEmpty) setState(() => _giftPops.removeAt(0));
      });
    }
    if (newLines.isNotEmpty || newGifts.isNotEmpty) _scrollChatToEnd();
    if (fresh == null) return;
    if (fresh.status != 'live') {
      _endLocally();
    } else if (fresh.pinnedGarmentId != _pinnedId) {
      await _showPinned(fresh.pinnedGarmentId);
    }
  }

  // The host pinned another item, or took it down.
  Future<void> _showPinned(String? garmentId) async {
    _pinnedId = garmentId;
    var item = _garments.where((g) => g.id == garmentId).firstOrNull;
    if (garmentId != null && item == null) {
      // Added to the price list after the viewer came.
      _garments = await CustomerService().getTailorGarments(_stream.tailorId);
      item = _garments.where((g) => g.id == garmentId).firstOrNull;
    }
    if (mounted) setState(() => _pinned = item);
  }

  void _endLocally() {
    _clock?.cancel();
    _pollTimer?.cancel();
    _frameTimer?.cancel();
    if (mounted) setState(() { _ended = true; _frame = null; });
  }

  String get _duration {
    final elapsed = DateTime.now().difference(_stream.startedAt);
    String two(int value) => value.toString().padLeft(2, '0');
    final minutes = two(elapsed.inMinutes % 60);
    final seconds = two(elapsed.inSeconds % 60);
    return elapsed.inHours > 0 ? '${elapsed.inHours}:$minutes:$seconds' : '$minutes:$seconds';
  }

  void _showMessage(String text, Color color) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, style: GoogleFonts.poppins()),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ));
  }

  void _addChat(_ChatLine line) {
    setState(() {
      _chat.add(line);
      if (_chat.length > 60) _chat.removeAt(0);
    });
    _scrollChatToEnd();
  }

  void _scrollChatToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients) {
        _chatScroll.animateTo(
          _chatScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // POST /api/streams/:id/messages. The line shows once the API has it, and
  // the next refresh does not add it again.
  Future<void> _sendMessage() async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty || _ended || _sendingMessage) return;
    _sendingMessage = true;
    _chatCtrl.clear();
    final sent = await CustomerService().sendStreamMessage(_stream.id, text);
    _sendingMessage = false;
    if (!mounted) return;
    if (sent == null) {
      _chatCtrl.text = text;
      _showMessage('Your message was not sent. Try again.', DarkColors.error);
      return;
    }
    if (_seenLines.add(sent.id)) _addChat(_lineFor(sent));
  }

  void _like() {
    if (_ended) return;
    final id = _nextHeart++;
    setState(() {
      _likes++;
      _hearts.add(id);
    });
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hearts.remove(id));
    });
    CustomerService().likeStream(_stream.id);
  }

  void _openGifts() {
    if (_ended || _sendingGift) return;
    if (!_stream.giftsEnabled) {
      _showMessage('$_tailorName turned off gifts for this stream', DarkColors.info);
      return;
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: DarkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: DarkColors.divider, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Send a Gift',
              style: GoogleFonts.poppins(color: DarkColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
            ),
            Text(
              'Gifts go to $_tailorName and are charged to your default payment method.',
              style: GoogleFonts.poppins(color: DarkColors.textMuted, fontSize: 11),
            ),
            const SizedBox(height: 16),
            Row(
              children: _gifts
                  .map((gift) => Expanded(
                        child: GestureDetector(
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            _confirmGift(gift);
                          },
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: gift.color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: gift.color.withValues(alpha: 0.3)),
                            ),
                            child: Column(
                              children: [
                                Text(gift.emoji, style: const TextStyle(fontSize: 26)),
                                const SizedBox(height: 4),
                                Text(
                                  gift.name,
                                  style: GoogleFonts.poppins(color: DarkColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 12),
                                ),
                                Text(
                                  'Rs ${gift.amount}',
                                  style: GoogleFonts.poppins(color: gift.color, fontWeight: FontWeight.w600, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmGift(_Gift gift) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DarkColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Send a ${gift.name}?',
          style: GoogleFonts.poppins(color: DarkColors.textPrimary, fontWeight: FontWeight.w600),
        ),
        content: Text(
          'Rs ${gift.amount} will be charged to your default payment method and sent to $_tailorName.',
          style: GoogleFonts.poppins(color: DarkColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.poppins(color: DarkColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Send Rs ${gift.amount}',
              style: GoogleFonts.poppins(color: DarkColors.primaryLight, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _sendingGift = true);
    final ok = await CustomerService().sendGift(_stream.id, gift.name);
    if (!mounted) return;
    setState(() => _sendingGift = false);
    if (!ok) {
      _showMessage('The gift could not be sent, and you were not charged.', DarkColors.error);
      return;
    }
    _addChat(_ChatLine('You', 'sent a ${gift.name} ${gift.emoji}', mine: true, gift: true));
    setState(() => _giftPops.add(_GiftPop('You', gift)));
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _giftPops.isNotEmpty) setState(() => _giftPops.removeAt(0));
    });
  }

  void _orderPinned(GarmentPricing item) {
    final tailor = _tailor;
    if (tailor == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PlaceOrderScreen(tailor: tailor, initialGarment: item.garment)),
    );
  }

  void _report() {
    showReportContentSheet(
      context,
      targetType: 'profile',
      targetId: _stream.tailorId,
      itemLabel: '$_tailorName, live stream "${_stream.title}"',
    );
  }

  @override
  Widget build(BuildContext context) {
    final pinned = _pinned;
    return AlwaysDark(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF04010F), Color(0xFF080318), Color(0xFF040210)],
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _pulse,
              builder: (_, child) => Opacity(opacity: 0.05 + _pulse.value * 0.06, child: child),
              child: Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.2, -0.4),
                    radius: 0.9,
                    colors: [DarkColors.teal, Colors.transparent],
                  ),
                ),
              ),
            ),
            // The live picture: the tailor's camera frames fill the stage; the
            // avatar shows only until the first frame (or after the stream ends).
            if (_frame != null && !_ended) ...[
              Positioned.fill(child: _buildFrameLayer()),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.30),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.55),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (_frame == null || _ended) Center(child: _buildStage()),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 0),
                child: _buildTopBar(),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildLikeButton(),
                      const SizedBox(height: 16),
                      _SideAction(
                        icon: Icons.card_giftcard_rounded,
                        color: DarkColors.gold,
                        label: _sendingGift ? 'Sending' : 'Gift',
                        onTap: _openGifts,
                      ),
                      const SizedBox(height: 16),
                      _SideAction(
                        icon: Icons.share_rounded,
                        color: DarkColors.info,
                        label: 'Share',
                        onTap: () => showComingSoon(context, 'Sharing live streams'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _giftPops.map(_buildGiftBubble).toList(),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pinned != null && !_ended) _buildPinned(pinned),
                    SizedBox(
                      height: 170,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12, right: 68),
                        child: ListView.builder(
                          controller: _chatScroll,
                          itemCount: _chat.length,
                          itemBuilder: (_, i) => _buildChatLine(_chat[i]),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    _buildInputBar(),
                  ],
                ),
              ),
            ),
            if (_ended) _buildEndedOverlay(),
          ],
        ),
      ),
    );
  }

  // The tailor's avatar where the video will be.
  // The latest camera frame, filling the stage. gaplessPlayback keeps the
  // current picture while the next loads, so the ~1s refresh does not flicker;
  // frame.at makes each URL unique so a new frame is fetched, not the cached one.
  Widget _buildFrameLayer() {
    final frame = _frame!;
    return Image.network(
      '${frame.url}?v=${Uri.encodeComponent(frame.at)}',
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }

  Widget _buildStage() {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Transform.scale(scale: 0.96 + _pulse.value * 0.04, child: child),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 114,
            height: 114,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: DarkColors.error.withValues(alpha: 0.65), width: 2.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [DarkColors.teal, DarkColors.tealLight]),
                ),
                child: Center(
                  child: Text(
                    initialsOf(_tailorName, max: 1),
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 44),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            constraints: const BoxConstraints(maxWidth: 240),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
            child: Text(
              _stream.title,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.maybePop(context),
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [DarkColors.teal, DarkColors.tealLight]),
              ),
              child: Center(
                child: Text(
                  initialsOf(_tailorName, max: 1),
                  style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _tailorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  Text(
                    _stream.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(color: Colors.white60, fontSize: 10),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _report,
              tooltip: 'Report',
              icon: const Icon(Icons.flag_outlined, color: Colors.white70, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LiveBadge(),
            const SizedBox(width: 7),
            _TopChip(icon: Icons.remove_red_eye_rounded, text: compactCount(_viewers)),
            const SizedBox(width: 7),
            _TopChip(icon: Icons.timer_rounded, text: _duration),
          ],
        ),
      ],
    );
  }

  Widget _buildLikeButton() {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        _SideAction(
          icon: Icons.favorite_rounded,
          color: DarkColors.error,
          label: compactCount(_likes),
          onTap: _like,
        ),
        // Hearts float up from the button for every tap.
        ..._hearts.map((id) => Positioned(
              top: 0,
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey<int>(id),
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 900),
                  builder: (_, t, child) => Transform.translate(
                    offset: Offset((id % 3 - 1) * 12.0 * t, -110 * t),
                    child: Opacity(opacity: 1 - t, child: child),
                  ),
                  child: const Icon(Icons.favorite_rounded, color: DarkColors.error, size: 26),
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildGiftBubble(_GiftPop pop) {
    final gift = pop.gift;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: gift.color.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '${pop.who} sent a ${gift.name} ${gift.emoji}',
        style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12),
      ),
    );
  }

  Widget _buildPinned(GarmentPricing item) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 68, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DarkColors.tealLight.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: DarkColors.teal.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.push_pin_rounded, color: DarkColors.tealLight, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pinned by $_tailorName', style: GoogleFonts.poppins(color: Colors.white60, fontSize: 10)),
                Text(
                  item.garment,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  'Rs ${item.price.toInt()} · ${item.estimatedTime}',
                  style: GoogleFonts.poppins(color: DarkColors.tealLight, fontSize: 11),
                ),
              ],
            ),
          ),
          if (_tailor != null)
            GestureDetector(
              onTap: () => _orderPinned(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [DarkColors.teal, DarkColors.tealLight]),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Order',
                  style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChatLine(_ChatLine line) {
    final nameColor = line.mine ? DarkColors.gold : _nameColors[line.name.length % _nameColors.length];
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '${line.name}  ',
              style: GoogleFonts.poppins(color: nameColor, fontWeight: FontWeight.w700, fontSize: 12),
            ),
            TextSpan(
              text: line.text,
              style: GoogleFonts.poppins(
                color: line.gift ? DarkColors.gold : Colors.white.withValues(alpha: 0.88),
                fontWeight: line.gift ? FontWeight.w600 : FontWeight.normal,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _chatCtrl,
              enabled: !_ended,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                hintText: _ended ? 'Chat is closed' : 'Say something...',
                hintStyle: GoogleFonts.poppins(color: Colors.white38, fontSize: 13),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          IconButton(
            onPressed: _sendMessage,
            icon: const Icon(Icons.send_rounded, color: DarkColors.primaryLight, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildEndedOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.78),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.live_tv_rounded, color: Colors.white54, size: 56),
                const SizedBox(height: 14),
                Text(
                  'This live stream has ended',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  'Thanks for watching $_tailorName.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(color: Colors.white60, fontSize: 13),
                ),
                const SizedBox(height: 24),
                GradientButton(text: 'Back', width: 180, onTap: () => Navigator.pop(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  const _SideAction({required this.icon, required this.color, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
}

class _TopChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _TopChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white70, size: 12),
            const SizedBox(width: 4),
            Text(text, style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}

class _ChatLine {
  final String name, text;
  final bool mine, gift;
  const _ChatLine(this.name, this.text, {this.mine = false, this.gift = false});
}

class _Gift {
  final String emoji, name;
  final int amount;
  final Color color;
  const _Gift(this.emoji, this.name, this.amount, this.color);
}

// A gift pop-up: who sent it, "You" for the viewer's own.
class _GiftPop {
  final String who;
  final _Gift gift;
  const _GiftPop(this.who, this.gift);
}
