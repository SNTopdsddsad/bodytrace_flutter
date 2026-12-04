# 阶段 2 · 切片 D1 开发计划与验收标准：补剂库管理与 30 天饮食趋势

> **适用仓库**：`D:\code\bodytrace_flutter`（后端契约：`d:\code\bodytrace\docs\BodyTrace_API_Reference.md`、`src/lib/supplements.ts`、`src/services/supplements.ts`、`src/services/trends.ts`）  
> **视觉基线**：[docs/design.md](design.md)（极简写实贴纸手账风 · v2）  
> **前置基线**：切片 A（`ed4e206`）、切片 B（`060b6f5`）与切片 C（139 项测试全绿）均已完成  
> **后端改动**：**0 改动**，100% 消费已上线 `/api/v1/supplements` 与 `/api/v1/trends`

---

## 1. 目标与范围边界

### 1.1 本切片要补齐的两大闭环能力
完成本切片后，BodyTrace 移动端的**日常饮食 + 补剂 + 身体变化 + 目标资料**将彻底脱离网页端独立闭环：

1. **个人补剂库全生命周期管理与习惯升级**：
   - 补齐补剂的新建（支持 8 个冷启动模板 + UUID `requestId` 幂等重试）、编辑（含多时段不同份数、按星期频率、常规/按需切换）、一键暂停/恢复与删除（保护历史服用快照）；
   - 补齐「按需常备（`asNeeded`）」补剂的一键快点打卡；
   - 将「习惯月历」升级为支持 **`14 天 | 30 天`** 切换的按补剂分项规律点阵（直接复用 `GET /api/v1/supplements` 已返回的 `windowIntakes`）。
2. **饮食营养趋势视图（7 / 30 / 90 天）**：
   - 接入 `GET /api/v1/trends?days=30`（支持切换 `7 / 30 / 90` 天），以无边框极简手账风展示每日热量柱状图 + 目标参考虚线 + 蛋白质折线，支持点选/滑动查看单日明细并一键回看当日饮食口袋。

### 1.2 明确不纳入本切片（Non-Goals）
- 力量训练 `/workouts`（归属 **切片 D2**）。
- 跨补剂成分含量叠加计算或医学剂量建议（严格遵循“计量极简，规格为自由短文本”约定）。
- 趋势数据包装成健康评分、自律星级或医学结论。
- 任何新增第三方重型图表依赖（趋势图沿用 `CustomPaint` 轻量自绘，与 `BodyScreen` 视觉风格完全一致）。

---

## 2. 界面与交互设计（对齐 `docs/design.md`）

保持底部 4 + 1 悬浮胶囊 Dock 不变，**不新增底部 Tab**；全部新增视图严格使用 `BodyTraceTokens`（无 `1px` 细灰边框、纯白 24pt 浮卡 + `#F1EFEA` 发丝线、哑光炭黑 `#1E1D1B` 胶囊、空气感无框数字）。

### 2.1 `06 · 每日补剂` 升级（`SupplementsScreen`，`wash-yellow`）

1. **顶部分段升级**（390px 单行居中无溢出）：
   - `SegmentedPill` 升级为 3 项：**`今日打卡 | 补剂库 | 习惯月历`**（查看过去日期时首项仍显示 `M月D日补记`）。
   - 右上角快捷胶囊随分段切换：
     - 在「今日打卡 / 习惯月历」：保持 `+ 临时服用`（纯白浮卡胶囊）；
     - 在「补剂库」：显示炭黑胶囊 `+ 新建补剂`。
2. **「今日打卡」新增「按需常备」区**：
   - 位于常规计划时段卡片下方、临时服用卡片上方；
   - 当个人补剂库中存在 `mode == asNeeded && status == active` 的补剂时，展示纯白卡片「按需常备」，每项显示名称、默认剂量（按 `formatSupplementDose` 排版，如 `1 片 × 500mg`）、当日已服次数与右侧轻量「+ 记一次」按钮（走 `POST /api/v1/supplements/intakes` 幂等打卡，支持点击当日记录撤销）。
