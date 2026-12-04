# 阶段 3A 开发计划与验收标准：品牌包装、正式发布打包与上架合规

> **适用仓库**：`D:\code\bodytrace_flutter`（含 1 项需同步到后端仓库 `d:\code\bodytrace` 的上架必查接口：账号永久注销）  
> **视觉基线**：[docs/design.md](design.md)（极简写实贴纸手账风 · v2）  
> **前置基线**：阶段 1 与阶段 2（切片 A / B / C / D1 / D2）全部完成（`92b3c6a`，183 项测试全绿）

---

## 1. 目标与核心阻塞项识别

在向 **主力 Android 长期日用** 与 **iOS App Store 上架** 推进前，当前仓库经核查存在 5 处必须收口的发布阻塞项：

| 编号 | 现状核查结果 | 上架 / 日用影响 | 本切片目标 |
| --- | --- | --- | --- |
| 1 | 仍使用默认 Flutter 蓝标与纯白启动页 | 桌面辨识度低、不符合贴纸手账品牌气质 | 落地统一贴纸手账风双端 App 图标与原生启动页 |
| 2 | Android `applicationId = com.bodytrace.bodytrace_flutter`、iOS `PRODUCT_BUNDLE_IDENTIFIER = com.bodytrace.bodytraceFlutter`，且 Android Release 仍用 debug keystore 签名 | 无法正式上架且后续更换包名会丢用户数据与更新链路 | 一次性锁定正式唯一应用标识并配置本地隔离的 Release 签名 |
| 3 | `ios/Runner/PrivacyInfo.xcprivacy` 尚不存在 | App Store Connect 审核会因缺少 Required Reason API 隐私清单直接拒收 | 补齐合规 `PrivacyInfo.xcprivacy` 并纳入 Xcode Runner Target |
| 4 | 后端 `d:\code\bodytrace` 目前仅有 `DELETE /api/v1/records`（清空记录），**尚无永久注销账号接口** | **Apple Guideline 5.1.1(v) 硬性红线**：凡支持应用内注册的 App 必须提供应用内永久删除账号能力，否则必被拒审 | 在后端新增受控注销接口并在移动端「档案与设置」接入完整注销流程 |
| 5 | 缺少公开可访问的隐私政策、用户协议页面与登录/设置内入口 | App Store 与国内安卓分发均要求登录前及设置内可查看隐私政策 | 在 `https://www.aigcwe.com` 托管静态隐私/条款页，并在 App 内接入入口 |

*(说明：当前应用仅提供自有手机号验证码与原邮箱登录，不接入第三方社交登录，因此不触发 Apple Guideline 4.8 强制 Sign in with Apple 要求。)*

---

## 2. 具体方案设计

### 2.1 品牌图标与原生启动页
1. **App 图标规格（贴纸手账风）**：
   - 母图：`assets/branding/app_icon_1024.png`（`1024 × 1024 px`，**不带透明通道**以符合 iOS App Store 审核规范）：
     - 底色：极淡鼠尾草/暖奶白渐变（`#EAF6DE → #F9F8F6`）；
     - 主体：居中带纯白厚刀版描边的极简圆润美食/手账徽标（与 `assets/stickers/` 质感统一，小尺寸下仍清晰可辨，不堆文字）。
   - Android 自适应图标（Adaptive Icon）：
     - 前景图 `assets/branding/app_icon_fg.png`（`1024 × 1024 px` 透明底，主体严格落在中心 `66%` 安全圆内防止被圆形/水滴图标裁切）；
     - 背景色：`#EEF6E6`（或柔和渐变 XML）。
   - 通过 `flutter_launcher_icons`（仅 `dev_dependencies`）一次性生成全套 Android `mipmap-*` 与 iOS `AppIcon.appiconset`。
2. **原生启动页（Native Splash）**：
   - 使用 `flutter_native_splash`（仅 `dev_dependencies`）配置与首屏一致的暖奶白底色 `#F9F8F6` + 居中轻柔贴纸徽标（兼容 Android 12+ `SplashScreen` API 与 iOS `LaunchScreen.storyboard`），消除冷启动闪烁纯白/黑屏。

### 2.2 正式包名、版本策略与 Release 打包瘦身
1. **锁定永久应用标识（发布后不可改）**：
   - 统一约定反向域名（例如 `com.aigcwe.bodytrace`，开工前由你最终拍板确认一次）：
     - Android `applicationId` 与 `namespace` 同步锁定；
     - iOS `PRODUCT_BUNDLE_IDENTIFIER` 同步锁定（`RunnerTests` 同步跟随），并在 Apple Developer 后台注册同款 App ID；
     - iOS `CFBundleDisplayName` 保持 `BodyTrace`，Android `android:label` 保持 `BodyTrace`。
