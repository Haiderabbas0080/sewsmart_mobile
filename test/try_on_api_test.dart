// The try-on from the app's own HTTP client to a running API, with the mock
// image service. It is skipped unless it is told where the API is
// (docs/TRY_ON.md):
//   flutter test test/try_on_api_test.dart --dart-define=API_URL=http://localhost:5055/api --dart-define=TRY_ON_PASSWORD=...
// It refuses to run against a live image service, so it never costs anything.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewsmart_mobile/core/models/app_models.dart';
import 'package:sewsmart_mobile/core/services/api_client.dart';
import 'package:sewsmart_mobile/core/services/chat_service.dart';
import 'package:sewsmart_mobile/core/services/upload_picker.dart';
import 'package:sewsmart_mobile/modules/customer/services/customer_service.dart';
import 'package:sewsmart_mobile/modules/customer/services/try_on_controller.dart';
import 'package:sewsmart_mobile/modules/customer/services/try_on_service.dart';

const _password = String.fromEnvironment('TRY_ON_PASSWORD');

// A striped picture, so the fabric can be recognised in the result.
Future<UploadFile> _picture(int width, int height, ui.Color a, ui.Color b) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..drawColor(a, ui.BlendMode.src);
  for (var x = 0.0; x < width; x += 60) {
    canvas.drawRect(ui.Rect.fromLTWH(x, 0, 24, height.toDouble()), ui.Paint()..color = b);
  }
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  return UploadFile(name: 'photo.png', bytes: Uint8List.fromList(bytes), contentType: 'image/png');
}

void main() {
  test('from the recommendations to three previews and the tailor chat', () async {
    SharedPreferences.setMockInitialValues({});
    final api = ApiClient();
    final login = ApiClient.asMap(
        await api.post('/auth/login', {'email': 'ayesha@email.com', 'password': _password, 'role': 'customer'}));
    await api.setToken(login['token'] as String);

    final service = TryOnService();
    final options = await service.getOptions();
    expect(options.isMock, isTrue, reason: 'this test never runs against a live image service');

    final designs = await CustomerService().getRecommendations(query: 'anarkali frock');
    final suggested = TryOnStyle.matching(designs.first.name);
    expect(suggested, {TryOnStyle.frock});

    final tryOn = TryOnController(service: service, styles: suggested, pollEvery: const Duration(milliseconds: 200));
    await tryOn.open();
    tryOn
      ..setPhoto(TryOnPhoto.person, await _picture(900, 1200, const ui.Color(0xFFAA8866), const ui.Color(0xFF775533)))
      ..setPhoto(TryOnPhoto.fabric, await _picture(600, 600, const ui.Color(0xFF1144AA), const ui.Color(0xFFFFDD55)))
      ..toggleStyle(TryOnStyle.shortKurti)
      ..toggleStyle(TryOnStyle.longKameez)
      ..setConsent(true);
    expect(tryOn.blocker, isNull);
    await tryOn.generate();
    expect(tryOn.ready.map((c) => c.style), TryOnStyle.values.take(3));
    expect(tryOn.ready.every((c) => c.isMock && UploadPicker.pictureType(c.image!) == 'image/jpeg'), isTrue);

    // Leaving and coming back finds them again.
    tryOn.dispose();
    final again = TryOnController(service: service, pollEvery: const Duration(milliseconds: 200));
    await again.open();
    for (var i = 0; i < 50 && again.ready.length < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(again.ready, hasLength(3));

    final chat = (await ChatService().getConversations()).firstWhere((c) => !c.isDirect);
    final sent = await ChatService().sendPreview(chat.orderId!, again.ready.first.previewId!, text: 'Mock preview');
    expect(sent?.fileUrl, isNotNull, reason: ChatService().lastError);
    final (address, headers) = api.picture(sent!.fileUrl!);
    expect((await http.get(Uri.parse(address))).statusCode, 401);
    final opened = await http.get(Uri.parse(address), headers: headers);
    expect(opened.statusCode, 200);
    expect(opened.bodyBytes, again.ready.first.image);

    again.clearCards();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await service.getRecent(), isEmpty);
    await api.setToken(null);
  }, skip: _password.isEmpty ? 'Needs a running API, see the top of this file' : false);
}
