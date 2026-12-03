# 阶段 2 · 切片 A 开发文档与验收标准：食物库、官方参考库与 14 天历史餐次一键复用

> **适用仓库**：`D:\code\bodytrace_flutter`（对应后端契约：`d:\code\bodytrace\docs\BodyTrace_API_Reference.md`）  
> **视觉基线**：[docs/design.md](design.md)（极简写实贴纸手账风 · v2）  
> **前置基线**：阶段 1 已完成（提交 `b3e4a05`，含登录、会话隔离、饮食日记、身体变化、每日补剂、目标与资料）  
> **后端改动**：**0 改动**，全部复用已上线 `/api/v1` 接口

---

## 1. 目标与边界

### 1.1 本切片要解决的核心问题
阶段 1 中，记餐入口只支持手动填写食物名称与每 100g 营养值（一次性快照），真实日常记餐效率仍明显低于 Web 端。切片 A 打通**高频记餐的三条主干路径**：

1. **个人食物库（查库秒记 + 完整管理）**：最近吃过（Top 12）、收藏、全部搜索、按常用份量一键记餐，以及食物的新建、编辑、收藏切换与删除。
2. **官方参考库（《中国食物成分表》1677 种）**：防抖搜索、预览每 100g 营养与可食部、按与 Web 端一致的去重规则转存个人库并直接记餐。
3. **近 14 天历史餐次一键复用**：在「今日食光」空餐次处提供“一键复用最近同餐次”快捷入口，并在记餐面板提供完整的 `同餐次 / 全部餐次` 筛选列表与幂等安全重试机制。

### 1.2 明确不纳入本切片（Non-Goals）
- 真实相机拍餐照、压缩上传 `/api/v1/meal-photos` 与端侧自动抠图白边贴纸（归属 **切片 B**）。
- DeepSeek 本机 BYOK AI 营养估算对话与草稿（归属 **切片 C**）。
- 补剂库增删改、30 天饮食趋势图、力量训练 `/workouts`（归属 **切片 D**）。
- 任何后端接口新增或字段变更。

---

## 2. 信息架构与交互设计（对齐 v2 贴纸手账风）

严格遵循 [docs/design.md](design.md) 的五条视觉铁律：**零 `1px` 灰边框、顶部粉彩晕染、纯白大圆角浮卡 + 发丝线分隔、无框空气感数字排版、哑光炭黑 `#1E1D1B` 胶囊压住粉彩**。底部保持 4 + 1 悬浮胶囊 Dock，**不新增底部 Tab**。

### 2.1 入口分布

| 入口位置 | 页面 / 形态 | 职责 |
| --- | --- | --- |
| `01 · 今日口袋`（`JournalScreen`） | 餐次区顶部「复用历史」轻量胶囊 + 空餐次快捷复用条 | 1 次点击即可复用近 14 天最近一次同餐次（如「复用昨天早餐」），或打开指定餐次的复用列表 |
| 底部中央 `+`（`QuickCaptureScreen`） | 顶部 `相机 \| 输入` 切换保留；「输入」模式内置 3 段胶囊：`查库记餐 \| 复用历史 \| 手动快照` | 拇指单手完成选餐次 → 查个人库/参考库/历史餐次 → 选克数一键入账 |
| `08 · 档案与设置` & `查库记餐` 右上角「管理」 | 独立二级页 **`我的食物库`（`FoodLibraryScreen`）** | 浏览、搜索、收藏星标、新建、编辑与删除个人食物库条目 |

### 2.2 核心交互流程

#### 流程 A：查库记餐（个人库 + 官方参考库）
1. 顶部选择目标餐次（`早餐 / 午餐 / 晚餐 / 加餐`，默认跟随当前时段或点击餐次入口传入）。
2. **统一搜索框**（无边框 `surface/pill` 圆角输入条，带清空按钮）：
   - 本地即时过滤个人食物库（不区分大小写，匹配名称与品牌）；
   - 输入非空时同时触发官方参考库搜索（**300ms 防抖**，清空即终止并清空结果）。
