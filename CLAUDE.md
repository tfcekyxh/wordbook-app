# 单词本项目规范

## 定位

移动端形态的本地单词本：SQLite 持久化，Node.js/Express 提供 API，前端为原生 HTML/CSS/JS，无前端框架。目标交互是手机 App 式：固定底部输入栏、卡片列表、底部弹层。

## 运行

```bash
npm install
npm start
# http://localhost:3000
```

数据库文件：`data/wordbook.db`。服务启动时会建表并对旧库做增量迁移，禁止清空或重建数据库来“修复”问题。

## 技术栈

- Node.js 22+
- Express 4
- better-sqlite3
- 原生 HTML/CSS/JS
- 翻译源：MyMemory 公共接口；少量常用词有离线兜底词典

## 数据模型

### words

- `id`：自增主键
- `word`：英文单词，`COLLATE NOCASE UNIQUE`
- `meaning`：中文释义，可为空
- `created_at`：本地时间
- `candidates`：JSON 字符串，保存翻译候选列表，默认 `[]`

### tags

- `id`：自增主键
- `name`：标签名，`COLLATE NOCASE UNIQUE`
- `is_default`：是否默认标签
- `created_at`

### word_tags

- `word_id` + `tag_id` 联合主键
- 外键级联删除：删单词或标签时自动清理关联

## API

- `GET /api/words`：返回单词及其 `tags`、`candidates`
- `POST /api/words`：仅做插入，不等待翻译；自动套用所有默认标签
- `POST /api/translate`：返回中文释义候选数组
- `PATCH /api/words/:id`：更新 `meaning`，可同时更新 `candidates`
- `PATCH /api/words/:id/tags`：更新单词标签
- `DELETE /api/words/:id`：删除单词
- `GET /api/tags`：标签列表
- `POST /api/tags`：创建标签
- `PATCH /api/tags/:id`：改名或切换默认状态
- `DELETE /api/tags/:id`：删除标签并级联清理关联

## 核心交互规则

1. 回车提交是**异步非阻塞**的：先入库、先清空输入框、先插入卡片；释义由后台补全。
2. 后台拿到候选后保存 `candidates`，默认使用第一个候选作为释义。
3. 只有 `candidates.length > 1` 的单词才显示释义切换图标。
4. 标签完全由用户创建和管理，系统/AI 不自动推断或生成标签。
5. 新增单词时，服务端自动打上所有 `is_default=1` 的标签。
6. 重复单词按大小写不敏感判断；空输入直接忽略。
7. 释义框可手动改；点击标签 chip 或单词文本打开标签弹层，可增删该单词标签；卡片不放标签图标按钮，标签 chip 前也不放图标。
8. 标签的创建和默认切换在单词标签弹层内完成，不设独立顶部入口。
9. 标签弹层不提供全局删除标签按钮；取消勾选仅移除当前单词的该标签。后端删除接口保留供维护使用。

## 界面规范

- 手机 App 风格；桌面预览用居中的手机外框。
- 低饱和灰阶配色：近单色、少渐变、少阴影，不使用红/绿/蓝等高饱和提示色。
- 顶部栏保持紧凑，内含单词搜索框；按单词、释义、标签名实时过滤，输入新词后自动清空搜索。
- 卡片字号和间距以一屏展示 5 个单词为目标。
- 底部固定输入栏，输入后按回车或点加号图标提交。
- 所有弹层从底部弹出。
- 界面文字极简：不写引导语、说明句、副标题；空状态只显示「空」。
- 状态提示只保留「已添加」「已保存」「已删除」「已更新」「空」等短词。
- 避免新增解释性文案；操作按钮一律使用内联 SVG 图标，不显示文字，仅保留 `aria-label`。
- 候选释义选项保留文字；其他操作（标签、切换释义、删除、新建、保存、关闭）均为图标。

## 数据安全

- 用户数据优先：验证时新增的测试数据必须自行删除，但不得删除用户已有单词、标签、释义或候选。
- 表结构变更必须增量迁移，旧数据保持可用。
- 删除单词需要确认；标签弹层内不提供全局删除入口。

## 演示录制

参考 `trae_projects/myinterviewquestion`：用 Playwright `page.screencast` 录制，ffmpeg + gifski 转为 390px 宽、12fps 的 `demo/output/demo.gif`，并嵌入 README 顶部。`npm run demo` 应自起隔离服务（端口 3301、库 `demo/.db/demo.db`），不得碰真实数据；原始 webm 与演示数据库不提交。

## 月度备份

参考 `trae_projects/myresume` 的实现：应用内定时器 + Resend 兼容 HTTP API，不用 SMTP，也不依赖外部自动化。

- 快照用 `VACUUM INTO`（`server/backup.js`），产出一致快照；禁止直接复制 `.sqlite` 文件，WAL 里可能有未落盘事务。
- 发信走 `server/mail.js`：请求体按 Resend 约定组织，附件内容为 base64；换服务商只改 `MAIL_API_URL`。
- 调度在 `server/backup-scheduler.js`：**每小时自检一次，只判断“本月是否已发”**，不要改成“定时到一个月后”。重启、宕机、漏跑都能补上，同月不重复。
- 已发月份记在 `<库文件>.backup-mail.json`（与库同目录），先写 `.tmp` 再改名；**不建表**，避免改变迁移/备份兼容性。失败退避 6 小时，错误原文写进状态文件。
- 配置只放 `.env`：`MAIL_API_URL`、`MAIL_API_KEY`、`MAIL_FROM`、`MAIL_TO`。真实邮箱和 Key 不写进源码、文档、`.env.example` 或测试；任一必填项为空则调度器静默关闭。
- 手动补发：`npm run backup:mail`，与定时器走同一条路径；发成功后本月不会再自动发第二封。
- 备份文件只新增到 `backups/`，不覆盖或删除历史备份；不得用备份流程改动主数据库数据。

## 验证清单

- 新单词回车后卡片立即出现，输入框清空。
- 后台自动回填默认释义并保存候选。
- 多候选单词显示「换释义」，单候选/无候选不显示。
- 「换释义」替换后数据库同步更新。
- 默认标签自动打标，单词标签可单独修改。
- 重复单词、空输入、删除、标签删除级联均正常。
- 服务重启后所有记录仍在。