3. **新增「补剂库」管理视图**：
   - 当补剂库为空时，在纯白引导卡内直接展示 **8 个冷启动预设模板芯片**（复合维生素、维生素 D3 + K2、深海鱼油、甘氨酸镁、一水肌酸、益生菌、维生素 B 族、维生素 C），轻点即预填打开 `SupplementEditorSheet` 微调保存；
   - 非空时按 **`常规计划`**、**`按需常备`**、**`已暂停`**（若有）分组展示纯白 24pt 卡片，卡内发丝线分隔：
     - 每行展示：名称、剂量与规格（`formatSupplementDose`）、时段摘要（如 `随早餐 · 睡前`）与星期频率（`每天` / `每周一·三·五`）；
     - 右侧操作：轻量「暂停 / 恢复」切换胶囊（即时发 `PATCH /api/v1/supplements/:id { "status": ... }`），点整行进入 `SupplementEditorSheet` 编辑或删除。
4. **新建 / 编辑底部表单（`SupplementEditorSheet`）**：
   - 新建模式下顶部提供可横向滑动的 8 个冷启动模板快捷芯片；
   - 表单字段：
     - 名称（必填 1–80 字）、默认数量（`0.01–100`，最多两位小数）、单位（预设芯片 `粒 / 片 / 勺 / 袋 / 滴 / ml / g` + 自定义 1–16 字）、单份规格（选填 ≤80 字，如 `200mg`）；
     - 服用模式切换：`常规计划 | 按需常备`；
     - 仅 `常规计划` 时展开：
       - **服用时段多选**（7 个时段芯片：`晨起空腹 / 随早餐 / 随午餐 / 随晚餐 / 训练前后 / 睡前 / 随时`），选中后每个时段可独立微调当次份数（默认等于默认数量，支持同一补剂早晚不同份数！）；
       - **星期频率**：`每天`（默认）或自定义勾选 `一 / 二 / 三 / 四 / 五 / 六 / 日`（全选 7 天自动归一为每天）；
     - 备注（选填 ≤200 字）；
   - 编辑模式底部提供柔和陶土红 `#C85A4E`「删除补剂」+ 二次确认弹窗，明示：**删除补剂仅移出个人清单，此前已记录的服用日志保留快照不受影响**。
5. **「习惯月历」升级（14 天 / 30 天分项规律点阵）**：
   - 顶部增加轻量切换胶囊 **`14 天 | 30 天`**；
   - 窗口以面板返回的业务 `today` 截止，从 `windowIntakes` 计算选定的 14 或 30 天。与 Web `buildSupplementHabitMatrix` 一致：有启用的常规项时仅展示常规项；没有常规项时展示窗口内有实际记录的启用按需项。整体汇总与分项使用同一窗口。
     - `full`（满金 `#E5C272`）、`partial`（浅金 42%）、`missed`（浅灰 `#EAE9E6`）、`extra`（鼠尾草轻点 `#689E54`）、`offDay / beforeStart`（极淡空位）；
     - 右侧标注 `完成天数 / 计划天数`（按需补剂标注 `服用 X 天`）。

### 2.2 饮食趋势二级页（`DietTrendsScreen`，`wash-green`）

1. **入口设计**：
   - 在 `01 · 今日口袋`（`JournalScreen`）顶部标题栏（或热量卡右上角）增加轻柔胶囊按钮 **`趋势`**，点击进入 `DietTrendsScreen`。