3. **无搜索词时的个人食物胶囊区**：
   - 分段胶囊：`最近 (N) | 收藏 (N) | 全部 (N)`（样式沿用 `SegmentedPill`）。
   - `最近` 来自 `GET /api/v1/foods/recents`（最多 12 种，按最近录入时间倒序）；
   - `收藏` 来自个人食物库 `isFavorite == true`；
   - `全部` 展示个人食物库完整列表（服务端已按收藏优先、名称升序）。
4. **选食物与克数确认**：
   - 点选任意个人食物 → 弹出轻量克数确认底栏/Sheet（默认带入 `food.servingGrams ?? 100`，提供 `50g / 100g / 150g / 200g` + 若有 `servingGrams` 则显示「1 份 (Xg)」快捷芯片 + 自定义输入，实时预览折算后的 `kcal / 蛋白 / 碳水 / 脂肪`），点击炭黑胶囊「贴进[餐次]」写入 `POST /api/v1/meals`（形态 1：`foodId`）。
5. **官方参考库结果区**（仅在有搜索词时出现）：
   - 标题行右侧提供快捷份量选择器（`50g / 100g / 150g / 200g`，默认 `100g`）。
   - 每条卡片展示：食物名、`[foodCode]`、分类、每 100g 热量/三大营养素（`null` 显示 `-`，热量为 `null` 显示「无能量数据」）、可食部比例（若有）及右侧「+ 100g 入账」轻量按钮。
   - 点击后执行**去重转存 + 记餐**（规则见 §3.3）。
6. **未搜到兜底**：列表底部提供「新建自定义食物」轻量入口，创建完成后可直接选择「存入食物库」或「存入并立即记餐」。

#### 流程 B：近 14 天历史餐次一键复用
1. **今日口袋空餐次快捷条**：
   - 当选中日期的某个餐次为空、且近 14 天（不含目标日当天）存在同餐次历史记录时，展示一条轻量纯白卡片，如：`复用昨天早餐` + 摘要 `鲜肉生煎包 120g · 牛奶 250g` + 总热量 `460 kcal` + 右侧炭黑小胶囊「复用」。
   - 标题文案严格复用 Web 规则（`formatQuickReuseTitle`）：相对真实 `today` 依次显示 `复用今天/昨天/前天[餐次]`，更早显示 `复用 M月D日 [餐次]`。
2. **复用历史餐次面板**（在 `QuickCaptureScreen` 的「复用历史」Tab，或从 `JournalScreen` 餐次标题点击「复用」直接打开对应目标餐次）：
   - 顶部目标餐次选择（`早餐 / 午餐 / 晚餐 / 加餐`）+ 筛选胶囊：`同餐次 | 全部餐次`。
   - 列表每张纯白卡片展示：相对日期 + 餐次微标、总热量 `kcal` 与条目数、最多前 3 项菜名与克数（超出显示 `等 N 项`）、右侧「复用」按钮。
   - 若正在进行复用或等待刷新，禁用其他复用按钮防并发连点。
   - **不确定结果恢复横幅（`UncertainCopyBanner`）**：超时或 5xx 时停留在当前视图并展示柔和提示卡，提供 **「刷新核对」** 与 **「用原编号重试」** 两个按钮，直到核对或重试成功前禁止用新编号发起其他复用。

#### 流程 C：我的食物库管理（`FoodLibraryScreen`）
1. 顶部 `wash-green` 氛围渐层 + 返回按钮 + 标题「我的食物库」+ 右上角炭黑胶囊 `+ 新建`。
2. 搜索栏 + `全部 / 仅收藏` 筛选胶囊。
3. 单张 24pt 纯白卡片内用 `#F1EFEA` 发丝线分隔列表项：展示名称、品牌（如有）、每 100g 热量与三大营养素、默认份量（如有）、右侧实心/空心星标按钮（即时切换 `PATCH /api/v1/foods/:id { isFavorite }`）。
4. 点条目进入编辑底部表单，支持修改字段或删除（柔和陶土红 `#C85A4E`「删除食物」+ 二次确认弹窗，明确告知：**已记录的历史饮食保留写入时的营养快照，不受删除影响**）。

