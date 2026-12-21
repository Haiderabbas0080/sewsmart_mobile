// ─── Upload Picker ────────────────────────────────────────────────────────────
// Lets the user pick a picture, or a PDF where the API takes one, and reads it
// for ApiClient.sendForm. It works the same on Android, iOS and the web, where
// the file never has a path, so the bytes are read straight away.
//
// The API takes JPG, PNG and WebP pictures, plus PDF for verification
// documents and chat, up to 5 MB each (docs/API.md 4.15). Checking here first
// saves sending a file the API would refuse.

import 'package:file_picker/file_picker.dart';

import 'api_client.dart';

// Why a picked file cannot be sent, in words for the user.
class UploadProblem implements Exception {
  final String message;
  const UploadProblem(this.message);

  @override
  String toString() => message;
}

class UploadPicker {
  UploadPicker._();

  // MAX_UPLOAD_MB on the API.
  static const int maxBytes = 5 * 1024 * 1024;

  static const _pictureTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };
  static const _pdfType = {'pdf': 'application/pdf'};

  // A JPG, PNG or WebP picture. null when the user closes the picker.
  static Future<UploadFile?> pickPicture() => _pick(_pictureTypes, 'a JPG, PNG or WebP picture');

  // A picture or a PDF, for verification documents.
  static Future<UploadFile?> pickPictureOrPdf() =>
      _pick({..._pictureTypes, ..._pdfType}, 'a JPG, PNG or WebP picture, or a PDF');

  static Future<UploadFile?> _pick(Map<String, String> types, String allowed) async {
    final PlatformFile? file;
    try {
      file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: types.keys.toList());
    } catch (_) {
      throw const UploadProblem('The file picker could not open. Try again.');
    }
    if (file == null) return null;

    final contentType = types[(file.extension ?? '').toLowerCase()];
    if (contentType == null) throw UploadProblem('Choose $allowed.');
    try {
      // The size the picker reported, so a big file is not read for nothing.
      final length = file.lengthSync() ?? await file.length();
      if (length != null && length > maxBytes) throw const UploadProblem(_tooBig);
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw const UploadProblem('The file is empty. Choose another one.');
      if (bytes.length > maxBytes) throw const UploadProblem(_tooBig);
      return UploadFile(name: file.name, bytes: bytes, contentType: contentType);
    } on UploadProblem {
      rethrow;
    } catch (_) {
      throw const UploadProblem('The file could not be read. Choose another one.');
    }
  }

  static const _tooBig = 'The file must be 5 MB or less.';
}
