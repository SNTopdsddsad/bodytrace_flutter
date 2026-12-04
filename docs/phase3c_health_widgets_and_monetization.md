# 阶段 3C 开发计划与验收标准：健康同步、iOS 桌面小组件与商业化订阅

> **适用仓库**：`D:\code\bodytrace_flutter`（注：C1/C2 后端 **0 改动**；C3 商业化可先以 RevenueCat 端侧权益快速上线，后续如需跨端强校验再于 `d:\code\bodytrace` 增量补权益表）  
> **前置基线**：阶段 3A（发布基建与合规）与阶段 3B（iOS 真机与 TestFlight）完成  
> **实施策略**：三个子模块 **完全解耦**，可按 **C1 → C2 → C3** 依次独立上线，互不阻塞

---

## 1. 模块定位与商业化策略

对于目标在 App Store 变现的极简贴纸手账 App，这三个能力分别承担不同角色：

| 子模块 | 核心价值 | 对留存 / 付费的作用 |
| --- | --- | --- |
| **C1 · HealthKit / Health Connect 健康同步** | 体脂秤、血压计、Apple Watch 数据免手输同步入库 | 消除最大录入摩擦，是最容易让 iPhone 用户觉得“值回票价”的功能之一 |
| **C2 · iOS 桌面 / 锁屏小组件（WidgetKit）** | 桌面一眼看剩余热量与补剂进度，点击直达拍记 | 提升每日打开频次与高颜值桌面晒图传播（小红书极强传播点） |
| **C3 · 商业化订阅与买断（RevenueCat + Apple IAP）** | 承接 iOS 付费意愿，形成可持续现金流 | 托管订阅、试用、恢复购买与掉单，避免自研收据校验坑 |

### 推荐的免费 / Pro 权益分层（克制、不恶心老用户）
- **免费版（永久完整可用）**：每日饮食与 4 餐记录、食物库与官方成分表、14 天餐次复用、基础餐照上传与端侧贴纸、手动记录体重/体脂/血压/补剂/力量训练、7/30 天基础趋势、**DeepSeek 本机 BYOK（用户自费 API Key，绝不套收费墙）**。
- **BodyTrace Pro（建议提供：月订 / 年订 / 永久买断）**：
  1. **Apple HealthKit / Health Connect 自动同步**（体重、体脂率、血压）；
  2. **iOS 桌面与锁屏小组件（WidgetKit）**全套贴纸手账样式；
  3. **90 天长期趋势与数据导出**（CSV / Markdown 健康周报，留作后续扩展）；
  4. **更多贴纸描边质感与氛围主题皮肤**（如奶油胶、牛皮纸手账等轻量视觉权益）。

---

## 2. 子模块 C1：HealthKit & Health Connect 健康同步

### 2.1 能力范围与同步方向
- **引入依赖**：`health`（同时封装 iOS Apple HealthKit 与 Android Health Connect）。
- **同步数据类型（严格对齐 BodyTrace 已有 `MeasurementKind`）**：
  - 体重：`HealthDataType.WEIGHT` → `weight`（kg，四舍五入两位小数）；
  - 体脂率：`HealthDataType.BODY_FAT_PERCENTAGE` → `bodyFat`（%，注意 HealthKit 可能返回 `0..1` 小数或 `0..100` 百分比，需统一规范校验后入库）；
  - 血压：`HealthDataType.BLOOD_PRESSURE_SYSTOLIC` + `BLOOD_PRESSURE_DIASTOLIC`（按相同测量时间戳配对成一条 `bloodPressure`，按 `Asia/Shanghai` 测量时间 `< 12:00` 判 `morning`，`>= 12:00` 判 `evening`！）。
- **首版推荐「显式确认同步 + 幂等去重」**（安全、零误写）：
  - 在 `05 · 身体变化` 顶部/设置区增加「健康数据同步」卡片，用户显式授权读取权限后，拉取近 7/30 天新增样本，展示待导入预览（如 `发现 3 条体重、1 条血压新记录`），用户点击「一键同步」批量写入 `POST /api/v1/measurements`；
  - 授权开关开启后，每次进入「身体变化」可轻柔提示有新数据待同步，绝不在后台无感乱改用户已有手动记录。

