# BodyTrace iOS 移动端设计规范（极简写实贴纸手账风 · v2）

> 适用范围：BodyTrace iOS 客户端（SwiftUI）与移动端网页视觉重构、Figma 设计延展及 AI 辅助 UI 生成。  
> 对应 Figma 文件：https://www.figma.com/design/MzJExBVl9Z31MOUTzjgbJM （主画布页面：`00 · Sticker Journal (v2)`）  
> 基准画板：`390 × 844 pt`（iPhone 逻辑分辨率，明亮模式基线）

---

## 1. 审美定调与核心原则

BodyTrace 移动端采用 **「极简写实贴纸手账风」**：把原本枯燥的饮食、补剂与身体指标记录，转化为轻盈、有呼吸感、每天都想打开的「美味与生活贴纸口袋」。

### 五条视觉铁律

1. **彻底去边框，靠柔光与留白分层**：卡片、列表项、按钮一律**不使用 `1px` 细灰边框**，改用极净奶白画布 + 纯白浮卡 + 极轻弥散暖投影，以及列表内极细发丝分隔线（`#F1EFEA`）。
2. **顶部极淡氛围晕染**：每个屏幕顶部根据场景/食物主色铺一层极淡的马卡龙粉彩渐变（占屏幕高度约 0%–56%），自然融进 `#F9F8F6` 奶白底色，避免整屏死白或沉闷深色。
3. **写实摄影白边贴纸做视觉主角**：核心食物与生活物件（生煎包、鸡胸肉沙拉、炙烤三文鱼、琥珀鱼油、极简白瓷秤、亚麻手账本）统一采用**自然光写实俯拍 + 纯白厚刀版描边 + 透明底**，搭配 2~3 颗极淡 `✦` 四角星芒，成为页面的绝对视觉焦点。
4. **空气感无框数字排版**：营养素（碳水/蛋白/脂肪/纤维/糖/盐）、身体目标与基础资料采用**无外框、无底色块、无粗进度条**的 3 列网格：`11px` 浅灰标签 + `16–17px` 精致中字重深墨数字。
5. **用极克制的炭黑药丸压住粉彩**：高饱和糖果按钮会让界面显廉价；高频主操作与选中态统一使用哑光深炭黑 `#1E1D1B` 胶囊/圆形按钮 + 纯白字，让整体柔美而不甜腻。

### Do / Don't（防止跑偏回「程序员后台风」）

| 推荐做法（Do） | 避免做法（Don't） |
| --- | --- |
| 使用系统无衬线圆润中字重数字（配合 `tabular-nums`） | 全屏滥用 `JetBrains Mono` 等宽代码字体 |
| 一张纯白大圆角卡（`24pt`）内用发丝线分隔条目 | 卡片套框、行内再套圆角灰框的「多层套娃」 |
| 每屏只保留 1 个视觉主角（大贴纸或主数值）+ 大面积留白 | 所有卡片视觉权重平均、到处塞满 10px 密集小标签 |
| 进度条采用 `4pt` 极细圆角丝线 | 使用 `10–14pt` 厚重粗条或满屏仪表盘 |
| 危险操作用柔和陶土红 `#C85A4E` 文字提示 | 使用刺眼纯红大色块按钮 |

---

## 2. 设计令牌（Design Tokens）

### 2.1 核心色板（Figma Variable Collection：`BodyTrace Sticker Journal v2`）

