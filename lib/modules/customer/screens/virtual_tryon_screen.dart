import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/upload_picker.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../services/try_on_controller.dart';
import '../widgets/try_on_share_sheet.dart';
import '../widgets/try_on_viewer.dart';

// The virtual try-on (docs/API.md 3.11). The customer adds a photo of
// themselves and one of their fabric, picks up to three cuts at a time, and compares the
// previews side by side before the cloth is cut.
class VirtualTryOnScreen extends StatefulWidget {
  // The recommended design this was opened from. Its cut is chosen already
  // when the name says which one it is.
  final String? designName;
  // Tests pass their own.
  final TryOnController? controller;
  const VirtualTryOnScreen({super.key, this.designName, this.controller});

  @override
  State<VirtualTryOnScreen> createState() => _VirtualTryOnScreenState();
}

class _VirtualTryOnScreenState extends State<VirtualTryOnScreen> {
  // Which photo was being taken, in case Android closes the app meanwhile.
  static const _pendingPhotoKey = 'try_on_pending_photo';

  late final Set<TryOnStyle> _suggested = TryOnStyle.matching(widget.designName ?? '');
  late final TryOnController _tryOn = widget.controller ?? TryOnController(styles: _suggested);
  final _resultsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _tryOn.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    await _recoverPhoto();
    if (mounted) await _tryOn.open();
  }

  // ── Photos ──────────────────────────────────────────────────────────────────

  Future<void> _recoverPhoto() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getString(_pendingPhotoKey);
    if (pending == null) return;
    await prefs.remove(_pendingPhotoKey);
    final photo = await UploadPicker.recoverPhoto();
    final which = TryOnPhoto.values.asNameMap()[pending];
    if (mounted && photo != null && which != null) _tryOn.setPhoto(which, photo);
  }

  Future<void> _choosePhoto(TryOnPhoto which) async {
    final hasPhoto = (which == TryOnPhoto.person ? _tryOn.person : _tryOn.fabric) != null;
    final action = await showModalBottomSheet<_PhotoAction>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _PhotoSheet(which: which, canRemove: hasPhoto),
    );
    if (action == null || !mounted || !await _confirmLosingPreviews()) return;

    if (action == _PhotoAction.remove) {
      _tryOn.setPhoto(which, null);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingPhotoKey, which.name);
    try {
      final photo = await UploadPicker.pickPhoto(camera: action == _PhotoAction.camera);
      if (mounted && photo != null) _tryOn.setPhoto(which, photo);
    } on UploadProblem catch (problem) {
      _say(problem.message, AppColors.error);
    } finally {
      await prefs.remove(_pendingPhotoKey);
    }
  }

  Future<bool> _confirmLosingPreviews() async {
    if (_tryOn.cards.isEmpty) return true;
    return _ask(
      title: 'Change the photo?',
      text: 'Your previews were made from the photos you have now, so they will be deleted.',
      yes: 'Change photo',
    );
  }

  // ── Previews ────────────────────────────────────────────────────────────────

  void _generate() {
    unawaited(_tryOn.generate());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final results = _resultsKey.currentContext;
      if (results != null) Scrollable.ensureVisible(results, duration: const Duration(milliseconds: 300));
    });
  }

  Future<void> _retry(TryOnCard card) async {
    if (!_tryOn.hasPhotos || !_tryOn.consent) {
      _say(_tryOn.hasPhotos ? 'Agree to the photo terms first' : 'Add your two photos again to make this preview',
          AppColors.warning);
      return;
    }
    if (card.state == TryOnState.uncertain) {
      final sure = await _ask(
        title: 'Make it again?',
        text: 'The first ${card.style.label} preview may still have been made. Making it again uses one more of your previews.',
        yes: 'Make it again',
      );
      if (!sure) return;
    }
    await _tryOn.retry(card);
  }

  Future<void> _share(TryOnCard card) async {
    final sentTo = await showTryOnShareSheet(context, card);
    if (sentTo != null) _say('Preview sent to $sentTo', AppColors.success);
  }

  void _openViewer(TryOnCard card) {
    final ready = _tryOn.ready;
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => TryOnViewer(cards: ready, initial: ready.indexOf(card), onShare: _share)),
    );
  }

  Future<bool> _ask({required String title, required String text, required String yes}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(title, style: _text(16, AppColors.textPrimary, FontWeight.w600)),
          content: Text(text, style: _text(13, AppColors.textSecondary)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  void _say(String text, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text, style: GoogleFonts.poppins()), backgroundColor: color));
  }

  // ── Page ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: AuroraBackground(
        orb1: AppColors.tealOrb,
        orb2: AppColors.purpleOrb,
        orb3: AppColors.pinkOrb,
        child: SafeArea(
          child: Column(
            children: [
              const SewAppBar(title: 'Virtual Try-On', subtitle: 'Your fabric, in different cuts'),
              Expanded(
                child: ListenableBuilder(listenable: _tryOn, builder: (context, _) => _buildBody()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_tryOn.loading) {
      return Center(child: CircularProgressIndicator(color: AppColors.teal, strokeWidth: 2));
    }
    final options = _tryOn.options;
    if (options == null || (!options.available && _tryOn.cards.isEmpty)) {
      return _buildUnavailable(options?.message ?? _tryOn.loadError ?? 'Previews cannot be made right now');
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (options.isMock) ...[
            const _Notice(
              icon: Icons.science_rounded,
              text: 'Development build. Previews are marked placeholders, not AI pictures.',
            ),
            const SizedBox(height: 16),
          ],
          _buildPhotos(),
          const SizedBox(height: 24),
          _buildStyles(),
          const SizedBox(height: 20),
          _buildConsent(options),
          const SizedBox(height: 16),
          _buildButton(options),
          if (_tryOn.cards.isNotEmpty) ...[
            const SizedBox(height: 28),
            _buildResults(),
          ],
        ],
      ),
    );
  }

  Widget _buildUnavailable(String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            EmptyState(icon: Icons.checkroom_rounded, title: 'Try-on is not available', subtitle: message),
            const SizedBox(height: 20),
            GradientButton(
              text: 'Try again',
              width: 180,
              colors: [AppColors.teal, AppColors.tealLight],
              onTap: _tryOn.open,
            ),
          ]),
        ),
      );

  Widget _buildPhotos() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: _PhotoTile(
            label: 'You',
            hint: 'Whole body, feet included',
            icon: Icons.accessibility_new_rounded,
            photo: _tryOn.person,
            onTap: _tryOn.busy ? null : () => _choosePhoto(TryOnPhoto.person),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _PhotoTile(
            label: 'Your fabric',
            hint: 'Flat, in daylight',
            icon: Icons.texture_rounded,
            photo: _tryOn.fabric,
            onTap: _tryOn.busy ? null : () => _choosePhoto(TryOnPhoto.fabric),
          ),
        ),
      ]),
    ]);
  }

  Widget _buildStyles() {
    final design = widget.designName;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader(title: 'Cuts to compare'),
      const SizedBox(height: 4),
      Text('Up to ${TryOnStyle.maxAtOnce} at a time', style: _text(12, AppColors.textSecondary)),
      if (design != null) ...[
        const SizedBox(height: 4),
        Text(
          _suggested.isEmpty
              ? '"$design" has no matching cut here. Choose the closest one.'
              : 'Chosen from "$design". You can change it.',
          style: _text(12, AppColors.textSecondary),
        ),
      ],
      const SizedBox(height: 10),
      for (final style in TryOnStyle.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _StyleRow(
            style: style,
            selected: _tryOn.selected.contains(style),
            onTap: _tryOn.busy ? null : () => _tryOn.toggleStyle(style),
          ),
        ),
    ]);
  }

  Widget _buildConsent(TryOnOptions options) => MergeSemantics(
        child: InkWell(
          onTap: _tryOn.busy ? null : () => _tryOn.setConsent(!_tryOn.consent),
          borderRadius: BorderRadius.circular(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              value: _tryOn.consent,
              activeColor: AppColors.teal,
              onChanged: _tryOn.busy ? null : (value) => _tryOn.setConsent(value ?? false),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Text(options.disclosureText, style: _text(12, AppColors.textSecondary, null, 1.5)),
              ),
            ),
          ]),
        ),
      );

  Widget _buildButton(TryOnOptions options) {
    final blocker = _tryOn.blocker;
    final count = _tryOn.toMake.length;
    return Column(children: [
      Semantics(
        button: true,
        enabled: blocker == null,
        child: Opacity(
          opacity: blocker == null || _tryOn.busy ? 1 : 0.45,
          child: IgnorePointer(
            ignoring: blocker != null,
            child: GradientButton(
              text: count == 0 ? 'Preview on me' : 'Make $count ${count == 1 ? 'preview' : 'previews'}',
              loading: _tryOn.busy,
              onTap: _generate,
              colors: [AppColors.teal, AppColors.tealLight],
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        blocker ?? '${options.remainingToday} left today',
        textAlign: TextAlign.center,
        style: _text(12, AppColors.textSecondary),
      ),
    ]);
  }

  // ── Comparison ──────────────────────────────────────────────────────────────

  Widget _buildResults() {
    final cards = _tryOn.ordered;
    final fabric = _tryOn.fabric;
    return Column(key: _resultsKey, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text(cards.length > 1 ? 'Compare' : 'Your preview',
              overflow: TextOverflow.ellipsis, style: _text(16, AppColors.textPrimary, FontWeight.w600)),
        ),
        if (fabric != null) ...[
          Text('Your fabric', style: _text(12, AppColors.textSecondary)),
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(fabric.bytes, width: 36, height: 36, cacheWidth: 144, fit: BoxFit.cover),
          ),
        ],
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        const gap = 10.0;
        // Every preview has the same size. Three on a phone scroll sideways, so
        // two can always be compared.
        final fit = (constraints.maxWidth - gap * (cards.length - 1)) / cards.length;
        final width = cards.length == 1 ? fit.clamp(0.0, 320.0) : (fit < 150 ? 150.0 : fit.clamp(0.0, 300.0));
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final card in cards) ...[
              if (card != cards.first) const SizedBox(width: gap),
              SizedBox(
                width: width,
                child: _PreviewCard(
                  card: card,
                  onOpen: () => _openViewer(card),
                  onRetry: () => _retry(card),
                  onCheck: () => _tryOn.checkAgain(card),
                  onShare: () => _share(card),
                ),
              ),
            ],
          ]),
        );
      }),
      const SizedBox(height: 14),
      const _Notice(
        icon: Icons.info_outline_rounded,
        text: 'AI preview. Confirm fit, print placement and stitching details with your tailor.',
      ),
      if (!_tryOn.busy)
        TextButton.icon(
          onPressed: () async {
            final sure = await _ask(
              title: 'Delete these previews?',
              text: 'They are removed from SewSmart. Previews you sent to a tailor stay in that chat.',
              yes: 'Delete',
            );
            if (sure) _tryOn.clearCards();
          },
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
          label: Text('Delete previews', style: GoogleFonts.poppins(fontSize: 12)),
        ),
    ]);
  }
}