---

## 3. 接口契约、模型扩展与业务规则

### 3.1 需对接的 `/api/v1` 接口清单

| 接口 | 用途 | 仓库层现状 | 本切片任务 |
| --- | --- | --- | --- |
| `GET /api/v1/foods?q=&favorite=` | 获取/搜索个人食物库 | 已有 `searchFoods` | 接入 Controller 缓存与 UI |
| `GET /api/v1/foods/recents` | 最近吃过的食物（最多 12） | 已有 `getRecentFoods` | 接入 Controller 缓存与 UI |
| `GET /api/v1/foods/reference?q=` | 搜索《中国食物成分表》最多 20 条 | 已有 `searchReferenceFoods` | 补齐 `edible` 等字段解析，接入 300ms 防抖 |
| `POST /api/v1/foods` | 新增个人食物 | **待补充** | 在 `BodyTraceRepository` 新增 `createFood` |
| `PATCH /api/v1/foods/:id` | 编辑食物 / 切换 `isFavorite` | **待补充** | 在 `BodyTraceRepository` 新增 `updateFood` |
| `DELETE /api/v1/foods/:id` | 删除个人食物 | **待补充** | 在 `BodyTraceRepository` 新增 `deleteFood` |
| `POST /api/v1/meals`（形态 1） | 按 `foodId + grams` 记餐 | 已有 `createMealFromFood` | 在 Controller 封装 `logMealFromFood` 并联动刷新 |
| `GET /api/v1/meals/recent?date=&days=14` | 查询近 14 天可复用历史餐次 | 已有 `getRecentMeals` | 扩展解析完整 `items` 明细，接入 Controller |
| `POST /api/v1/meals/copy` | 原子整餐复制（UUID `requestId` 幂等） | 已有 `copyMeal` | 接入 Controller 幂等重试状态机 |

### 3.2 模型补充（`lib/core/models/meal_models.dart`）
1. **`ReferenceFoodItem`**：补充解析可空字段 `englishName`（`String?`）、`dietaryFiber`（`double?`）、`edible`（`int?`），与 `/api/v1/foods/reference` 响应完全对齐。
2. **`RecentMealItem` 与 `RecentMealSummary`**：
   - 将原先仅保存 `itemNames: List<String>` 升级为保存完整 `items: List<RecentMealItem>`（含 `id / foodId / name / grams / calories / protein / carbs / fat`），并保留便捷只读 getter `itemNames` 兼容旧调用。
3. **`FoodCreatePayload` 与 `FoodPatchPayload`**：
   - `FoodCreatePayload.toJson()`：`name`（trim 后 1–100 字）、`brand`（空串转 `null`，≤50 字）、`calories`（`0–2000`）、`protein / carbs / fat`（`0–200`，默认 `0`）、`servingGrams`（可空，`1–5000`）。
   - `FoodPatchPayload.toJson()`：**仅序列化本次显式修改的字段**（例如仅切换收藏时只发 `{"isFavorite": true}`，严禁把未修改的 `protein/carbs/fat` 覆盖为 `0`）。

### 3.3 关键业务规则（必须与 Web 端 100% 对齐）