2. **页面布局**：
   - **顶栏**：返回按钮 + 标题 `营养趋势` + `SegmentedPill` 切换 **`7天 | 30天 | 90天`**（默认 `30天`）；
   - **空气感摘要区**（无框 3 列主数字 + 轻量副行）：
     - 主 3 列：`日均热量 (kcal)`、`日均蛋白质 (g)`、`有记录天数 (X / N 天)`；
     - 副 3 列：`日均碳水 (g)`、`日均脂肪 (g)`、`每日目标 (kcal)`；
     - **口径铁律**：所有日均值**仅在 `hasMealEntries == true` 的已记录天中计算**，绝不把未记录的 0 掺进分母拉低均值；0 条记录时主数字展示 `--` 并呈现温馨空态。
   - **主趋势图表卡（纯白 24pt `AiryCard` + 自绘 `CustomPaint`）**：
     - 上方互动选中条：默认显示最新有记录日（或手选任意一天）的 `M月D日 · 热量 · 蛋白 · 碳水 · 脂肪`；若选中日 `hasMealEntries == false`，清晰展示 `当天暂无饮食记录`；附轻量「查看当日」按钮（一键切换 `selectedDate` 并返回 `JournalScreen` 核对当天餐卡）；
     - 图表区（支持点击与横向拖拽选日 + `HapticFeedback.selectionClick()`）：
       - 柱状系列：每日总热量（未超目标 `#689E54` 鼠尾草绿，超目标 `#D97E5C` 暖桃色，无记录日显示极淡 `#F1EFEA` 矮圆点）；
       - 水平虚线：每日热量目标参考线（`goalCalories`），标注具体数值；
       - `热量+蛋白` 使用独立标尺（kcal / g），`仅热量` 显示柱和目标线，`宏量对比` 在统一克数标尺上显示蛋白质、碳水和脂肪三条线。所有折线在未记录日断开。
       - 横轴日期刻度自动稀疏标注（7 天标首/中/尾或隔日，30/90 天标首/1/3/2/3/尾，避免文字拥挤重叠）。
   - **底部 `TipsCard`**：固定中性客观说明——「均值仅统计有饮食记录的日期；未记录日期显示为 0 仅表示暂无已记录摄入，不代表当天未进食，也不作健康评分或医学结论。」

---

## 3. 接口契约、模型扩展与业务规则

### 3.1 需新增对接的 `/api/v1` 接口

| 接口 | 用途 | 仓库层现状 | 本切片任务 |
| --- | --- | --- | --- |
| `POST /api/v1/supplements` | 新建补剂（支持 UUID `requestId` 幂等） | **待补充** | 新增 `createSupplement`（严格 `.strict()` 字段集） |
| `PATCH /api/v1/supplements/:id` | 编辑补剂或切换 `active / paused` | **待补充** | 新增 `updateSupplement`（仅提交改动字段且非空） |
| `DELETE /api/v1/supplements/:id` | 删除补剂（保留历史服用快照） | **待补充** | 新增 `deleteSupplement` |
| `GET /api/v1/trends?days=30` | 查询近 7 / 30 / 90 天每日饮食合计与目标 | **待补充** | 新增 `getTrends({int days = 30})` |

### 3.2 模型与纯领域逻辑

1. **补剂模型扩展（`lib/core/models/supplement_models.dart` & `lib/core/domain/supplement_helper.dart`）**：
   - `SupplementCreatePayload`：严格输出 `{ requestId?, name, defaultQuantity, unit, spec, mode, status, schedule, weekdays, note }`（**绝不附带多余键**，服务端启用 `.strict()`）：
     - `defaultQuantity` / `schedule[].quantity` 先校验有限数、`0.01 <= q <= 100` 和最多两位小数，合法数值才可归一化；`1.234` 提示修改。
     - `schedule` 按固定 7 时段顺序去重排序；`mode == asNeeded` 强制输出 `schedule: []`、`weekdays: null`；
     - `weekdays` 去重升序，空数组或满 7 天归一为 `null`；
     - `spec` / `note` 去首尾空白后为空时序列化为 `null`。
   - `SupplementPatchPayload`：仅序列化本次改动字段；若 `mode` 变更为 `asNeeded`，同时显式提交 `schedule: []`、`weekdays: null`；至少包含 1 个字段否则拒绝发送。
   - `formatSupplementDose(quantity, unit, spec)` & `formatWeekdaysLabel(weekdays)` & `buildHabitMatrix(supplements, windowIntakes, today, days)`：与 Web `src/lib/supplements.ts` 算法 100% 对齐。
   - `supplementTemplates`：内置 Web 同款 8 个冷启动模板与 7 个预设单位 `['粒', '片', '勺', '袋', '滴', 'ml', 'g']`。
