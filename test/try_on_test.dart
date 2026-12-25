// The virtual try-on: which cut a design name means, what the controller does
// with answers from the server, and the screen. The server is a stand-in here.
// test/try_on_api_test.dart talks to the real one.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewsmart_mobile/core/models/app_models.dart';
import 'package:sewsmart_mobile/core/services/api_client.dart';
import 'package:sewsmart_mobile/core/services/upload_picker.dart';
import 'package:sewsmart_mobile/modules/customer/screens/virtual_tryon_screen.dart';
import 'package:sewsmart_mobile/modules/customer/services/try_on_controller.dart';
import 'package:sewsmart_mobile/modules/customer/services/try_on_service.dart';
import 'package:sewsmart_mobile/modules/customer/widgets/try_on_share_sheet.dart';

final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
UploadFile photo([String name = 'photo.png']) => UploadFile(name: name, bytes: png, contentType: 'image/png');

class FakeService implements TryOnService {
  TryOnOptions options = const TryOnOptions(
      available: true, isMock: true, disclosureVersion: 'v', disclosureText: 'I agree to the terms', remainingToday: 9);
  List<TryOnPreview> recent = [];
  // What the server ends each cut with.
  final Map<TryOnStyle, String> endings = {};
  // Errors for the next create calls, in order. null lets one through.
  final List<ApiException?> createErrors = [];
  Completer<void>? holdCreate;
  int pollErrors = 0;

  final List<({String key, TryOnStyle style})> created = [];
  final List<String> removed = [];
  final Map<String, TryOnPreview> _byKey = {};
  final Map<String, TryOnStyle> _styles = {};

  @override
  Future<TryOnOptions> getOptions() async => options;

  @override
  Future<List<TryOnPreview>> getRecent() async => recent;

  @override
  Future<TryOnPreview> create({
    required String key,
    required TryOnStyle style,
    required UploadFile person,
    required UploadFile fabric,
    required String disclosureVersion,
  }) async {
    created.add((key: key, style: style));
    await holdCreate?.future;
    final error = createErrors.isEmpty ? null : createErrors.removeAt(0);
    if (error != null) throw error;
    return _byKey.putIfAbsent(key, () {
      final id = 'TRY${1001 + _byKey.length}';
      _styles[id] = style;
      return TryOnPreview(id: id, status: 'queued', style: style, isMock: true);
    });
  }

  @override
  Future<TryOnPreview> getPreview(String id) async {
    if (pollErrors > 0) {
      pollErrors--;
      throw const ApiException(0, 'offline');
    }
    final style = _styles[id];
    final status = endings[style] ?? 'ready';
    return TryOnPreview(id: id, status: status, style: style, message: status == 'ready' ? null : 'It was $status');
  }

  @override
  Future<Uint8List> getImage(String id) async => png;

  @override
  Future<void> remove(String id) async => removed.add(id);
}

TryOnController controllerFor(FakeService service, {Set<TryOnStyle> styles = const {}, int maxPolls = 5}) =>
    TryOnController(service: service, styles: styles, pollEvery: Duration.zero, maxPolls: maxPolls);

Future<TryOnController> prepared(FakeService service, Set<TryOnStyle> styles, {int maxPolls = 5}) async {
  final tryOn = controllerFor(service, styles: styles, maxPolls: maxPolls);
  await tryOn.open();
  tryOn
    ..setPhoto(TryOnPhoto.person, photo())
    ..setPhoto(TryOnPhoto.fabric, photo())
    ..setConsent(true);
  return tryOn;
}