1. **官方参考库转存去重规则（对齐 `src/lib/reference-food-client.ts`）**：
   - 转存到个人食物库的映射值固定为：
     - `name`: `ref.name`
     - `brand`: `'中国食物成分表 · ${ref.foodCode}'`
     - `calories`: `ref.calories ?? 0`
     - `protein`: `ref.protein ?? 0`
     - `carbs`: `ref.carbs ?? 0`
     - `fat`: `ref.fat ?? 0`
     - `servingGrams`: `100`
   - 判重条件（`findReferenceCopy`）：同时匹配 `name`、`brand`、`calories`、`protein`、`carbs`、`fat`（数值允许浮点误差 `1e-6`）。
   - 在线记餐时先按名称查询 `GET /api/v1/foods?q=<ref.name>`，使用服务端最新的匹配副本。没有匹配项时才调 `POST /api/v1/foods` 新建。Demo 模式使用本地食物库匹配。
2. **历史餐次筛选与排序规则（对齐 `src/lib/meal-reuse.ts`）**：
   - 始终排除目标 `(targetDate, targetMealType)` 自身（禁止自复制，服务端亦返回 400）。
   - `same`（同餐次）：仅保留 `meal.mealType == targetMealType && meal.date < targetDate`。
   - `all`（全部餐次）：保留窗口内除自身外的所有餐次（**包含同一天的其他餐次**，例如将今天午餐复用到今天晚餐）。
   - 排序：按 `date` 倒序，同日按 `breakfast → lunch → dinner → snack`。
   - 复制只复制食物条目与营养基准快照，**不复制餐次照片**；源记录对应的个人食物已被删（`foodId == null`）或属于一次性快照时仍正常复用。
3. **日期与营养边界**：
   - 选中日期为未来日期（`BizDate.isFuture(selectedDate, referenceToday: today)`）时，禁止记餐与复用历史餐次，界面给出明确提示；但个人食物库的新建/编辑/收藏/删除仍可用。
   - 记餐克数范围为 `1–5000`（支持小数），客户端校验提示清晰，同时不替代服务端校验。
   - 饮食记录写入后保存营养快照；在「我的食物库」修改或删除某食物后，不得回写或修改历史 `MealEntry` 列表中的既有快照。

---

## 4. 状态管理、并发与幂等架构

延续阶段 1 `BodyTraceController` 已验证的 `_sessionEpoch` / `_dateEpoch` 隔离架构，新增以下状态与保护机制：

### 4.1 `BodyTraceState` 扩展字段

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `foods` | `List<FoodItem>` | 当前用户的个人食物库（收藏优先 + 名称升序） |
| `recentFoods` | `List<FoodItem>` | 最近吃过的食物（最多 12 种） |
| `foodsLoaded` | `bool` | 区分「尚未加载」与「个人库确实为空」 |
| `recentMeals` | `List<RecentMealSummary>` | 相对 `selectedDate` 近 14 天可复用历史餐次 |
| `recentMealsDate` | `String?` | 标记 `recentMeals` 对应的基准业务日期，防切日串显 |
| `foodWriteBusy` | `bool` | 食物库/记餐写操作进行中防重入 |
| `mealCopyBusy` | `bool` | 历史餐次复用进行中防重入 |
| `uncertainMealCopy` | `UncertainMealCopy?` | 超时/5xx 待核对复用记录：`{ requestId, targetDate, targetMealType, source, message }` |

### 4.2 并发与异常状态机

1. **会话隔离（`_sessionEpoch`）**：
   - 登出、401 踢出、切换账号、切换服务端地址调用 `_resetSession()` 时，**强制清空** `foods`、`recentFoods`、`recentMeals`、`uncertainMealCopy` 与进行中的搜索序号，确保绝不跨账号残留。
2. **日期隔离（`_dateEpoch`）**：
   - 切换 `selectedDate` 时同步拉取该日期的 `summary`、`supplements` 与 `recentMeals(date: ymd, days: 14)`；若旧日期请求晚于新日期返回，因 `_currentDay(session, day) == false` 直接丢弃。
   - 切换 `selectedDate` 时若存在其他日期的 `uncertainMealCopy`，按目标日隔离展示或提示先切回原日期核对，避免误把 A 日的 `requestId` 重试到 B 日触发 409。
