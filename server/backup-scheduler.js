const fs = require('fs');
const { DB_PATH } = require('./env');
const { createSnapshot } = require('./backup');
const { mailConfigured, mailRecipients, sendMail } = require('./mail');

// State lives next to the database so it survives restarts and deployments.
// Not a table: schema changes would alter backup compatibility.
const STATE_PATH = `${DB_PATH}.backup-mail.json`;

const TICK_MS = 60 * 60 * 1000;
const RETRY_MS = 6 * 60 * 60 * 1000;
const STARTUP_DELAY_MS = 30_000;

function readState() {
  try {
    return JSON.parse(fs.readFileSync(STATE_PATH, 'utf8'));
  } catch {
    return {};
  }
}

function writeState(state) {
  const tmp = `${STATE_PATH}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(state, null, 2));
  fs.renameSync(tmp, STATE_PATH);
}

function backupMonth(now = new Date()) {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Shanghai',
    year: 'numeric',
    month: '2-digit',
  }).formatToParts(now);

  const year = parts.find((part) => part.type === 'year')?.value ?? '';
  const month = parts.find((part) => part.type === 'month')?.value ?? '';
  return `${year}-${month}`;
}

function formatBytes(bytes) {
  return bytes < 1024 * 1024
    ? `${(bytes / 1024).toFixed(1)} KB`
    : `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}

async function sendSnapshot() {
  const snapshot = createSnapshot();

  try {
    const content = fs.readFileSync(snapshot.file);
    const month = backupMonth();

    await sendMail({
      subject: `单词本数据备份 ${month}`,
      text: [
        `附件是单词本整库快照（SQLite 单文件，${formatBytes(content.byteLength)}）。`,
        '本地 backups 目录也保留了同一份文件。',
        '这封邮件由服务每月自动发送，同一个月只发一次。',
      ].join('\n'),
      attachments: [{ filename: snapshot.filename, content }],
    });

    return { filename: snapshot.filename, month, bytes: content.byteLength };
  } finally {
    snapshot.cleanup();
  }
}

async function runBackupJob() {
  try {
    const result = await sendSnapshot();
    writeState({ sentMonth: result.month, lastAttemptAt: Date.now() });
    return result;
  } catch (error) {
    writeState({
      ...readState(),
      lastAttemptAt: Date.now(),
      lastError: error.message,
    });
    throw error;
  }
}

let running = false;

async function checkAndSend() {
  if (running) return;

  const state = readState();
  if (state.sentMonth === backupMonth()) return;
  if (state.lastAttemptAt && Date.now() - state.lastAttemptAt < RETRY_MS) return;

  running = true;

  try {
    const result = await runBackupJob();
    console.log(`[backup-mail] 已发送 ${result.month} 的备份：${result.filename}（${formatBytes(result.bytes)}）`);
  } catch (error) {
    console.error(`[backup-mail] 本月备份邮件发送失败，${RETRY_MS / 60 / 60 / 1000} 小时后重试:`, error);
  } finally {
    running = false;
  }
}

function startBackupScheduler() {
  if (!mailConfigured()) {
    console.log('[backup-mail] 未配置 MAIL_API_KEY 或收件人，每月自动备份邮件功能关闭');
    return;
  }

  setTimeout(() => void checkAndSend(), STARTUP_DELAY_MS).unref();
  setInterval(() => void checkAndSend(), TICK_MS).unref();

  console.log(`[backup-mail] 每月自动备份已开启，收件人：${mailRecipients().join('、')}`);
}

module.exports = {
  backupMonth,
  formatBytes,
  runBackupJob,
  startBackupScheduler,
};
