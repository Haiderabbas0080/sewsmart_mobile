// ─── Try-On Service ───────────────────────────────────────────────────────────
// The virtual try-on calls (docs/API.md 3.11). Each one throws an ApiException
// when it fails, because the controller has to know why.

import 'dart:typed_data';

import '../../../core/models/app_models.dart';
import '../../../core/services/api_client.dart';

class TryOnService {
  final ApiClient _api = ApiClient();

  // GET /api/ai/try-on/options
  Future<TryOnOptions> getOptions() async =>
      TryOnOptions.fromJson(ApiClient.asMap(await _api.get('/ai/try-on/options')));

  // POST /api/ai/try-on. Sending the same key again gives back the same
  // preview, so it is safe after a lost connection and is never paid twice.
  Future<TryOnPreview> create({
    required String key,
    required TryOnStyle style,
    required UploadFile person,
    required UploadFile fabric,
    required String disclosureVersion,
  }) async =>
      TryOnPreview.fromJson(ApiClient.asMap(await _api.sendForm(
        'POST',
        '/ai/try-on',
        headers: {'Idempotency-Key': key},
        fields: {'style': style.id, 'consent': 'true', 'disclosure_version': disclosureVersion},
        files: {'person': person, 'fabric': fabric},
      )));

  // GET /api/ai/try-on, the last day's previews, newest first.
  Future<List<TryOnPreview>> getRecent() async =>
      (await _api.getList('/ai/try-on')).map(TryOnPreview.fromJson).toList();

  // GET /api/ai/try-on/:id
  Future<TryOnPreview> getPreview(String id) async =>
      TryOnPreview.fromJson(ApiClient.asMap(await _api.get('/ai/try-on/$id')));

  // GET /api/ai/try-on/:id/image
  Future<Uint8List> getImage(String id) => _api.getBytes('/ai/try-on/$id/image');

  // DELETE /api/ai/try-on/:id cancels the preview and deletes its picture.
  Future<void> remove(String id) => _api.delete('/ai/try-on/$id');
}