### 2.2 关键防重与安全设计
- **稳定确定性 `requestId` 去重（无需后端加字段！）**：
  - 为每条来自 HealthKit / Health Connect 的外部样本，基于 `(userId, sourcePlatform, kind, sampleUuid 或 date+time+value)` 计算 **UUID v5** 作为 `POST /api/v1/measurements` 的 `requestId`；
  - 配合本地已同步样本索引与既有历史测量比对（同日同时分同值自动跳过），即使重复点「同步」或卸载重装，后端也会通过 `requestId` 幂等返回 `200`，绝不产生重复测量记录！
- **平台配置**：
  - iOS：Xcode 开启 `HealthKit` Capability，`Info.plist` 添加 `NSHealthShareUsageDescription`（及如需写回添加 `NSHealthUpdateUsageDescription`）；
  - Android：`AndroidManifest.xml` 声明 Health Connect 权限与意图过滤器，未安装 Health Connect 的国产机型（如 `PYB110`）优雅提示不支持/引导安装而不崩溃。

---

## 3. 子模块 C2：iOS 桌面与锁屏小组件（WidgetKit）

### 3.1 架构与数据流（`home_widget` + 原生 SwiftUI Widget Extension）
1. **数据共享通道**：
   - 在 Apple Developer 与 Xcode 为 `Runner` 和新增 `BodyTraceWidgetExtension` 同时开启 **App Groups**（`group.<正式BundleID>`）。
   - Flutter 侧通过 `home_widget` 在每次首页汇总、记餐、补剂打卡、体重更新、改目标或切日后，将极简展示快照写入 App Group `UserDefaults` 并调用 `HomeWidget.updateWidget(...)` 触发 Timeline 刷新。
2. **极简安全载荷（严禁写入 Token / Key / 敏感身份）**：
   ```json
   {
     "bizDate": "2026-12-04",
     "remainingKcal": 480,
     "consumedKcal": 1420,
     "goalKcal": 1900,
     "proteinG": 104,
     "carbsG": 91,
     "fatG": 52,
     "supplementDone": 3,
     "supplementPlanned": 5,
     "latestWeightKg": "68.40",
     "updatedAtUtc": "2026-12-04T09:15:00Z"
   }
   ```
   - **安全与隐私底线**：退出登录、401 踢出、切换账号或执行「清空历史记录」时，必须立即清空 App Group 共享快照并刷新小组件为「轻点打开 BodyTrace」未登录/空态。
   - **跨午夜防陈旧**：SwiftUI Widget 渲染前比较 `bizDate` 与当前 `Asia/Shanghai` 日期；若已跨天，不再展示昨天的剩余热量，自动切为「新的一天 · 轻点记录第一餐」。

### 3.2 三款极简贴纸手账风小组件（SwiftUI）
- **小号桌面组件（`systemSmall`）**：淡绿柔光背景（`#EAF6DE → #F9F8F6`）+ 大字号剩余热量 + `4pt` 极细鼠尾草进度条 + 今日补剂 `3/5`；点击通过 Deep Link `bodytrace://journal` 直达今日口袋。
- **中号桌面组件（`systemMedium`）**：左侧剩余热量与三列无框宏量（蛋白/碳水/脂肪），右侧今日补剂进度、最新体重与哑光炭黑圆形 `+ 拍记` 快捷入口（`widgetURL` / `Link` 走 `bodytrace://capture` 直达拍记页！）。
- **锁屏组件（`accessoryCircular` / `accessoryRectangular`）**：极简剩余热量进度环或「剩余 480 kcal · 补剂 3/5」纯文字信息。

---

## 4. 子模块 C3：商业化订阅与支付墙（RevenueCat + Apple IAP）

### 4.1 技术接入架构
1. **依赖与配置**：
   - 接入 `purchases_flutter`（RevenueCat SDK），App Store Connect 创建订阅组（月度、年度含可选 7 天免费试用、非消耗型永久买断）并关联 RevenueCat Offering `default` 与 Entitlement `pro`；
   - RevenueCat Public SDK Key 通过 `--dart-define=REVENUECAT_IOS_KEY=...` 注入，不硬编码私密 REST Key。
2. **账号绑定与多账号隔离**：
   - 登录 BodyTrace 成功后调用 `Purchases.logIn(user.id)`（使用后端稳定 `user.id`，绝不用手机号或邮箱）；
   - 退出登录 / 401 时调用 `Purchases.logOut()` 并重置本地 `isPro` 状态，确保换号不继承他人权益；
   - 离线/弱网容错：依赖 RevenueCat 本地加密缓存的 `CustomerInfo`，无网启动不会误把已付费用户降级为免费版。
