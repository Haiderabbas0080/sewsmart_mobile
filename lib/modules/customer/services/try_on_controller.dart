// ─── Try-On Controller ────────────────────────────────────────────────────────
// What the try-on screen shows and does: the two photos, the chosen cuts and
// one card for each cut. A preview costs money, so:
//   - a card gets one key when it is made, and the same key is used when the
//     connection was lost, which never makes a second preview
//   - a new key is used only when the customer asks to make the cut again
//
// A card that was replaced or cleared is no longer in `cards`. Answers that
// arrive for it later are ignored.

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';
import 'try_on_service.dart';

enum TryOnState { queued, generating, ready, failed, uncertain }

enum TryOnPhoto { person, fabric }

class TryOnCard {
  final TryOnStyle style;
  // null for a preview made before the screen was opened.
  final String? key;
  String? previewId;
  TryOnState state;
  Uint8List? image;
  String? message;
  bool isMock;

  TryOnCard({required this.style, this.key, this.previewId, this.state = TryOnState.queued, this.isMock = false});

  bool get isActive => state == TryOnState.queued || state == TryOnState.generating;
}

class TryOnController extends ChangeNotifier {
  final TryOnService _service;
  final Duration _pollEvery;
  final int _maxPolls;

  TryOnController({
    TryOnService? service,
    Set<TryOnStyle> styles = const {},
    this._pollEvery = const Duration(seconds: 2),
    this._maxPolls = 120,
  })  : _service = service ?? TryOnService(),
        selected = {...styles};

  TryOnOptions? options;
  // Why the options could not be loaded.
  String? loadError;
  bool loading = true;

  UploadFile? person, fabric;
  final Set<TryOnStyle> selected;
  bool consent = false;
  final Map<TryOnStyle, TryOnCard> cards = {};

  bool _disposed = false;
  bool _submitting = false;

  // ── What the screen asks ────────────────────────────────────────────────────

  bool get hasPhotos => person != null && fabric != null;
  bool get busy => _submitting || cards.values.any((card) => card.isActive);

  // The cards in the order of the cuts, so the comparison does not jump.
  List<TryOnCard> get ordered => [
        for (final style in TryOnStyle.values)
          if (cards[style] != null) cards[style]!,
      ];
  List<TryOnCard> get ready => ordered.where((card) => card.image != null).toList();

  // The chosen cuts the button makes: new ones and failed ones. A finished cut
  // is kept, and an uncertain one is made again only from its own card.
  List<TryOnStyle> get toMake => [
        for (final style in TryOnStyle.values)
          if (selected.contains(style) && (cards[style] == null || cards[style]!.state == TryOnState.failed)) style,
      ];

  // Why the button cannot be used, or null when it can.
  String? get blocker {
    final options = this.options;
    if (options == null || !options.available) return options?.message ?? 'Previews cannot be made right now';
    if (busy) return 'Your previews are being made';
    if (person == null) return 'Add a photo of yourself';
    if (fabric == null) return 'Add a photo of your fabric';
    if (selected.isEmpty) return 'Choose at least one cut';
    if (toMake.isEmpty) return 'These cuts are ready. Choose another one.';
    if (toMake.length > TryOnStyle.maxAtOnce) return 'Choose up to ${TryOnStyle.maxAtOnce} cuts at a time';
    if (!consent) return 'Agree to the photo terms';
    if (options.remainingToday < toMake.length) {
      return options.remainingToday == 0
          ? 'You have used all your previews for today'
          : 'You have ${options.remainingToday} left today. Choose fewer cuts.';
    }
    return null;
  }

  // ── Opening ─────────────────────────────────────────────────────────────────

  // Loads the options, and the previews that were made or still being made
  // when the screen was left.
  Future<void> open() async {
    loading = true;
    loadError = null;
    _notify();
    try {
      options = await _service.getOptions();
    } on ApiException catch (e) {
      loadError = e.message;
    }
    loading = false;
    _notify();
    if (options != null) await _restore();
  }

  Future<void> _restore() async {
    final List<TryOnPreview> recent;
    try {
      recent = await _service.getRecent();
    } on ApiException {
      return;
    }
    // The customer already started something new.
    if (_disposed || recent.isEmpty || cards.isNotEmpty || person != null || fabric != null) return;
    // Only the latest photos: a comparison never mixes two fabrics.
    for (final preview in recent.where((p) => p.sourceId == recent.first.sourceId)) {
      final style = preview.style;
      if (style == null || cards.containsKey(style)) continue;
      final card = cards[style] = TryOnCard(style: style, previewId: preview.id, isMock: preview.isMock);
      unawaited(_follow(card, preview));
    }
    _notify();
  }

  Future<void> _refreshOptions() async {
    try {
      options = await _service.getOptions();
      _notify();
    } on ApiException {
      // The old numbers stay. The server checks them anyway.
    }
  }

  // ── Choosing ────────────────────────────────────────────────────────────────

  // Previews of the old photo no longer belong here, so they are deleted.
  void setPhoto(TryOnPhoto which, UploadFile? photo) {
    if (which == TryOnPhoto.person) {
      person = photo;
    } else {
      fabric = photo;
    }
    consent = false;
    clearCards();
  }

