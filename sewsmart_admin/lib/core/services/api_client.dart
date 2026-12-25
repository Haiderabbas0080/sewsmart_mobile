// ─── API Client ───────────────────────────────────────────────────────────────
// Every call of the admin panel to the SewSmart backend goes through here. It
// adds the admin's sign-in token, turns JSON into Dart maps and lists, and
// turns an error answer into an ApiException with the server's message
// (docs/API.md section 1).
//
// The panel runs in the browser on the same computer as the API, so the
// address is http://localhost:5000/api. Another address:
//   flutter run -d chrome --dart-define=API_URL=http://192.168.1.5:5000/api

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  // 0 when the server could not be reached at all.
  final int status;
  final String message;
  const ApiException(this.status, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  static final ApiClient _instance = ApiClient._();
  factory ApiClient() => _instance;
  ApiClient._();

  static const String baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:5000/api',
  );
  static const Duration _timeout = Duration(seconds: 20);

  final http.Client _http = http.Client();

  // The admin's token, from the sign-in. Kept in memory: reloading the page
  // asks for the sign-in again.
  String? token;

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
        if (token != null) 'Authorization': 'Bearer $token',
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

  // A list answer as a list of maps, ready for the models' fromJson.
  Future<List<Map<String, dynamic>>> getList(String path, {Map<String, Object?>? query}) async {
    final data = await get(path, query: query);
    return [for (final item in (data as List)) Map<String, dynamic>.from(item as Map)];
  }

  // An object answer as a map.
  Future<Map<String, dynamic>> getMap(String path, {Map<String, Object?>? query}) async =>
      Map<String, dynamic>.from(await get(path, query: query) as Map);

  static final RegExp _privateFile = RegExp(r'/api(/verifications/[^/?]+/documents/[^/?]+)$');

  // The bytes of a tailor's document, from the link the API gave. The token is
  // only ever sent to the panel's own API.
  Future<Uint8List> getFile(String url) async {
    final path = _privateFile.firstMatch(url)?.group(1);
    if (path == null) throw const ApiException(404, 'The file could not be loaded.');
    http.Response res;
    try {
      res = await _http.get(_uri(path), headers: _headers()).timeout(_timeout);
    } catch (_) {
      throw const ApiException(0, 'Cannot reach the SewSmart server. Check that the API is running.');
    }
    if (res.statusCode >= 400) throw ApiException(res.statusCode, 'The file could not be loaded.');
    return res.bodyBytes;
  }

  Future<dynamic> _send(Future<http.Response> Function() request) async {
    http.Response res;
    try {
      res = await request().timeout(_timeout);
    } catch (_) {
      throw const ApiException(0, 'Cannot reach the SewSmart server. Check that the API is running.');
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