3. **高审美极简支付墙（`PaywallScreen`，`wash-lavender`）**：
   - 严格沿用 [docs/design.md](design.md) 审美（顶部贴纸插画 + 柔光纯白权益卡 + 炭黑订阅主按钮），**不做成廉价弹窗轰炸**；
   - **App Store 3.1.2 审核强制元素（缺一必拒）**：
     - 清晰标出每个方案的**精确价格、计费周期、折合月价与自动续费说明**（价格一律从 StoreKit `Package.storeProduct.priceString` 动态读取，禁止硬编码金额）；
     - 显眼可点的 **「恢复购买」**（`Purchases.restorePurchases()`）按钮；
     - 底部可点击的 **隐私政策**、**使用条款（EULA）** 链接与取消订阅指引。
4. **后续服务端扩展预留**：
   - 首版可在移动端直接以 RevenueCat `pro` 权益控制客户端专属功能（HealthKit 同步、小组件、主题皮肤）；
   - 如未来需要 Web 端共享 Pro 或后端强校验权益，再在 `d:\code\bodytrace` 补充 RevenueCat Webhook 接收与 `GET /api/v1/entitlements`（不阻塞首版上架）。

---

## 5. 建议实施顺序与模块拆解

| 阶段 | 子模块 | 核心交付物 |
| --- | --- | --- |
| **3C-1** | 健康同步 | `health` 权限封装、`HealthSyncService`（UUID v5 幂等去重 + 血压时段划分）、`BodyScreen` 同步入口与单元测试 |
| **3C-2** | iOS 小组件 | App Group 配置、`WidgetSnapshotBridge`（`home_widget`）、SwiftUI `BodyTraceWidgetExtension`（Small/Medium/LockScreen）+ Deep Link 路由 |
| **3C-3** | 商业化变现 | `EntitlementService`（`purchases_flutter`）、`PaywallScreen`、Pro 权益门控（HealthKit/小组件/主题）与沙盒/StoreKit 测试 |

---

## 6. 验收标准（Acceptance Criteria）

### A. 健康数据同步验收（C1）
- **AC-01 授权与优雅降级**：在 iPhone 上触发 HealthKit 授权弹窗，拒绝授权不崩溃且给出明确重试指引；在未安装 Health Connect 的 Android 真机（如 `PYB110`）清晰提示环境不支持而不崩溃。**[真机]** **[iOS 真机]**
- **AC-02 精确映射与幂等防重**：在 Apple 健康中新增一条体重、体脂率及一条上午/晚间血压记录，App 内预览数量与数值准确（血压正确识别 `morning/evening`，体脂率百分比不放大/缩小 100 倍）；点击同步成功写入 `/api/v1/measurements`；连续点击同步两次不产生重复记录。**[iOS 真机]**
- **AC-03 多账号隔离**：退出账号 A 并登录账号 B，账号 B 不会自动把账号 A 的已同步本地状态误复用或错写进账号 A。

### B. iOS 小组件验收（C2）
- **AC-04 三种尺寸与实时同步**：iPhone 桌面成功添加小号、中号及锁屏组件，风格与 [docs/design.md](design.md) 一致；在 App 内记一餐或打一次补剂后，退回桌面小组件在数秒内更新最新数值。**[iOS 真机]**
- **AC-05 Deep Link 直达与安全隔离**：点击中号小组件 `+ 拍记` 直达 `QuickCaptureScreen`；跨 `Asia/Shanghai` 午夜后小组件不再显示昨日剩余热量；在 App 退出登录或清空记录后，小组件立即清空敏感数据回到未登录/空态。**[iOS 真机]**

### C. 商业化订阅验收（C3）
- **AC-06 Sandbox 购买、试用与恢复闭环**：使用 Xcode StoreKit Configuration 与 App Store Sandbox 账号完成月订/年订/买断购买流程，支付墙价格完全来自 StoreKit 实时读取；购买后 `isPro` 立即生效并解锁对应 Pro 权益；卸载重装或换 iPhone 点击「恢复购买」正常恢复权益。**[iOS 真机]**
- **AC-07 账号切换与离线韧性**：账号 A 购买后退出并切到未付费账号 B，账号 B 不继承 `isPro`；已付费账号在飞行模式下冷启动仍保留本地缓存的 Pro 权益不误锁。**[iOS 真机]**
- **AC-08 审核合规与测试门禁**：支付墙具备自动续费声明、恢复购买、隐私政策与使用条款链接；不阻断免费版基础记录与 BYOK DeepSeek 使用；`flutter analyze` 0 issues、全量 `flutter test` 100% 通过。