| 令牌名 | Hex | 用途 | SwiftUI 建议命名 |
| --- | --- | --- | --- |
| `surface/canvas` | `#F9F8F6` | 页面主底色（极净暖奶白纸面） | `Color.btCanvas` |
| `surface/card` | `#FFFFFF` | 悬浮内容卡片、输入卡、`tips` 卡 | `Color.btCard` |
| `surface/pill` | `#F3F1ED` | 轻柔次级按钮、加减圆钮、差值胶囊 | `Color.btPill` |
| `surface/pill-muted` | `#EAE9E6` | 顶部 `相机 \| 输入` 轨道底色、键盘底 | `Color.btPillMuted` |
| `ink/primary` | `#262422` | 标题、正文、主要数字（暖炭墨，不用纯黑） | `Color.btInk` |
| `ink/secondary` | `#6B6760` | 次级标题、标签胶囊文字、常规图标 | `Color.btInkSecondary` |
| `ink/muted` | `#A29E97` | 辅助说明、日期、单位、营养标签名 | `Color.btInkMuted` |
| `ink/on-dark` | `#FFFFFF` | 炭黑胶囊与按钮上的反白文字 | `Color.btOnDark` |
| `accent/charcoal` | `#1E1D1B` | 核心主操作按钮、选中态药丸、底部中央 `+` | `Color.btCharcoal` |
| `accent/sage` | `#689E54` | 热量丝线、体重趋势线、正向变化、AI 在线点 | `Color.btSage` |
| `accent/sage-soft` | `#EEF6E6` | 轻量绿色柔底（如精准录入胶囊） | `Color.btSageSoft` |
| `accent/honey` | `#E5C272` | 补剂完成点阵、语音声波暖金强调 | `Color.btHoney` |
| `accent/peach` | `#D97E5C` | 体脂率趋势线、三文鱼/晚餐氛围点缀 | `Color.btPeach` |
| `accent/blue` | `#5A8FB8` | 血压收缩压序列、AI 补记氛围点缀 | `Color.btBlue` |
| `accent/lavender` | `#8B79C2` | 睡前补剂圆点、个人档案天数标签 | `Color.btLavender` |
| `accent/coral` | `#C85A4E` | 清空历史记录等危险操作文字 | `Color.btCoral` |
| `divider/hairline` | `#F1EFEA` | 卡片内 1pt 极细发丝分隔线、图表网格线 | `Color.btHairline` |

### 2.2 顶部氛围渐变配方（Vertical Linear Gradient，`0% → 28% → 56% → 100%`）

| 氛围名 | 适用页面 / 餐次 | 顶部 (`0%`) | 过渡 (`28%`) | 底部 (`56%–100%`) |
| --- | --- | --- | --- | --- |
| `wash-green` | 今日口袋、鸡胸肉沙拉详情 | `#EAF6DE` | `#F4F9EE` | `#F9F8F6` |
| `wash-yellow` | 一拍即贴相机、生煎包详情、每日补剂 | `#FFF2CF` | `#FDF8EA` | `#F9F8F6` |
| `wash-peach` | 炙烤三文鱼详情、体脂率视图 | `#FDE8DC` | `#FDF4EE` | `#F9F8F6` |
| `wash-blue` | AI 语音文字补记、血压视图 | `#E8F3FB` | `#F4F8FB` | `#F9F8F6` |
| `wash-sage` | 身体变化（体重主视图） | `#E8F4E7` | `#F3F8F2` | `#F9F8F6` |
| `wash-lavender` | 我的档案与目标、档案与设置 | `#EFEAFA` | `#F6F4FB` | `#F9F8F6` |

> 餐次贴纸横卡渐变（从左至右 `0% → 62% → 100%`）：早餐 `#FFF7E2 → #FFFFFF`，午餐 `#EFF8E7 → #FFFFFF`，晚餐 `#FDEFE7 → #FFFFFF`。

### 2.3 字体与排版阶梯

- **字体族**：iOS 原生优先使用系统字体（中文 `PingFang SC`，拉丁与数字 `SF Pro` 并启用等宽对齐特性 `.monospacedDigit()`）；Figma 与跨平台预览统一使用 **`Noto Sans SC`**（`Regular / Medium / Bold`）。
- **字号规范**：

| 层级 | 字号 / 行高 | 字重 | 使用场景 |
| --- | --- | --- | --- |
| 核心主数字 | `30–32 / 36` | `Bold (600–700)` | 剩余热量 `480`、最新体重 `68.40`、目标热量 `1,900` |
| 页面标题 | `20–22 / 28` | `Bold (600–700)` | `今日食光`、`身体变化`、`每日补剂`、`我的档案` |
| 贴纸详情名 | `20–22 / 28` | `Medium (500)` | `鸡胸肉沙拉`、`生煎包`、`炙烤三文鱼` |
| 详情热量副标 | `16–17 / 22` | `Regular (400)` | `285 kcal`（淡灰 `#A29E97`） |
| 空气指标值 | `15–17 / 22` | `Medium (500)` | `158g`、`32g`、`65.0 kg`、`168 cm` |
| 正文 / 列表项 | `14–15 / 20` | `Medium (500)` | 餐次食物名、补剂名、设置项标题 |
| 正文说明 / tips | `12 / 20` | `Regular (400)` | `tips` 卡片正文、快捷芯片文案 |
| 微标 / 指标名 | `10–11 / 15` | `Regular (400)` | `碳水`、`蛋白质`、时间戳、餐次小胶囊 |

### 2.4 圆角、间距与阴影

