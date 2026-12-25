'use strict';

// Why a provider gave no picture. `uncertain` means the request may have been
// carried out and charged, so nobody should repeat it without a warning.
class ProviderError extends Error {
  constructor(code, { uncertain = false, detail } = {}) {
    super(code);
    this.name = 'ProviderError';
    this.code = code;
    this.uncertain = uncertain;
    // For the server log only: a status or a reason, never the request or answer.
    this.detail = detail;
  }
}

module.exports = { ProviderError };