TextStyle _text(double size, Color color, [FontWeight? weight, double? height]) =>
    GoogleFonts.poppins(fontSize: size, color: color, fontWeight: weight, height: height);

// ── Notice ────────────────────────────────────────────────────────────────────
class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Notice({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: AppColors.warning, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: _text(12, AppColors.textPrimary, null, 1.4))),
        ]),
      );
}

// ── Photo tile ────────────────────────────────────────────────────────────────
class _PhotoTile extends StatelessWidget {
  final String label, hint;
  final IconData icon;
  final UploadFile? photo;
  final VoidCallback? onTap;
  const _PhotoTile({required this.label, required this.hint, required this.icon, required this.photo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    return Semantics(
      button: true,
      label: photo == null ? 'Add photo: $label. $hint' : 'Change photo: $label',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: photo == null ? AppColors.divider : AppColors.teal),
            ),
            child: photo == null
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, color: AppColors.tealLight, size: 40),
                      const SizedBox(height: 10),
                      Text(label, style: _text(14, AppColors.textPrimary, FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(hint, textAlign: TextAlign.center, style: _text(12, AppColors.textSecondary)),
                    ]),
                  )
                : Stack(fit: StackFit.expand, children: [
                    // The whole photo, so a missing head or missing feet show.
                    Image.memory(
                      photo.bytes,
                      fit: BoxFit.contain,
                      cacheWidth: 600,
                      errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: AppColors.textMuted),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                        child: Icon(Icons.edit_rounded, color: AppColors.tealLight, size: 16),
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}

// ── Photo sheet ───────────────────────────────────────────────────────────────
enum _PhotoAction { camera, library, remove }

class _PhotoSheet extends StatelessWidget {
  final TryOnPhoto which;
  final bool canRemove;
  const _PhotoSheet({required this.which, required this.canRemove});

  static const _tips = {
    TryOnPhoto.person: [
      'One adult, standing upright, facing the camera',
      'From head to feet, with nothing cut off',
      'Arms a little away from the body',
      'Even light and an upright photo',
    ],
    TryOnPhoto.fabric: [
      'About a metre of cloth, laid flat without folds',
      'Take the photo from straight above, in daylight',
      'Show the print at least twice if it repeats',
      'Of a suit, only the piece you want sewn, with its border or neck in view',
    ],
  };

  @override
  Widget build(BuildContext context) {
    Widget option(_PhotoAction action, IconData icon, String text, [Color? color]) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: color ?? AppColors.tealLight),
          title: Text(text, style: _text(14, color ?? AppColors.textPrimary)),
          onTap: () => Navigator.pop(context, action),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(which == TryOnPhoto.person ? 'A photo of you' : 'A photo of your fabric',
              style: _text(16, AppColors.textPrimary, FontWeight.w600)),
          const SizedBox(height: 10),
          for (final tip in _tips[which]!)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.check_rounded, size: 16, color: AppColors.success),
                const SizedBox(width: 8),
                Expanded(child: Text(tip, style: _text(12, AppColors.textSecondary))),
              ]),
            ),
          const SizedBox(height: 6),
          if (UploadPicker.hasCamera) option(_PhotoAction.camera, Icons.photo_camera_rounded, 'Take a photo'),
          option(_PhotoAction.library, Icons.photo_library_rounded, 'Choose a photo'),
          if (canRemove) option(_PhotoAction.remove, Icons.delete_outline_rounded, 'Remove photo', AppColors.error),
        ]),
      ),
    );
  }
}

