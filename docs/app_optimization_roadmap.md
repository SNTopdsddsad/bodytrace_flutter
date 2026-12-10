# BodyTrace 移动端功能体检与分步整改实施文档

> **适用仓库**：主仓 `D:\code\bodytrace_flutter`（部分步骤含明确标注的后端联动，对应 `D:\code\bodytrace`）  
> **基准提交**：`3af59eb`（阶段 1–2 功能完成，阶段 3A 已完成正式包名 `com.aigcwe.bodytrace`、品牌图标/启动页、Android Release 签名守卫与 `ios/Runner/PrivacyInfo.xcprivacy`）  
> **视觉基线**：[docs/design.md](design.md)（严格遵守五条视觉铁律，颜色/渐变/阴影统一从 `BodyTraceTokens` 读取）  
> **接口契约**：`D:\code\bodytrace\docs\api\README.md`（以及 `auth.md` / `meals.md` / `measurements.md` / `workouts.md` / `records.md`）  
> **文档定位**：将功能审查中发现的所有体验断点、上架阻塞、逻辑硬伤与架构债，拆解为 **12 个可独立推进、独立提交、独立验收的原子步骤**。按顺序勾选推进即可。

---

## 总览执行看板

> 建议严格按 **Phase A → Phase B → Phase C** 顺序推进；同一 Phase 内若无依赖标注可按需调整顺序。  
> **正式提审/上线前待办：确认并替换《隐私政策》《用户协议》中的最终运营方名称与官方联系邮箱（当前临时配置为 BodyTrace（aigcwe.com） / xuwudi404@outlook.com）**。

| 状态 | 编号 | 阶段 | 步骤名称 | 后端联动 | 核心解决的问题 |
| --- | --- | --- | --- | --- | --- |
| [x] | **Step 01** | Phase A (P0) | 弱网与离线冷启动兜底 | 否 | 解决断网冷启动直接踢回登录页、切日期瞬间白屏 |
| [x] | **Step 02** | Phase A (P0) | App Store 强制合规收口 | **是** | 落地 7 天冷静期软封存注销、云端动态/本机离线双兜底隐私与条款页，默认隐藏「Pro 筹备中」占位条 |
| [x] | **Step 03** | Phase A (P0) | 疏通记餐高频 3 大死结 | 否 | 解绑 `+` 强制开相机、AI 会话自动解锁、补全食光/补剂选日期 |
| [x] | **Step 04** | Phase B (P1) | 拍照→看图估卡与 AI 引擎升级 | 否 | 打通识图估卡、开放兼容端点、官方强制联网与失败降级 |
| [x] | **Step 05** | Phase B (P1) | 食物库、成分表与餐食详情精修 | 可选 | 成分表任意克数不污染个人库、详情页真贴纸/换餐次、文案去工程化 |
| [x] | **Step 06** | Phase B (P1) | 相机打磨与贴纸跨机自愈 | 否 | 对焦/闪光灯/单张删片、抠图首帧预热、首页贴纸按需重抠 |
| [x] | **Step 07** | Phase B (P1) | 力量训练产品逻辑重构 | **是** | 去掉全动作库分母进度条、支持 `0kg` 自重、加组间计时器与动态入口 |
| [x] | **Step 08** | Phase B (P1) | 身体/趋势口径修正与全站一致性扫除 | 否 | 统一宏量配色、修达标口径与伪体重条、开放 `range=all`、清原生弹窗与异常泄露 |
| [x] | **Step 09** | Phase C (P2) | 补剂按昼夜时段本地推送提醒 | 否 | 补齐晚间统一（默认）与 7 时段本地通知提醒（iOS 优先，Android 保编译），让补剂打卡真正“记得吃” |
| [x] | **Step 10** | Phase C (P2) | 健康生态同步与 iOS 桌面/锁屏小组件 | **是**（合规条款） | 落地 iOS HealthKit 只读热量收支与 UUID v5 幂等指标导入、4 主题 6 卡片 WidgetKit 小组件及 5.1.3 隐私合规披露 |
| [x] | **Step 11** | Phase C (P2) | 深色模式、单位偏好与 TDEE 引导 | 否 | 落地 `design.md` 深色主题，让设置页偏好项真正可配置 |
| [x] | **Step 12** | Phase C (P2) | 状态层拆分与 4-Tab 重绘治理 | 否 | 根 Tab 全面改用 `.select` 止血，按业务域拆解 26 个状态子模块与 10 个超千行巨型 UI 文件，并落地 Step 10 会话生命周期钩子 |

---

## Phase A（P0 · 上架合规与日用生死线）

> **阶段目标**：消除会让真实用户立刻弃用的断网/卡手问题，并清零 App Store 提审硬性拒审项。

---

### Step 01 · 弱网与离线冷启动兜底

