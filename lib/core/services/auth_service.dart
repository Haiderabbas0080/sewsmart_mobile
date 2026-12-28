// ─── Auth Service ─────────────────────────────────────────────────────────────
// Sign-up, sign-in and the signed-in user's profile, through the SewSmart API
// (docs/API.md 3.3). The token is saved on the device, so the app opens
// signed in next time (restoreSession).

import '../models/app_models.dart';
import 'api_client.dart';

class AuthResult {
  final bool success;
  final String? token;
  final UserModel? user;
  final String? error;
  const AuthResult({required this.success, this.token, this.user, this.error});
}

// Where a sign-up code was sent. channel is 'email' (emailed) or 'log' (the
// email could not be sent, so it is only in the API window); destination is
// the masked email.
class OtpSendResult {
  final bool ok;
  final String channel;
  final String destination;
  // Why the code was not sent, when it is something the user can change, such
  // as an email that already has an account.
  final String? error;
  const OtpSendResult({required this.ok, required this.channel, required this.destination, this.error});

  bool get emailed => channel == 'email';
}

class AuthService {
  // ── Singleton ──────────────────────────────────────────────────────────────
  static final AuthService _instance = AuthService._();
  factory AuthService() => _instance;
  AuthService._();

  final ApiClient _api = ApiClient();

  UserModel? _currentUser;
  UserModel? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;

  // ── Session ────────────────────────────────────────────────────────────────
  // Signs in again with the saved token. Returns the user, or null when there
  // is no token, it stopped working, or the server cannot be reached.
  Future<UserModel?> restoreSession() async {
    final token = await _api.loadToken();
    if (token == null) return null;
    try {
      _currentUser = UserModel.fromJson(ApiClient.asMap(await _api.get('/users/me')));
      return _currentUser;
    } on ApiException catch (e) {
      if (e.status == 401 || e.status == 403) await _api.setToken(null);
      return null;
    }
  }

  Future<AuthResult> _signedIn(dynamic data) async {
    final body = ApiClient.asMap(data);
    final token = body['token'] as String;
    await _api.setToken(token);
    _currentUser = UserModel.fromJson(ApiClient.asMap(body['user']));
    return AuthResult(success: true, token: token, user: _currentUser);
  }

  // ── Login ──────────────────────────────────────────────────────────────────
  // POST /api/auth/login
  Future<AuthResult> login(String email, String password) async {
    try {
      return await _signedIn(await _api.post('/auth/login', {'email': email, 'password': password}));
    } on ApiException catch (e) {
      return AuthResult(success: false, error: e.message);
    }
  }

  // ── Register ───────────────────────────────────────────────────────────────
  // POST /api/auth/register. A customer confirms the phone with the OTP first.
  Future<AuthResult> register({
    required String name, required String email, required String phone,
    required String password, required UserRole role, String? city,
    int? experienceYears, List<String>? specialties,
  }) async {
    try {
      return await _signedIn(await _api.post('/auth/register', {
        'role': role.name,
        'name': name,
        'email': email,
        'phone': phone,
        'password': password,
        if (city != null && city.isNotEmpty) 'city': city,
        if (role == UserRole.tailor && experienceYears != null) 'experience_years': experienceYears,
        if (role == UserRole.tailor && specialties != null && specialties.isNotEmpty) 'specialties': specialties,
      }));
    } on ApiException catch (e) {
      return AuthResult(success: false, error: e.message);
    }
  }

  // ── OTP ────────────────────────────────────────────────────────────────────
  // POST /api/auth/send-otp and POST /api/auth/verify-otp. The server emails
  // the code (Brevo) and also prints it in the window where the API runs.
  // Customers and tailors both confirm their email this way before sign-up.
  Future<OtpSendResult> sendOtp(String phone, {required String email, String? name}) async {
    try {
      final body = <String, dynamic>{'phone': phone, 'email': email};
      if (name != null && name.isNotEmpty) body['name'] = name;
      final res = ApiClient.asMap(await _api.post('/auth/send-otp', body));
      return OtpSendResult(
        ok: true,
        channel: (res['channel'] as String?) ?? 'log',
        destination: (res['destination'] as String?) ?? email,
      );
    } on ApiException catch (e) {
      return OtpSendResult(ok: false, channel: 'log', destination: email, error: e.status == 409 ? e.message : null);
    }
  }