  void toggleStyle(TryOnStyle style) {
    if (!selected.remove(style)) selected.add(style);
    _notify();
  }

  void setConsent(bool value) {
    consent = value;
    _notify();
  }

  void clearCards() {
    final old = cards.values.toList();
    cards.clear();
    for (final card in old) {
      _discard(card.previewId);
    }
    _notify();
  }

  void _discard(String? previewId) {
    if (previewId == null) return;
    // When this fails the server still deletes it after its time is over.
    unawaited(_service.remove(previewId).catchError((Object _) {}));
  }

  // ── Making ──────────────────────────────────────────────────────────────────

  Future<void> generate() async {
    if (blocker != null) return;
    await _make(toMake);
  }

  // Makes one failed or uncertain cut again, as a new preview.
  Future<void> retry(TryOnCard card) async {
    if (!_live(card) || card.isActive || _submitting || !hasPhotos || !consent) return;
    _discard(card.previewId);
    await _make([card.style]);
  }

  // Asks what became of an uncertain preview. It never starts a new one: a
  // request that did not arrive is sent again with the same key.
  Future<void> checkAgain(TryOnCard card) async {
    if (!_live(card) || card.isActive) return;
    card
      ..state = TryOnState.queued
      ..message = null;
    _notify();
    final id = card.previewId;
    if (id == null) {
      await _submit(card);
    } else {
      await _follow(card, null);
    }
  }

  Future<void> _make(List<TryOnStyle> styles) async {
    _submitting = true;
    final made = [for (final style in styles) cards[style] = TryOnCard(style: style, key: _newKey())];
    _notify();
    final running = <Future<void>>[];
    // One upload after the other, which is easier on a phone's connection.
    for (final card in made) {
      final preview = await _send(card);
      if (preview != null) running.add(_follow(card, preview));
    }
    _submitting = false;
    _notify();
    await Future.wait(running);
    if (!_disposed) await _refreshOptions();
  }

  Future<void> _submit(TryOnCard card) async {
    final preview = await _send(card);
    if (preview != null) await _follow(card, preview);
  }

  // Sends one card. null when it failed or is no longer wanted.
  Future<TryOnPreview?> _send(TryOnCard card) async {
    final me = person, cloth = fabric, terms = options, key = card.key;
    if (!_live(card) || me == null || cloth == null || terms == null || key == null) return null;
    try {
      final preview = await _service.create(
        key: key,
        style: card.style,
        person: me,
        fabric: cloth,
        disclosureVersion: terms.disclosureVersion,
      );
      if (!_live(card)) {
        // Replaced while it was being sent. Leaving the screen keeps it.
        if (!_disposed) _discard(preview.id);
        return null;
      }
      card
        ..previewId = preview.id
        ..isMock = preview.isMock;
      return preview;
    } on ApiException catch (e) {
      // No answer, or a gateway that gave up: the request may have arrived.
      final lost = e.status == 0 || e.status == 502 || e.status == 504;
      _end(card, lost ? TryOnState.uncertain : TryOnState.failed,
          lost ? 'The connection was lost. Check if the preview was made.' : e.message);
      if (e.code == 'consent_outdated') {
        consent = false;
        await _refreshOptions();
      }
      return null;
    }
  }

  // Asks for the status until the preview is done, a little less often each
  // time. A lost connection in between is not a failure.
  Future<void> _follow(TryOnCard card, TryOnPreview? preview) async {
    for (var asked = 0; _live(card); asked++) {
      if (preview != null && !preview.isActive) return _finish(card, preview);
      if (preview != null) {
        card.state = preview.status == 'queued' ? TryOnState.queued : TryOnState.generating;
        _notify();
      }
      if (asked >= _maxPolls) {
        return _end(card, TryOnState.uncertain, 'This is taking longer than usual. Check again in a minute.');
      }
      if (asked > 0 || preview != null) await Future<void>.delayed(_pollEvery * (asked < 10 ? 1 : 2));
      if (!_live(card)) return;
      try {
        preview = await _service.getPreview(card.previewId!);
      } on ApiException catch (e) {
        if (e.status >= 400 && e.status < 500) return _end(card, TryOnState.failed, e.message);
      }
    }
  }

  Future<void> _finish(TryOnCard card, TryOnPreview preview) async {
    if (preview.status != 'ready') {
      return _end(
        card,
        preview.status == 'uncertain' ? TryOnState.uncertain : TryOnState.failed,
        preview.message ?? 'This preview is no longer kept',
      );
    }
    try {
      final image = await _service.getImage(preview.id);
      if (!_live(card)) return;
      card.image = image;
      _end(card, TryOnState.ready, null);
    } on ApiException catch (e) {
      _end(card, e.status == 410 ? TryOnState.failed : TryOnState.uncertain,
          e.status == 410 ? e.message : 'The preview is made but could not be loaded. Check again.');
    }
  }

  void _end(TryOnCard card, TryOnState state, String? message) {
    if (!_live(card)) return;
    card
      ..state = state
      ..message = message;
    _notify();
  }

  // ── Small things ────────────────────────────────────────────────────────────

  bool _live(TryOnCard card) => !_disposed && identical(cards[card.style], card);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static final Random _random = Random.secure();
  static String _newKey() =>
      [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  // Leaving the screen does not cancel anything. open() finds it again.
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