- **页面边距**：左右 `20 pt`，模块纵向间距 `14 pt`，卡片内边距 `16–18 pt`。
- **圆角阶梯**：
  - 设备画板：`46 pt`
  - 大内容浮卡 / 餐次贴纸卡：`24 pt`
  - 底部 `tips` 卡 / 迷你双列卡：`20–22 pt`
  - 胶囊按钮 / 分段切换器 / 悬浮底栏：`999 pt`（全圆角）
- **阴影（Effect Styles）**：
  - `v2 / Airy Card Shadow`：`y: 8, blur: 24, spread: -10, rgba(46, 41, 33, 0.06)`
  - `v2 / Floating Dock Shadow`：`y: 10, blur: 26, spread: -8, rgba(33, 31, 28, 0.12)`
  - `v2 / Die-Cut Sticker Shadow`：仅在支持透明 Alpha 轮廓投影的环境（CSS `filter: drop-shadow` / SwiftUI `.shadow()` on transparent Image）使用，投影 `y: 10, blur: 18, rgba(68, 56, 42, 0.14)`；在 Figma 中若贴纸容器为矩形，建议调轻或关闭矩形外框投影以免出现方形阴影。

---

## 3. 写实白边贴纸制作规范

所有贴纸素材均需保持统一的杂志静物摄影质感：

- **规格**：`512 × 512 px` 透明底 PNG（本地导出位于 `stickers/`），留 `16px` 四周安全留白。
- **造型**：俯拍（90° 平拍）或轻俯角（约 15°–20°），纯白均匀厚刀版贴纸白边包裹主体，自然柔和日光，无杂乱桌面道具、无水印文字。
- **已有 6 枚贴纸资产**：
  - `stickers/bun.png` — 早餐 / 拍照示例（金黄脆底生煎包 + 极简萌系小笑脸）
  - `stickers/salad.png` — 午餐（哑光白瓷碗鸡胸肉蔬菜沙拉）
  - `stickers/salmon.png` — 晚餐（白瓷盘炙烤三文鱼 + 青柠）
  - `stickers/supplements.png` — 每日补剂（白瓷小碟 + 3 颗透光琥珀鱼油 + 2 颗白片）
  - `stickers/scale.png` — 身体变化（极简无印风哑光白瓷体重秤 + 鼠尾草嫩叶）
  - `stickers/profile.png` — 个人档案（奶油亚麻硬壳口袋手账本 + 嫩叶书签）
- **后续新增贴纸通用 AI 提示词模板**：
  > `Square 1:1 overhead flat-lay studio product/food photography of [具体食物或物件描述], cut out cleanly as a die-cut paper sticker with a uniform thick pure-white border outline and a very soft delicate drop shadow, bright natural daylight, Japanese minimalist lifestyle magazine style, centered with generous padding on a completely solid flat uniform pastel background [十六进制浅色], no text, no logos, no watermarks.`
  > 生成后沿纯白描边外侧抠除纯色背景并导出透明底 PNG 即可无缝融入任意氛围渐变背景。

---

## 4. 核心可复用组件

1. **`v2 / Status Bar`（`390 × 52 pt`）**：左侧时间、居中灵动岛胶囊、右侧信号/Wi-Fi/电量矢量图标，背景透明以透出顶部氛围渐变。
2. **`v2 / Floating Dock`（`390 × 88 pt`，4 个变体：`Journal / Supplements / Body / Profile`）**：
   - 底部自下而上铺设 `#F9F8F6` 透明过渡渐变遮罩。
   - 悬浮纯白磨砂胶囊（高 `54 pt`，全圆角），左右各 2 个轻文字导航（`食光 / 补剂`、`身体 / 我的`），选中项为 `#262422 Bold`，未选中为 `#A29E97 Regular`。
   - 中央突出 `44 × 44 pt` 深炭黑 `#1E1D1B` 圆形 `+` 按钮，直达拍记/AI 补记流程。
3. **`Segmented Pill`（顶部居中分段胶囊）**：纯白半透轨道 + `#1E1D1B` 深炭黑选中药丸（或浅灰轨道 + 纯白选中药丸用于相机/输入），高度 `34–36 pt`。
4. **`v2 / Open-Air Stat Cell`**：无框垂直布局，`11px` 浅灰标签 + `16–17px Medium` 数值，用于营养 6 宫格、身体指标与每日目标。
5. **`Tips Card`**：`22 pt` 纯白圆角卡，标题固定小写 `tips`，正文温和中性，不做焦虑营销或医学结论。

---

## 5. 全套 8 个核心页面与业务约束