#### 1. 问题根因
- [app_state.dart](../lib/core/state/app_state.dart#L441-L471) 中 `bootstrap()` 只要在地铁、地下室健身房、飞机上请求 `/api/auth/get-session` 失败（非 401 的网络超时/断网），就直接执行 `_resetSession(...)` 把用户踢回 `LoginScreen`，且 [login_screen.dart](../lib/features/auth/login_screen.dart) 没有「重试连接」按钮，逼用户重走短信登录。
- [app_state.dart](../lib/core/state/app_state.dart#L803-L809) 中每次 `selectDate()` 会先将 `summary: null, supplements: null` 置空再等网络，断网连刚看过的今天/昨天记录也无法回看。

#### 2. 涉及文件
- 新增：`lib/core/cache/local_snapshot_cache.dart`
- 修改：`lib/core/state/app_state.dart`、`lib/features/auth/login_screen.dart`、`lib/features/shell/app_shell.dart`
- 测试：新增 `test/offline_bootstrap_and_cache_test.dart`

#### 3. 分步实施方案
1. **建立账号隔离的轻量本地快照缓存（`LocalSnapshotCache`）**：
   - 使用已有依赖 `path_provider`（或 `shared_preferences`）在应用私有目录按 `sha256(origin + '|' + userId)` 分目录存储只读快照 JSON。
   - 缓存内容仅限非敏感展示快照：`AuthUser`、近 7 天 `DailySummary`（**写入前剥离所有 `MealPhoto.url` / `thumbUrl`，禁止长期缓存可能带签名的 COS URL**）、`DailyGoals`、`UserProfile`、`MeasurementDashboard`、近 7 天 `SupplementDashboard`、`foods`。
   - **安全清场铁律**：在 `_resetSession()`、`signOut()`、401 踢出、切换服务端 origin、`clearAllRecords()`、`deleteAccount()` 时必须立即删除对应本地快照文件。
2. **改造 `bootstrap()` 弱网分支**：
   - 新增状态字段 `bool isOfflineCached`（默认 `false`）与 `bool hasSavedSession`（供无缓存且断网时登录页展示「重连上次账号」）。
   - `bootstrap()` 读到本地 Token 后：
     - 先尝试加载最近一份本地快照；若命中快照，先用快照进入 `AppSessionMode.live`（标记 `isOfflineCached: true`）让首屏秒开，再后台静默调用 `getSession()` + `refreshAll()`。
     - 若 `getSession()` 返回 **401 或 `null`**：立即清除 Token + 本地快照并回 `LoginScreen`（与原安全语义一致）。
     - 若 `getSession()` 遇**超时/无网络**：**保留 Token 与本地快照不踢人**，保持 `isOfflineCached: true`，在 `AppShell` 顶部展示极轻胶囊条「当前离线，展示上次同步内容 · 重试连接」。
     - 若本机无快照且首次冷启动断网：停留在 `LoginScreen`，保留 Token 并显示「检测到上次登录会话 · 点击重试连接」按钮（直接重新触发 `bootstrap()`），不再逼用户重新收短信。
3. **优化 `selectDate()` 与切日缓存命中**：
   - `selectDate(ymd)` 切换日期时，先检查本地缓存是否有该日 `summary` / `supplements`；有则先展示旧快照 + 轻量加载态，联网成功后静默覆盖；若联网失败且有缓存，保留缓存并弹轻提示「暂时无法刷新最新数据」。

#### 4. 验收标准
- [x] 飞行模式下冷启动已登录账号：秒出上次首页数据，顶部出现轻柔「离线 · 重试」提示，**不会**退回登录页。
- [x] 恢复网络点击「重试」：正常拉取云端最新数据，离线条自动消失。
- [x] 模拟服务端返回 `401`：本地 Token 与离线快照被彻底清除，立即回到登录页。
- [x] 退出登录 / 切换账号后：本地缓存目录无前账号残留文件。
- [x] `flutter analyze` 0 issues，新增单测与原测试 100% 通过。

---

### Step 02 · App Store 强制合规收口（7 天冷静期注销 + 云端/离线合规页 + 隐藏未完成占位）

> 本步直接承接并收口 [phase3a_branding_release_and_compliance.md](phase3a_branding_release_and_compliance.md) 中尚未落地的 3 项硬阻塞。
>
> **正式提审/上线前待办：确认并替换《隐私政策》《用户协议》中的最终运营方名称与官方联系邮箱（当前临时配置为 BodyTrace（aigcwe.com） / xuwudi404@outlook.com）**。

#### 1. 问题根因
- 后端 `d:\code\bodytrace` 仅有清空记录 `DELETE /api/v1/records`，缺少账号注销闭环，违反 **Apple Guideline 5.1.1(v)**。
- [login_screen.dart](../lib/features/auth/login_screen.dart) 与 [profile_settings_screen.dart](../lib/features/profile/profile_settings_screen.dart) 缺少隐私政策与用户协议入口。
- [profile_screen.dart](../lib/features/profile/profile_screen.dart#L32) 与 [profile_settings_screen.dart](../lib/features/profile/profile_settings_screen.dart#L136-L161) 在首页与设置页放置了两处「BodyTrace Pro · 筹备中」占位条，点击弹出仅有「知道了」按钮的死胡同窗，易触发 **Apple Guideline 2.1 / 2.2** 占位功能拒审。

#### 2. 涉及文件
- **后端（`D:\code\bodytrace`）**：
  - `src/services/account.ts`、`src/app/api/v1/account/route.ts`（`DELETE /api/v1/account` + 7 天惰性封存与自动恢复 + `GET /api/v1/profile` 返回 `deletionRestoredAt`）
  - `src/lib/legal.ts`、`src/app/api/v1/legal/route.ts`、`src/app/privacy/page.tsx`、`src/app/terms/page.tsx`
  - `docs/api/` 契约文档与后端集成测试
- **移动端（`D:\code\bodytrace_flutter`，零新增第三方插件，复用 `Dio`）**：
  - `lib/core/legal/legal_documents.dart`、`lib/features/legal/legal_document_screen.dart`
  - `docs/legal_web/privacy.html`、`docs/legal_web/terms.html`
  - `lib/core/config/app_config.dart`
  - `lib/core/models/profile_models.dart`、`lib/core/repositories/bodytrace_repository.dart`
  - `lib/core/state/app_state.dart`
  - `lib/features/auth/login_screen.dart`
  - `lib/features/profile/profile_screen.dart`、`lib/features/profile/profile_settings_screen.dart`、`lib/features/profile/profile_editor_sheets.dart`
  - `test/step02_compliance_test.dart`

#### 3. 分步实施方案
1. **后端新增 7 天冷静期软封存注销（`DELETE /api/v1/account`）与动态合规接口/网页**：
   - `DELETE /api/v1/account` 兼容移动端 `Authorization: Bearer <token>`（无 `Origin` 头）与 Web Origin 校验；事务内锁 `user` 行记录 `deletionRequestedAt`、清空 `deletionRestoredAt` 并立即吊销全部 `session`（所有已发 Token 即刻返回 `401`），返回 `{ ok: true, graceDays: 7, deletionRequestedAt, effectiveAt }`。
   - **7 天内重登自动恢复**：冷静期内重新通过手机号验证码或邮箱登录时，自动清空 `deletionRequestedAt` 并记录 `deletionRestoredAt`（由 `GET /api/v1/profile` 下发信号）。
   - **满 7 天惰性封存与号码释放**：期满未登录账号在后续登录查找/清理时原子写入 `deletedAt`、改写释放原 `phoneNumber` 与 `email`、清除残余认证凭据并调用 `unbindUserSocialRelations` 解除关联绑定；此后同一手机号再次注册将生成全新隔离 `user.id`。
   - 上线公开免登录 `GET /api/v1/legal` 与 `/privacy`、`/terms` 网页（同步导出零依赖 `docs/legal_web/privacy.html` 与 `terms.html`），单点维护 `LEGAL_OPERATOR_NAME` 与 `LEGAL_CONTACT_EMAIL`，如实披露手机号/饮食/指标/腾讯云 COS 餐照、端侧离线抠图、本机 BYOK AI 密钥直连、7 天注销冷静期规则与非医疗健康参考免责声明。
2. **移动端接入 7 天冷静期注销与恢复提示闭环**：
   - `BodyTraceRepository.requestAccountDeletion()` 调用 `DELETE /api/v1/account`。
   - `BodyTraceController.requestAccountDeletion()`：拒绝演示模式并守卫在途写入，取消待执行延迟删除、在途餐照与 AI 请求 → 调接口 → 彻底清理安全存储（Token + 本机 AI Key）、贴纸缓存、Step 01 离线快照及本地补剂提醒通知 → `_resetSession` 退回登录页提示 7 天冷静期规则。
   - `ProfileSettingsScreen` 在「清空全部历史记录」下方新增柔和陶土红入口 **「注销账号」**（Demo 模式隐藏），采用 `BodyTraceSheetFrame` 勾选确认防误触（无需手动打字）；7 天内重登命中近期 `deletionRestoredAt` 时弹出轻提示「欢迎回来，已自动撤销注销申请」。
3. **接入云端同步 + 本机内置离线兜底的隐私政策与用户协议页**：
   - `LegalDocumentScreen` 首帧零白屏立即展示 `LegalDocuments.fallback` 本机内置条款（离线可用），后台通过 `Dio`（6 秒超时）拉取 `GET /api/v1/legal` 原位静默升级为「云端同步」版本，并提供一键复制网页链接。
   - `LoginScreen` 增加非阻断温和提示「登录即表示阅读并同意《用户协议》与《隐私政策》」；`ProfileSettingsScreen` 新增「关于与合规」分组提供「隐私政策」「用户协议」双入口。
4. **上架前隐藏未完成的 Pro 占位条（`BODYTRACE_PRO_PREVIEW`）**：
   - `AppConfig` 增加编译开关 `static const bool enableProPreview = bool.fromEnvironment('BODYTRACE_PRO_PREVIEW', defaultValue: false);`。
   - `ProfileScreen` 仅在 `AppConfig.enableProPreview || proTier != ProfileProTier.preview` 时渲染 `_ProBookmarkStrip`；`ProfileSettingsScreen` 默认隐藏「BodyTrace Pro 会员计划 · 筹备中」入口，待商业化接通后再开启。

#### 4. 验收标准
- [x] 走完「设置 → 注销账号 → 勾选知晓规则确认 → 回到登录页」，原 Token 即刻失效返回 `401`，本机 Token、AI Key、贴纸/离线缓存与本地提醒全部清空；7 天内重登自动恢复并提示「欢迎回来，已自动撤销注销申请」，满 7 天封存并释放手机号。
- [x] 登录页与设置页均可直接查看《隐私政策》与《用户协议》（支持离线内置兜底与云端 `/api/v1/legal` 同步），内容与 `PrivacyInfo.xcprivacy` 一致。
- [x] 默认构建（`BODYTRACE_PRO_PREVIEW=false`）下，「我的」页与「设置」页不再出现任何「筹备中 / Coming Soon」占位入口。
- [x] `flutter analyze` 与 `test/step02_compliance_test.dart` 及全量测试通过。

---

### Step 03 · 疏通记餐最高频的 3 个体验死结（入口 / AI 锁屏 / 选日期）

#### 1. 问题根因
- **入口死结**：底栏中央 `+` 永远默认拉起相机（[quick_capture_screen.dart](../lib/features/capture/quick_capture_screen.dart#L143-L145)），首页餐次卡头部又只有「拍餐照」没有「+ 记食物」，导致文字记账、搜库、复用都要先冷启动相机再伸手够屏顶切「输入」。
- **AI 锁屏死结**：AI 对话永不自动重置，记完午饭晚上再打开输入台，旧对话依然占满屏幕，把实时查库、顺手复用、最近常吃全隐藏（[quick_capture_screen.dart](../lib/features/capture/quick_capture_screen.dart#L195-L202) 与 [L812-L815](../lib/features/capture/quick_capture_screen.dart#L812-L815)）。
- **选日死结**：食光页 7 日条写死 `delta = -5 .. +1` 且无日历按钮（[journal_screen.dart](../lib/features/journal/journal_screen.dart#L309-L311)）；补剂页完全无选日控件，习惯月历圆点只能看不能跳；多处历史日文案硬编码「今日」（[journal_screen.dart](../lib/features/journal/journal_screen.dart#L532)、[meal_reuse_panel.dart](../lib/features/capture/meal_reuse_panel.dart#L323)、[quick_capture_screen.dart](../lib/features/capture/quick_capture_screen.dart#L1724)）。

#### 2. 涉及文件
- `lib/core/network/secure_store.dart`（新增 `StorageKeys.lastCaptureMode`）
- `lib/features/capture/quick_capture_screen.dart`
- `lib/features/capture/meal_reuse_panel.dart`
- `lib/features/journal/journal_screen.dart`
- `lib/features/supplements/supplements_screen.dart`
- `lib/features/supplements/supplement_habit_matrix.dart`

#### 3. 分步实施方案
1. **改造记餐入口，彻底消除单手够屏顶**：
   - `QuickCaptureScreen` 在未显式传入 `openHistory/openLibrary/openAi/recoveredGallery` 且未指定 `initialMode` 时，**默认记住用户上次选用的 `_CaptureMode`**（存于 `AppPreferences`，首次安装建议默认 `input` 或保留 `camera` 但记住上次切换）。
   - 在 `JournalScreen` 的 `_MealPouchCard` 头部，除「拍餐照/再拍」外，新增同风格的轻量胶囊 **「+ 记餐」**（直接打开 `QuickCaptureScreen(initialMealType: group.mealType, openAi: false, initialMode: CaptureMode.input)`）。
   - 在 `JournalScreen` 餐次流下方，为当天尚未记录的餐次提供极轻的单行快捷补充胶囊（如 `+ 早餐` `+ 午餐` `+ 晚餐` `+ 加餐`，仅展示未记录餐次，零边框柔色胶囊），点选直达该餐输入台。
2. **修复 AI 会话霸屏与自动归位**：
   - 在 `AiActions` 中新增判断 `bool get isAiSessionSettled`：存在草稿且**所有草稿状态均为 `logged` 或 `stored`**（无 `pending` / `foodUnknown` / `mealUnknown`）。
   - 当重新打开 `QuickCaptureScreen`、或用户切换业务日期（`selectDate`）、或所有待记草稿刚全部入账并关闭页面时，若 `isAiSessionSettled == true`，自动调用 `newAiConversation()` 释放输入台。
   - 当 AI 会话仍有未提交草稿时，允许在 Omnibox 下方展示可折叠摘要条「还有 N 条 AI 草稿未核对（展开 / 清空）」，用户继续打字搜索食物库时不再被强制禁用实时搜索。
3. **补齐食光与补剂的任意非未来日期选择**：
   - 抽取统一日期选择器辅助方法 `pickPastBizDate(context, {required String initialDate, required String today})`（封装 `showDatePicker`，`firstDate` 支持近 3 年，`lastDate` 严格锁定 `today`）。
   - `JournalScreen`：顶部日期副标（如 `12月7日 · 周一 ▾`）改为可点击按钮打开 `pickPastBizDate`；当选中的 `selectedDate` 早于 7 日条范围时，在 7 日条左侧/上方显示醒目柔色胶囊「正在查看 YYYY年M月D日 · 切换日期」，防止 7 日条无高亮造成迷失。
   - `SupplementsScreen`：
     - 顶部日期区增加轻量日期胶囊（显示今日或 `M月D日 ▾`），点击可 `pickPastBizDate`；
     - `_RhythmHeroBanner` 里的 7 日点阵 `_MiniDayDot` 改为可点，直接调用 `ctrl.selectDate(day.date)`；
     - `SupplementHabitMatrix` 选中某日圆点后，信息条右侧新增「去补记 ›」按钮，点击后调用 `ctrl.selectDate(selected.date)` 并自动切回「今日打卡 / M月D日补记」视图。
4. **修正历史日「今日」硬编码文案**：
   - `journal_screen.dart:532`：`isToday ? '今日餐食贴纸' : '当日餐食贴纸'`。
   - `meal_reuse_panel.dart:323` 与 `quick_capture_screen.dart:1724`：读取 `state.selectedDate == state.today`，非今日改为 `'将复用到 ${BizDate.displayMonthDay(date)} ${meal.label}'` / `'确认贴进 ${BizDate.displayMonthDay(date)} ${meal.label}'`。

#### 4. 验收标准
- [x] 从「我的/食光」切到「输入」后退出，再次点底栏 `+` 直接打开输入台不再强启相机；点击餐次卡「+ 记餐」直达对应餐次输入台。
- [x] 用 AI 记完一餐并退回首页，再次点 `+` 打开输入台，能直接看到「顺手复用」和「最近常吃」，且打字可实时查库。
- [x] 在食光页与补剂页均能通过日历选择 10 天前的日期并正常加载/补记，历史日期下不出现误导性的「今日」按钮文案。
- [x] `flutter analyze` 与全量测试通过。

---

## Phase B（P1 · 打通产品核心护城河与体验一致性）

> **阶段目标**：把「拍照贴纸 + AI 估卡」连成杀手级闭环，修正力量训练与趋势指标的逻辑偏差，彻底消灭新旧混装感。

---

### Step 04 · 打通「拍照 → 看图估卡」与 AI 引擎解绑升级

#### 1. 问题根因
- [deepseek_config.dart](../lib/core/ai/deepseek_config.dart#L13-L26) 正则死锁 `https://api.deepseek.com`，且 [L42-L44](../lib/core/ai/deepseek_config.dart#L42-L44) 会将用户显式输入的 `deepseek-chat` 静默改为 `deepseek-flash`。
- [deepseek_client.dart](../lib/core/ai/deepseek_client.dart#L204-L207) 与 [L256](../lib/core/ai/deepseek_client.dart#L256) 每次估算强制调用按次收费的官方联网搜索，无开关、搜索失败不降级。
- 拍完餐照弹「顺手记营养」完全不带图，AI 请求体不支持多模态 `image_url`。
- 空态文案写着“说一句”但无语音能力。

#### 2. 涉及文件
- `lib/core/ai/deepseek_config.dart`
- `lib/core/ai/deepseek_client.dart`
- `lib/core/state/ai_actions.dart`
- `lib/features/ai/deepseek_config_sheet.dart`
- `lib/features/capture/meal_photo_camera.dart`
- `lib/features/capture/quick_capture_screen.dart`
- `lib/features/journal/journal_screen.dart`
- 测试：`test/deepseek_client_test.dart`、`test/ai_state_test.dart`、`test/ai_widget_test.dart`

#### 3. 分步实施方案
1. **修复模型名静默篡改 & 扩展兼容配置（`DeepSeekConfig`）**：
   - 修复 `model` 构造逻辑：仅当 `model.trim().isEmpty` 时才回退 `defaultDeepSeekModel`，**绝不再篡改用户显式填写的 `deepseek-chat` 或其他模型名**。
   - 新增配置字段（向后兼容旧 JSON 恢复）：
     - `bool allowCustomEndpoint`（或 `AiProviderPreset`：`deepseekOfficial` / `openaiCompatible`）：官方模式保留 `https://api.deepseek.com` 校验；自定义兼容模式允许任意合法 `https://` Base URL（拒绝 `http://` 非调试地址、拒绝 userinfo/query/fragment）。
     - `bool enableWebSearch`（仅 DeepSeek 官方模式生效，默认 `false` 或明确可切开关，省钱且降延迟）。
     - `bool supportsVision`（开启后支持把餐照发给多模态模型看图估卡，如 `gpt-4o-mini`、`qwen-vl-plus`、`gemini-2.5-flash` 等 OpenAI 兼容端点）。
2. **联网搜索优雅降级**：
   - 在 `DeepSeekClient.estimate()` 中：仅当 `config.isOfficialDeepSeek && config.enableWebSearch && !isPurePortionFollowUp` 时才调用 `_search()`。
   - `_search()` 抛错时（非用户主动取消），捕获错误并**降级为 `sources = const []`** 继续调聊天模型估算，同时在返回对象上附带非阻断提示 `searchWarning: '联网检索暂不可用，已改用模型与本地食物库估算'`。
3. **打通「拍照 → AI 看图估卡」闭环**：
   - `DeepSeekClient._message()` 支持 `messages` 中的 `content` 为 `String` 或 OpenAI Vision 标准数组 `[{"type":"text",...}, {"type":"image_url","image_url":{"url":"data:image/jpeg;base64,..."}}]`（图片二次压缩到最长边 ≤ 1024px、JPEG 质量 75 控制 token 消耗，绝不把原始 base64 写入 `DebugLogStore`）。
   - `MealPhotoCamera` 预览页底部提供主次双动作：「贴进午餐」（仅贴图）与「贴入并 AI 估卡」（上传成功后直接跳转 `QuickCaptureScreen(initialMealType: slot.mealType, openAi: true, referencePhotoBytes: firstDraft.jpeg)`）。
   - 在 `QuickCaptureScreen` 输入台顶部展示本次附带餐照的迷你贴纸缩略图：
     - 若 `aiConfig.supportsVision == true`：自动（或一键点击「看图估卡」）携带图片发给模型生成可核对营养草稿；
     - 若当前为纯文本模型（如 DeepSeek 文本模型）：展示缩略图作为参照，提示「当前模型仅支持文字描述 · 可对照照片输入或切换视觉模型」。
4. **过程反馈与诚实文案**：
   - `AiConversation` 增加阶段状态 `AiStage { idle, searching, estimating }`，UI 按钮/进度条实时展示「检索成分表中… → 正在估算营养…」。
   - 在接入真语音识别前，将 [journal_screen.dart](../lib/features/journal/journal_screen.dart#L616) 改为「点底部 + 拍张餐照，或输入吃了什么贴进今天」，[quick_capture_screen.dart](../lib/features/capture/quick_capture_screen.dart#L682) 改为「输入吃了什么，或直接搜食物名…」。

#### 4. 验收标准
- [x] 配置 `deepseek-chat` 保存后重读，模型名保持 `deepseek-chat` 不被覆盖。
- [x] DeepSeek 官方强制开启联网检索（纯份量追问跳过），模拟 `/v1/tools/search` 返回 500 时仍可降级成功返回营养草稿并给轻提示。
- [x] 使用支持视觉的兼容模型：拍一张餐照点「贴入并 AI 估卡」，自动生成对应菜品草稿且 Debug 日志不含明文 API Key 与图片 Base64。
- [x] `flutter analyze` 与 AI 相关全部单测通过。

---

### Step 05 · 食物库、成分表与餐食详情精修

#### 1. 问题根因
- [food_lookup_panel.dart](../lib/features/foods/food_lookup_panel.dart#L80-L94) 成分表只能选 `50/100/150/200g`，且每次点入账强制写入个人食物库（`logReferenceFood`），忽略了后端 `POST /api/v1/meals` 已原生支持「形态 2 一次性快照记餐」与成分表自带的 `dietaryFiber`。
- [food_library_screen.dart](../lib/features/foods/food_library_screen.dart#L117) 只能编辑不能直接记餐；全量 `Column` 渲染且按码点排序。
- [meal_detail_screen.dart](../lib/features/journal/meal_detail_screen.dart#L156) 永远只画静态餐次贴纸、只能改克数不能换餐次，6 宫格凑数，底部 `TipsCard` 像技术说明书。

#### 2. 涉及文件
- 移动端：`lib/features/foods/food_lookup_panel.dart`、`lib/features/foods/food_library_screen.dart`、`lib/features/foods/food_editor_sheet.dart`、`lib/core/state/food_library_actions.dart`、`lib/features/capture/meal_reuse_panel.dart`、`lib/features/journal/meal_detail_screen.dart`
- 可选后端联动（`D:\code\bodytrace`）：若希望原子「换餐次/改名」，可扩展 `PATCH /api/v1/meals/:id`

#### 3. 分步实施方案
1. **成分表录入支持任意克数 + 默认不污染个人库（0 后端改动）**：
   - 点击成分表条目，弹出统一克数确认 Sheet（基于 `BodyTraceSheetFrame`）：
     - 展示每 100g 热量、蛋白、碳水、脂肪，并在存在 `item.dietaryFiber` 时展示「膳食纤维 X g/100g」与可食部；
     - 保留 `50/100/150/200g` 快捷芯片 + 自由数字输入框（实时折算总热量与三大营养素）；
     - 底部加轻量勾选「顺便存入我的食物库」（默认关闭）：未勾选时直接调 `logQuickSnapshotMeal`（后端 `POST /api/v1/meals` 形态 2），勾选时走原 `logReferenceFood`。
2. **食物库管理页升级 & 新建即记餐克数明确**：
   - `FoodLibraryScreen`：行内提供主点击「记入今日餐次」（弹出选餐次+克数 Sheet）与右侧快捷图标「编辑 / 收藏」；列表改用 `SliverList` / `ListView.separated` 虚拟滚动；排序优先收藏与最近使用，再按名称排序。
   - `FoodEditorSheet`：勾选「保存后顺手记入」时显式展示「本次食用克数」输入框（默认回填 `servingGrams` 或 `100`），不再静默按 100g 落库。
   - 在 `refreshAll()` 完成后低优先级异步预热一次 `loadFoods()`，保证首次进入「我的」页即可直接看到食物库准确条数。
3. **餐次复用支持局部挑拣**：
   - `MealReusePanel` 点击历史餐次卡片可展开内部条目清单（带勾选框）：全部勾选时沿用原子 `POST /api/v1/meals/copy`；若用户取消勾选了部分条目，则逐条按原快照写入目标餐次，避免整餐复制后再回首页逐条删。
4. **餐食贴纸详情页（Screen 04）焕新**：
   - 贴纸主角：读取当日该餐次的 `group.photos`；若有用户已拍餐照，优先展示用户真实贴纸（可轻点切换查看该餐大图），无照片时回退静态餐次贴纸。
   - **支持「调整餐次」**：
     - 方案 A（纯前端，立即可用）：在详情页右上角「更多」提供「移至其他餐次」，按当前条目的每 100g 基准调 `POST /api/v1/meals` 写入目标餐次，确认成功后 `DELETE /api/v1/meals/:id` 删除原条目（带明确失败提示防双写）。
     - 方案 B（推荐，同步改后端 `PATCH /api/v1/meals/:id`）：后端允许可选传 `mealType`，单事务原位迁移且保留原 `id` 与 `createdAt`。
   - **重塑 6 宫格与 `TipsCard`**：
     - 第一行继续展示「碳水 / 蛋白质 / 脂肪」克数；第二行改为对用户更有决策价值的数据：「占今日热量目标 %」「蛋白供能比 %」「每 100g 热量」。
     - `TipsCard` 改为温和的营养语境提示（例如根据蛋白密度、占全天目标比例给出中性一句轻提示，把「快照技术说明」收进极小 info 提示或直接去掉）。

#### 4. 验收标准
- [x] 从中国食物成分表搜索食物，可输入任意克数（如 `75g`）单次入账且不新增个人食物库条目；勾选「存入个人库」时正常防重入库。
- [x] 在「我的食物库」中可直接选中食物记入今日任意餐次。
- [x] 餐食详情页在该餐拍过照时展示真实贴纸，并可将误记到午餐的条目移至晚餐；`TipsCard` 无工程术语。
- [x] `flutter analyze` 与食物库/记餐测试全通过。

---

### Step 06 · 相机打磨与贴纸跨设备自愈

#### 1. 问题根因
- [meal_photo_camera.dart](../lib/features/capture/meal_photo_camera.dart#L448-L450) 相机无点击对焦/测光、无闪光灯、无镜头切换，`Center(child: CameraPreview(camera))` 易出现灰边，相册多选预览不能删单张废片。
- [sticker_cutout_service.dart](../lib/core/native/sticker_cutout_service.dart#L61) 写死 3 秒超时，Android 首次加载 `u2netp.onnx` 易超时并连累下一张命中「贴纸处理中」静默丢失贴纸。
- [meal_photo_card.dart](../lib/features/journal/meal_photo_card.dart#L451-L456) 换机或重登后首页不会自动重抠贴纸，且大图页删除 1 张会直接 `Navigator.pop()` 退出整个大图页（[L558](../lib/features/journal/meal_photo_card.dart#L558)）；[meal_sticker_regeneration.dart](../lib/core/media/meal_sticker_regeneration.dart#L24) 拒绝局域网 HTTP 调试。

#### 2. 涉及文件
- `lib/features/capture/meal_photo_camera.dart`
- `lib/core/native/sticker_cutout_service.dart`
- `lib/core/media/meal_sticker_regeneration.dart`
- `lib/core/state/meal_photo_actions.dart`
- `lib/features/journal/meal_photo_card.dart`
- `android/app/src/main/kotlin/com/aigcwe/bodytrace/StickerCutoutHandler.kt`

#### 3. 分步实施方案
1. **相机取景与多选预览打磨**：
   - 取景框内部使用 `ClipRRect` + `FittedBox(fit: BoxFit.cover)` 铺满圆角取景框消除留灰。
   - 支持点击取景框任意位置调用 `camera.setFocusPoint` + `setExposurePoint` 并显示柔光白色圆形对焦反馈动效；顶部角标增加闪光灯模式切换（关 / 自动 / 常亮）。
   - 相册多选预览条新增「移除当前张」小按钮（保留其余选图），不再只能全部「重拍」。
2. **抠图首帧预热与超时优化**：
   - Android 原生 `StickerCutoutHandler` 增加轻量 `warmUp` MethodChannel 方法（在进入 `MealPhotoCamera` 时后台静默初始化 ORT Session），并将首帧 Dart 超时提升至 6 秒（后续调用保持 3 秒），防止多选时第一张超时拖垮整批。
3. **首页贴纸跨设备自愈**：
   - 在 `MealPhotoActions` 增加单并发后台重抠队列（`enqueueStickerRegeneration(MealPhoto photo)`，同一会话对失败写真做去重防止死循环）：当首页 `MealPhotoHeroSlot` 渲染已上传餐照但本机贴纸缓存缺失时，自动入队静默下载缩略图/原图并在端侧补抠写盘，完成后通过 `_stickerWrites` 自动刷新贴纸呈现。
   - `meal_sticker_regeneration.dart` 在 `kDebugMode` 下允许与当前 `state.baseUrl` 同 origin 的 `http` 图片地址重抠。
4. **大图查看器体验与风格修复**：
   - `_MealPhotoViewer` 删除照片后：若该餐仍有剩余照片，**留在当前大图页**并把 `_page` 钳制到有效索引平滑展示下一张；仅在删空最后一张时再 `pop`。
   - 替换 `_MealPhotoViewer` 中的原生 `Icons.arrow_back`、`FilledButton.tonal` 与 `AlertDialog`，统一改为 `design.md` 规范的圆角返回胶囊、柔光切换胶囊与 `BodyTraceSheetFrame` 删除确认弹层。

#### 4. 验收标准
- [x] 真机相机支持点击对焦、闪光灯切换、无灰边；相册选 3 张后可单删中间 1 张再上传剩余 2 张。
- [x] 退出账号重新登录（清空本地贴纸缓存）后，回到首页等待数秒，历史餐照自动恢复白边贴纸而非停留在方框。
- [x] 某餐有 3 张照片，在大图页删除第 2 张时留在查看器内展示剩余 2 张。
- [x] `flutter analyze` 与照片/缓存测试全通过。

---

### Step 07 · 力量训练产品逻辑重构（回归真正的健身工具）

#### 1. 问题根因
- [workouts_screen.dart](../lib/features/workouts/workouts_screen.dart#L343-L345) 与 [L417-L425](../lib/features/workouts/workouts_screen.dart#L417-L425) 将全动作库所有 `active` 动作总数作为「今日已练进度」的分母，严重违背推/拉/腿等分化训练常识。
- [workout_helper.dart](../lib/core/domain/workout_helper.dart#L80) 与后端 `POST /api/v1/workouts/logs` 强制 `weightKg >= 0.01`，彻底封死了引体向上、俯卧撑、卷腹等自重训练。
- 缺少健身房刚需的**组间休息计时器**与**肌群/分化筛选**；力量训练入口藏在 [body_screen.dart](../lib/features/body/body_screen.dart#L465) 中段且无任何动态统计数据。

#### 2. 涉及文件
- **后端（`D:\code\bodytrace`）**：
  - `src/services/workouts.ts`（或校验 schema 文件）：放宽 `weightKg` 下限为 `0`，确保 `0 kg` 时的 `totalVolumeKg` / `volumeDeltaPct`（防除以 0）/ PR 判断逻辑清晰稳定
  - `docs/api/workouts.md` & `docs/openapi.yaml` & 后端单元测试
- **移动端（`D:\code\bodytrace_flutter`）**：
  - `lib/core/domain/workout_helper.dart`
  - `lib/features/workouts/workouts_screen.dart`
  - `lib/features/workouts/workout_set_editor_sheet.dart`
  - `lib/features/workouts/workout_widgets.dart`
  - `lib/features/workouts/workout_exercise_detail_screen.dart`
  - `lib/features/body/body_screen.dart`
  - `lib/features/journal/journal_screen.dart`

#### 3. 分步实施方案
1. **去掉错误的“全库打卡率”分母**：
   - `WorkoutsScreen` 顶部 Hero 区取消 `activeDoneCount / activeExercises.length` 与进度条，改为展示清爽三列空气数字：**「已练动作（N 项）」「总组数（M 组）」「总容量（X kg）」**，若有新 PR 在下方挂一枚暖金小胶囊 `✦ 本日刷新 K 项新高`。
   - 「待打卡动作」区提供顶部轻筛选芯片（默认「全部」+ 按动作备注/部位关键字快速筛，或支持用户本地保存「推 / 拉 / 腿 / 全身」快捷分组），不再把所有未练部位标成“剩余 8 项待完成”。
2. **支持 `0 kg` 自重动作（前后端联动）**：
   - 后端与前端 `WorkoutLogUpdatePayload` 将重量校验从 `[0.01, 1000]` 调整为 `[0, 1000]`。
   - 在 `WorkoutSetEditorSheet` 新增「自重（0 kg）」快捷切换芯片，单手快调条允许减至 `0`；UI 展示 `0 kg` 组时格式化为 `自重 × 12`（而非生硬的 `0×12`）；当历史记录为纯自重（容量均为 0）时，单动作走势图自动切为「总次数 / 单组最多次数」维度，避免曲线全贴 0 轴。
3. **内置组间休息计时器（`WorkoutRestTimer`）**：
   - 在 `WorkoutSetEditorSheet` 与 `WorkoutsScreen` 底部/顶栏提供轻柔炭黑浮窗计时胶囊：支持 `60s / 90s / 120s / 180s` 一键启动、暂停、`+15s`、重置；每次点击「+ 加一组」可选择自动开启计时，倒计时结束时触发 `HapticFeedback.heavyImpact()` 震动提醒（前台计时器，0 额外权限）。
4. **提升入口曝光与动态摘要**：
   - `BodyScreen` 的 `_WorkoutEntryCard` 接入 `workoutDashboardProvider` 读取本周摘要，动态展示「本周已练 X 天 · Y 组 · 总容量 Z kg」（加载中优雅占位），配色改为 `AmbientWash.sage` 同系柔光（不再错用午餐渐变）。
   - 在 `JournalScreen` 底部双迷你卡区域扩展轻量训练摘要条（或当天有训练记录时展示「今日力量训练 · X 动作 · Y 组 ›」），让饮食与训练在首页产生呼吸感联动。

#### 4. 验收标准
- [x] 动作库有 12 个动作、今日练 3 个时，页面不再显示 `3/12` 或 25% 进度条。
- [x] 新建「引体向上」并记录 `0 kg × 10`（3 组），前后端保存成功，列表展示 `自重 × 10`，单动作走势可正常查看次数曲线不除零崩溃。
- [x] 组间休息倒计时可正常倒数、加时、到点震动提醒。
- [x] `BodyScreen` 力量训练卡片展示本周实时训练数据。
- [x] 后端单测 + `flutter analyze` + `test/workout_*` 全部通过。

---

### Step 08 · 身体变化、趋势指标与全站视觉/异常一致性大扫除

#### 1. 问题根因
- **跨页配色精神分裂**：首页 `碳水=黄 / 蛋白=绿 / 脂肪=橙`，趋势页瞬间变成 `碳水=绿 / 蛋白=蓝 / 脂肪=橙`，图表超标柱用橙色、正上方超标徽章却用陶土红（[diet_trends_screen.dart](../lib/features/trends/diet_trends_screen.dart#L325-L343)）。
- **数据逻辑失真**：
  - 趋势页 `withinGoalDays`（[trend_models.dart](../lib/core/models/trend_models.dart#L40-L42)）仅判 `<= goalCalories`，一天喝一杯 50 kcal 美式也算达标；目标虚线只画最后一天的目标，历史换过目标会出现柱色与虚线矛盾；90 天图每柱宽 `2.6px` 手指点不准且无下拉刷新。
  - 身体页后端已支持 `range=all`，前端只暴露 `7/30/90`；新建测量未保存重放 `requestId`（[measurement_actions.dart](../lib/core/state/measurement_actions.dart#L366)）。
  - 我的页体重旅程条用写死 `24.0 kg` 算伪进度（[profile_screen.dart](../lib/features/profile/profile_screen.dart#L1065-L1069)）。
- **UI 漏网项与异常泄露**：多处 `$error` 直接打印 `ApiException(...)`；[supplements_screen.dart](../lib/features/supplements/supplements_screen.dart#L319-L321) SnackBar 被 Dock 遮挡；`food_editor_sheet.dart`、`food_library_screen.dart` 残留原生 Material 组件；死代码 `MealPhotoCard` 未删。

#### 2. 涉及文件
- `lib/core/theme/bodytrace_tokens.dart`
- `lib/core/widgets/journal_form_widgets.dart`（新增统一 `showBodyTraceToast`）
- `lib/core/models/trend_models.dart`
- `lib/features/trends/diet_trends_screen.dart`、`lib/features/trends/diet_trends_chart.dart`
- `lib/features/body/body_screen.dart`、`lib/features/body/body_trend_chart.dart`、`lib/core/state/measurement_actions.dart`
- `lib/features/profile/profile_screen.dart`
- `lib/features/supplements/supplements_screen.dart`
- `lib/features/foods/food_editor_sheet.dart`、`lib/features/foods/food_library_screen.dart`
- `lib/features/journal/meal_detail_screen.dart`、`lib/features/journal/meal_photo_card.dart`、`lib/features/capture/meal_photo_camera.dart`

#### 3. 分步实施方案
1. **建立全站统一的营养素色彩令牌**：
   - 在 `BodyTraceTokens` 新增显式语义属性：
     - `Color get macroCarbs => honey;`
     - `Color get macroProtein => sage;`
     - `Color get macroFat => peach;`
     - `Color get calorieOver => coral;`
     - `Color get calorieInRange => sage;`
   - 全站（`JournalScreen`、`DietTrendsScreen`、`DietTrendsChart`、`ProfileScreen`、`ProfileEditorSheets`）统一改为读取上述语义 getter；趋势页「热量+蛋白」双轴图中，若热量柱已用 `sage`，蛋白折线可用 `blue` 并在图例明确标示，或热量柱用柔暖灰/浅鼠尾草、超标柱统一用 `coral` 与上方徽章严格一致。
2. **修正趋势页 4 处体验与口径**：
   - `DietTrendsSummary`：将“达标天数”口径升级为合理完成区间（例如 `goalCalories > 0 && calories >= goalCalories * 0.7 && calories <= goalCalories * 1.05`），或拆分为「记录天数 · 达标天数（70%–105%）」并在底部 `TipsCard` 清晰说明口径，不再把 50 kcal 当达标。
   - `DietTrendsChart`：目标虚线按各日 `p.goalCalories` 绘阶梯/分段虚线（目标未变时视觉仍是直线，目标变过时与柱子超标颜色 100% 吻合）。
   - 在选中日卡片增加左右 `< / >` 逐日切换微调按钮，解决 90 天视图下手指点不准的问题。
   - 给 `DietTrendsScreen` 包裹 `ConstrainedBox(maxWidth: 480)` 与 `RefreshIndicator`。
3. **补齐身体变化「全部历史」与新增幂等**：
   - `BodyTrendChart` 周期切换胶囊保留 `7天 | 30天 | 90天`（确保折线图密度优雅），同时在历史列表底部「展开全部」旁增加「查看全部历史」拉取 `range=all`（或直接在胶囊扩展 `全部`，图表端自动按点距抽样展示）。
   - `MeasurementActions.recordMeasurement` 在编辑器提交生命周期内持有稳定 `requestId`，超时/不确定时复用原 UUID 重试。
4. **移除我的页伪体重进度条**：
   - `_WeightJourneyCard` 移除写死的 `24.0 kg` 公式：若 `measurements` 中存在多条体重记录，取最早记录为起点计算真实进度；若只有 1 条或尚未向目标移动，不渲染虚假进度条，改为简洁柔光状态胶囊「当前 75.0 → 目标 70.0 · 距目标 5.0 kg」。
5. **统一 Toast、脱敏异常、迁移残留原生 UI & 清理死代码**：
   - 在 `journal_form_widgets.dart` 封装统一的 `showBodyTraceToast(context, message, {bool isError = false, bool aboveDock = true})` 与 `formatUserError(Object error, {String fallback = '操作失败，请稍后重试。'})`（统一优先读 `ApiException.message` / `FormatException.message`，绝不输出 `ApiException(500, ...)`）。
   - `JournalScreen`、`BodyScreen`、`ProfileScreen`、`WorkoutsScreen`、`SupplementsScreen` 全部复用统一 Toast，解决补剂页 SnackBar 撞 Dock 问题；清理 `meal_detail_screen.dart`、`meal_photo_camera.dart`、`meal_photo_card.dart` 中的裸 `$error`。
   - 将 `food_editor_sheet.dart` 与 `food_library_screen.dart` 迁移至 `BodyTraceSheetFrame`、`BodyTraceLabeledField`、圆角返回胶囊与 `ConstrainedBox(maxWidth: 480)`。
   - 移除生产零引用的死代码 `MealPhotoCard`（并同步精简仅测它的废弃测试）。

#### 4. 验收标准
- [x] 首页与趋势页三大营养素色彩及超标色完全一致；90 天趋势图可通过 `< / >` 逐日查看且支持下拉刷新。
- [x] 只记录 50 kcal 的日期不再计入「达标天数」；修改过热量目标的历史曲线柱色与目标虚线完全吻合。
- [x] 「我的」页设置新目标体重后不再凭空显示 80%+ 虚假进度。
- [x] 身体变化可查看到 90 天前的历史记录；全站搜索 `\$error` 与原生 `AlertDialog` 为 0（除刻意保留的场景）。
- [x] `flutter analyze` 与全量测试通过。

---

## Phase C（P2 · 护城河扩展、生态接入与架构重构）

> **阶段目标**：把 App 从“精致好用的手动手账”升级为“低摩擦、主动陪伴、可持续迭代的长期日用产品”。

---

### Step 09 · 补剂按昼夜时段本地推送提醒

#### 1. 问题根因
- 补剂页拥有极细致的 7 个昼夜时段与自定义星期排班，但完全没有提醒机制，用户忙起来依然会忘记吃鱼油/睡前镁。

#### 2. 涉及文件
- `pubspec.yaml`（引入 `flutter_local_notifications`、`timezone`）
- 新增：`lib/core/notifications/supplement_reminder_service.dart`
- 修改：`lib/features/supplements/supplements_screen.dart`、`lib/features/profile/profile_settings_screen.dart`、`lib/core/state/app_state.dart`、`ios/Runner/AppDelegate.swift`、`android/app/src/main/AndroidManifest.xml`

#### 3. 分步实施方案
1. **时段默认提醒时间表（本机可自定义）**：
   - 为 7 个时段预设温和默认时刻（如晨起 `07:30`、随早餐 `08:30`、随午餐 `12:30`、随晚餐 `18:30`、训练前后不默认开启、睡前 `22:30`），允许用户在补剂页或设置页按时段开关并微调时间。
2. **动态调度与防打扰**：
   - 仅当某时段存在至少 1 个活跃常规补剂时才注册对应星期的本地重复通知；文案柔和不制造焦虑（如「随午餐补剂 · 鱼油等 2 项待打卡」）。
   - 用户提前完成该时段打卡时，可取消当日剩余提醒（若支持一次性调度）或点通知后直接通过 payload 跳转到 `AppTab.supplements`。
   - **权限与生命周期铁律**：首次开启开关时再申请系统通知权限（拒权优雅提示去系统设置，不反复骚扰）；退出登录、切换账号、注销账号时立即取消全部已注册本地通知。

#### 4. 验收标准
- [x] 在 iOS 真机开启提醒并在 1 分钟后测试触发，锁屏正常弹出中文温和提醒，点击直达补剂 Tab（iOS 真机已实测通过；Android 本期保编译，本地推送后续接入）。
- [x] 暂停/删除该时段全部补剂或退出登录后，对应通知被彻底取消。

---

### Step 10 · 生态接入：iOS HealthKit 只读同步、每日热量收支与 WidgetKit 小组件矩阵

> **C1（Apple HealthKit 只读同步与每日热量收支）与 C2（iOS 桌面/锁屏小组件矩阵）** 已基于第一方原生桥接与 [phase3c_health_widgets_and_monetization.md](phase3c_health_widgets_and_monetization.md) 落地收口。
>
> **正式提审/上线前待办：确认并替换《隐私政策》《用户协议》中的最终运营方名称与官方联系邮箱（当前临时配置为 BodyTrace（aigcwe.com） / xuwudi404@outlook.com）**。

#### 实施清单（已落地架构）
1. **第一方只读 iOS HealthKit 同步与每日热量收支（`lib/core/health/` + `ios/Runner/HealthKitPlugin.swift`）**：
   - 采用原生 Swift `HealthKit` 只读桥接（避免重型第三方健康插件依赖）：仅在用户显式授权后，按 `Asia/Shanghai` 业务日在端侧读取活动能量消耗、静息能量消耗、步数与体能训练摘要，在 `BodyScreen` 渲染「每日热量收支（缺口 / 平衡 / 盈余）」卡片。
   - **全天 BMR 基线防午间失真**：查看今日（`date == today`）时采用 `max(估算全天 BMR, HealthKit 已累计静息消耗) + 活动消耗` 计算全天总消耗基线，避免午间静息累计不足或未佩戴 Apple Watch（`hkBasal == 0`）时误报虚假热量盈余；查看历史日期（`date < today`）且 `hkBasal > 0` 时优先采用实测 `hkBasal + hkActive`。
   - **UUID v5 幂等身体指标预览导入**：支持体重、体脂率（自动将 `0..1` 小数归一化为百分比，如 `0.182 → 18.2%`）与血压（按 `Asia/Shanghai` `< 12:00` 判 `morning`、`>= 12:00` 判 `evening` 配对收缩压/舒张压），以确定性 **UUID v5** 生成 `POST /api/v1/measurements` 的 `requestId`，过滤已存在于 `MeasurementDashboard` 的样本后通过 `BodyTraceSheetFrame` 预览确认批量导入（0 后端表结构改动）。
   - **跨平台优雅折叠与重绘隔离**：在不支持 HealthKit 的 Android ROM 上（`supported: false`），`BodyEnergyBalanceCard` 优雅折叠为 `SizedBox.shrink()` 零报错；刷新 HealthKit 状态严格局部化，对 `JournalScreen`、`SupplementsScreen`、`ProfileScreen` 产生 **0 次跨 Tab 重建**。
2. **iOS 桌面与锁屏小组件矩阵（WidgetKit 4 主题 / 6 卡片 `BodyTraceWidgetBundle`）**：
   - 通过零第三方插件的第一方原生桥接（`ios/Runner/WidgetBridgePlugin.swift` + `lib/core/widgets_bridge/`）与 App Group 本地共享沙盒向 SwiftUI `BodyTraceWidgetExtension` 推送严格脱敏的当日快照（严禁写入 Token / AI API Key / 邮箱，且在 `selectedDate` 浏览历史日期时保护今日热量快照不被历史数据覆盖）。
   - **4 主题 / 6 卡片覆盖**：
     1. 食光日记小号 / 中号（`systemSmall` / `systemMedium`，中号带哑光炭黑 `+ 拍记` 胶囊直达 `bodytrace://capture`）；
     2. 身体与热量收支小号（`systemSmall`，联动 HealthKit 当日热量缺口/盈余与最新体重）；
     3. 补剂节律小号（`systemSmall`，展示当日补剂完成进度）；
     4. 锁屏圆形 / 矩形组件（`accessoryCircular` / `accessoryRectangular`）；
     - 同时完整适配浅色/暗夜模式，内置 `Asia/Shanghai` 跨午夜自动归零，支持 `bodytrace://journal`、`bodytrace://supplements`、`bodytrace://body`、`bodytrace://capture` Deep Link 切 Tab / 拉起 `QuickCaptureScreen`（防重复弹窗叠栈），监听 `sessionLifecycleProvider` 在 `signOut()`、`clearAllRecords()`、`requestAccountDeletion()` 时即刻擦除快照，并预留 Phase 2 好友搭子小组件槽位。
3. **Apple App Store Guideline 5.1.3 隐私合规披露**：
   - 双端同源更新《BodyTrace 隐私政策》（后端 `src/lib/legal.ts`、独立静态页 `docs/legal_web/privacy.html` & `terms.html`、客户端离线兜底 `lib/core/legal/legal_documents.dart`），明确声明通过 Apple HealthKit 读取的所有健康与运动数据**绝不用于广告宣传、精准营销或数据挖掘，绝不发送给第三方 AI 模型，也绝不出售或共享给任何第三方广告商及数据经纪商**，并披露 WidgetKit App Group 本地脱敏摘要与登出即清规则。
4. **延后至首发后迭代 Backlog（保持首版依赖极简）**：
   - 可选的本机 CSV / Markdown 健康周报导出与包装食品条码扫码延后至首发上线后的迭代 Backlog，确保首版提审包体与原生权限面最小化。

#### 验收标准
- [x] iOS HealthKit 只读授权、全天 BMR 基线热量收支卡片、UUID v5 幂等体重/体脂率/晨夜间血压预览导入、Android 不支持环境优雅折叠及 4-Tab 重绘隔离全部验证通过。
- [x] iOS WidgetKit `BodyTraceWidgetBundle`（4 主题 / 6 卡片、浅/深色自适应、`Asia/Shanghai` 午夜归零、历史日防覆盖、`sessionLifecycleProvider` 登出/清库/注销即刻擦除与 4 条 Deep Link 路由）原生编译与单测通过。
- [x] 双端《BodyTrace 隐私政策》补齐 Apple Guideline 5.1.3 HealthKit 承诺与 WidgetKit App Group 披露，保留上线前替换临时运营主体名称与联系邮箱（`xuwudi404@outlook.com`）待办提示，前后端合规测试 100% 通过。

---

### Step 11 · 深色模式、偏好设置活性化与 TDEE 参考计算

#### 1. 问题根因
- [design.md](design.md#L144) 规划了「外观（浅·深·系统）& 时区单位」，但目前 `AppTheme` 与 `BodyTraceTokens` 只有亮色，导致 [profile_settings_screen.dart](../lib/features/profile/profile_settings_screen.dart#L168-L195) 的「偏好与本机能力」整张卡片全是不可点的只读文字。
- 每日热量目标全靠用户自己猜数字，缺乏基于身高/体重/性别的科学参考建议。

#### 2. 涉及文件
- `lib/core/theme/bodytrace_tokens.dart`、`lib/core/theme/app_theme.dart`、`lib/main.dart`
- `lib/core/state/app_state.dart`（新增 `ThemeMode` 持久化）
- `lib/features/profile/profile_settings_screen.dart`、`lib/features/profile/profile_editor_sheets.dart`

#### 3. 分步实施方案
1. **落地手账风暗夜模式（`BodyTraceTokens.dark`）**：
   - 延续“温润纸感、去硬边框”原则：画布采用暖深炭 `#141312`、浮卡 `#1E1C1A`、次级胶囊 `#2A2724`、主文字暖米白 `#F2EFEA`、主操作胶囊反转为暖白 `#F2EFEA` + 深炭字；顶部保留极淡暗色粉彩晕染（如暗鼠尾草 `#1A241A → #141312`）。
   - 贴纸在暗夜背景下保留极柔光晕/微调投影，避免生硬发光。
   - 在 `ProfileSettingsScreen` 的「偏好与本机能力」新增可切换项 **「外观主题（跟随系统 / 浅色 / 深色）」** 与 **「底部 + 默认打开（上次使用 / 输入台 / 相机）」**，让设置页真正有用。
2. **每日目标页增加“轻参考估算器”（纯前端，不改 Profile 表结构）**：
   - 在 `showDailyGoalsEditorSheet` 顶部提供折叠入口「帮我算参考热量」：预填档案中已有的性别、身高、最新体重，只需临时选年龄与活动强度（久坐/轻度/中度/高强度）与目标倾向（减脂/维持/增肌），按 Mifflin-St Jeor 公式给出建议热量与宏量配比，一键填入输入框供用户再微调。

#### 4. 验收标准
- [x] 浅色/深色/跟随系统三态切换即时生效且重启持久化，全 App 无白底白字或硬编码浅色色块溢出。
- [x] 目标参考计算器给出合理 TDEE 与宏量建议，不破坏原有 `PUT /api/v1/goals` 契约。

---

### Step 12 · 工程架构治理：消除 4-Tab 全量重绘与拆解上帝 Controller

#### 1. 问题根因
- `BodyTraceController` 含 11 个 `part` 文件膨胀至 **6,256 行**、单状态对象 `BodyTraceState` 承载 **39 个字段**。
- [app_shell.dart](../lib/features/shell/app_shell.dart#L214) 使用 `IndexedStack` 保活 4 个一级页面，而 `JournalScreen`、`SupplementsScreen`、`BodyScreen`、`ProfileScreen` 均直接整对象 `ref.watch(bodyTraceControllerProvider)`（未用 `.select`），任意微小状态抖动都会触发后台 4 个千行大页全量 rebuild。
- 全仓有 9 个超过 1,000 行的巨型单文件（最高 `app_state.dart` 1,946 行、`quick_capture_screen.dart` 1,797 行）。

#### 2. 分步实施方案（先止血、再分域渐进拆解，严禁推倒重写）
1. **第一阶段（止血，收益立竿见影）**：
   - 为 4 个根 Tab 各自的 `build()` 全面改用细粒度 `ref.watch(bodyTraceControllerProvider.select(...))`（仅订阅本 Tab 渲染所需的字段元组），并用 Widget 测试验证“更新补剂打卡状态时 `BodyScreen` 与 `ProfileScreen` 零重建”。
2. **第二阶段（拆解巨型 UI 文件）**：
   - 将超过 1,000 行的 8 个页面按职责拆成 `*_screen.dart`（页面编排，目标 ≤ 400 行）+ `widgets/`（卡片/头部/行项子组件）+ `sheets/`（独立弹层表单）。
3. **第三阶段（按业务域拆解状态控制器）**：
   - 保持 `AuthSessionNotifier`（会话/Token/Epoch/BaseUrl/全局 `today` 与 `selectedDate`）作为轻量底座；
   - 按依赖从外向内逐个拆出独立 Riverpod `Notifier`：
     1. `AiNutritionNotifier`（最独立，优先拆）
     2. `WorkoutNotifier`（已大量使用独立 `FutureProvider`，顺势独立）
     3. `MeasurementNotifier`
     4. `SupplementNotifier`
     5. `FoodLibraryNotifier` & `JournalNotifier`
   - 每拆一个域立刻跑全量测试，确保多账号切换（`sessionEpoch` 监听）与 `clearAllRecords` 联动清理零遗漏。

#### 4. 验收标准
- [x] 4 个根 Tab 之间单域状态变更不触发其他 3 个 Tab 重建（由 `test/step12_architecture_and_rebuild_test.dart` 自动化 rebuild count 测试与 `sessionLifecycleProvider` 生命周期测试保护）。
- [x] `lib/core/state/` 全部 26 个文件均 `<= 526` 行（无超过 600 行的上帝类），10 个历史超千行巨型 UI 文件全部按 `*_screen.dart` + `widgets/` + `sheets/` 拆解至 `<= 600` 行且补齐中文文档与逻辑注释。
- [x] `flutter analyze` 0 issues、全量 `flutter test` 100% 通过。

---

## 全局执行与提交规范（每步通用门禁）

每完成上述任一 Step，必须通过以下 5 项检查后再进入下一步：

1. **静态分析门禁**：`flutter analyze` 必须为 **0 issues**。
2. **自动化测试门禁**：原有全部测试 100% 通过，且每个 Step 均需补齐对应的单元测试或 Widget 测试。
3. **视觉红线核查**：新增或修改的所有卡片、表单、弹窗、Toast 必须符合 [docs/design.md](design.md) 五条铁律，不引入 `1px` 灰边框、不硬编码散落色值（统一走 `BodyTraceTokens`）、不回退原生 `AlertDialog` / `TextFormField` 浮动标签。
4. **前后端契约同步**：涉及 `D:\code\bodytrace` 改动的步骤（Step 02、Step 07、可选 Step 05），须先更新后端接口文档、运行 `npm run docs:api` 并通过后端测试后再接入移动端。
5. **原子化提交**：严格遵循 **1 Step = 1–2 个独立清晰提交**，避免把无关重构与业务功能混在一个巨型提交里，便于回溯与真机回归。