// ── Style row ─────────────────────────────────────────────────────────────────
class _StyleRow extends StatelessWidget {
  final TryOnStyle style;
  final bool selected;
  final VoidCallback? onTap;
  const _StyleRow({required this.style, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: GlassCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          borderColor: selected ? AppColors.teal : null,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(style.label, style: _text(14, AppColors.textPrimary, FontWeight.w600)),
                Text(style.description, style: _text(12, AppColors.textSecondary)),
              ]),
            ),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              color: selected ? AppColors.teal : AppColors.textMuted,
            ),
          ]),
        ),
      );
}

// ── Preview card ──────────────────────────────────────────────────────────────
class _PreviewCard extends StatelessWidget {
  final TryOnCard card;
  final VoidCallback onOpen, onRetry, onCheck, onShare;
  const _PreviewCard({
    required this.card,
    required this.onOpen,
    required this.onRetry,
    required this.onCheck,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final image = card.image;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(card.style.label, style: _text(13, AppColors.textPrimary, FontWeight.w600)),
      const SizedBox(height: 6),
      AspectRatio(
        aspectRatio: 3 / 4,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: image == null
              ? _buildState()
              : Semantics(
                  button: true,
                  label: 'Open the ${card.style.label} preview',
                  child: GestureDetector(
                    onTap: onOpen,
                    // Never cropped, so the face and the hem always show.
                    child: Image.memory(
                      image,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: AppColors.textMuted),
                    ),
                  ),
                ),
        ),
      ),
      if (image != null)
        TextButton.icon(
          onPressed: onShare,
          icon: const Icon(Icons.send_rounded, size: 16),
          label: Text('Send to tailor', style: GoogleFonts.poppins(fontSize: 12)),
        ),
    ]);
  }

  Widget _buildState() {
    if (card.isActive || card.state == TryOnState.ready) {
      return Semantics(
        liveRegion: true,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.teal)),
          const SizedBox(height: 12),
          Text(card.state == TryOnState.queued ? 'Waiting' : 'Sewing it up',
              style: _text(12, AppColors.textSecondary)),
        ]),
      );
    }
    final uncertain = card.state == TryOnState.uncertain;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(uncertain ? Icons.help_outline_rounded : Icons.error_outline_rounded,
              color: uncertain ? AppColors.warning : AppColors.error, size: 26),
          const SizedBox(height: 8),
          Text(card.message ?? 'This preview was not made',
              textAlign: TextAlign.center, style: _text(11, AppColors.textSecondary)),
          if (uncertain) TextButton(onPressed: onCheck, child: const Text('Check again')),
          TextButton(onPressed: onRetry, child: Text(uncertain ? 'Make again' : 'Try again')),
        ]),
      ),
    );
  }
}
