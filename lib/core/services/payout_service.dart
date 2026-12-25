// ─── Payout Service ───────────────────────────────────────────────────────────
// Payout accounts and withdrawals for tailors (docs/API.md 3.12). The API
// reads the user from the sign-in token. lastError holds the server's message
// of the last call that failed.

import '../models/app_models.dart';
import 'api_client.dart';

class PayoutService {
  static final PayoutService _instance = PayoutService._();
  factory PayoutService() => _instance;
  PayoutService._();

  final ApiClient _api = ApiClient();

  // The app states a minimum payout of Rs 500.
  static const double minimumWithdrawal = 500;

  String? lastError;

  Future<T> _try<T>(Future<T> Function() call, T fallback) async {
    lastError = null;
    try {
      return await call();
    } on ApiException catch (e) {
      lastError = e.message;
      return fallback;
    }
  }

  // ── Payout accounts ─────────────────────────────────────────────────────────
  // GET /api/payout-accounts, the default first.
  Future<List<PayoutAccount>> getPayoutAccounts() => _try(
        () async => (await _api.getList('/payout-accounts')).map(PayoutAccount.fromJson).toList(),
        const <PayoutAccount>[],
      );

  // POST /api/payout-accounts. type is jazzCash, easyPaisa or bank. bankName
  // and iban apply to bank only.
  Future<PayoutAccount?> addPayoutAccount({
    required String type, required String accountNumber,
    required String accountName, String? bankName, String? iban,
  }) => _try(
        () async => PayoutAccount.fromJson(ApiClient.asMap(await _api.post('/payout-accounts', {
          'type': type,
          'account_number': accountNumber,
          'account_name': accountName,
          if (type == 'bank' && bankName != null) 'bank_name': bankName,
          if (type == 'bank' && iban != null && iban.trim().isNotEmpty) 'iban': iban,
        }))),
        null,
      );

  // PUT /api/payout-accounts/:id. The type cannot change.
  Future<PayoutAccount?> updatePayoutAccount(String id, {
    required String type, required String accountNumber,
    required String accountName, String? bankName, String? iban,
  }) => _try(
        () async => PayoutAccount.fromJson(ApiClient.asMap(await _api.put('/payout-accounts/$id', {
          'account_number': accountNumber,
          'account_name': accountName,
          if (type == 'bank' && bankName != null) 'bank_name': bankName,
          if (type == 'bank') 'iban': iban ?? '',
        }))),
        null,
      );

  // PUT /api/payout-accounts/:id/default
  Future<bool> setDefaultPayoutAccount(String id) => _try(() async {
        await _api.put('/payout-accounts/$id/default');
        return true;
      }, false);

  // DELETE /api/payout-accounts/:id. The default cannot go while others remain.
  Future<bool> removePayoutAccount(String id) => _try(() async {
        await _api.delete('/payout-accounts/$id');
        return true;
      }, false);

  // ── Withdrawals ─────────────────────────────────────────────────────────────
  // GET /api/withdrawals, newest first.
  Future<List<WithdrawalModel>> getWithdrawals() => _try(
        () async => (await _api.getList('/withdrawals')).map(WithdrawalModel.fromJson).toList(),
        const <WithdrawalModel>[],
      );

  // POST /api/withdrawals. Leave amount out to withdraw the whole available
  // balance. Paid to the default payout account on the next Monday.
  Future<WithdrawalModel?> requestWithdrawal({double? amount}) => _try(
        () async => WithdrawalModel.fromJson(ApiClient.asMap(await _api.post('/withdrawals', {
          'amount': ?amount,
        }))),
        null,
      );
}