2. **饮食趋势模型与统计纯函数（`lib/core/models/trend_models.dart`）**：
   - `TrendPoint`：`date`、`calories`、`protein`、`carbs`、`fat`、`hasMealEntries`、`goalCalories`；
   - `DietTrendsResponse`：`days`、`trends`；
   - `DietTrendsSummary`（纯函数统计）：
     - `recordedDays = trends.where((d) => d.hasMealEntries).toList()`（**必须用 `hasMealEntries`，保证零热量食物记录日也计入有记录天数！**）；
     - `avgCalories` / `avgProtein` / `avgCarbs` / `avgFat`（无记录时为 `null` 展示 `--`，避免显示误导性 `0`）；
     - `withinGoalDays`（有记录且 `calories <= goalCalories` 的天数，仅作客观计数，不包装成评分）。

### 3.3 并发、幂等与缓存隔离

1. **新建补剂幂等重试（`createSupplement`）**：
   - 首次提交有效表单时分配 UUID `requestId`，由当前账号的控制器保存原请求；
   - 仅当提交发生 **超时 / 断网 / 5xx** 时保留该 `requestId` 供用户原地重试（重放相同载荷服务端返回 `200 { supplement }`，绝不重复新建）；
   - 首次结果未知时，保留原 UUID 和原始载荷。用户修改后再次保存，先按原样重放取得同一补剂，再用 `PATCH` 提交修改。关闭表单后重开仍可恢复本次会话内的待确认操作。
   - 编辑已有补剂或建库后的局部编辑丢失回包时，再次保存会按服务端当前值核对本次改动过的字段。即使用户把剂量改回原值，也应保存最终选择，并保留其他设备对无关字段的修改。
   - 收到明确 `409` 时提示具体原因并刷新补剂面板。
2. **补剂管理写锁与面板联动**：
   - 补剂库管理和打卡共用 `supplementWriteBusy` 写锁。清空历史与正在进行的补剂写入互斥。
   - `create / update / deleteSupplement` 成功后，在线模式重拉 `GET /api/v1/supplements?date=<selectedDate>`（携带 `_sessionEpoch` 与 `_dateEpoch` 守卫），同步刷新今日打卡列表、补剂库与 14/30 天点阵；
   - 删除或暂停某补剂时，若有针对该补剂残留的待重试打卡 `requestId`，同步清理相关键避免死卡。
   - 按需记录结果待确认时，「+ 记一次」切换为「重试上次」。刷新后仍可按原编号、原剂量重试。确认成功后按钮恢复，每次新记录使用新的编号。
   - 成功清空历史后，清除服用记录的待重试请求，保留当前账号待确认的补剂建库和编辑。
3. **趋势缓存与失效联动**：
   - 趋势请求按会话及周期隔离。离页后释放缓存，返回前台或跨业务日时更新窗口，写入后使在途旧回包失效。
   - 「查看当日」加载期间只接受一次点击。完成时仅在趋势页仍处于前台时返回日记。
   - 任何饮食写入/改克数/删除、复用历史餐次、修改每日目标（`saveGoals`）或清空历史记录（`clearAllRecords`）后，标记趋势缓存失效（下次进入或当前停留即拉最新数据）；
   - 退出登录 / 401 / 切换账号 / 切换服务端地址（`_resetSession`）清空趋势缓存与加载序号。
4. **Demo 演示模式完整支持**：
   - Demo 模式下支持补剂库完整增删改、暂停/恢复、8 个模板套用、按需常备打卡、14/30 天点阵实时联动；
   - Demo 模式下生成 7 / 30 / 90 天趋势模拟数据（包含若干未记录日 `hasMealEntries: false`、1 个 0 kcal 零热量记录日，以及随 Demo 改目标/记餐实时联动的今日数据）。

---

## 4. 模块文件清单与分步开发计划（4 个原子提交）

