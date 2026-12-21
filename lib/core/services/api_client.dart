// ─── API Client ───────────────────────────────────────────────────────────────
// Every call to the SewSmart backend goes through here. It adds the sign-in
// token, turns JSON into Dart maps and lists, and turns an error answer into
// an ApiException with the server's message (docs/API.md section 1).
//
// The address of the API:
//   - in the browser on this computer: http://localhost:5000/api
//   - in the Android emulator: http://10.0.2.2:5000/api, the emulator's name
//     for this computer
//   - anything else, such as a phone on the same Wi-Fi:
//       flutter run --dart-define=API_URL=http://192.168.1.5:5000/api

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  // 0 when the server could not be reached at all.
  final int status;
  final String message;
  const ApiException(this.status, this.message);

  bool get notFound => status == 404;

  @override
  String toString() => message;
}

// A file to send as multipart form data: a picture or a PDF the user picked.
// contentType must be the real type, such as image/jpeg, because the API
// checks it against the file's first bytes (docs/API.md 4.15).
class UploadFile {
  final String name;
  final Uint8List bytes;
  final String contentType;
  const UploadFile({required this.name, required this.bytes, required this.contentType});

  bool get isPdf => contentType == 'application/pdf';
}

class ApiClient {
  static final ApiClient _instance = ApiClient._();
  factory ApiClient() => _instance;
  ApiClient._();

  static const String _fromBuild = String.fromEnvironment('API_URL');

  static String get baseUrl {
    if (_fromBuild.isNotEmpty) return _fromBuild;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:5000/api';
    }
    return 'http://localhost:5000/api';
  }

  static const String _tokenKey = 'api_token';
  static const Duration _timeout = Duration(seconds: 20);
  // A picture of 5 MB takes longer to send than a JSON body.
  static const Duration _uploadTimeout = Duration(seconds: 90);

  final http.Client _http = http.Client();
  String? _token;

  bool get hasToken => _token != null;

  // Reads the token saved at the last sign-in. Call it once when the app starts.
  Future<String?> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
    return _token;
  }

  // Saves the token after sign-in, or forgets it with null after sign-out.
  Future<void> setToken(String? token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, token);
    }
  }

  Uri _uri(String path, [Map<String, Object?>? query]) {
    final params = <String, String>{};
    query?.forEach((key, value) {
      if (value != null && value.toString().isNotEmpty) params[key] = value.toString();
    });
    final uri = Uri.parse('$baseUrl$path');
    return params.isEmpty ? uri : uri.replace(queryParameters: params);
  }

  Map<String, String> _headers({bool json = false}) => {
        'Accept': 'application/json',
        if (json) 'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<dynamic> get(String path, {Map<String, Object?>? query}) =>
      _send(() => _http.get(_uri(path, query), headers: _headers()));

  Future<dynamic> post(String path, [Object? body]) => _send(() => _http.post(
        _uri(path),
        headers: _headers(json: true),
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ));

  Future<dynamic> put(String path, [Object? body]) => _send(() => _http.put(
        _uri(path),
        headers: _headers(json: true),
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ));

  Future<dynamic> delete(String path) =>
      _send(() => _http.delete(_uri(path), headers: _headers()));

  // Multipart form data, for the endpoints that take a file. fields are the
  // text fields and files the files, each under its form field name, such as
  // {'image': file}.
  Future<dynamic> sendForm(
    String method,
    String path, {
    Map<String, String> fields = const {},
    Map<String, UploadFile> files = const {},
  }) =>
      _send(() async {
        final request = http.MultipartRequest(method, _uri(path))
          ..headers.addAll(_headers())
          ..fields.addAll(fields);
        files.forEach((field, file) {
          request.files.add(http.MultipartFile.fromBytes(
            field,
            file.bytes,
            filename: file.name,
            contentType: MediaType.parse(file.contentType),
          ));
        });
        return http.Response.fromStream(await _http.send(request));
      }, timeout: _uploadTimeout);

  // A list answer as a list of maps, ready for the models' fromJson.
  Future<List<Map<String, dynamic>>> getList(String path, {Map<String, Object?>? query}) async {
    final data = await get(path, query: query);
    return [for (final item in (data as List)) Map<String, dynamic>.from(item as Map)];
  }

  // An object answer as a map.
  static Map<String, dynamic> asMap(dynamic data) => Map<String, dynamic>.from(data as Map);

  Future<dynamic> _send(Future<http.Response> Function() request, {Duration timeout = _timeout}) async {
    http.Response res;
    try {
      res = await request().timeout(timeout);
    } catch (_) {
      throw const ApiException(
        0,
        'Cannot reach the SewSmart server. Check that the API is running.',
      );
    }
    final text = utf8.decode(res.bodyBytes);
    dynamic data;
    if (text.isNotEmpty) {
      try {
        data = jsonDecode(text);
      } catch (_) {
        data = null;
      }
    }
    if (res.statusCode >= 400) {
      final message = data is Map && data['message'] is String
          ? data['message'] as String
          : 'Something went wrong (${res.statusCode})';
      throw ApiException(res.statusCode, message);
    }
    return data;
  }
}

// Numbers from JSON can be int or double. These read them as double.
double toDouble(dynamic value) => value == null ? 0 : (value as num).toDouble();

// A date as the API wants it: 2026-12-20.
String dateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