  Future<bool> verifyOtp(String phone, String otp) async {
    try {
      await _api.post('/auth/verify-otp', {'phone': phone, 'otp': otp});
      return true;
    } on ApiException {
      return false;
    }
  }

  // ── Forgot Password ────────────────────────────────────────────────────────
  // POST /api/auth/forgot-password. The API always says yes, so the screen
  // does not show which emails have an account.
  Future<bool> forgotPassword(String email) async {
    try {
      await _api.post('/auth/forgot-password', {'email': email});
      return true;
    } on ApiException {
      return false;
    }
  }

  // ── Reset Password ─────────────────────────────────────────────────────────
  // POST /api/auth/reset-password. token is the code from the reset email.
  Future<bool> resetPassword(String token, String newPassword) async {
    try {
      await _api.post('/auth/reset-password', {'token': token, 'new_password': newPassword});
      return true;
    } on ApiException {
      return false;
    }
  }

  // ── Profile ────────────────────────────────────────────────────────────────
  // GET /api/users/me
  Future<UserModel?> getProfile() async {
    try {
      _currentUser = UserModel.fromJson(ApiClient.asMap(await _api.get('/users/me')));
    } on ApiException {
      // Keep the user we have.
    }
    return _currentUser;
  }

  // PUT /api/users/me
  Future<AuthResult> updateProfile({String? name, String? phone, String? city}) async {
    if (_currentUser == null) return const AuthResult(success: false, error: 'Not signed in');
    final newName = name?.trim();
    if (newName != null && newName.isEmpty) {
      return const AuthResult(success: false, error: 'Name cannot be empty');
    }
    try {
      final data = await _api.put('/users/me', {
        'name': ?newName,
        if (phone != null) 'phone': phone.trim(),
        if (city != null) 'city': city.trim(),
      });
      _currentUser = UserModel.fromJson(ApiClient.asMap(data));
      return AuthResult(success: true, user: _currentUser);
    } on ApiException catch (e) {
      return AuthResult(success: false, error: e.message);
    }
  }

  // POST /api/users/me/avatar — a profile picture (multipart).
  Future<AuthResult> updateAvatar(UploadFile image) async {
    if (_currentUser == null) return const AuthResult(success: false, error: 'Not signed in');
    try {
      final data = await _api.sendForm('POST', '/users/me/avatar', files: {'avatar': image});
      _currentUser = UserModel.fromJson(ApiClient.asMap(data));
      return AuthResult(success: true, user: _currentUser);
    } on ApiException catch (e) {
      return AuthResult(success: false, error: e.message);
    }
  }

  // DELETE /api/users/me/avatar — remove the profile picture.
  Future<AuthResult> removeAvatar() async {
    if (_currentUser == null) return const AuthResult(success: false, error: 'Not signed in');
    try {
      final data = await _api.delete('/users/me/avatar');
      _currentUser = UserModel.fromJson(ApiClient.asMap(data));
      return AuthResult(success: true, user: _currentUser);
    } on ApiException catch (e) {
      return AuthResult(success: false, error: e.message);
    }
  }

  // ── Logout ─────────────────────────────────────────────────────────────────
  // POST /api/auth/logout, then forget the token on this device.
  Future<void> logout() async {
    try {
      if (_api.hasToken) await _api.post('/auth/logout');
    } on ApiException {
      // Signed out on this device anyway.
    }
    await _api.setToken(null);
    _currentUser = null;
  }
}