| 顺序 | 涉及文件 | 变更内容 |
| --- | --- | --- |
| **Step 1** | `lib/core/models/supplement_models.dart`<br>`lib/core/models/trend_models.dart`（新增）<br>`lib/core/domain/supplement_helper.dart`（新增）<br>`lib/core/repositories/bodytrace_repository.dart`<br>`test/supplement_and_trends_domain_test.dart`（新增） | 补齐 `SupplementCreatePayload` / `SupplementPatchPayload` / `TrendPoint` / `DietTrendsSummary`；实现剂量格式化、星期文案、8 模板与 14/30 天 `buildHabitMatrix` 纯函数；补齐 4 个 Repository 接口方法；编写独立预期值单元测试 |
| **Step 2** | `lib/core/state/app_state.dart`<br>`lib/core/state/supplement_library_actions.dart`（新增）<br>`lib/core/state/trends_actions.dart`（新增）<br>`test/supplement_library_and_trends_state_test.dart`（新增） | 接入补剂 CRUD 幂等与快照保护、按需常备打卡、趋势加载/切换防竞态/写后失效与 `_resetSession` 隔离、Demo 夹具；补齐 Mock HTTP 状态与并发回归测试 |
| **Step 3** | `lib/features/supplements/supplement_editor_sheet.dart`（新增）<br>`lib/features/supplements/supplement_habit_matrix.dart`（新增）<br>`lib/features/supplements/supplements_screen.dart`<br>`lib/features/trends/diet_trends_chart.dart`（新增）<br>`lib/features/trends/diet_trends_screen.dart`（新增）<br>`lib/features/journal/journal_screen.dart` | 落地补剂库列表、新建/编辑表单（8 模板、多时段多份数、星期频率、删除确认）、按需常备快点与 14/30 天分项规律点阵；落地 `DietTrendsScreen` 自绘交互图表（热量柱 + 目标虚线 + 蛋白折线 + 选日跳转）及 `JournalScreen` 入口 |
| **Step 4** | `test/supplement_library_and_trends_widget_test.dart`（新增）<br>`test/widget_test.dart`<br>`README.md` | 补齐 `390×844` 全流程 Widget 测试（防溢出、软键盘提交、趋势点选交互、模板创建与暂停删除）；在 `PYB110` 真机联调 `https://www.aigcwe.com` 并逐项验收 |

---

## 5. 验收标准（Acceptance Criteria）

> 正式环境验收与本地 Demo 分开记录。清空正式历史仅在明确可整体清空的一次性账号中验收。本轮真机范围为 PYB110 上的隔离 Demo。

### A. 补剂库 CRUD 与按需打卡验收

- **AC-01 补剂库分组与冷启动模板**：进入 `每日补剂 → 补剂库`，可按 `常规计划 / 按需常备 / 已暂停` 查看已有补剂；在新建表单或空态可看到 8 个预设模板芯片，点击任一模板（如「甘氨酸镁」）自动带入名称、数量、单位、规格与默认时段，修改后可成功创建。**[真机]**
- **AC-02 多时段、不同份数与星期频率校验**：
  - 新建常规计划补剂，支持勾选多个时段（如随早餐 1 粒 + 睡前 2 粒）及自定义星期（如周一/三/五），保存后在对应星期与时段准确出现在「今日打卡」；全选 7 天自动归一为「每天」（`weekdays: null`）；
  - 表单拦截空名称、数量 `<=0` 或 `>100` 或超过两位小数、常规计划未选时段、按需模式残留时段等非法输入；提交 JSON 严格符合 `.strict()` 无多余字段。**[真机]**
- **AC-03 新建补剂幂等重试**：首次已落库但响应丢失，重试使用原 UUID 与原载荷。修改表单后重试，应先重放原创建再局部编辑，列表最终只有一项。
- **AC-04 局部编辑、暂停/恢复与删除保护历史快照**：
  - 点击「暂停」仅发送 `PATCH /api/v1/supplements/:id { "status": "paused" }`，暂停后移出今日计划且归入「已暂停」组；点「恢复」重新生效；
  - 修改补剂名称/剂量或删除该补剂后，查看今日及历史已打卡记录，原有名称、数量、单位与规格**快照保持不变**，且仍可对旧打卡执行撤销操作。**[真机]**
