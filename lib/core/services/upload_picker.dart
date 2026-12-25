// ─── Upload Picker ────────────────────────────────────────────────────────────
// Lets the user pick a picture, or a PDF where the API takes one, and reads it
// for ApiClient.sendForm. It works the same on Android, iOS and the web, where
// the file never has a path, so the bytes are read straight away.
//
// The API takes JPG, PNG and WebP pictures, plus PDF for verification
// documents and chat, up to 5 MB each (docs/API.md 4.15). Checking here first
// saves sending a file the API would refuse.

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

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

  // ── Camera and photo library ────────────────────────────────────────────────
  // For photos of a person or of cloth. The phone makes the photo smaller and
  // turns an iPhone's HEIC into JPEG, so a photo of any size can be sent.
  static final ImagePicker _photos = ImagePicker();

  static bool get hasCamera => _photos.supportsImageSource(ImageSource.camera);

  // null when the user closes the camera or the library.
  static Future<UploadFile?> pickPhoto({required bool camera}) async {
    final XFile? photo;
    try {
      photo = await _photos.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 90,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      if (e.code.contains('denied') || e.code.contains('restricted')) {
        throw UploadProblem(camera
            ? 'SewSmart may not use the camera. Allow it in your phone settings, or choose a photo instead.'
            : 'SewSmart may not open your photos. Allow it in your phone settings.');
      }
      throw UploadProblem(camera ? 'The camera could not open. Try again.' : 'Your photos could not open. Try again.');
    } catch (_) {
      throw UploadProblem(camera ? 'The camera could not open. Try again.' : 'Your photos could not open. Try again.');
    }
    return photo == null ? null : _readPhoto(photo);
  }

  // Android may close the app while the camera is open. The photo taken then
  // is handed over at the next start. null when there is none.
  static Future<UploadFile?> recoverPhoto() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final lost = (await _photos.retrieveLostData()).file;
      return lost == null ? null : await _readPhoto(lost);
    } catch (_) {
      return null;
    }
  }

  static Future<UploadFile> _readPhoto(XFile photo) async {
    final Uint8List bytes;
    try {
      bytes = await photo.readAsBytes();
    } catch (_) {
      throw const UploadProblem('The photo could not be read. Choose another one.');
    }
    if (bytes.length > maxBytes) throw const UploadProblem(_tooBig);
    final type = pictureType(bytes);
    if (type == null) throw const UploadProblem('Choose a JPG, PNG or WebP picture.');
    return UploadFile(name: 'photo.${type.split('/').last}', bytes: bytes, contentType: type);
  }

  // The type of a picture from its first bytes, as the API checks it. null for
  // anything else.
  static String? pictureType(Uint8List bytes) {
    bool at(int start, List<int> expected) =>
        bytes.length >= start + expected.length && listEquals(bytes.sublist(start, start + expected.length), expected);
    if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
    return null;
  }
}
