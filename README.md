# 单词本

移动端风格的本地单词本：Express + SQLite，支持回车录入、异步中文释义、用户自定义标签、默认标签、搜索与月度数据库备份。

![单词本演示](demo/output/demo.gif)

## 运行

```bash
npm install
npm start
```

服务默认监听 `PORT`（未设置时为 `3000`），访问 `http://localhost:3000`。

## 环境变量

可选：

```env
PORT=3000
SQLITE_PATH=/absolute/path/to/wordbook.db
```

月度备份（留空则自动备份关闭）：

```env
MAIL_API_URL=https://api.resend.com/emails
MAIL_API_KEY=
MAIL_FROM=onboarding@resend.dev
MAIL_TO=
```

`MAIL_TO` 支持逗号分隔多个收件人。真实邮箱和 Key 只放在部署环境变量中，不提交到仓库。

## Railway 部署

- Build Command：`npm install`
- Start Command：`npm start`
- Healthcheck：访问 `/`

务必给 SQLite 配置持久化卷，例如 `/data`，并设置：

```env
SQLITE_PATH=/data/wordbook.db
```

备份文件会写到数据库同级的 `backups/` 目录，因此也要落在同一个持久化卷内。没有持久化卷时，重新部署会丢失单词数据。

## 月度备份

服务启动 30 秒后自检，之后每小时检查一次；每个自然月只发送一次成功邮件。失败后退避 6 小时重试。同月去重状态写在 `<SQLITE_PATH>.backup-mail.json`。

手动验证：

```bash
npm run backup:mail
```

更多说明见 `BACKUP.md`。

## 演示录制

演示 GIF 参考 `trae_projects/myinterviewquestion` 的方案：Playwright `page.screencast` 录 webm，`ffmpeg` + `gifski` 转 390px 宽、12fps 的 GIF。录制使用独立端口 `3301` 和 `demo/.db/demo.db`，不会碰真实数据。

```bash
npx playwright install chromium ffmpeg  # 首次
brew install ffmpeg gifski             # 转码依赖
npm run demo                           # 录制并生成 demo/output/demo.gif
```

GIF 已随仓库提交，直接内嵌在本文顶部。原始 webm 和演示数据库不会提交。

## 技术栈

- Node.js 22+
- Express 4
- better-sqlite3
- 原生 HTML/CSS/JS

项目规范见 `CLAUDE.md`。

## iOS（SideStore）

`ios/sidestore` 分支包含原生 SwiftUI 版适配工程、云端 IPA 构建工作流和侧载说明。核心数据模型、SQLite 表结构、异步释义与标签规则保持一致；Web 端与 CLI 部署不受影响。

- 工程：`ios/Wordbook/Wordbook.xcodeproj`
- 构建脚本：`scripts/build-ios-ipa.sh`
- 工作流：`.github/workflows/ios-sidestore.yml`
- 说明：`ios/README.md`