3. **复用历史餐次幂等重试状态机（`copyMeal`）**：
   - 每次用户主动点击复用，生成新的 UUID `requestId`。
   - 请求返回 `201` 或 `200` 且 `entries` 非空 → 清除 `uncertainMealCopy`，刷新当日 `summary` 与 `recentFoods` / `recentMeals`。
   - 请求返回 **明确 `4xx`**（`400 / 404 / 409`）→ 展示服务端 `error` 文案；若为 `404`（源餐已被删）或 `409`（编号冲突/已删），清除 `uncertainMealCopy` 并主动刷新 `summary` 与 `recentMeals`。
   - 请求发生 **超时 / 断网 / `5xx`** → **绝不静默重试或换新编号**；保存 `UncertainMealCopy`（携带原 `requestId` 与源/目标槽位），由用户选择：
     - 「刷新核对」：重新拉取当日 `summary`，由用户确认餐卡是否已入账（若已入账可手动关闭提示）；
     - 「用原编号重试」：用**同一个 `requestId` 和相同载荷**重发 `POST /api/v1/meals/copy`（若服务端首次已落库，服务端幂等返回 `200 { entries }`，不重复创建）。
4. **参考库“转存 + 记餐”两步写保护**：
   - 第 1 步 `createFood` 成功后，立即将新 `FoodItem` 合并进 `state.foods`。
   - 若第 2 步 `createMealFromFood` 被服务端明确拒绝（如 HTTP 400），保留已转存的食物，提示记餐失败原因，供用户修正后重试。
   - 若记餐请求超时、断网或收到 5xx，服务端可能已保存餐食。提示「记餐结果待确认」，引导用户回到日记核对目标日期和餐次，核对期间只读取记录。
5. **清空历史记录（`DELETE /api/v1/records`）联动**：
   - 清空成功后，保留 `state.foods`（后端不删个人食物库），但必须将 `recentFoods`、`recentMeals`、`uncertainMealCopy` 清空并刷新。
6. **Demo 模式全流程支持**：
   - 在 `_DemoFixtures` 预置 8~10 种常见个人食物（含收藏与默认份量）、4~6 条模拟官方参考库结果、以及近 14 天可复用历史餐次，确保未连线上环境时所有 UI、交互和 Widget 测试均可离线跑通。

---

## 5. 代码落点与建议实施顺序（4 个原子提交）

| 顺序 | 模块与文件 | 变更内容 |
| --- | --- | --- |
| **Step 1** | `lib/core/models/meal_models.dart`<br>`lib/core/domain/meal_reuse_helper.dart`（新增）<br>`lib/core/domain/reference_food_helper.dart`（新增）<br>`lib/core/repositories/bodytrace_repository.dart`<br>`test/food_and_meal_reuse_domain_test.dart`（新增） | 补齐 DTO（`RecentMealItem`、`edible`、`FoodCreatePayload`、`FoodPatchPayload`）；实现纯函数筛选/相对日期文案/摘要/参考库去重；补齐 `createFood` / `updateFood` / `deleteFood`；覆盖纯规则单元测试 |
| **Step 2** | `lib/core/state/app_state.dart`<br>`test/food_and_meal_reuse_state_test.dart`（新增） | 在 `BodyTraceController` 接入食物库加载与 CRUD、参考库去重转存记餐、近 14 天餐次加载与 `copyMeal` 幂等重试状态机、Demo 模式夹具、会话/日期/清空联动；编写带 Mock Dio/Repo 的状态回归测试 |
| **Step 3** | `lib/features/foods/food_library_screen.dart`（新增）<br>`lib/features/capture/quick_capture_screen.dart`<br>`lib/features/journal/journal_screen.dart`<br>`lib/features/profile/profile_screen.dart` | 落地「我的食物库」管理页；升级 `QuickCaptureScreen` 输入模式为 `查库记餐 \| 复用历史 \| 手动快照`；在 `JournalScreen` 接入空餐次快捷复用条与餐次复用入口；在 `ProfileScreen` 接入食物库管理入口 |
| **Step 4** | `test/widget_test.dart`<br>`test/food_and_meal_reuse_widget_test.dart`（新增）<br>`README.md` | 覆盖关键 UI 流程与 390×844 无溢出测试；在 `PYB110` Android 真机联调 `https://www.aigcwe.com` 并逐项过验收表 |