| 编号 | 页面名称 | 氛围底色 | 核心结构与移动端专属交互 | 对应 BodyTrace 业务约束 |
| --- | --- | --- | --- | --- |
| `01` | **今日口袋** | `wash-green` | 顶部日期与「今天」黑胶囊 → 无框 7 日条 → 细丝热量卡与三列宏量 → 写实美食贴纸餐次流 → 补剂/体重迷你贴纸卡 → 悬浮底栏 | 未来日期灰态禁用不可记录；饮食汇总按当日已有快照计算 |
| `02` | **一拍即贴相机** | `wash-yellow` | 顶部 `相机 \| 输入` 切换 → 大圆角取景框 + 虚线贴纸识别框 + 餐照提示胶囊 → 极简 `✕ / 快门 / 相册` | 每餐支持最多 6 张照片，与食物记录独立保存 |
| `03` | **AI 补记** | `wash-blue` | 顶部 `相机 \| 输入` → 居中时间与餐次微标 → 单张纯白输入卡（DeepSeek 估算草稿）→ 复用昨日与常用胶囊 → 暖金声波语音条 + 键盘 | AI 仅生成可核对营养草稿，用户确认后再落库；支持一键复用近 14 天餐次 |
| `04` | **餐食贴纸详情** | 随餐次动态 | 返回 + 可编辑份量胶囊（`220g ✎`）→ 大号写实贴纸 + `✦` 星芒 → 居中标题与淡灰热量 → 6 宫格空气营养网格 → 纯白 `tips` 卡 | 修改克数按该记录已有营养快照等比缩放，原食物被删仍可编辑 |
| `05` | **身体变化** | `wash-sage` | 顶部 `+ 记一笔` → `体重 \| 体脂率 \| 血压` 分段切换 → 体重秤贴纸 + 主数值 → 无框 3 列目标差 → `-0.15 / +0.15 / 精准录入` 单手胶囊 → 30 天折线图 → 发丝分隔历史列表 | 缺失日期折线**断开不补零**；血压按**晨间/夜间同时段**独立对比 |
| `06` | **每日补剂** | `wash-yellow` | 顶部 `+ 新建` → `今日打卡 \| 习惯月历` → 琥珀鱼油贴纸 + 今日完成度 → 7 天点阵 + `一键打完随午餐` 黑胶囊 → 随早餐/随午餐/睡前纯白打卡卡 | 打卡支持按时段批量幂等提交；底部保留临时服用入口 |
| `07` | **我的与目标** | `wash-lavender` | 亚麻手账本贴纸 + 用户身份头 → `每日目标 \| 档案与设置` → 每日热量 `−/+` 微调与三列宏量目标 → 身体基础资料卡 | 每日目标统一读取基础目标（`goalSource: base`）；个人资料字段允许留空（`null`），当前体重由身体变化同步 |
| `08` | **档案与设置** | `wash-lavender` | 3 组纯白呼吸卡片：DeepSeek AI 本机 Key & 我的食物库 / 外观（浅·深·系统）& 时区单位 / 数据隔离、清空历史记录 & 退出账号 | 清空记录仅清饮食、餐照、身体指标与补剂打卡，保留个人食物库与补剂清单 |

---

## 6. 与现有 Web 端的差异设计总结

- **导航下沉**：Web 端顶部多按钮 + 弹窗浮层 → 移动端收束为底部悬浮 4+1 胶囊 Dock，单手拇指全覆盖。
- **入口合一**：Web 端右侧常驻食物百宝箱 + 快捷键 → 移动端收进底部中央黑色 `+` 按钮，打开极简「相机 / 输入」二合一极速拍记页。
- **密度减负**：Web 端 12 栏一屏三栏手账 → 移动端单列纵滑，优先展示贴纸主角与核心数字，细节（营养 6 宫格、完整设置、习惯月历）下钻或分段展示。

---

## 7. 当前目录资产清单

```text
bodytrace_sticker/
├── design.md                                 # 本设计规范文档
├── bodytrace_sticker_journal_preview.html    # 6 屏可交互高保真网页预览（双击浏览器直接打开）
├── stickers/                                 # 6 枚 512×512 透明底写实白边 PNG 贴纸（开发直用）
│   ├── bun.png
│   ├── salad.png
│   ├── salmon.png
│   ├── supplements.png
│   ├── scale.png
│   └── profile.png
├── originals/                                # 6 枚高清带淡彩底原图（JPG）
└── figma_previews/                           # Figma 实时渲染验收截图（01 ~ 05 屏）
```
