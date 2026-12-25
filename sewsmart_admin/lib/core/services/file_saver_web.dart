// The file saver in the browser. See file_saver.dart.

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

// Starts the browser's download of [bytes] as [fileName]. true when it started.
bool saveFile(Uint8List bytes, String fileName, String mimeType) {
  final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body?.appendChild(link);
  link.click();
  link.remove();
  // The browser has taken the file by then, so its address can go.
  Future<void>.delayed(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
  return true;
}

// A text file such as a CSV, in UTF-8. The byte order mark in front makes
// Excel read the letters right.
bool saveTextFile(String text, String fileName, String mimeType) =>
    saveFile(Uint8List.fromList(utf8.encode('\uFEFF$text')), fileName, mimeType);

// Opens a file in a new browser tab, such as a PDF document.
void openInNewTab(Uint8List bytes, String mimeType) {
  final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  web.window.open(url, '_blank');
  // Long enough for the new tab to load it.
  Future<void>.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}
