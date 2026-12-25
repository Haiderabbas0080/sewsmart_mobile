// ─── Verification Service ─────────────────────────────────────────────────────
// Tailors send their documents here, and the admin approves or rejects them on
// the Verifications screen (docs/API.md 3.22). The API reads the user from the
// sign-in token. lastError holds the message of the last call that failed.

import '../models/app_models.dart';
import 'api_client.dart';

class VerificationService {
  static final VerificationService _instance = VerificationService._();
  factory VerificationService() => _instance;
  VerificationService._();

  final ApiClient _api = ApiClient();

  String? lastError;

  // GET /api/verifications/me. The latest request of the signed-in tailor, or
  // null when they have not sent one yet (the API answers 404).
  Future<VerificationRequest?> getMyVerification() async {
    lastError = null;
    try {
      return VerificationRequest.fromJson(ApiClient.asMap(await _api.get('/verifications/me')));
    } on ApiException catch (e) {
      if (!e.notFound) lastError = e.message;
      return null;
    }
  }

  // POST /api/verifications, as multipart form data: cnic_number plus a file
  // for each of cnicFront, cnicBack and businessProof, the keys of documents.
  // A document left out stays as in the pending or approved request.
  Future<VerificationRequest?> submitVerification({
    required String cnicNumber, required Map<String, UploadFile> documents,
  }) async {
    lastError = null;
    try {
      return VerificationRequest.fromJson(ApiClient.asMap(await _api.sendForm(
        'POST',
        '/verifications',
        fields: {'cnic_number': cnicNumber.trim()},
        files: documents,
      )));
    } on ApiException catch (e) {
      lastError = e.message;
      return null;
    }
  }
}
