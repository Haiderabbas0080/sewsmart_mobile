// ignore_for_file: use_build_context_synchronously
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/payout_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/tailor_service.dart';

// The tailor's live stream (docs/API.md 3.16). The video needs a streaming
// service later (decision 12); the title, the numbers, the chat, the gifts
// and the pinned item are real and come from the API every few seconds.

// ─────────────────────────────────────────────────────────────────────────────
// Entry point
// ─────────────────────────────────────────────────────────────────────────────
class TailorLiveScreen extends StatefulWidget {
  const TailorLiveScreen({super.key});
  @override
  State<TailorLiveScreen> createState() => _TailorLiveScreenState();
}

enum _Phase { setup, live, ended }

// ─────────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────────
class _TailorLiveScreenState extends State<TailorLiveScreen>
    with TickerProviderStateMixin {

  // ── Phase ─────────────────────────────────────────────────────────────────
  _Phase _phase = _Phase.setup;

  // ── Setup form ─────────────────────────────────────────────────────────────
  final _titleCtrl = TextEditingController();
  String _category  = 'Bridal Work';
  bool   _giftsOn   = true;
  bool   _frontCam  = true;

  // ── Live stats ─────────────────────────────────────────────────────────────
  int    _viewers    = 0;
  int    _peakView   = 0;
  int    _likes      = 0;
  double _earnings   = 0;
  int    _durSec     = 0;

  // ── Chat ──────────────────────────────────────────────────────────────────
  final List<_Msg> _msgs = [];
  final _chatScroll = ScrollController();

  // ── Gift overlay ──────────────────────────────────────────────────────────
  final List<_GiftPop> _pops = [];
  // How many of each gift arrived during the stream, by gift name.
  final Map<String, int> _giftCounts = {};

  // ── The stream on the server ───────────────────────────────────────────────
  final _tailors = TailorService();
  LiveStream? _stream;
  bool _starting = false;
  bool _polling = false;
  // Chat lines and gifts already shown, by ID, so each shows once.
  final Set<String> _seenLines = {};
  final Set<String> _seenGifts = {};
  // The tailor's price list, for pinning an item.
  List<GarmentPricing> _garments = [];

  // ── Timers ────────────────────────────────────────────────────────────────
  // The clock ticks every second; the numbers and the chat come every 3 seconds.
  Timer? _clockTmr, _pollTmr;

  // ── Camera ──────────────────────────────────────────────────────────────────
  // The real camera. Its preview shows here, and while live a snapshot goes to
  // the server about once a second (the viewer's "video"). _frameTmr drives it.
  CameraController? _cam;
  List<CameraDescription> _cameras = [];
  bool _camReady = false;
  String? _camError;
  Timer? _frameTmr;
  bool _sendingFrame = false;
  // The snapshot being taken, which has to finish before the camera closes.
  Future<void>? _shooting;
  bool _switching = false;

  // ── Animations ────────────────────────────────────────────────────────────
  late final AnimationController _pulseCtrl;
  late final Animation<double>   _pulseAnim;

  // ─── Categories and gifts, as the API has them ────────────────────────────
  static const _kCats = [
    'Bridal Work', 'Stitching Tutorial', 'Design Showcase', 'Q&A Session',
  ];
  static const _kGifts = <_Gift>[
    _Gift('⭐', 'Star',    10,  DarkColors.gold),
    _Gift('🌹', 'Rose',   50,  DarkColors.error),
    _Gift('💎', 'Diamond',100, DarkColors.info),
    _Gift('👑', 'Crown',  500, DarkColors.secondary),
  ];

  // ─────────────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.88, end: 1.0).animate(
        CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));
    _initCamera();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _chatScroll.dispose();
    _clockTmr?.cancel();
    _pollTmr?.cancel();
    _frameTmr?.cancel();
    _cam?.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  // ── Camera ──────────────────────────────────────────────────────────────────
  // Opens the camera so the preview works in setup and the snapshots work while
  // live. A missing camera or a denied permission just leaves a friendly note;
  // the stream still runs (chat, gifts, numbers) without the picture.
  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (mounted) setState(() => _camError = 'No camera found on this device');
        return;
      }
      if (!await _openCamera() && mounted) {
        setState(() => _camError = 'Camera unavailable — allow camera access');
      }
    } catch (_) {
      if (mounted) setState(() => _camError = 'Camera unavailable — allow camera access');
    }
  }

  // Opens the front or the back camera. Most phones can only have one open, so
  // the one in use closes first. False when it could not open.
  Future<bool> _openCamera() async {
    final old = _cam;
    if (old != null) {
      setState(() { _cam = null; _camReady = false; });
      // The preview leaves the screen before its camera closes.
      await WidgetsBinding.instance.endOfFrame;
      await _shooting?.timeout(const Duration(seconds: 3), onTimeout: () {});
      try {
        await old.dispose();
      } catch (_) {
        // Closed already.
      }
      if (!mounted) return false;
    }
    final want = _frontCam ? CameraLensDirection.front : CameraLensDirection.back;
    final desc = _cameras.firstWhere((c) => c.lensDirection == want, orElse: () => _cameras.first);
    final controller = CameraController(
      desc,
      ResolutionPreset.medium, // ~480p keeps each snapshot small over the network
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await controller.initialize();
    } catch (_) {
      try {
        await controller.dispose();
      } catch (_) {
        // It never opened.
      }
      return false;
    }
    if (!mounted) { await controller.dispose(); return false; }
    try {
      // The back camera would flash at every snapshot in a dark room.
      await controller.setFlashMode(FlashMode.off);
    } catch (_) {
      // No flash on this camera.
    }
    if (!mounted) { await controller.dispose(); return false; }
    setState(() { _cam = controller; _camReady = true; _camError = null; });
    return true;
  }

  // Goes back to the camera that worked when the other one does not open.
  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _switching) return;
    setState(() { _switching = true; _frontCam = !_frontCam; });
    if (!await _openCamera() && mounted) {
      final failed = _frontCam ? 'front' : 'back';
      setState(() => _frontCam = !_frontCam);
      final back = await _openCamera();
      if (mounted) {
        if (!back) setState(() => _camError = 'Camera unavailable — allow camera access');
        _snack('The $failed camera could not be opened', DarkColors.error);
      }
    }
    if (mounted) setState(() => _switching = false);
  }

  // Starts sending snapshots while live. Each tick captures one frame and posts
  // it; a slow or failed send simply skips that frame.
  void _startFrames(String streamId) {
    _frameTmr?.cancel();
    _frameTmr = Timer.periodic(const Duration(milliseconds: 1300), (_) => _sendFrame(streamId));
  }

  void _stopFrames() {
    _frameTmr?.cancel();
    _frameTmr = null;
  }

  Future<void> _sendFrame(String streamId) async {
    final cam = _cam;
    if (cam == null || !_camReady || _sendingFrame || _phase != _Phase.live) return;
    if (cam.value.isTakingPicture) return;
    _sendingFrame = true;
    try {
      final picture = cam.takePicture();
      _shooting = picture.then((_) {}, onError: (_) {});
      final shot = await picture;
      final bytes = await shot.readAsBytes();
      await _tailors.sendStreamFrame(streamId, bytes);
    } catch (_) {
      // Skip this frame; the next tick tries again.
    }
    _sendingFrame = false;
  }

  // The live camera preview filling its box, or the given placeholder until the
  // camera is ready. previewSize is landscape, so width and height are swapped
  // for the portrait screen.
  Widget _cameraLayer({required Widget placeholder}) {
    final cam = _cam;
    if (!_camReady || cam == null) return placeholder;
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: cam.value.previewSize?.height ?? 1080,
        height: cam.value.previewSize?.width ?? 1920,
        child: CameraPreview(cam),
      ),
    );
  }

  // The first letter of the business name, for the avatar.
  String get _initial {
    final name = (_stream?.tailorName ?? '').trim().isNotEmpty
        ? _stream!.tailorName.trim()
        : (AuthService().currentUser?.name ?? 'S').trim();
    return name.isEmpty ? 'S' : name[0].toUpperCase();
  }

  // ── Duration string ───────────────────────────────────────────────────────
  String get _dur {
    final m = _durSec ~/ 60, s = _durSec % 60;
    return '${m.toString().padLeft(2,'0')}:${s.toString().padLeft(2,'0')}';
  }

  void _snack(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, style: GoogleFonts.poppins()),
      backgroundColor: color,
    ));
  }

  _Gift? _giftByName(String name) => _kGifts.where((g) => g.name == name).firstOrNull;

  // ── Start stream ──────────────────────────────────────────────────────────
  // POST /api/streams. A stream still live from before, such as after the
  // app was closed while streaming, is picked up again instead.
  Future<void> _startStream() async {
    if (_starting) return;
    if (_titleCtrl.text.trim().length < 3) {
      _snack('Please add a stream title of at least 3 letters', DarkColors.error);
      return;
    }
    setState(() => _starting = true);
    var stream = await _tailors.startStream(
      tailorId: AuthService().currentUser?.id ?? '',
      title: _titleCtrl.text,
      category: _category,
      giftsEnabled: _giftsOn,
    );
    var resumed = false;
    if (stream == null && (_tailors.lastError ?? '').contains('End your current live stream')) {
      stream = await _tailors.getMyLiveStream();
      resumed = stream != null;
    }
    if (!mounted) return;
    setState(() => _starting = false);
    if (stream == null) {
      _snack(_tailors.lastError ?? 'You could not go live. Try again.', DarkColors.error);
      return;
    }
    _goLive(stream);
    if (resumed) _snack('Your live stream was still on, so it carries on.', DarkColors.info);
  }

  // Never below zero, even when the phone's clock is behind the server's.
  int _secondsSince(DateTime start) {
    final seconds = DateTime.now().difference(start).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  void _goLive(LiveStream stream) {
    setState(() {
      _phase = _Phase.live;
      _stream = stream;
      _applyNumbers(stream);
      _durSec = _secondsSince(stream.startedAt);
      _msgs.clear(); _pops.clear();
      _seenLines.clear();
      // Gifts from before the screen opened do not pop up again.
      _seenGifts..clear()..addAll(stream.recentGifts.map((g) => g.id));
      if (_titleCtrl.text.trim().isEmpty) _titleCtrl.text = stream.title;
    });
    _clockTmr?.cancel();
    _clockTmr = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _durSec = _secondsSince(stream.startedAt));
    });
    _pollTmr?.cancel();
    _pollTmr = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
    _poll();
    _loadGarments();
    _startFrames(stream.id);
  }

  void _applyNumbers(LiveStream stream) {
    _viewers = stream.viewers;
    _peakView = stream.peakViewers;
    _likes = stream.likes;
    _earnings = stream.earnings;
    _giftCounts
      ..clear()
      ..addEntries(stream.gifts.map((g) => MapEntry(g.name, g.count)));
  }

  // GET /api/streams/:id and its messages: the numbers, the new chat lines
  // and the new gifts.
  Future<void> _poll() async {
    final current = _stream;
    if (current == null || _polling || _phase != _Phase.live) return;
    _polling = true;
    final fresh = await _tailors.getStream(current.id);
    final lines = await _tailors.getStreamMessages(current.id);
    _polling = false;
    if (!mounted || _phase != _Phase.live) return;
    final newLines = lines.where((line) => _seenLines.add(line.id)).toList();
    final newGifts = (fresh?.recentGifts ?? const <LiveGiftEvent>[])
        .where((gift) => _seenGifts.add(gift.id))
        .toList();
    setState(() {
      if (fresh != null) {
        _stream = fresh;
        _applyNumbers(fresh);
      }
      for (final line in newLines) {
        _msgs.add(_Msg(line.viewerName, line.text));
      }
      while (_msgs.length > 40) {
        _msgs.removeAt(0);
      }
      for (final event in newGifts) {
        final gift = _giftByName(event.gift);
        if (gift != null) _pops.add(_GiftPop(event.viewerName, gift));
      }
      while (_pops.length > 3) {
        _pops.removeAt(0);
      }
    });
    if (newLines.isNotEmpty) _scrollChatToEnd();
    for (var i = 0; i < newGifts.length; i++) {
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted && _pops.isNotEmpty) setState(() => _pops.removeAt(0));
      });
    }
    // Ended somewhere else, such as on another phone.
    if (fresh != null && fresh.status != 'live') _finish(fresh);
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

  Future<void> _loadGarments() async {
    final garments = await _tailors.getGarments(AuthService().currentUser?.id ?? '');
    if (mounted) setState(() => _garments = garments);
  }

  // ── Reply in the chat ─────────────────────────────────────────────────────
  void _openReply() {
    final current = _stream;
    if (current == null) return;
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      // A dialog opens outside this screen's dark theme, and the light theme
      // gave the field a white background under its white text.
      builder: (dCtx) => Theme(
        data: AppTheme.dark,
        child: AlertDialog(
        backgroundColor: DarkColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Reply to your viewers',
            style: GoogleFonts.poppins(color: DarkColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 300,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          cursorColor: DarkColors.tealLight,
          style: GoogleFonts.poppins(color: DarkColors.textPrimary, fontSize: 13),
          decoration: InputDecoration(
            filled: true,
            fillColor: DarkColors.card,
            counterStyle: GoogleFonts.poppins(color: DarkColors.textSecondary, fontSize: 10),
            hintText: 'Write a message...',
            hintStyle: GoogleFonts.poppins(color: DarkColors.textMuted, fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: Text('Cancel', style: GoogleFonts.poppins(color: DarkColors.textMuted)),
          ),
          TextButton(
            onPressed: () async {
              final text = ctrl.text.trim();
              if (text.isEmpty) return;
              Navigator.pop(dCtx);
              final line = await _tailors.sendStreamMessage(current.id, text);
              if (!mounted) return;
              if (line == null) {
                _snack(_tailors.lastError ?? 'Your reply was not sent', DarkColors.error);
                return;
              }
              // A refresh may have shown it already.
              if (!_seenLines.add(line.id)) return;
              setState(() => _msgs.add(_Msg(line.viewerName, line.text)));
              _scrollChatToEnd();
            },
            child: Text('Send',
                style: GoogleFonts.poppins(color: DarkColors.tealLight, fontWeight: FontWeight.w600)),
          ),
        ],
        ),
      ),
    );
  }

  // ── Share ─────────────────────────────────────────────────────────────────
  // There is no web page for a stream, so the text says where to watch it.
  Future<void> _shareStream(BuildContext button) async {
    final current = _stream;
    if (current == null) return;
    final box = button.findRenderObject() as RenderBox?;
    final name = current.tailorName.isNotEmpty ? current.tailorName : (AuthService().currentUser?.name ?? 'I');
    try {
      await SharePlus.instance.share(ShareParams(
        subject: '$name is live on SewSmart',
        text: '$name is live on SewSmart now: "${current.title}"\n'
            'Open the SewSmart app and look under Live Now to watch, ask questions and order.',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (_) {
      if (mounted) _snack('Sharing is not available on this device', DarkColors.error);
    }
  }

  // ── Pin items ─────────────────────────────────────────────────────────────
  static const _maxPinned = 5;

  // Pins an item above the others, or takes it down.
  Future<void> _togglePin(GarmentPricing item) async {
    final current = _stream;
    if (current == null) return;
    final ids = current.pinned.map((g) => g.id).toList();
    final unpin = ids.remove(item.id);
    if (!unpin) {
      if (ids.length >= _maxPinned) {
        _snack('You can pin up to $_maxPinned items. Unpin one first.', DarkColors.warning);
        return;
      }
      ids.insert(0, item.id);
    }
    final fresh = await _tailors.pinStreamItems(current.id, ids);
    if (!mounted) return;
    if (fresh == null) {
      _snack(_tailors.lastError ?? 'Could not pin the item', DarkColors.error);
      return;
    }
    setState(() => _stream = fresh);
  }

  // ── End stream ────────────────────────────────────────────────────────────
  // PUT /api/streams/:id/end. The summary shows the server's final numbers.
  Future<void> _endStream() async {
    final current = _stream;
    if (current == null) return;
    final ended = await _tailors.endStream(current.id);
    if (!mounted) return;
    if (ended != null) {
      _finish(ended);
      return;
    }
    final latest = await _tailors.getStream(current.id);
    if (!mounted) return;
    if (latest != null && latest.status != 'live') {
      _finish(latest);
    } else {
      _snack(_tailors.lastError ?? 'The stream could not be ended. Try again.', DarkColors.error);
    }
  }

  void _finish(LiveStream ended) {
    _clockTmr?.cancel();
    _pollTmr?.cancel();
    _stopFrames();
    setState(() {
      _stream = ended;
      _applyNumbers(ended);
      _durSec = ended.durationSeconds;
      _phase = _Phase.ended;
      _pops.clear();
    });
  }

  void _resetToSetup() {
    _stopFrames();
    setState(() {
      _phase = _Phase.setup;
      _stream = null;
      _viewers = 0; _peakView = 0; _likes = 0;
      _earnings = 0; _durSec = 0;
      _msgs.clear(); _pops.clear(); _giftCounts.clear();
      _seenLines.clear(); _seenGifts.clear();
      _titleCtrl.clear();
    });
  }

  // POST /api/withdrawals for the stream's earnings, from the summary.
  Future<void> _withdrawEarnings() async {
    if (_earnings < PayoutService.minimumWithdrawal) {
      _snack(
        'The minimum withdrawal is Rs ${PayoutService.minimumWithdrawal.toInt()}. These earnings stay in your balance.',
        DarkColors.warning,
      );
      return;
    }
    final payouts = PayoutService();
    final withdrawal = await payouts.requestWithdrawal(amount: _earnings);
    if (!mounted) return;
    if (withdrawal == null) {
      _snack(payouts.lastError ?? 'The withdrawal could not be asked for. Try again.', DarkColors.error);
    } else {
      _snack('Rs ${withdrawal.amount.toInt()} withdrawal requested. It is paid on Monday.', DarkColors.success);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    // While live, the back button asks before ending the stream instead of
    // closing the screen and dropping the viewers.
    // The live studio keeps the dark look while the light theme is on too.
    return AlwaysDark(
      child: PopScope(
        canPop: _phase != _Phase.live,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmEnd();
        },
        child: switch (_phase) {
          _Phase.setup => _buildSetup(),
          _Phase.live => _buildLive(),
          _Phase.ended => _buildSummary(),
        },
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 1 ── SETUP SCREEN
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildSetup() {
    return Scaffold(
      backgroundColor: DarkColors.bg,
      body: AuroraBackground(
        // The live studio keeps the dark look in the light theme too.
        alwaysDark: true,
        orb1: DarkColors.tealOrb,
        orb2: DarkColors.purpleOrb,
        orb3: DarkColors.orangeOrb,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                // ── Header ──────────────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 6),
                  child: Row(children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.arrow_back_ios_rounded,
                          color: DarkColors.textPrimary, size: 20),
                    ),
                    const SizedBox(width: 4),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('Live Stream', style: GoogleFonts.poppins(
                          color: DarkColors.textPrimary,
                          fontWeight: FontWeight.bold, fontSize: 18)),
                      Text('Show your work live, get orders and gifts',
                          style: GoogleFonts.poppins(
                              color: DarkColors.textMuted, fontSize: 11)),
                    ])),
                  ]),
                ),

                // ── Camera preview ───────────────────────────────────────────
                Container(
                  height: 196,
                  decoration: BoxDecoration(
                    color: DarkColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: DarkColors.divider),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(alignment: Alignment.center, children: [
                    // Real camera preview, or the avatar until the camera is ready.
                    Positioned.fill(
                      child: _cameraLayer(
                        placeholder: Stack(alignment: Alignment.center, children: [
                          AnimatedBuilder(
                            animation: _pulseAnim,
                            builder: (ctx, child) => Transform.scale(
                              scale: _pulseAnim.value,
                              child: Container(
                                width: 98, height: 98,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: DarkColors.tealLight.withValues(alpha: 0.35),
                                      width: 2),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: 72, height: 72,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                  colors: [DarkColors.teal, DarkColors.tealLight]),
                            ),
                            child: const Center(
                              child: Icon(Icons.videocam_rounded, color: Colors.white, size: 34),
                            ),
                          ),
                        ]),
                      ),
                    ),
                    // PREVIEW badge
                    Positioned(top: 12, left: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                            color: DarkColors.error,
                            borderRadius: BorderRadius.circular(6)),
                        child: Text('PREVIEW', style: GoogleFonts.poppins(
                            color: Colors.white, fontSize: 9,
                            fontWeight: FontWeight.bold)),
                      ),
                    ),
                    // Flip camera, only with a second camera to flip to.
                    if (_cameras.length > 1)
                    Positioned(top: 8, right: 10,
                      child: GestureDetector(
                        onTap: _switchCamera,
                        child: Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.flip_camera_ios_rounded,
                              color: Colors.white, size: 20),
                        ),
                      ),
                    ),
                    // Camera label / status
                    Positioned(bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          _camError ?? (!_camReady
                              ? (_switching ? 'Switching camera…' : 'Starting camera… allow camera access if asked')
                              : (_frontCam ? '📷 Front Camera' : '📷 Back Camera')),
                          style: GoogleFonts.poppins(
                              color: _camError != null ? DarkColors.gold : Colors.white70, fontSize: 11),
                        ),
                      ),
                    ),
                  ]),
                  ),
                ),
                const SizedBox(height: 22),

                // ── Title ────────────────────────────────────────────────────
                Text('Stream Title', style: GoogleFonts.poppins(
                    color: DarkColors.textPrimary,
                    fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: DarkColors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DarkColors.divider),
                  ),
                  child: TextField(
                    controller: _titleCtrl,
                    style: GoogleFonts.poppins(
                        color: DarkColors.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText:
                          'e.g. "Bridal Lehenga Live Stitching Session"',
                      hintStyle: GoogleFonts.poppins(
                          color: DarkColors.textMuted, fontSize: 12),
                      prefixIcon: const Icon(Icons.title_rounded,
                          color: DarkColors.tealLight, size: 18),
                      border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false,
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 13, horizontal: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // ── Category ─────────────────────────────────────────────────
                Text('Category', style: GoogleFonts.poppins(
                    color: DarkColors.textPrimary,
                    fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: _kCats.map((cat) {
                    final sel = _category == cat;
                    return GestureDetector(
                      onTap: () => setState(() => _category = cat),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: sel
                              ? DarkColors.teal.withValues(alpha: 0.18)
                              : DarkColors.card,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: sel
                                ? DarkColors.tealLight
                                : DarkColors.divider,
                          ),
                        ),
                        child: Text(cat,
                            style: GoogleFonts.poppins(
                                color: sel
                                    ? DarkColors.tealLight
                                    : DarkColors.textSecondary,
                                fontSize: 12,
                                fontWeight: sel
                                    ? FontWeight.w600
                                    : FontWeight.normal)),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),

                // ── Gifts toggle ─────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: DarkColors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: DarkColors.divider),
                  ),
                  child: Row(children: [
                    Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(
                        color: DarkColors.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.card_giftcard_rounded,
                          color: DarkColors.gold, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Enable Gifts',
                            style: GoogleFonts.poppins(
                                color: DarkColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13)),
                        Text('Viewers can send you paid gifts',
                            style: GoogleFonts.poppins(
                                color: DarkColors.textMuted, fontSize: 11)),
                      ],
                    )),
                    Switch(
                      value: _giftsOn,
                      onChanged: (v) => setState(() => _giftsOn = v),
                      activeTrackColor: DarkColors.teal.withValues(alpha: 0.5),
                      activeColor: DarkColors.tealLight, // ignore: deprecated_member_use
                    ),
                  ]),
                ),
                const SizedBox(height: 12),

                // ── Gift types ───────────────────────────────────────────────
                if (_giftsOn) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DarkColors.gold.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: DarkColors.gold.withValues(alpha: 0.22)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const Icon(Icons.monetization_on_rounded,
                              color: DarkColors.gold, size: 14),
                          const SizedBox(width: 6),
                          Text('Viewer Gift Types',
                              style: GoogleFonts.poppins(
                                  color: DarkColors.gold,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12)),
                        ]),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment:
                              MainAxisAlignment.spaceEvenly,
                          children: _kGifts.map((g) => Column(children: [
                            Text(g.emoji,
                                style: const TextStyle(fontSize: 24)),
                            const SizedBox(height: 4),
                            Text(g.name,
                                style: GoogleFonts.poppins(
                                    color: g.color,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600)),
                            Text('Rs ${g.amount}',
                                style: GoogleFonts.poppins(
                                    color: DarkColors.textMuted,
                                    fontSize: 10)),
                          ])).toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // ── Tips ─────────────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: DarkColors.primary.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: DarkColors.primary.withValues(alpha: 0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.tips_and_updates_rounded,
                            color: DarkColors.primaryLight, size: 14),
                        const SizedBox(width: 6),
                        Text('Tips to Get More Orders',
                            style: GoogleFonts.poppins(
                                color: DarkColors.primaryLight,
                                fontWeight: FontWeight.w600,
                                fontSize: 12)),
                      ]),
                      const SizedBox(height: 8),
                      ...[
                        'Go live between 6 PM – 10 PM (peak hours)',
                        'Show work-in-progress for higher engagement',
                        'Reply to comments — it attracts more gifts',
                        'Tell your customers in chat before you go live',
                        'Pin your best design to drive direct orders',
                      ].map((t) => Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(children: [
                          const Icon(Icons.check_circle_rounded,
                              color: DarkColors.success, size: 12),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(t,
                                style: GoogleFonts.poppins(
                                    color: DarkColors.textSecondary,
                                    fontSize: 11)),
                          ),
                        ]),
                      )),
                    ],
                  ),
                ),
                const SizedBox(height: 30),

                // ── GO LIVE button ───────────────────────────────────────────
                GestureDetector(
                  onTap: _starting ? null : _startStream,
                  child: Container(
                    width: double.infinity, height: 56,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [Color(0xFFDC2626), Color(0xFFF87171)]),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: DarkColors.error.withValues(alpha: 0.45),
                          blurRadius: 18, offset: const Offset(0, 7)),
                      ],
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      Container(
                        width: 10, height: 10,
                        decoration: const BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 12),
                      Text(_starting ? 'Going Live…' : 'Go Live',
                          style: GoogleFonts.poppins(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              letterSpacing: 1.4)),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 2 ── LIVE SCREEN
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLive() {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [

        // ── Dark camera bg ────────────────────────────────────────────────
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xFF04010F), Color(0xFF080318), Color(0xFF040210)],
            ),
          ),
        ),

        // ── Live camera, filling the screen while streaming ────────────────
        Positioned.fill(child: _cameraLayer(placeholder: const SizedBox.shrink())),
        // A scrim over the video so the chat and stats stay readable.
        if (_camReady)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.55),
                  ],
                ),
              ),
            ),
          ),

        // ── Animated radial glow ──────────────────────────────────────────
        AnimatedBuilder(
          animation: _pulseAnim,
          builder: (ctx, child) => Opacity(
            opacity: 0.05 + _pulseAnim.value * 0.06,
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
        ),

        // ── Tailor avatar (centre) — only until the camera is live ─────────
        if (!_camReady)
        Center(
          child: AnimatedBuilder(
            animation: _pulseAnim,
            builder: (_, child) => Transform.scale(
              scale: 0.96 + _pulseAnim.value * 0.04, child: child),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Live ring
              Container(
                width: 114, height: 114,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: DarkColors.error.withValues(alpha: 0.65),
                      width: 2.5),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                          colors: [DarkColors.teal, DarkColors.tealLight]),
                    ),
                    child: Center(
                      child: Text(_initial,
                          style: const TextStyle(color: Colors.white,
                              fontWeight: FontWeight.bold, fontSize: 44)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8)),
                // Why there is no picture, or the title.
                child: Text(_switching ? 'Switching camera…' : (_camError ?? _titleCtrl.text),
                    style: GoogleFonts.poppins(
                        color: Colors.white70, fontSize: 12)),
              ),
            ]),
          ),
        ),

        // ── TOP BAR ──────────────────────────────────────────────────────
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              // LIVE
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: DarkColors.error,
                    borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 6, height: 6,
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle)),
                  const SizedBox(width: 5),
                  Text('LIVE',
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11)),
                ]),
              ),
              const SizedBox(width: 7),
              // Viewers
              _TopChip(Icons.remove_red_eye_rounded, '$_viewers'),
              const SizedBox(width: 7),
              // Timer
              _TopChip(Icons.timer_rounded, _dur),
              const Spacer(),
              // Earnings
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: DarkColors.success.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.payments_rounded,
                      color: Colors.white, size: 13),
                  const SizedBox(width: 4),
                  Text('Rs ${_earnings.toInt()}',
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ]),
              ),
            ]),
          ),
        ),

        // ── RIGHT SIDE ACTIONS ────────────────────────────────────────────
        SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _SideBtn(
                  icon: Icons.favorite_rounded,
                  color: DarkColors.error,
                  label: _likes > 999
                      ? '${(_likes / 1000).toStringAsFixed(1)}k'
                      : '$_likes',
                ),
                const SizedBox(height: 14),
                Builder(
                  builder: (button) => GestureDetector(
                    onTap: () => _shareStream(button),
                    child: const _SideBtn(icon: Icons.share_rounded, color: Colors.white, label: 'Share'),
                  ),
                ),
              ]),
            ),
          ),
        ),

        // ── PINNED ITEMS, the newest on top ─────────────────────────────────
        Builder(builder: (context) {
          final pinned = _stream?.pinned ?? const <GarmentPricing>[];
          if (pinned.isEmpty) return const SizedBox.shrink();
          return SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 52, left: 12, right: 68),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                for (final item in pinned)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: DarkColors.teal.withValues(alpha: 0.6)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.push_pin_rounded, color: DarkColors.tealLight, size: 14),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('${item.garment} · Rs ${item.price.toInt()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ),
                  ],
                ),
              ),
            ),
          );
        }),

        // ── GIFT POP-UPS ──────────────────────────────────────────────────
        SafeArea(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 12, top: 50),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _pops.map((p) => _GiftBubble(pop: p)).toList(),
              ),
            ),
          ),
        ),

        // ── BOTTOM: Chat + Controls ───────────────────────────────────────
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Chat
              SizedBox(
                height: 170,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 68),
                  child: ListView.builder(
                    controller: _chatScroll,
                    itemCount: _msgs.length,
                    itemBuilder: (_, i) {
                      final m = _msgs[i];
                      final colors = [
                        DarkColors.tealLight, DarkColors.primaryLight,
                        DarkColors.gold, DarkColors.error, DarkColors.info,
                      ];
                      final c = colors[m.viewer.length % colors.length];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: RichText(
                          text: TextSpan(children: [
                            TextSpan(
                              text: '${m.viewer}  ',
                              style: GoogleFonts.poppins(
                                  color: c,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12),
                            ),
                            TextSpan(
                              text: m.text,
                              style: GoogleFonts.poppins(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 12),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 6),

              // Controls bar
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 18),
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // No Mic button: the live preview sends pictures only, no
                    // sound, so muting did nothing.
                    // Flip, only with a second camera to flip to.
                    if (_cameras.length > 1)
                    GestureDetector(
                      onTap: _switchCamera,
                      child: const _CtrlBtn(
                          icon: Icons.flip_camera_ios_rounded,
                          label: 'Flip',
                          color: Colors.white70),
                    ),
                    // Showcase
                    GestureDetector(
                      onTap: () => _showShowcase(),
                      child: const _CtrlBtn(
                          icon: Icons.checkroom_rounded,
                          label: 'Showcase',
                          color: DarkColors.tealLight),
                    ),
                    // Reply in the chat
                    GestureDetector(
                      onTap: _openReply,
                      child: const _CtrlBtn(
                          icon: Icons.chat_bubble_rounded,
                          label: 'Reply',
                          color: DarkColors.primaryLight),
                    ),
                    // End live
                    GestureDetector(
                      onTap: _confirmEnd,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 9),
                        decoration: BoxDecoration(
                            color: DarkColors.error,
                            borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          const Icon(Icons.stop_circle_rounded,
                              color: Colors.white, size: 15),
                          const SizedBox(width: 5),
                          Text('End',
                              style: GoogleFonts.poppins(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12)),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),

      ]),
    );
  }

  // ── Showcase bottom sheet ────────────────────────────────────────────────
  // Stays open while items are pinned. The pinned ones are listed first.
  void _showShowcase() {
    showModalBottomSheet(
      context: context,
      backgroundColor: DarkColors.surface,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => StatefulBuilder(builder: (shCtx, refresh) {
        final pinnedItems = _stream?.pinned ?? const <GarmentPricing>[];
        final pinnedIds = pinnedItems.map((g) => g.id).toSet();
        final items = [...pinnedItems, ..._garments.where((g) => !pinnedIds.contains(g.id))];
        return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                  width: 36, height: 4,
                  decoration: BoxDecoration(
                      color: DarkColors.divider,
                      borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 16),
            Text('Pin Designs to Showcase',
                style: GoogleFonts.poppins(
                    color: DarkColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15)),
            Text('Up to $_maxPinned at a time. Viewers can order them from the stream.',
                style: GoogleFonts.poppins(
                    color: DarkColors.textMuted, fontSize: 11)),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Add items to your price list first. Viewers order from it.',
                    style: GoogleFonts.poppins(color: DarkColors.textMuted, fontSize: 12)),
              ),
            ...items.map((item) {
              final pinned = pinnedIds.contains(item.id);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(
                    color: DarkColors.teal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(pinned ? Icons.push_pin_rounded : Icons.checkroom_rounded,
                      color: DarkColors.tealLight, size: 20),
                ),
                title: Text(item.garment,
                    style: GoogleFonts.poppins(
                        color: DarkColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                subtitle: Text('Rs ${item.price.toInt()}',
                    style: GoogleFonts.poppins(
                        color: DarkColors.success, fontSize: 12)),
                trailing: GestureDetector(
                  onTap: () async {
                    // The limit is said on the live screen, under the sheet.
                    if (!pinned && pinnedItems.length >= _maxPinned) Navigator.pop(shCtx);
                    await _togglePin(item);
                    if (shCtx.mounted) refresh(() {});
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: DarkColors.teal.withValues(alpha: pinned ? 0.35 : 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: DarkColors.tealLight.withValues(alpha: 0.3)),
                    ),
                    child: Text(pinned ? 'Unpin' : 'Pin',
                        style: GoogleFonts.poppins(
                            color: DarkColors.tealLight,
                            fontWeight: FontWeight.w600,
                            fontSize: 12)),
                  ),
                ),
              );
            }),
          ],
        ),
        );
      }),
    );
  }

  // ── Confirm end dialog ───────────────────────────────────────────────────
  void _confirmEnd() {
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: DarkColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16)),
        title: Text('End Live Stream?',
            style: GoogleFonts.poppins(
                color: DarkColors.textPrimary,
                fontWeight: FontWeight.bold)),
        content: Text(
          "You've earned Rs ${_earnings.toInt()} so far.\n"
          "Are you sure you want to end?",
          style: GoogleFonts.poppins(
              color: DarkColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: Text('Keep Streaming',
                style: GoogleFonts.poppins(color: DarkColors.tealLight)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dCtx);
              _endStream();
            },
            child: Text('End Stream',
                style: GoogleFonts.poppins(
                    color: DarkColors.error,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 3 ── SUMMARY SCREEN
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildSummary() {
    return Scaffold(
      backgroundColor: DarkColors.bg,
      body: AuroraBackground(
        // The live studio keeps the dark look in the light theme too.
        alwaysDark: true,
        orb1: DarkColors.tealOrb,
        orb2: DarkColors.orangeOrb,
        orb3: DarkColors.purpleOrb,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 48),
            child: Column(
              children: [

                // ── Trophy ──────────────────────────────────────────────────
                Container(
                  width: 92, height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                        colors: [DarkColors.gold, DarkColors.warning]),
                    boxShadow: [BoxShadow(
                        color: DarkColors.gold.withValues(alpha: 0.45),
                        blurRadius: 24)],
                  ),
                  child: const Icon(Icons.emoji_events_rounded,
                      color: Colors.white, size: 50),
                ),
                const SizedBox(height: 16),
                Text('Stream Ended!',
                    style: GoogleFonts.poppins(
                        color: DarkColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
                Text('Great session — here\'s your summary',
                    style: GoogleFonts.poppins(
                        color: DarkColors.textMuted, fontSize: 12)),
                const SizedBox(height: 24),

                // ── Earnings card ────────────────────────────────────────────
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      DarkColors.success.withValues(alpha: 0.18),
                      DarkColors.success.withValues(alpha: 0.07),
                    ]),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: DarkColors.success.withValues(alpha: 0.4)),
                  ),
                  child: Column(children: [
                    Text('Total Earnings',
                        style: GoogleFonts.poppins(
                            color: DarkColors.textMuted, fontSize: 13)),
                    const SizedBox(height: 6),
                    Text('Rs ${_earnings.toInt()}',
                        style: GoogleFonts.poppins(
                            color: DarkColors.success,
                            fontWeight: FontWeight.bold,
                            fontSize: 38)),
                    Text('from viewer gifts',
                        style: GoogleFonts.poppins(
                            color: DarkColors.textMuted, fontSize: 11)),
                  ]),
                ),
                const SizedBox(height: 16),

                // ── Stats grid ────────────────────────────────────────────────
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.55,
                  children: [
                    _StatCard('Peak Viewers', '$_peakView',
                        Icons.remove_red_eye_rounded, DarkColors.info),
                    _StatCard('Total Likes', '$_likes',
                        Icons.favorite_rounded, DarkColors.error),
                    _StatCard('Duration', _dur,
                        Icons.timer_rounded, DarkColors.primary),
                    _StatCard('Category', _category,
                        Icons.category_rounded, DarkColors.teal),
                  ],
                ),
                const SizedBox(height: 16),

                // ── Gift breakdown ────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: DarkColors.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: DarkColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.card_giftcard_rounded,
                            color: DarkColors.gold, size: 15),
                        const SizedBox(width: 7),
                        Text('Gifts Received',
                            style: GoogleFonts.poppins(
                                color: DarkColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13)),
                      ]),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: _kGifts.map((g) {
                          final cnt = _giftCounts[g.name] ?? 0;
                          return Column(children: [
                            Text(g.emoji,
                                style: const TextStyle(fontSize: 26)),
                            const SizedBox(height: 4),
                            Text('×$cnt',
                                style: GoogleFonts.poppins(
                                    color: g.color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14)),
                            Text('Rs ${g.amount}',
                                style: GoogleFonts.poppins(
                                    color: DarkColors.textMuted,
                                    fontSize: 10)),
                          ]);
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),

                // ── Withdraw button, only when the stream earned something ────
                if (_earnings > 0)
                GestureDetector(
                  // POST /api/withdrawals. Payouts have a minimum, as the payout screen explains.
                  onTap: _withdrawEarnings,
                  child: Container(
                    width: double.infinity, height: 54,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                          colors: [DarkColors.success, Color(0xFF16A34A)]),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(
                          color: DarkColors.success.withValues(alpha: 0.38),
                          blurRadius: 16, offset: const Offset(0, 6))],
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      const Icon(Icons.account_balance_wallet_rounded,
                          color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Text('Withdraw Rs ${_earnings.toInt()}',
                          style: GoogleFonts.poppins(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),

                // ── Go live again ─────────────────────────────────────────────
                GestureDetector(
                  onTap: _resetToSetup,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: DarkColors.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: DarkColors.divider),
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      const Icon(Icons.replay_rounded,
                          color: DarkColors.tealLight, size: 18),
                      const SizedBox(width: 8),
                      Text('Go Live Again',
                          style: GoogleFonts.poppins(
                              color: DarkColors.tealLight,
                              fontWeight: FontWeight.w600,
                              fontSize: 14)),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),

                // ── Back to dashboard ─────────────────────────────────────────
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      color: DarkColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: DarkColors.divider),
                    ),
                    child: Center(
                      child: Text('Back to Dashboard',
                          style: GoogleFonts.poppins(
                              color: DarkColors.textSecondary,
                              fontSize: 13)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Small reusable widgets
// ─────────────────────────────────────────────────────────────────────────────

class _TopChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _TopChip(this.icon, this.label);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
        color: Colors.black54, borderRadius: BorderRadius.circular(8)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: Colors.white70, size: 13),
      const SizedBox(width: 4),
      Text(label, style: GoogleFonts.poppins(
          color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
    ]),
  );
}

