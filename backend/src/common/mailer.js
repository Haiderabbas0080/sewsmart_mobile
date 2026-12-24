'use strict';

// Sends email through Brevo's transactional API (https://api.brevo.com).
// It is optional: without BREVO_API_KEY the app runs exactly as before and
// sendEmail returns false, so callers fall back to the server log. This keeps
// the tests offline and lets the demo work without an email account.
//
// Set in backend/.env to turn it on:
//   BREVO_API_KEY=xkeysib-...
//   BREVO_SENDER_EMAIL=the address verified as a sender in Brevo
//   BREVO_SENDER_NAME=SewSmart

const BREVO_URL = 'https://api.brevo.com/v3/smtp/email';

// Returns true when the email was accepted by Brevo, false otherwise (not
// configured, a bad key, an unverified sender, or the network failed). It never
// throws, so a sign-up never fails just because the email could not go out.
async function sendEmail({ to, name, subject, html }) {
  const key = process.env.BREVO_API_KEY;
  if (!key) return false;
  // Brevo accepts the request from an unverified sender and then drops the
  // email, so the app would say "sent" for an email that never arrives. Without
  // a sender the code stays in the server log instead.
  const senderEmail = (process.env.BREVO_SENDER_EMAIL || '').trim();
  if (!senderEmail) {
    console.warn('[mailer] BREVO_SENDER_EMAIL is not set. Set it to a sender verified in Brevo; the code is only logged.');
    return false;
  }
  const sender = {
    email: senderEmail,
    name: process.env.BREVO_SENDER_NAME || 'SewSmart',
  };
  try {
    const res = await fetch(BREVO_URL, {
      method: 'POST',
      headers: { 'api-key': key, 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({
        sender,
        to: [{ email: to, name: name || to }],
        subject,
        htmlContent: html,
      }),
    });
    if (!res.ok) {
      console.warn(`[mailer] Brevo refused the email (${res.status}). Check BREVO_API_KEY and that the sender is verified.`);
      return false;
    }
    return true;
  } catch (error) {
    console.warn(`[mailer] Could not reach Brevo: ${error.message}`);
    return false;
  }
}

module.exports = { sendEmail };