- **AC-05 按需常备打卡**：按需项以 `slot: anytime` 提交，主动记两次使用两个 UUID，单次超时重试沿用原 UUID。按记录自身的 `id + version` 撤销其中一笔，其余快照保留。按需项不计入常规计划完成率。**[真机]**
- **AC-06 14 / 30 天分项规律点阵**：从历史日期打开月历，窗口仍截止业务今天。验证常规与按需并存、仅有按需记录、创建前记录及同日多时段完成情况。**[真机]**

### B. 30 天饮食趋势验收

- **AC-07 周期切换与防竞态**：从「今日口袋」点击「趋势」进入 `DietTrendsScreen`，默认加载近 30 天（`GET /api/v1/trends?days=30`）；可切换 `7天 / 30天 / 90天`，慢网下快速连续切换不会出现旧周期回包覆盖当前周期数据。**[真机]**
- **AC-08 均值口径与零热量边界严格准确**：
  - 日均热量与日均蛋白质/碳水/脂肪**严格仅按 `hasMealEntries == true` 的天数计算**；未记录日（`hasMealEntries: false`）不拉低均值；
  - 若某天仅记录了一条 0 kcal 食物（`hasMealEntries: true, calories: 0`），该天计入「有记录天数」并参与均值计算；完全无记录时显示友好空态与 `--`。
- **AC-09 图表渲染与单日互动跳转**：
  - 热量柱状图清晰区分未超目标与超目标，横向虚线准确标出当前 `goalCalories`；蛋白质折线在未记录日断开不伪造零谷底；
  - 点击或横向拖动图表任意日期，顶部实时更新该日热量与三大营养素明细（未记录日显示「当天暂无饮食记录」），点击「查看当日」可跳回「今日口袋」并定位到该业务日期。**[真机]**
- **AC-10 写后刷新联动与客观口径**：
  - 在日记新增/删除餐食、修改每日热量目标或执行「清空历史记录」后，再次进入趋势页立即反映最新摄入与目标线；
  - 趋势页展示客观口径说明，不出现任何健康评分、诊断或夸大效果文案。**[真机]**

### C. 安全隔离、视觉与自动化门禁

- **AC-11 多账号与日期隔离**：退出登录 / 401 / 切换账号 / 切换服务端后，趋势缓存与补剂库编辑状态全部清空，不跨账号残留。
- **AC-12 视觉一致性与小屏无溢出**：补剂库、编辑表单、14/30 天点阵与趋势图表严格使用 `BodyTraceTokens`（无 `1px` 细灰边框、炭黑胶囊、空气感排版），在 `390×844` 与 `PYB110` 真机无 `RenderFlex overflow`，软键盘弹出不遮挡保存按钮。**[真机]**
- **AC-13 Demo 离线可体验与全量测试门禁**：
  - Demo 模式下补剂增删改暂停、8 模板、按需打卡、14/30 天点阵与 7/30/90 天趋势交互全部可用；
  - `flutter analyze`：**0 errors / 0 warnings / 0 infos**；
  - `flutter test`：原有 139 项测试 + 新增的领域纯逻辑测试、状态与并发测试、Widget 流程测试 **100% 通过**。

## 6. 开发验证记录（2026-12-04）

- 审查修复后，Flutter 静态分析通过，全量 157 项测试通过。新增回归覆盖编辑丢包后恢复原剂量、保留其他设备的修改、清空后续建、按需记录的重试按钮和趋势页重复返回。
- 模拟后端覆盖创建丢回包后修改再提交、按需服用重试、账号切换与迟到回包。Demo 验证补剂删除后仍可撤销历史快照，以及记餐、改克数、修改目标和清空后趋势刷新。
- PYB110 的 5 个隔离 Demo 流程全部通过。覆盖系统键盘下保存、多时段份数与星期、按需连记与撤销、暂停恢复、删除后的历史快照、30 天月历及三个周期的趋势选日。日期加载期间连点只返回一次，新打开的页面也能正常保留。验收后已覆盖恢复 `versionCode=2001` 的日常 Release 包，并确认手机安装包的 SHA-256 与本次构建一致。正式账号联调留待单独验收。
