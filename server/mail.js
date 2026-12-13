const {
  MAIL_API_URL,
  MAIL_API_KEY,
  MAIL_FROM,
  MAIL_TO,
} = require('./env');

// HTTP mail API, not SMTP. Payload follows the Resend convention.
const TIMEOUT_MS = 120_000;

function mailConfigured() {
  return MAIL_API_KEY !== '' && MAIL_TO.length > 0;
}

function mailRecipients() {
  return MAIL_TO;
}

async function sendMail({ subject, text, attachments }) {
  const response = await fetch(MAIL_API_URL, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${MAIL_API_KEY}`,
      'Content-Type': 'application/json',
    },
    signal: AbortSignal.timeout(TIMEOUT_MS),
    body: JSON.stringify({
      from: MAIL_FROM,
      to: mailRecipients(),
      subject,
      text,
      attachments: attachments.map((attachment) => ({
        filename: attachment.filename,
        content: attachment.content.toString('base64'),
      })),
    }),
  });

  if (!response.ok) {
    const detail = await response.text().catch(() => '');
    throw new Error(`邮件接口返回 ${response.status}：${detail.slice(0, 500)}`);
  }
}

module.exports = {
  mailConfigured,
  mailRecipients,
  sendMail,
};