void main() {
  group('cut from words', () {
    test('understands the ways customers ask', () {
      expect(TryOnStyle.matching('Is kapray mein short shirt aur long kameez dono dikha dein'),
          {TryOnStyle.shortKurti, TryOnStyle.longKameez});
      expect(TryOnStyle.matching('long shirt'), {TryOnStyle.longKameez});
      expect(TryOnStyle.matching('Frock'), {TryOnStyle.frock});
      expect(TryOnStyle.matching('short kameez'), {TryOnStyle.shortKurti});
      expect(TryOnStyle.matching('cotton shalwar'), {TryOnStyle.shalwar});
      expect(TryOnStyle.matching('Straight pants'), {TryOnStyle.trousers});
    });

    test('matches the designs of the recommendations catalogue', () {
      expect(TryOnStyle.matching('Long Anarkali Frock'), {TryOnStyle.frock});
      expect(TryOnStyle.matching('Formal Shalwar Kameez'), {TryOnStyle.longKameez});
      expect(TryOnStyle.matching('Classic Kameez'), {TryOnStyle.longKameez});
      expect(TryOnStyle.matching('Festive Sharara'), {TryOnStyle.shararaSuit});
      for (final name in [
        'Kids Party Frock', 'Party Wear Short Dress', 'Heavy Bridal Lehenga', 'Classic Kurta Pajama',
        'Sherwani Set', 'Floor-length Maxi', 'Lawn Summer Suit', 'Formal Blazer & Trousers', 'Cotton Palazzo Set', '',
      ]) {
        expect(TryOnStyle.matching(name), isEmpty, reason: name);
      }
    });
  });

  test('a picture is recognised by its bytes', () {
    expect(UploadPicker.pictureType(png), 'image/png');
    expect(UploadPicker.pictureType(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
    expect(UploadPicker.pictureType(utf8.encode('RIFF1234WEBP')), 'image/webp');
    expect(UploadPicker.pictureType(utf8.encode('....ftypheic')), isNull);
  });

  group('controller', () {
    test('makes three cuts at a time and then the others', () async {
      final service = FakeService();
      final tryOn = await prepared(service, {...TryOnStyle.values.take(4)});
      expect(tryOn.blocker, 'Choose up to 3 cuts at a time');
      await tryOn.generate();
      expect(service.created, isEmpty);
      tryOn.toggleStyle(TryOnStyle.shalwar);
      await tryOn.generate();
      expect(tryOn.ready, hasLength(3));
      // The three that are ready do not count towards the next round.
      tryOn.toggleStyle(TryOnStyle.shalwar);
      expect(tryOn.blocker, isNull);
      await tryOn.generate();
      expect(service.created.map((c) => c.style), TryOnStyle.values.take(4));
    });

    test('says what is missing before anything can be made', () async {
      final service = FakeService();
      final tryOn = controllerFor(service);
      await tryOn.open();
      expect(tryOn.blocker, 'Add a photo of yourself');
      tryOn.setPhoto(TryOnPhoto.person, photo());
      expect(tryOn.blocker, 'Add a photo of your fabric');
      tryOn.setPhoto(TryOnPhoto.fabric, photo());
      expect(tryOn.blocker, 'Choose at least one cut');
      tryOn.toggleStyle(TryOnStyle.frock);
      expect(tryOn.blocker, 'Agree to the photo terms');
      await tryOn.generate();
      expect(service.created, isEmpty);
      tryOn.setConsent(true);
      expect(tryOn.blocker, isNull);
    });

    test('makes each cut once, with its own key', () async {
      final service = FakeService();
      final tryOn = await prepared(service, {TryOnStyle.frock, TryOnStyle.shortKurti});
      await Future.wait([tryOn.generate(), tryOn.generate()]);
      expect(service.created.map((c) => c.style), [TryOnStyle.shortKurti, TryOnStyle.frock]);
      expect(service.created.map((c) => c.key).toSet(), hasLength(2));
      expect(tryOn.ready.map((c) => c.style), [TryOnStyle.shortKurti, TryOnStyle.frock]);
      expect(tryOn.blocker, 'These cuts are ready. Choose another one.');
    });

    test('keeps the finished cut when another one fails, and makes only that one again', () async {
      final service = FakeService()..endings[TryOnStyle.longKameez] = 'failed';
      final tryOn = await prepared(service, {TryOnStyle.frock, TryOnStyle.longKameez});
      await tryOn.generate();
      final failed = tryOn.cards[TryOnStyle.longKameez]!;
      expect(failed.state, TryOnState.failed);
      expect(failed.message, 'It was failed');
      final kept = tryOn.cards[TryOnStyle.frock];

      service.endings.clear();
      await tryOn.retry(failed);
      expect(tryOn.cards[TryOnStyle.frock], same(kept));
      expect(tryOn.ready, hasLength(2));
      expect(service.created, hasLength(3));
      expect(service.created.map((c) => c.key).toSet(), hasLength(3));
    });

    test('checks a lost request with the same key and does not start a new one', () async {
      final service = FakeService()..createErrors.add(const ApiException(0, 'offline'));
      final tryOn = await prepared(service, {TryOnStyle.frock});
      await tryOn.generate();
      final card = tryOn.cards[TryOnStyle.frock]!;
      expect(card.state, TryOnState.uncertain);
      expect(tryOn.toMake, isEmpty, reason: 'the button never repeats an uncertain preview');

      await tryOn.checkAgain(card);
      expect(card.state, TryOnState.ready);
      expect(service.created.map((c) => c.key).toSet(), hasLength(1));
    });

    test('rides out a lost connection while waiting, and gives up in the end', () async {
      final service = FakeService()..pollErrors = 2;
      final tryOn = await prepared(service, {TryOnStyle.frock});
      await tryOn.generate();
      expect(tryOn.ready, hasLength(1));

      final slow = FakeService()..endings[TryOnStyle.frock] = 'generating';
      final waiting = await prepared(slow, {TryOnStyle.frock}, maxPolls: 3);
      await waiting.generate();
      expect(waiting.cards[TryOnStyle.frock]!.state, TryOnState.uncertain);
      slow.endings.clear();
      await waiting.checkAgain(waiting.cards[TryOnStyle.frock]!);
      expect(waiting.ready, hasLength(1));
      expect(slow.created, hasLength(1));
    });

    test('shows the server\'s reason when it refuses', () async {
      final service = FakeService()..createErrors.add(const ApiException(429, 'No more today', 'daily_limit'));
      final tryOn = await prepared(service, {TryOnStyle.frock});
      await tryOn.generate();
      expect(tryOn.cards[TryOnStyle.frock]!.state, TryOnState.failed);
      expect(tryOn.cards[TryOnStyle.frock]!.message, 'No more today');
    });

    test('ignores an answer for photos that were replaced', () async {
      final service = FakeService()..holdCreate = Completer<void>();
      final tryOn = await prepared(service, {TryOnStyle.frock});
      final making = tryOn.generate();
      await pumpEventQueue();
      tryOn.setPhoto(TryOnPhoto.fabric, photo('other.png'));
      expect(tryOn.consent, isFalse);
      service.holdCreate!.complete();
      await making;
      expect(tryOn.cards, isEmpty);
      expect(service.removed, ['TRY1001']);
    });

    test('finds the previews of the last photos again after a restart', () async {
      final service = FakeService()
        ..recent = const [
          TryOnPreview(id: 'TRY3', status: 'uncertain', style: TryOnStyle.frock, sourceId: 'new', message: 'Unsure'),
          TryOnPreview(id: 'TRY2', status: 'ready', style: TryOnStyle.shortKurti, sourceId: 'new'),
          TryOnPreview(id: 'TRY1', status: 'ready', style: TryOnStyle.longKameez, sourceId: 'old'),
        ];
      final tryOn = controllerFor(service);
      await tryOn.open();
      await pumpEventQueue();
      expect(tryOn.ordered.map((c) => c.state), [TryOnState.ready, TryOnState.uncertain]);
      expect(service.created, isEmpty);
    });

    test('leaving the screen stops the work and cancels nothing', () async {
      final service = FakeService()..endings[TryOnStyle.frock] = 'generating';
      final tryOn = await prepared(service, {TryOnStyle.frock}, maxPolls: 1000000);
      final making = tryOn.generate();
      await pumpEventQueue();
      tryOn.dispose();
      await making;
      expect(service.removed, isEmpty);
    });
  });

  group('screen', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> show(WidgetTester tester, Widget screen) async {
      tester.view
        ..physicalSize = const Size(360, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pump();
      await tester.pump();
    }

    // Lets polls and pictures finish without waiting for the spinner to stop.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('chooses the cut of the recommended design and lets it be changed', (tester) async {
      final tryOn = controllerFor(FakeService(), styles: TryOnStyle.matching('Long Anarkali Frock'));
      await show(tester, VirtualTryOnScreen(designName: 'Long Anarkali Frock', controller: tryOn));
      expect(find.text('Chosen from "Long Anarkali Frock". You can change it.'), findsOneWidget);
      expect(tryOn.selected, {TryOnStyle.frock});
      await tester.tap(find.text('Anarkali Frock'));
      await tester.tap(find.text('Long Kameez'));
      expect(tryOn.selected, {TryOnStyle.longKameez});
    });

    testWidgets('keeps the button off until everything is there, then compares two cuts', (tester) async {
      final service = FakeService();
      final tryOn = controllerFor(service);
      await show(tester, VirtualTryOnScreen(controller: tryOn));
      expect(find.textContaining('not AI pictures'), findsOneWidget);
      await tester.tap(find.text('Preview on me'), warnIfMissed: false);
      expect(service.created, isEmpty);

      tryOn
        ..setPhoto(TryOnPhoto.person, photo())
        ..setPhoto(TryOnPhoto.fabric, photo());
      await tester.pump();
      await tester.tap(find.text('Short Kurti'));
      await tester.tap(find.text('Anarkali Frock'));
      await tester.pump();
      expect(find.text('Agree to the photo terms'), findsOneWidget);
      await tester.tap(find.text('I agree to the terms'));
      await tester.pump();
      await tester.tap(find.text('Make 2 previews'));
      await settle(tester);

      expect(find.text('Compare'), findsOneWidget);
      expect(find.text('Short Kurti'), findsNWidgets(2));
      expect(find.text('Anarkali Frock'), findsNWidgets(2));
      expect(find.text('Send to tailor'), findsNWidgets(2));
      expect(find.textContaining('Confirm fit, print placement'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Open the Short Kurti preview'));
      await settle(tester);
      expect(find.text('1 of 2'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await settle(tester);
      expect(find.text('2 of 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('warns before an uncertain preview is made again', (tester) async {
      final service = FakeService()..endings[TryOnStyle.frock] = 'uncertain';
      final tryOn = await tester.runAsync(() => prepared(service, {TryOnStyle.frock}));
      await show(tester, VirtualTryOnScreen(controller: tryOn));
      tryOn!.setConsent(true);
      await tester.pump();
      await tester.tap(find.text('Make 1 preview'));
      await settle(tester);
      await tester.tap(find.text('Make again'));
      await settle(tester);
      expect(find.textContaining('may still have been made'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(service.created, hasLength(1));
    });

    testWidgets('says so when previews are switched off', (tester) async {
      final service = FakeService()
        ..options = const TryOnOptions(
            available: false, message: 'Previews are switched off right now', disclosureVersion: 'v', disclosureText: '');
      await show(tester, VirtualTryOnScreen(controller: controllerFor(service)));
      expect(find.text('Previews are switched off right now'), findsOneWidget);
    });

    test('sends the sign-in token for a shared preview and for nothing else', () async {
      SharedPreferences.setMockInitialValues({});
      final api = ApiClient();
      const shared = 'http://other-host:1/api/orders/ORD-1001/messages/MSG1/file';
      expect(api.picture(shared).$2, isNull);
      await api.setToken('secret');
      addTearDown(() => api.setToken(null));
      final (address, headers) = api.picture(shared);
      expect(address, '${ApiClient.baseUrl}/orders/ORD-1001/messages/MSG1/file');
      expect(headers, {'Authorization': 'Bearer secret'});
      for (final url in ['http://localhost:5000/uploads/chat/a.jpg', 'https://example.com/a.jpg', '']) {
        expect(api.picture(url), (url, null));
      }
    });

    testWidgets('sends a preview only after the tailor and the picture are confirmed', (tester) async {
      final sent = <(String, String, String)>[];
      final card = TryOnCard(style: TryOnStyle.longKameez, state: TryOnState.ready, previewId: 'TRY1001')..image = png;
      String? result;
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTryOnShareSheet(
              context,
              card,
              loadChats: () async => const [
                ConversationModel(orderId: 'ORD-1001', garmentType: 'Kameez', otherUserId: 'T001', otherUserName: 'Sana'),
                // A chat from before any order cannot take a preview.
                ConversationModel(otherUserId: 'T003', otherUserName: 'Zara'),
              ],
              send: (order, preview, text) async {
                sent.add((order, preview, text));
                return null;
              },
            ),
            child: const Text('share'),
          ),
        ),
      );
      await tester.tap(find.text('share'));
      await settle(tester);
      expect(find.text('Zara'), findsNothing);
      await tester.tap(find.text('Sana'));
      await settle(tester);
      expect(sent, isEmpty);
      expect(find.text('Send this picture to Sana?'), findsOneWidget);
      await tester.tap(find.text('Send to Sana'));
      await settle(tester);
      expect(sent.single.$1, 'ORD-1001');
      expect(sent.single.$2, 'TRY1001');
      expect(sent.single.$3, contains('AI preview'));
      expect(result, 'Sana');
    });
  });
}