2. **Android 正式签名配置（绝不把密钥提交到 Git）**：
   - 在本机安全目录生成正式 Upload Keystore（`bodytrace-release.jks`），仓库仅保存 `android/key.properties.example` 模板并在 `.gitignore` 明确忽略 `android/key.properties` 与 `*.jks / *.keystore`；
   - `android/app/build.gradle.kts` 读取 `android/key.properties`：存在时自动启用正式 `release` 签名，缺失时给出明确提示（不再静默回退 debug 签名发布）。
3. **Release 构建与包体瘦身**：
   - Android 日常分发/自用命令固定采用 `flutter build apk --release --split-per-abi`（`arm64-v8a` 单架构包避免把 `x86_64` / `armeabi-v7a` 的 ONNX Runtime `.so` 全部打进同一个 APK），上架 Google Play 用 `flutter build appbundle --release`；
   - 核对 Release 下 `kDebugMode` 守卫彻底生效：登录页与设置页不显示「接口调试日志」入口、不打印 `[BodyTrace-API]` 控制台日志、`usesCleartextTraffic` 仅存在于 `debug/AndroidManifest.xml` 中。

### 2.3 iOS 隐私清单（`ios/Runner/PrivacyInfo.xcprivacy`）
新建 `ios/Runner/PrivacyInfo.xcprivacy` 并添加到 `Runner.xcodeproj` 的 `Copy Bundle Resources`：
- `NSPrivacyTracking`: `false`
- `NSPrivacyTrackingDomains`: `[]`
- `NSPrivacyAccessedAPITypes`（按实际插件依赖逐条声明，不虚报）：
  - `NSPrivacyAccessedAPICategoryUserDefaults` → `CA92.1`（`shared_preferences` 存取本机应用偏好）
  - `NSPrivacyAccessedAPICategoryFileTimestamp` → `C617.1`（`path_provider` / 贴纸 LRU 缓存按修改时间清理）
  - `NSPrivacyAccessedAPICategoryDiskSpace` → 按实际插件审计结果决定是否需要（如无引用则不声明）
- `NSPrivacyCollectedDataTypes`（与 App Store Connect 隐私营养标签一致）：
  - 联系信息（手机号 / 邮箱：仅用于账号认证，不追踪、不用于广告）；
  - 健康与健身（饮食、体重/体脂/血压、补剂、力量训练：核心应用功能，绑定用户身份，不追踪）；
  - 照片或视频（用户主动拍摄/选择的餐次照片：核心应用功能，不追踪）。

### 2.4 永久注销账号闭环（Apple Guideline 5.1.1(v) 强制合规）
1. **后端新增接口（在 `d:\code\bodytrace` 增量实现，独立提交审查）**：
   - 新增 `DELETE /api/v1/account`（走 `requireSession(request)` 认证 + Origin 检查，仅允许删除当前登录会话对应的 `user.id`）：
     - 事务内锁定该 `user` 行（与清空/照片同锁序），先收集该用户全部 `bodytrace_meal_photo` 的 COS `objectKey / thumbKey`；
     - 删除 `user` 行（利用外键 `ON DELETE CASCADE` 或显式清理全部关联业务表、会话表、账号表与幂等请求表，确保无孤儿用户数据残留）；
     - 事务提交后尽力删除 COS 照片对象（失败记录日志并由现有 `db:cleanup-photos` 孤儿清理脚本兜底）；
     - 成功返回 `200 { "ok": true }`，之后原 Bearer Token / Cookie 立即全部失效（返回 `401`）。
   - 同步更新 `d:\code\bodytrace\docs\BodyTrace_API_Reference.md` 与 `npm run docs:api`，并补充集成测试验证账号彻底清除、COS 清理与他账号不受影响。
2. **移动端注销交互（`ProfileScreen` → `08 · 档案与设置`）**：
   - 在「清空全部历史记录」下方新增柔和陶土红 `#C85A4E` 入口 **「永久注销账号」**；
   - 采用两步防误触确认弹窗：清晰列明将被永久删除的数据范围（账号身份、饮食与餐照、个人食物库、身体指标、补剂与力量训练全部不可恢复），需用户手动输入「确认注销」或勾选确认后才解锁确认按钮；
   - 注销请求前先取消在途上传与 AI 请求；成功后调用 `_resetSession()` 彻底清空本机安全存储（Token、DeepSeek Key）、本地贴纸缓存目录与临时文件，并回到登录页展示「账号已永久注销」。

