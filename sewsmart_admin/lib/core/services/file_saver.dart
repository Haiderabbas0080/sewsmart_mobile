// ─── File Saver ───────────────────────────────────────────────────────────────
// Saves the files the panel makes, such as the CSV and PDF exports, through the
// browser's download, and opens uploaded documents in a new tab. The panel runs
// in the browser; on other platforms the stub saves nothing and returns false.

export 'file_saver_stub.dart' if (dart.library.js_interop) 'file_saver_web.dart';
