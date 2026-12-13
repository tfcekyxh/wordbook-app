const { mailConfigured, mailRecipients } = require('../server/mail');
const { formatBytes, runBackupJob } = require('../server/backup-scheduler');

if (!mailConfigured()) {
  console.error('未配置 MAIL_API_KEY 或 MAIL_TO，请先填写 .env');
  process.exit(1);
}

runBackupJob()
  .then(({ filename, month, bytes }) => {
    console.log(
      `已发送 ${month} 的备份邮件：${filename}（${formatBytes(bytes)}）→ ${mailRecipients().join('、')}`,
    );
  })
  .catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