class _SideBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  const _SideBtn({required this.icon, required this.color, required this.label});
  @override
  Widget build(BuildContext context) => Column(children: [
    Container(
      width: 46, height: 46,
      decoration: BoxDecoration(
        color: Colors.black54,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Icon(icon, color: color, size: 22),
    ),
    const SizedBox(height: 4),
    Text(label, style: GoogleFonts.poppins(
        color: Colors.white70, fontSize: 10)),
  ]);
}

class _CtrlBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _CtrlBtn({required this.icon, required this.label, required this.color});
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 22),
      const SizedBox(height: 3),
      Text(label, style: GoogleFonts.poppins(color: color, fontSize: 10)),
    ],
  );
}

class _GiftBubble extends StatelessWidget {
  final _GiftPop pop;
  const _GiftBubble({required this.pop});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: pop.gift.color.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text(pop.gift.emoji, style: const TextStyle(fontSize: 14)),
      const SizedBox(width: 5),
      Text('${pop.viewer} sent ${pop.gift.name}!',
          style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600)),
    ]),
  );
}

class _StatCard extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  const _StatCard(this.label, this.value, this.icon, this.color);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: DarkColors.card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: DarkColors.divider),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: color, size: 20),
      const Spacer(),
      // A long value (a category like "Stitching Tutorial") shrinks to fit.
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value,
            maxLines: 1,
            style: GoogleFonts.poppins(
                color: DarkColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18)),
      ),
      Text(label,
          style: GoogleFonts.poppins(
              color: DarkColors.textMuted, fontSize: 10)),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Data classes
// ─────────────────────────────────────────────────────────────────────────────

class _Msg {
  final String viewer, text;
  const _Msg(this.viewer, this.text);
}

class _GiftPop {
  final String viewer;
  final _Gift gift;
  const _GiftPop(this.viewer, this.gift);
}

class _Gift {
  final String emoji, name;
  final int amount;
  final Color color;
  const _Gift(this.emoji, this.name, this.amount, this.color);
}
