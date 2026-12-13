# 单词本月度数据库备份说明

## 背景

单词本的数据全部落在一个 SQLite 文件里。为了每月自动留一份可恢复快照并发送到邮箱，本次改造完全参考了 `trae_projects/myresume` 项目的备份实现。

改造前曾用 WorkBuddy 外部自动化 + Agent Mail 的方案，现已删除，不再使用。

## 最终方案

- **快照**：用 SQLite 官方推荐的 `VACUUM INTO` 生成一致快照，不直接复制 `.db` 文件（直接复制可能漏掉 WAL 中未落盘的事务）。
- **调度**：服务进程内置定时器，每小时自检一次，只判断「本月是否已经成功发送」，而不是固定等到下个月 1 号。
- **去重**：已发送月份记录在 `<数据库文件>.backup-mail.json`，与数据库同目录。同一个月只发一次；服务重启、宕机或漏跑后都能自动补上。
- **失败重试**：发送失败后记录错误原文，6 小时后再次尝试；同一时刻只跑一个备份任务。
- **发信**：走 Resend 兼容的 HTTPS API，不走 SMTP；附件内容为 base64。
- **配置**：真实邮箱和 API Key 只放在 `.env`，不写入源码、文档、`.env.example` 或测试。

## 相关文件

### 新增

- `server/env.js`：读取 `.env`，统一提供数据库路径与邮件配置。
- `server/backup.js`：用 `VACUUM INTO` 生成快照，保存到 `backups/`。
- `server/mail.js`：封装 Resend 兼容 HTTP 发信。
- `server/backup-scheduler.js`：调度、同月去重、失败退避与状态落盘。
- `scripts/backup-mail.js`：手动补发脚本，与定时器共用同一条路径。
- `.env`：本地配置，已加入 `.gitignore`。
- `.env.example`：配置模板，不含真实邮箱或 Key。
- `.gitignore`：忽略 `node_modules/`、`data/`、`backups/`、`.env`。

### 修改

- `server.js`：启动时加载并启动备份调度器。
- `package.json`：新增 `npm run backup:mail`。
- `CLAUDE.md`：补充月度备份规范。

### 删除

- `scripts/monthly-backup.js`：旧的外部自动化备份脚本。
- `backup-config.json`：旧的收件人配置文件。
- WorkBuddy 外部自动化任务「每月备份单词本数据库并邮件发送」。

## 配置方式

在项目根目录 `.env` 中填写：

```env
MAIL_API_URL=https://api.resend.com/emails
MAIL_API_KEY=你的ResendKey
MAIL_FROM=onboarding@resend.dev
MAIL_TO=收件邮箱
```

说明：

- `MAIL_TO` 支持逗号分隔多个收件人。
- 使用 Resend 且未验证自有域名时，`MAIL_FROM` 通常只能是 `onboarding@resend.dev`，并且只能发给注册邮箱。
- `MAIL_API_KEY` 或 `MAIL_TO` 任一为空，调度器会静默关闭，不影响单词本其它功能。
- `.env` 已在 `.gitignore` 中，不要提交真实邮箱或 Key。

## 使用方式

### 自动发送

保持服务运行即可：

```bash
npm start
```

服务启动 30 秒后检查一次本月是否已发送；之后每小时自检一次。  
月份按 `Asia/Shanghai` 判断，例如 `2026-12`。

### 手动补发

配置好 `.env` 后运行：

```bash
npm run backup:mail
```

它会生成快照、发送邮件，并把当前月份标记为已发送。发送成功后，本月不会再自动发第二封。

### 本地备份文件

快照保存在：

```text
backups/wordbook-<时间戳>.db
```

文件只新增，不覆盖、不删除历史备份。备份流程不会修改主数据库。

## 状态文件

状态文件路径：

```text
data/wordbook.db.backup-mail.json
```

内容包含：

- `sentMonth`：最近一次成功发送的月份
- `lastAttemptAt`：最近一次尝试时间戳
- `lastError`：最近一次失败原因

写入时先写 `.tmp` 再改名，避免进程中断留下半截 JSON。状态刻意不放进数据库表，避免改变备份文件的结构兼容性。

## 验证结果

本次改造已完成以下验证：

- 所有新增/修改脚本语法检查通过。
- `VACUUM INTO` 快照生成成功，并能读出当前 4 个单词。
- 未配置邮箱时，`npm run backup:mail` 正确提示并退出。
- 服务启动日志显示调度器因未配置邮箱而关闭。
- WorkBuddy 外部自动化已删除。
- 用户已有的 4 个单词和「营运」标签未受影响。

## 注意事项

- 服务不运行时不会执行自检；但下次启动 30 秒后会补上漏掉的月份。
- 备份文件会持续累积，当前没有自动清理策略。
- 换邮件服务商时，只需改 `MAIL_API_URL`，请求体保持 Resend 兼容格式。
- 不要把真实邮箱或 API Key 写进 `CLAUDE.md`、`.env.example`、测试或 git 历史。