### 2.5 隐私政策、用户协议与可选首屏快开
1. **隐私政策与条款页面**：
   - 在 `d:\code\bodytrace` 增加公开只读静态页 `/privacy` 与 `/terms`（`https://www.aigcwe.com/privacy`、`https://www.aigcwe.com/terms`），如实披露数据收集范围、腾讯云 COS 餐照存储、阿里云短信发送、以及用户自填 DeepSeek API Key 仅存本机直连官方不经服务端；
   - 在移动端登录页底部（勾选/明示协议提示）与 `08 · 档案与设置` 增加「隐私政策」「用户协议」入口（通过系统浏览器或应用内纯读页打开）。
2. **可选轻量化冷启动优化（非阻塞）**：
   - 将当前账号最近一次 `DailySummary` 摘要缓存于本机（按 `userId + date` 隔离、不缓存签名照片 URL、登出即删），冷启动恢复会话期间先秒出上次快照、连网完成后无缝刷新。

---

## 3. 分步开发计划（4 个原子阶段）

| 顺序 | 涉及仓库与文件 | 变更内容 |
| --- | --- | --- |
| **Step 1** | `d:\code\bodytrace`：`src/services/account.ts`、`src/app/api/v1/account/route.ts`、`src/app/(public)/privacy/page.tsx` & `terms/page.tsx`、集成测试与 API 文档 | 实现 `DELETE /api/v1/account` 永久注销接口与公开隐私政策/用户协议页面，部署上线至 `https://www.aigcwe.com` |
| **Step 2** | `D:\code\bodytrace_flutter`：`assets/branding/*`、`pubspec.yaml`、Android `mipmap-*` & `drawable`、iOS `AppIcon` & `LaunchScreen` | 生成贴纸手账风 1024px 图标、Android 自适应图标与原生暖奶白启动页 |
| **Step 3** | `D:\code\bodytrace_flutter`：`build.gradle.kts`、`.gitignore`、`android/key.properties.example`、`ios/Runner/PrivacyInfo.xcprivacy`、`project.pbxproj` | 锁定正式包名/Bundle ID、配置 Android Release Keystore 签名与 ABI 分包、补齐 iOS 隐私清单 |
| **Step 4** | `D:\code\bodytrace_flutter`：`bodytrace_repository.dart`、`app_state.dart`、`login_screen.dart`、`profile_screen.dart`、单元测试与 Widget 测试 | 接入「永久注销账号」两步确认流程、隐私/条款入口、验证 Release 构建防混淆与调试开关关闭 |

---

## 4. 验收标准（Acceptance Criteria）

- **AC-01 品牌视觉落地**：安装 Release 包后，Android 与 iOS 桌面均显示新版贴纸手账风 `BodyTrace` 图标（无默认 Flutter 蓝标、无白边裁切错位），冷启动展示暖奶白原生启动页并平滑过渡到首屏。**[真机]**
- **AC-02 正式应用标识与签名安全**：Android `applicationId` 与 iOS `PRODUCT_BUNDLE_IDENTIFIER` 已替换为正式唯一标识；`git status` 与历史提交中**不包含**任何 `.jks`、`key.properties` 或签名口令；`flutter build apk --release --split-per-abi` 产出可用正式签名 `arm64-v8a` APK 且体积受控。
- **AC-03 Release 安全边界**：Release 包在登录页与设置页不展示「接口调试日志」入口；`AndroidManifest.xml` 主配置不开启 `usesCleartextTraffic`；ProGuard 混淆后 ONNX 离线贴纸抠图与所有网络请求均正常运行无崩溃。**[真机]**
- **AC-04 账号永久注销端到端闭环（合成测试账号验收）**：
  - 使用专用合成测试账号在移动端点击「永久注销账号」→ 通过二次防误触确认 → 调用 `DELETE /api/v1/account` 返回 `200`；
  - 本机 Token、DeepSeek Key、本地贴纸缓存与待上传文件全部清空，跳转登录页；
  - 用原 Token 请求 `/api/v1/goals` 返回 `401`，数据库内该用户及关联记录全部清理，其他账号数据毫发无损。**[真机]**
- **AC-05 iOS 隐私清单合规**：`ios/Runner/PrivacyInfo.xcprivacy` 合法可解析、已加入 Runner Bundle 资源，声明的 Required Reason APIs 与实际代码/插件一致且 `NSPrivacyTracking == false`。
- **AC-06 隐私政策与协议可访问**：`https://www.aigcwe.com/privacy` 与 `/terms` 在未登录状态下返回 HTTP `200`，在 App 登录页与设置页均可正常打开阅读，内容与实际数据收集及 DeepSeek 本机 BYOK 行为完全一致。**[真机]**
- **AC-07 自动化门禁**：后端新增账号注销集成测试通过；Flutter `flutter analyze` 0 issues、原有 183 项测试 + 新增注销与合规流程测试 100% 通过。