---

## 6. 验收标准（Acceptance Criteria）

> 全部条目须同时满足方可认定切片 A 验收通过。标记 **[真机]** 的条目须在连接 `https://www.aigcwe.com` 的 Android 真机（`PYB110`）上实测确认。

### A. 个人食物库功能验收

- **AC-01 列表加载与分组**：登录后进入「查库记餐」，可看到真实个人食物库（`全部`）、`收藏` 与 `最近`（最多 12 种、按最近录入时间倒序）；收藏食物在 `全部` 列表中置顶。**[真机]**
- **AC-02 个人食物一键记餐**：点击任意个人食物，克数默认带入 `servingGrams`（无 `servingGrams` 时默认 `100g`），可点快捷芯片或输入小数克数（如 `125.5g`），实时预览折算营养；确认后写入 `POST /api/v1/meals`（带 `foodId`），返回「今日口袋」立即看到新增餐食与更新后的热量/三大营养素合计。**[真机]**
- **AC-03 新建自定义食物**：在「我的食物库」或「查库记餐」底部新建食物（填写名称、可选品牌、每 100g 热量/蛋白/碳水/脂肪、可选默认份量），边界校验拦截空名、热量 `>2000` 或 `<0`、营养素 `>200`、份量 `<1` 或 `>5000`；保存成功后立即可用于记餐。**[真机]**
- **AC-04 收藏切换（局部 PATCH）**：点击食物星标切换收藏态，发出 `PATCH /api/v1/foods/:id` 且请求体**仅包含 `{"isFavorite": ...}`**，不覆盖其他营养字段；收藏分组数量与列表即时同步。**[真机]**
- **AC-05 编辑与删除保护历史快照**：编辑某食物名称/热量或删除该食物后，个人库更新成功；回到「今日口袋」或历史日期查看此前使用该食物记录的餐食，名称与营养数值**保持写入时快照不变**，且仍可打开详情修改克数或删除。**[真机]**

### B. 官方参考库（《中国食物成分表》）验收

- **AC-06 防抖搜索与空词处理**：输入关键词（如「鸡蛋」）约 300ms 后请求 `GET /api/v1/foods/reference?q=鸡蛋` 并展示条目（名称、`[foodCode]`、每 100g 营养、`null` 显示 `-`、可食部比例）；连续快速输入只展示最后一次搜索词对应的结果；清空输入框立即清空结果且不发请求。**[真机]**
- **AC-07 转存去重与跨端复用**：
  - 首次对某官方参考条目点击 `+ 100g 入账`：自动创建个人食物（`brand = "中国食物成分表 · <foodCode>"`、`servingGrams = 100`）并记入所选餐次，提示「已转存至食物库并记入…」。
  - 再次对同一官方条目记餐（或该条目此前已在 Web 端转存过且营养未改）：**复用已有个人食物 `foodId`，不产生重复食物条目**。**[真机]**
- **AC-08 两步写结果核对**。参考库转存成功后，新食物在个人库立即可见。记餐返回 HTTP 400 时显示明确的失败原因。模拟服务端已保存但响应丢失、或记餐返回 5xx 时，界面提示结果待确认，引导用户回到日记核对目标日期和餐次。核对后已入账的餐食只有一条。

### C. 14 天历史餐次一键复用验收

