// The file saver outside the browser. See file_saver.dart.

import 'dart:typed_data';

bool saveFile(Uint8List bytes, String fileName, String mimeType) => false;

bool saveTextFile(String text, String fileName, String mimeType) => false;

void openInNewTab(Uint8List bytes, String mimeType) {}
