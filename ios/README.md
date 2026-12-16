# 单词本 iOS（SideStore 分支）

本目录是 `ios/sidestore` 分支专属的 iOS 适配工程。原有 Node/Express + SQLite Web 应用保持不变；iOS 端是原生 SwiftUI 应用，共享同一套数据模型、SQLite 表结构和交互规则。

最新未签名 IPA 与 SHA256 由 CI 发布在 [GitHub Release](https://github.com/tfcekyxh/wordbook-app/releases/tag/ios-sidestore-latest)，直接用 SideStore 打开安装即可。

## 核心功能对照

| Web 原实现 | iOS 实现 | 说明 |
| --- | --- | --- |
| Express + better-sqlite3 API | `WordbookStore` + 系统 `libsqlite3` | 无 Node 运行时、无本地 HTTP 服务，数据全部在应用沙盒 |
| `data/wordbook.db` | `Application Support/wordbook.db` | 相同表结构与 `candidates` 增量迁移，旧库可直接迁移 |
| 回车添加、异步翻译回填 | 相同；`Task` 后台请求 MyMemory，先入库后回填 | 保留离线兜底词典与最多 6 个候选 |
| 候选释义切换、自定义释义 | 底部弹层（`.sheet`） | 仅候选数 > 1 时显示切换按钮 |
| 标签创建、默认标签、单词标签 | 标签底部弹层 | 自动套用默认标签；重复名大小写不敏感 |
| 按单词/释义/标签实时搜索 | `.searchable` | 输入新词后自动清空搜索 |
| 删除确认、短状态提示 | `confirmationDialog` + 短提示条 | 文案保持一致 |
| 月度邮件备份（Resend） | 工具栏导出 SQLite 快照 + 系统分享面板 | 见下方「平台差异」 |
| CDN 分析脚本 | 不引入 | 避免侧载应用产生不必要的外部请求 |

## 平台差异处理

- **没有 Node/Express**：所有 CRUD 直接走 SQLite C API（`SQLite3.framework` / `libsqlite3.tbd`），零第三方依赖，无需 CocoaPods/SwiftPM 拉包。
- **后台执行限制**：iOS 无法保证按月的后台定时任务；改为用户主动导出 `VACUUM INTO` 一致性快照，可通过系统分享存入「文件」或发送给邮箱。不打包任何邮件 API Key。
- **文件系统**：数据库放在 `Application Support`，备份快照放在 `Documents`（便于用户在“文件”App 中查看）。
- **网络翻译**：沿用 MyMemory HTTPS 接口，8 秒超时；离线时用与 Web 端相同的兜底词典。应用不会内置任何 API Key。
- **ATS**：仅访问 HTTPS，无需放宽 App Transport Security。

## 本地开发

需要 macOS + Xcode 16（含 iOS 16 SDK）：

```bash
open ios/Wordbook/Wordbook.xcodeproj
# 在 Signing & Capabilities 中选择自己的 Team，选择 iPhone 或模拟器运行
```

## 云端构建 IPA

GitHub Actions 工作流 `.github/workflows/ios-sidestore.yml` 在 `macos-15` runner 上执行：

1. 模拟器编译检查（验证 Swift 类型与工程配置）；
2. `scripts/build-ios-ipa.sh` 归档并打包**未签名** IPA；
3. 校验 bundle id、架构、IPA 完整性并输出 SHA256；
4. 上传 Artifact `wordbook-sidestore-ipa`。

手动复现：

```bash
bash scripts/build-ios-ipa.sh
# 产物：ios/build/output/Wordbook-SideStore.ipa
```

## SideStore 侧载

1. 在 iPhone 上安装 SideStore（通常需要先用电脑装一次）并启用 LocalDevVPN。
2. 系统设置 → 通用 → VPN 与设备管理，信任 SideStore 的描述文件；iOS 16+ 需开启开发者模式。
3. 下载 IPA，在 SideStore 中打开并点 Install。SideStore 会用你自己的 Apple ID 重签名（免费账号证书 7 天有效）。
4. 首次启动若提示"未受信任的企业级开发者"，回到设备管理信任对应证书。
5. 证书到期前在 SideStore 内刷新应用；数据保存在应用沙盒中，刷新不会丢失。

无需把证书或 Apple ID 密码放进仓库。可选的真机签名路径见下节。

## 可选：使用自己的证书签名

在 GitHub 仓库 Settings → Secrets and variables → Actions 配置：

| Secret | 说明 |
| --- | --- |
| `SIGNING_P12_BASE64` | `.p12` 证书的 base64（`base64 -i cert.p12 \| tr -d '\n'`） |
| `SIGNING_P12_PASSWORD` | `.p12` 导入密码 |
| `SIGNING_PROFILE_BASE64` | `.mobileprovision` 的 base64 |
| `SIGNING_TEAM_ID` | Apple Developer Team ID |

配置后工作流会额外产出 `ios/build/output/signed/Wordbook.ipa`。模板在 `ios/Signing/`，手动导出时替换 `teamID` 和 `provisioningProfiles` 即可。

## E2E 测试

### 1. Store 数据流 E2E（稳定，CI 必跑）

`scripts/run-store-e2e.sh` 直接用 `swiftc` 编译真实的 Store/SQLite 源码并跑 35 项断言，覆盖初始化、新增、重复拒绝、候选回填与切换、标签创建/默认/分配、搜索、备份快照、冷重启持久化、释义同步策略（候选切换后输入框必须显示新值）、删除。无需 Xcode 或模拟器：

```bash
bash scripts/run-store-e2e.sh
# E2E result: 35 passed, 0 failed
```

### 2. XCUITest 界面 E2E（需 Xcode + 模拟器）

用例在 `ios/Wordbook/WordbookUITests/`，覆盖冷启动、即时添加、异步释义回填、重复词、候选切换、标签默认与分配、搜索、删除确认、冷重启数据保留。CI 中该步骤为信息性步骤（模拟器环境不稳定时不会阻断 IPA 构建）。测试通过启动环境变量注入隔离数据库（`WORDBOOK_TEST_DB`）和固定翻译候选（`WORDBOOK_TEST_CANDIDATES`），不依赖网络。本地运行：

```bash
xcodebuild test \
  -project ios/Wordbook/Wordbook.xcodeproj \
  -scheme Wordbook \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:WordbookUITests \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test
```

## 验证清单

- [ ] 模拟机编译通过（CI 第一步）。
- [ ] IPA 内 `Payload/Wordbook.app/Wordbook` 为 arm64 可执行文件。
- [ ] Bundle ID 与 SideStore 安装时显示的一致。
- [ ] 侧载后冷启动不闪退，列表可加载。
- [ ] 新增单词后立即出现卡片，后台回填释义。
- [ ] 多候选显示切换按钮，切换后持久化。
- [ ] 标签新建/默认/勾选/取消勾选均生效。
- [ ] 搜索、删除确认、重启后数据保留。
- [ ] 导出备份可分享且文件可打开。
