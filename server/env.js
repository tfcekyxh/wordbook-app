const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');

// Minimal .env loader: real addresses and keys stay out of source and docs.
const envPath = path.join(ROOT, '.env');
if (fs.existsSync(envPath)) {
  for (const rawLine of fs.readFileSync(envPath, 'utf8').split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith('#')) continue;

    const separator = line.indexOf('=');
    if (separator === -1) continue;

    const key = line.slice(0, separator).trim();
    let value = line.slice(separator + 1).trim();
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1);
    }

    if (key && process.env[key] === undefined) {
      process.env[key] = value;
    }
  }
}

const PORT = Number(process.env.PORT) || 3000;
const DB_PATH = path.resolve(process.env.SQLITE_PATH || path.join(ROOT, 'data', 'wordbook.db'));

// Resend-compatible HTTP API; no SMTP.
const MAIL_API_URL = process.env.MAIL_API_URL || 'https://api.resend.com/emails';
const MAIL_API_KEY = process.env.MAIL_API_KEY || '';
const MAIL_FROM = process.env.MAIL_FROM || 'onboarding@resend.dev';
const MAIL_TO = (process.env.MAIL_TO || '')
  .split(',')
  .map((address) => address.trim())
  .filter(Boolean);

module.exports = {
  ROOT,
  PORT,
  DB_PATH,
  MAIL_API_URL,
  MAIL_API_KEY,
  MAIL_FROM,
  MAIL_TO,
};