- **AC-09 空餐次快捷复用入口**：当某日某餐次为空且近 14 天（早于目标日）存在同餐次记录时，「今日口袋」对应位置展示「复用昨天[餐次] / 复用 M月D日 [餐次]」快捷卡片（含菜名克数摘要与总热量）；点击后单次原子复制成功，餐卡与总热量立即刷新。**[真机]**
- **AC-10 筛选规则与自复制防护**：打开「复用历史」面板：
  - `同餐次` 仅列出早于 `selectedDate` 的同餐次记录；
  - `全部餐次` 列出近 14 天除 `(selectedDate, targetMealType)` 自身外的全部餐次（验证今天午餐可复用到今天晚餐，且列表永不出现当前目标餐次自身）。**[真机]**
- **AC-11 快照保真与不复制照片**：复用包含「已删除食物」或「一次性手动快照」的历史餐次能正常复制并保留原名称与营养基准；源餐次有照片时，目标餐次**不复制照片**。**[真机]**
- **AC-12 相对日期文案准确**：相对真实 `today` 显示 `今天 / 昨天 / 前天`，3 天前及更早显示 `M月D日 · 周X`（快捷入口显示 `M月D日`），跨月/跨年日期计算在 `Asia/Shanghai` 下准确无误。

### D. 幂等、异常与数据安全验收

- **AC-13 复用超时 / 5xx 幂等安全重试**：模拟 `POST /api/v1/meals/copy` 超时或 502/503，界面停留在待核对态并展示「刷新核对」与「用原编号重试」；点击「用原编号重试」时携带**与首次完全相同的 `requestId`**（日志可核验）；服务端首次已落库时返回 `200` 且目标餐次条目**不翻倍**。
- **AC-14 复用 404 / 409 陈旧状态恢复**：当源历史餐次已在另一设备删除（返回 `404`）或该 `requestId` 冲突/已删（返回 `409`）时，清除待重试横幅、展示可读错误提示，并自动刷新当日餐卡与历史餐次列表。
- **AC-15 防重复点击**：任何创建食物、记餐、切换收藏、删除食物、复用餐次操作在请求未结束前均有加载态并禁用重复触发，不会因连点发出多条重复写请求。
- **AC-16 未来日期守卫**：当处于未来日期视图时，禁止通过个人库、参考库、历史复用或手动快照记餐；个人食物库本身仍可正常浏览与管理。
- **AC-17 会话与日期切换隔离**：
  - 退出登录 / 切换账号 / 收到 401 后，个人食物库、最近常吃、历史餐次及待重试复用状态全部清空，不泄露给下一账号；
  - 慢网下快速从今天切到昨天时，先发出但后返回的旧日期 `recentMeals` 响应不会覆盖当前日期数据。
- **AC-18 清空历史记录联动**：执行 `DELETE /api/v1/records` 后，`recentFoods`、`recentMeals` 与待重试复用状态清空，个人食物库 `foods` 列表完整保留。**[真机]**

### E. 视觉体验与工程质量验收

- **AC-19 极简贴纸手账风一致性**：新增「我的食物库」「查库记餐」「复用历史」界面全部使用 `BodyTraceTokens`，无 `1px` 硬灰边框、无代码风等宽字体堆砌、卡片圆角与阴影柔和、炭黑胶囊克制统一。
- **AC-20 响应式与键盘安全**：在 `390×844` 逻辑屏与 `PYB110` 真机上，所有列表、胶囊行、克数输入底栏和食物表单均无 `RenderFlex overflow`；软键盘弹出时提交按钮可见可点，状态栏与底部安全区不遮挡内容。**[真机]**
- **AC-21 Demo 演示模式完整可用**：点击「先用贴纸演示数据逛逛」后，个人食物库增删改收藏、模拟参考库搜索转存、历史餐次一键复用均可离线交互验证。
- **AC-22 静态检查与自动化测试门禁**：
  - `flutter analyze`：**0 errors / 0 warnings / 0 infos**；
  - `flutter test`：原有 5 套回归测试 + 新增的领域规则测试、Controller 状态/幂等测试与 Widget 流程测试 **100% 通过**；
  - 单元测试须使用独立手算预期值覆盖边界与失败路径，禁止复制实现代码自证正确。
