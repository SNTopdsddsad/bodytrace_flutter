# 阶段 2 · 切片 B 开发文档与验收标准：真机餐照上传与端侧「一拍即贴」白边贴纸引擎

> **适用仓库**：`D:\code\bodytrace_flutter`（后端契约：`d:\code\bodytrace\docs\BodyTrace_API_Reference.md`、`src/services/meal-photos.ts`）<br>
> **视觉基线**：[docs/design.md](design.md)（极简写实贴纸手账风 · v2 §3 贴纸规范 & §5 屏 01/02/04）<br>
> **前置基线**：切片 A 已验收通过（提交 `ed4e206`，69 项测试全绿）<br>
> **后端改动**：**0 改动**，100% 消费已上线 `/api/v1/meal-photos` 与 `/api/v1/summary`

---

## 1. 目标、架构边界与关键权衡

### 1.1 本切片要交付的两大核心能力
1. **真机餐照完整闭环（拍照 / 相册 → 预处理 → 幂等上传 → 查看 / 删除）**：
   - 将 `02 · 一拍即贴相机` 从演示占位升级为真实可用的拍照与相册选图入口，同时在 `01 · 今日口袋` 的餐次卡片支持补传、点击全屏大图查看与删除餐照；
   - 完整实现与 Web 端同等严谨的**固定字节预处理 + UUID `requestId` 幂等重试 + 结果未知先 `GET ?requestId=` 核对**状态机。
2. **端侧「一拍即贴」白边贴纸引擎（App 核心视觉灵魂）**：
   - 实现原生 `com.bodytrace/sticker_cutout` MethodChannel，离线将食物餐照一键抠出主体并合成 **512×512 透明底 + 纯白厚刀版描边 PNG 贴纸**；
   - 贴纸用于「今日口袋」餐食卡片和拍记反馈展示，拍完即可把真实饭菜变成手账贴纸，零云端算力费。

### 1.2 核心架构边界（非常重要）
- **原图上云、贴纸留端**：
  - 上传到 `POST /api/v1/meal-photos` 的**始终是预处理后的完整真实餐照**（长边 ≤ 1600px JPEG/WebP），保证 Web 端和云端备份看到的是高清完整餐照，且 **0 后端改动**；
  - 端侧生成的透明白边贴纸 PNG **仅保存在本机缓存目录**（按 `userId / photoId` 索引，支持点开贴纸随时看原图、或在清理缓存后由已上传餐照重新生成），严禁将抠图结果替代原图上传。
- **双端离线抠图方案（方案 1 · 无 GMS 依赖）**：
  - **iOS 17+**：Apple 原生 Vision 框架 `VNGenerateForegroundInstanceMaskRequest`（0 MB 增量包体、100% 离线、秒级食物主体抠图）；
  - **Android** 集成 ONNX Runtime Android（`onnxruntime-android`）和随包分发的轻量模型 `u2netp.onnx`。离线抠图以 `PYB110` 的 release 包实测为验收依据。
  - **包体隔离原则**：`u2netp.onnx` 仅放在 `android/app/src/main/assets/models/u2netp.onnx`，**严禁**加入 `pubspec.yaml` 的 Flutter 公共 `assets:`，避免污染 iOS IPA 与 Web 产物；
  - **统一优雅降级**：当设备不支持（iOS < 17、Web 预览）、模型缺失/异常、耗时超限（> 3s）或前景置信度异常（前景占比 `< 3%` 或 `> 94%`）时，**绝不阻断餐照上传**，自动降级为「圆角纯白厚边拍立得贴纸」卡片，视觉与 [docs/design.md](design.md) 保持一致。

### 1.3 明确不纳入本切片（Non-Goals）
- 拍照后自动 AI 识别菜品并估算热量（归属 **切片 C** DeepSeek 估算，本切片拍照只负责餐照上传与贴纸视觉，可选跳转「查库记餐 / 手动快照」补录营养）。
- 历史身材照（`body` 分组已下线，客户端严禁提交 `type` 字段）。
- 服务端新增贴纸存储字段或云端抠图接口。

---

## 2. 界面与交互设计（对齐 `docs/design.md`）

严格遵循 v2 贴纸手账五条视觉铁律，保持底部 4 + 1 悬浮底栏不变。

### 2.1 `02 · 一拍即贴相机`（`QuickCaptureScreen` 相机模式，`wash-yellow`）
1. **顶部栏**：关闭 `✕` + 居中 `SegmentedPill(lightActive)`：`相机 | 输入`。
2. **餐次与配额栏**：
   - `早餐 / 午餐 / 晚餐 / 加餐` 选择胶囊；
   - 显示当前业务日期、餐次和配额 `已拍 N / 6 张`。从历史日记补拍时沿用该日的 `BizDate`。满 6 张或处于未来日期时禁用拍摄和选图，满额时仍可核对已提交的编号。
3. **圆角取景框（`32pt` 圆角 + 内嵌纯白虚线贴纸识别框）**：
   - **取景态**：优先使用真实摄像头实时预览（`camera` 插件）；当用户拒绝相机权限、运行在无摄像头模拟器或 Web 时，展示温和的权限引导卡片并提供「前往系统设置」或「从相册选图」降级入口。
   - **拍后确认态（「一拍即贴」核心爽点）**：
     - 拍完/选图后，在取景框内即时播放轻柔加载光晕并调用端侧抠图（目标 ≤ 1.5s），成功时在淡彩底上弹跳呈现**带纯白刀版描边 + `✦` 四角星芒的写实美食贴纸**（支持右上角小胶囊切换 `贴纸效果 | 原图餐照`）；
     - 底部呈现两个克制按钮：`重拍`（`surface/pill`）与 `贴进[餐次]`（哑光炭黑 `#1E1D1B` 胶囊，点击触发真实餐照上传并绑定本地贴纸缓存）；
     - 上传成功后弹出轻量 SnackBar，提供可选快捷动作 **「顺手记营养」**（一键切换到「输入 → 查库记餐」，不强制打断只想拍餐照的用户）。
4. **底部极简快门行**：
   - 左：关闭/返回；中：`72pt` 纯白环 + 炭黑快门圆钮（带 `HapticFeedback.mediumImpact()`）；右：相册按钮（支持单选或多选，最多选剩余可用配额张数，超出配额自动截断并提示）。
   - 打开相册时记住业务日期和餐次。多选后显示目标餐次和入选张数，一次确认，按选中顺序逐张上传。每张图有独立的 `requestId` 和预处理字节，成功一张就从待上传列表移除一张，只对结果未确认的照片提供核对入口。
   - Android 在系统选图期间回收应用进程后，同一账号重新进入日记可选择「继续预览」或「放弃选图」。继续预览会回到原日期和餐次，需要再次确认才会上传。预处理结束后释放插件生成的临时副本，保留系统相册原件。

### 2.2 `01 · 今日口袋` 餐照与贴纸展示升级（`JournalScreen`）
1. **餐次视觉展示（无食物也可独立成卡）**：
   - 某餐次有已上传餐照时，在对应餐次区域展示餐照贴纸条（优先展示本地已生成的透明白边贴纸缩略图；若本地无贴纸缓存则展示 `16pt` 圆角原图缩略图 + 轻白边拍立得样式）；
   - 右侧提供轻柔 `+ 拍一张` 小按钮（未满 6 张且非未来日期时可用），直达对应餐次的相机/选图；
   - 该日该餐只要有待核对照片，就显示餐照卡、待核对张数和原因，并提供**「重试核对」**与**「放弃」**。首张上传超时、尚无食物和已保存照片时，也能从日记进入这张卡。
2. **全屏餐照查看与删除（`MealPhotoViewerSheet` / 独立路由）**：
   - 点击任意餐照/贴纸缩略图，打开全屏查看器（支持左右滑动切换同餐次多张照片、双指缩放原图 `photo.url`、切换「原图 / 贴纸」预览）；
   - 右上角提供删除按钮（二次确认弹窗，明确提示「删除照片不影响已记录的食物营养」），调用 `DELETE /api/v1/meal-photos/:photoId` 并同步删除本地贴纸缓存。
   - 删除回包不确定时，使用相同照片 ID 再确认一次。收到 `200` 或 `404` 后移除本地卡片和贴纸。两次结果均未知时保留卡片，提示用户稍后重试删除。

---

## 3. 接口契约、预处理与状态机设计

### 3.1 后端接口契约核对（严格对齐 `src/services/meal-photos.ts`）

| 接口 | 方法 | 关键约束 |
| --- | --- | --- |
| `/api/v1/meal-photos` | `POST` (`multipart/form-data`) | 仅提交 `date`、`mealType`、`requestId`（UUID）、`file`（`1 B – 8 MiB`）；**严禁提交顶层 `type` 字段**；不手动覆写 `Content-Type` boundary；首次 `201 { photo }`，同 `(userId, requestId, date, mealType, sha256)` 重放 `200 { photo }` |
| `/api/v1/meal-photos?requestId=UUID` | `GET` | 仅 HTTP 200 且 JSON 显式包含 `"photo": null` 表示此刻未查到。非空对象须为有效 `MealPhotoDto`（含有效照片 ID、业务日期和合法餐次），核实属于原槽位后才能确认上传。`409` 表示该编号对应的照片已删除。 |
| `/api/v1/meal-photos/:photoId` | `DELETE` | 无请求体；`200 { ok: true }`；不存在/非本人/已删均 `404`；释放有效配额但服务端保留删除标记 |

**HTTP 状态码客户端处理矩阵**：

| 状态码 | 含义 | 客户端行为 |
| --- | --- | --- |
| `201` / `200` | POST 返回有效且属于原槽位的照片，或 GET 核对到该照片 | 进入 §3.3 同一完成分支。POST 的 2xx 缺少有效照片时进入结果未知分支。 |
| `400` | 非法参数、未来日期、满 6 张、坏图/超 4000 万像素 | 明确失败，展示服务端 `error`，移除或禁止该项无效重传，刷新当日餐照 |
| `401` | 未登录/会话失效 | 触发全局会话过期退出，清空待上传队列与本地缓存引用 |
| `404` | POST 提交前用户已删除；DELETE 的照片不存在、已删或不属于当前用户 | POST 停止本项并显示服务端说明。DELETE 视为当前用户已无法访问该照片，移除本地卡片和贴纸并刷新餐次。 |
| `409` | 编号用于其他餐次/其他文件内容，或对应照片已删除 | **严禁静默换新 `requestId` 重传**；清除该待重试项，提示用户重新选图，刷新当日餐照 |
| `413` | 文件超过 8 MiB，或请求体声明长度超过 `8 MiB + 512 KiB` | 提示照片过大，建议重新选图。 |
| 明确的业务 `503` | 服务端返回「照片功能尚未配置」 | 直接提示配置原因，保留原编号和字节供稍后手动重试。 |
| 其他 `5xx`（含来源不明的网关 503）、超时、断网或无效 POST 成功响应 | 上传结果待核对 | 保留原编号、槽位和固定字节，仅补做一次 GET。仍未确认则显示原因，等待用户处理。GET 自身失败不触发新的 POST 或循环查询。 |

### 3.2 图片预处理与固定字节规则（`lib/core/media/meal_photo_preparer.dart`）
1. **输入格式**。移动端支持相机 JPEG 和相册 JPEG / PNG / WebP / HEIC / HEIF。Web 可选图格式取决于浏览器的解码能力；无法读取时提示用户改选 JPEG 或 PNG。
2. **一次性预处理步骤**：
   - 自动按 EXIF 方向矫正并剥离方向歧义（iOS HEIC 同步转码为 JPEG）；
   - 长边等比缩放到 `≤ 1600 px`（原图小于 1600px 不放大）；
   - 编码为 JPEG（quality `85`）；
   - 校验文件大小 `1 B ≤ size ≤ 8 MiB`（若仍超 8 MiB 则再尝试 quality `72` 一次，仍超限则报错拒绝，不发起网络请求）。
3. **固定字节铁律**：
   - 每张照片绑定选图时的业务日期、餐次、独立 UUID 和最终 JPEG 字节。Android / iOS 保存到 `<appSupportDir>/pending_uploads/<账号范围>/<date>_<mealType>_<requestId>.jpg`，有贴纸时保存同名 PNG。同账号重新打开应用后，日记可按原编号和字节手动核对，确认完成或放弃后删除待传文件。
   - 旧版临时 JPEG 的文件名只有请求编号。升级前已有的待核对照片应先在旧版完成核对，升级后无法从旧文件还原原日期和餐次。
   - Flutter Web 从选图结果读取字节，使用 `compressWithList`。在当前标签页内以 `Uint8List` 保存最终 JPEG，切换拍记与日记时仍可用原编号、原字节重试。刷新或关闭标签页即释放这份内存，再次进入时从服务端刷新餐照。[压缩插件平台支持表](https://pub.dev/packages/flutter_image_compress#platform-features)

### 3.3 上传与核对状态机（`lib/core/state/meal_photo_actions.dart`）
首次上传和手动重试均使用原编号、原槽位和同一份 JPEG。移动端从账号的待传目录读取，Web 从当前标签页的内存读取。

```text
用户确认上传 / 点击重试（沿用同一 requestId、固定字节和原槽位）
  │
  ├─ 1. 校验当前账号、原槽位日期非未来、任务未取消且未被清空操作作废
  ├─ 2. 先执行 GET /api/v1/meal-photos?requestId=<id>（超时 15s）
  │     ├─ 200 + 有效照片：原日期和餐次均匹配 → 第 4 步；槽位不符 → 按 409 处理
  │     ├─ 200 + 显式 {"photo":null} → 进入第 3 步
  │     ├─ 明确 4xx → 按矩阵终止本轮；409 移除该项，禁止换号重传
  │     └─ 缺 photo 字段、无效 DTO、非 JSON、超时或 5xx → 保留待核对项，中止本轮
  │
  ├─ 3. 确认任务仍有效且原餐次有名额，用原编号和原字节执行 POST（超时 60s，支持 CancelToken）
  │     若原餐次已满，提示满额并保留原编号供核对，本轮到此结束。
  │     ├─ 201 / 200 + 有效且匹配原槽位的照片 → 第 4 步
  │     ├─ 明确 4xx 或“照片功能尚未配置”的业务 503 → 按矩阵处理
  │     └─ 结果未知 → 仅做一次事后 GET，沿用第 2 步的响应校验
  │          ├─ 核对成功 → 第 4 步；409 或槽位不符 → 移除该项并提示冲突
  │          ├─ 此刻未查到或仍未知 → 保留原编号、槽位和固定字节，等待手动重试
  │          └─ 其他明确 4xx → 按矩阵处理
  └─ 4. 同一完成分支：按 photo.id 去重并更新原槽位；结束该项上传，绑定贴纸并释放临时资源。
        刷新原日期的 summary 时校验当前会话与显示日期。贴纸落盘或列表刷新失败仅重试对应步骤。
```

### 3.4 会话、日期、取消与清空隔离
- **槽位与页面**：选图时记录服务端地址、账号、业务日期和餐次。切换槽位或关闭页面时取消该页等待。已开始 POST 而结果未知的项仍按原槽位保留；回到日记先刷新，可用原编号核对。
- **会话与晚返回的操作**：退出、401、切账号或换服务端时，取消旧任务，清除其待上传字节和临时文件。预处理完成后、GET 转 POST 前、异步结果更新页面或写缓存前，均检查任务仍属于有效会话、未取消且未被清空作废；旧响应不能写入新账号或新槽位。
- **清空历史记录**：发出 `DELETE /api/v1/records` 前暂停新选图、上传和重试，作废该账号已有任务，取消等待并丢弃旧队列与待传字节。清空确认成功后删除该账号贴纸缓存、刷新日记；明确失败则保留已绑定缓存并提示失败；若回包未知则提示「清空结果待核对」并重新读取服务端记录。上述情况均不自动重放旧上传。
- **服务端边界**：取消仅能终止本地等待。已送达服务端、仍在转码或写 COS 的上传，以及其他设备的请求，可能在清空事务后保存；用户再进入餐次时以最新服务端列表为准。
- **Signed URL 不持久化**：`MealPhoto.url` 和 `thumbUrl` 仅保留在当前会话内，贴纸缓存按 §4.5 管理。

---

## 4. 端侧「一拍即贴」原生插件规格（已锁定方案 1）

### 4.1 统一 MethodChannel 协议（`com.bodytrace/sticker_cutout`）
升级现有 [sticker_cutout_service.dart](file:///D:/code/bodytrace_flutter/lib/core/native/sticker_cutout_service.dart)：

| 方法 | 入参 | 返回结构 (`Map<String, dynamic>`) |
| --- | --- | --- |
| `isSupported` | 无 | `{ "supported": bool, "engine": "ios_vision" \| "android_onnx_u2netp" \| "none", "reason": String? }` |
| `generateSticker` | `{ "bytes": Uint8List, "maxEdgePx": 512, "borderWidthPx": 16.0, "paddingPx": 16.0 }` | `{ "status": "ok" \| "no_subject" \| "unsupported" \| "error", "pngBytes": Uint8List?, "engine": String, "durationMs": int, "foregroundRatio": double?, "message": String? }` |

### 4.2 统一输出视觉与几何规格（双端一致，对齐 `docs/design.md` §3）
1. **输入旋正与工作分辨率**：输入图先按 EXIF 旋正并等比缩放到长边 `≤ 512 px` 作为合成底图（记为 `workW × workH`），兼顾清晰度与内存安全。
2. **置信度守卫**：从前景软遮罩计算有效主体像素占比 `foregroundRatio = count(alpha >= 128) / (workW * workH)`；若 `foregroundRatio < 0.03`（空墙/纯背景）或 `foregroundRatio > 0.94`（整图误判前景），直接返回 `status: "no_subject"`，由前端降级为圆角拍立得贴纸。
3. **居中裁切与留白**：取主体紧密包围盒（Bounding Box），按 `maxEdgePx = 512`、描边宽 `borderWidthPx = 16`、四周安全留白 `paddingPx = 16` 等比适配画布（前景裁切区长边上限 `512 - 2 * (16 + 16) = 448 px`），确保最终透明 PNG 长宽均 `≤ 512 px` 且白边绝不被裁切。
4. **纯白厚刀版描边合成**：在透明底上先铺平滑抗锯齿纯白 `#FFFFFF` 轮廓层，再用 `SRC_OVER` 叠加原始前景彩色像素（保留边缘柔化 Alpha 过渡），输出无损透明 PNG。
5. **线程与超时保护**：双端推理与图形合成全部放在后台工作线程；Flutter 调用层加 `3000 ms` 超时守卫，超时返回降级结果，不阻塞快门或上传。

### 4.3 Android 原生实现规格（ONNX Runtime + `u2netp.onnx`）

1. **模型资产与来源管理**：
   - 模型路径为 `android/app/src/main/assets/models/u2netp.onnx`（约 `4.7 MB`，U²-Netp 显著性目标分割模型）。
   - 使用 rembg 的 `v0.0.0/u2netp.onnx` 发布制品。在 `android/app/src/main/assets/models/README.md` 记录制品链接、许可来源和实际打包文件的 SHA-256。模型随 APK 分发。[权重来源及上游校验值](https://github.com/danielgatis/rembg/blob/v2.0.67/rembg/sessions/u2netp.py#L49-L56)
   - **包体隔离**：绝不放进 Flutter 公共 `assets/`，iOS 与 Web 打包体积 `0` 增加。
2. **Gradle 与混淆配置**：
   - `android/app/build.gradle.kts`：
     - 依赖：`implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")`（实施时对齐当前稳定版）；
     - 禁用压缩：`androidResources { noCompress += "onnx" }`，避免解压模型开销；
     - Release 建议配合 `--split-per-abi` 分别输出 `arm64-v8a` 等单架构包，控制用户下载体积。
   - `android/app/proguard-rules.pro`：显式保留 JNI 反射类 `-keep class ai.onnxruntime.** { *; }`，防止 Release 混淆导致崩溃。
3. **ORT 会话生命周期与线程策略**：
   - 使用懒加载单例（`OrtEnvironment` + `OrtSession`），**应用冷启动时不初始化模型**，仅在首次触发 `generateSticker` 时于 `Dispatchers.Default` 后台加载；
   - `SessionOptions`：`setIntraOpNumThreads(min(4, Runtime.getRuntime().availableProcessors()))`、`setOptimizationLevel(ALL_OPT)`；**固定使用 CPU Execution Provider**（不开启 NNAPI，避开各家国产 ROM NNAPI 驱动兼容坑）；
   - 每次推理的 `OnnxTensor`、`OrtSession.Result` 与临时 `Bitmap` 必须在 `use` / `finally` 中显式释放，防止连续连拍 OOM。
4. **`u2netp.onnx` 预处理与后处理精确公式**：
   - 将旋正后的工作图转为 RGB，按配套参考实现使用 Lanczos 重采样到 `320×320`。取缩放后整张图三个通道中的最大值 `peak`。全黑图直接返回 `no_subject`。其余图按下式做浮点运算，再依次按 R、G、B 平面写入 `float32` 张量，形状为 `[1, 3, 320, 320]`，输入名取自 `session.inputNames.first()`。[权重配套的归一化实现](https://github.com/danielgatis/rembg/blob/v2.0.67/rembg/sessions/base.py#L46-L59)
     - `r = (R / peak - 0.485f) / 0.229f`
     - `g = (G / peak - 0.456f) / 0.224f`
     - `b = (B / peak - 0.406f) / 0.225f`
   - **输出张量**：取首个融合显著性输出 `d0`（`[1, 1, 320, 320]` `float32`）：
     - 计算 `minV` 与 `maxV`；若 `maxV - minV < 1e-5f` 判为 `no_subject`；
     - 归一化 `p = (v - minV) / (maxV - minV)`；
     - 柔化阈值去杂影：`p <= 0.15f → 0`，`p >= 0.65f → 255`，中间 `[0.15, 0.65]` 线性映射到 `0..255`（有效过滤桌面浅阴影避免被一起描白边）；
     - 双线性插值还原到工作图尺寸 `workW × workH`。
5. **Android 纯白圆润刀版描边算法（2D 欧氏距离变换）**：
   - 不依赖已废弃的 RenderScript，也不使用易锯齿的多次偏移叠画；
   - 在 Kotlin 中对裁切+留白后的前景二值掩码（`alpha >= 140`）执行线性时间 $O(W \cdot H)$ **Felzenszwalb–Huttenlocher 2D 欧氏距离变换**（约 40 行纯 Kotlin，512×512 耗时 `< 10 ms`）；
   - 计算每像素到最近前景的欧氏距离 `dist`：
     - `dist <= borderWidthPx - 1.0f` → 白边不透明度 `255`；
     - `borderWidthPx - 1.0f < dist < borderWidthPx + 1.0f` → 线性抗锯齿过渡 `255 → 0`；
     - 其余透明 `0`；
   - 先绘制 `#FFFFFF` 描边层，再通过 `PorterDuff.Mode.SRC_OVER` 叠加原始前景软 Alpha 图像，最终 `Bitmap.compress(PNG, 100)` 返回字节数组。

### 4.4 iOS 原生实现规格（Apple Vision `iOS 17+`）
- 将 `ios/Runner/StickerCutoutPlugin.swift` 加入 Runner target 的 **Build Phases → Compile Sources**，提交对应的 `ios/Runner.xcodeproj/project.pbxproj`。在 `AppDelegate.didInitializeImplicitFlutterEngine(_:)` 中通过当前引擎的 `pluginRegistry` 注册通道。
- 在 `DispatchQueue.global(qos: .userInitiated)` 执行 Vision 与合成。
  - 用 `if #available(iOS 17.0, *)` 守卫 `VNGenerateForegroundInstanceMaskRequest`。执行请求后，先用 `request.results?.first` 取观测结果。若无观测结果或 `observation.allInstances.isEmpty`，返回 `no_subject` 并显示拍立得预览。存在实例时才调用 `observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)` 获取前景软遮罩。[Apple Vision 结果类型](https://developer.apple.com/documentation/vision/vngenerateforegroundinstancemaskrequest/results)
  - 用 `CoreImage` 完成：`CIMorphologyMaximum`（半径 `borderWidthPx`）生成圆润白边底图 → 填充 `#FFFFFF` → `CISourceOverCompositing` 叠加前景彩图 → 裁切并居中输出 `≤ 512×512` 透明 PNG；
- iOS `< 17.0`：`isSupported` 返回 `supported: false, engine: "none"`，自动降级为圆角拍立得贴纸。

### 4.5 本地贴纸缓存管理（`lib/core/media/sticker_cache_store.dart`）
- Android / iOS 将贴纸存入 `<appSupportDir>/stickers/<sanitizedUserId>/<photoId>.png`。Web 直接使用完整餐照显示拍立得效果。
- 缓存上限：按 LRU 保留最近 `150` 张（总占用约 `15–25 MB`），超限时自动清理最旧文件；
- 拍记页先在内存持有生成的贴纸。POST 成功或 GET 核对到同一张照片时，均按 §3.3 的成功分支将已有贴纸绑定到 `photo.id`。
- 确认删除单张餐照时移除对应的 `<photoId>.png`。确认清空历史记录或退出登录时清理该用户的贴纸目录和内存索引。

### 4.6 依赖与权限变更清单
- `pubspec.yaml` 新增依赖：
  - `image_picker`（相册多选 + 系统相机兜底）
  - `camera`（`02 · 一拍即贴` 页内极简取景框）
  - `flutter_image_compress`（原生 EXIF 矫正 + HEIC 转 JPEG + 长边 1600px 压缩）
  - `path_provider`（直接依赖，供 Android / iOS 管理临时上传文件与贴纸缓存）
- Android 配置：
  - `android/app/src/main/AndroidManifest.xml`：补充 `<uses-permission android:name="android.permission.CAMERA"/>` 与 `<uses-feature android:name="android.hardware.camera" android:required="false"/>`。
  - `android/app/build.gradle.kts`：添加 `onnxruntime-android`、`noCompress += "onnx"` 与 ProGuard 规则引用。
  - `android/app/src/main/assets/models/u2netp.onnx` + `README.md`。
- iOS 配置：
  - `ios/Runner/Info.plist`：将 `CFBundleDisplayName` 更新为 `BodyTrace`，补充 `NSCameraUsageDescription` 与 `NSPhotoLibraryUsageDescription` 中文说明。

---

## 5. 模块文件清单与建议实施顺序（4 个原子提交）

| 顺序 | 涉及文件 | 变更内容 |
| --- | --- | --- |
| **Step 1** | `pubspec.yaml`、`AndroidManifest.xml`、`Info.plist`<br>`lib/core/media/meal_photo_preparer.dart`（新增）<br>`lib/core/media/sticker_cache_store.dart`（新增）<br>`lib/core/native/sticker_cutout_service.dart`（升级）<br>`test/meal_photo_preparer_and_cache_test.dart`（新增） | 添加依赖与权限；实现一次性预处理（1600px / ≤8MiB / 固定字节）、用户隔离贴纸缓存与升级后的 `StickerCutoutService` 契约及单元测试 |
| **Step 2** | `lib/core/network/api_client.dart`（支持 `CancelToken` 与 60s 上传超时）<br>`lib/core/repositories/bodytrace_repository.dart`<br>`lib/core/state/app_state.dart`<br>`lib/core/state/meal_photo_actions.dart`（新增）<br>`test/meal_photo_state_test.dart`（新增） | 落地餐照上传、先查后传、502/超时核对、409/400 处理、删除餐照、Demo 模拟上传与清空记录联动；覆盖完整 Mock 状态机与幂等测试 |
| **Step 3** | `android/app/build.gradle.kts`、`android/app/proguard-rules.pro`<br>`android/app/src/main/assets/models/u2netp.onnx` + `README.md`<br>`android/app/.../StickerCutoutHandler.kt` & `MainActivity.kt`<br>`ios/Runner/StickerCutoutPlugin.swift`、`AppDelegate.swift`、`ios/Runner.xcodeproj/project.pbxproj` | 实现 Android 模型推理、圆润白边合成、懒加载与资源释放。将 iOS 17+ Vision 插件加入 Runner 并注册通道。核对暗图推理结果和无主体降级，双端输出透明 PNG。 |
| **Step 4** | `lib/features/capture/quick_capture_screen.dart`<br>`lib/features/journal/meal_photo_widgets.dart`（新增）<br>`lib/features/journal/meal_photo_viewer.dart`（新增）<br>`lib/features/journal/journal_screen.dart`<br>`test/meal_photo_widget_test.dart`（新增）<br>`README.md` | 落地真实取景框 + 拍后白边贴纸确认态 + 相册多选 + 餐照补传/重试条 + 全屏大图查看与删除；补齐 Widget 回归测试并在 `PYB110` 真机验收 |

---

## 6. 验收标准（Acceptance Criteria）

> 全部条目通过后认定切片 B 验收完成。**[真机]** 使用 Android `PYB110`，在线用例连接 `https://www.aigcwe.com`，离线抠图按 AC-09 开启飞行模式。**[iOS 真机]** 使用 Mac 和 iOS 17+ iPhone，在交付报告中单列验证状态。

### A. 拍照、选图与预处理验收

- **AC-01 真实相机取景与权限降级**：打开底部中央 `+` 进入「相机」页，授予相机权限后圆角取景框显示实时画面与虚线贴纸引导框；若拒绝相机权限，不崩溃、不黑屏，展示清晰引导并可直接点右侧相册选图完成上传。**[真机]**
- **AC-02 相册多选与配额截断**。当前餐次已有 4 张时勾选 4 张，仅接受前 2 张并提示「这一餐还可以添加 2 张照片」。一次确认后，两张图使用不同 UUID 传到选图时的日期和餐次。模拟第一张成功、第二张超时，返回日记后只对第二张发起核对，第一张只显示一次。**[真机]**
- **AC-03 预处理与大小守卫**：拍摄的高分辨率原图（如 4000×3000 / >10 MB）在上传前自动按 EXIF 旋正并压缩至长边 `≤ 1600px`、体积 `≤ 8 MiB`；即使面对无法解码的损坏文件或超限文件，也能在本地清晰报错而不崩溃。**[真机]**
- **AC-04 拍照独立于食物与满额禁止**：空餐次（0 条食物）允许直接上传餐照，上传后「今日口袋」正常显示该餐次照片卡片；达到 6 张上限后，该餐次的拍照/补传入口禁用并显示 `已满 6/6 张`；删除最后一条食物记录后照片仍完整保留。**[真机]**
  - 空餐次的首张上传超时且核对未果时，退出拍记后仍能在原日期、原餐次找到「重试核对」和「放弃」。若刷新后已显示 6 张，仍可对原编号执行 GET。查到该照片时直接完成，返回 `{"photo":null}` 时提示满额，本轮 POST 次数为 0。

### B. 餐照上传幂等、核对与删除验收

- **AC-05 Multipart 契约严格合规**：检查调试日志（`[BodyTrace-API]`），`POST /api/v1/meal-photos` 携带 `date`、`mealType`、`requestId`（UUID）与 `file`，**绝不包含顶层 `type` 字段**，不手动拼错 multipart boundary；上传成功后刷新 App 仍能从 `GET /api/v1/summary` 读出该照片，且在 Web 端登录同一账号可见同一张高清完整餐照。**[真机]**
- **AC-06 固定字节与先查后传幂等重试**
  - 「重试核对」先 GET 原编号。模拟 `200 {}`、无有效 ID 的照片、非 JSON、超时或 502，断言保留待重试项且本轮 POST 次数为 0；只有显式 `200 {"photo":null}` 可让本轮以原编号和相同 SHA-256 的字节 POST 一次。
  - 模拟 POST 已落库但回包丢失，以及 2xx 缺少有效照片：各仅补做一次 GET。事后 GET 明确未查到或仍未知时等待用户手动重试；无论首次还是事后核对，错槽位或 409 均停止该项。
  - 分别由 POST 和 GET 返回同一有效照片，均只展示一张且原待重试项已移除。模拟贴纸缓存写入失败或汇总刷新失败，断言保留“已上传”状态、不会再次发送 POST。
- **AC-07 `409` 冲突与 `400/413/503` 明确处理**：服务端返回 `409`（照片已删除或编号冲突）时，移除该待重试项、展示可读错误并刷新餐照列表，**绝不静默换新 `requestId` 重传**；返回 `400 / 413 / 503` 时展示清晰中文提示，不陷入死循环。
- **AC-08 大图查看与安全删除**：点击任意餐照缩略图可打开全屏查看器（支持缩放与多张切换）；点击删除并二次确认后调用 `DELETE /api/v1/meal-photos/:photoId`，照片从界面移除、配额立即释放（如 6→5 可继续上传），且对应本地贴纸缓存文件同步删除。**[真机]**

### C. 端侧「一拍即贴」白边贴纸引擎验收

- **AC-09 端侧离线主体抠图与白边合成**
  - 在 `PYB110` 安装本次构建的 Release APK，在首次触发抠图前开启飞行模式并关闭 Wi-Fi，拍摄或选取一张未生成贴纸的食物照片。验证 `status == "ok"`、`engine == "android_onnx_u2netp"`。iOS 17+ 真机用同样步骤验证 `ios_vision`。两端均须生成透明底、纯白抗锯齿描边的 PNG（`≤ 512×512`，四边保留安全留白），单张端侧处理耗时 `≤ 2.5s` 且 UI 无掉帧。**[真机]** **[iOS 真机]**
  - Android 另用一张含清晰主体的固定暗图（`320×320` RGB PNG，最亮通道值为 64）对照同一权重的参考实现。逐通道核对归一化张量，并确认在部署侧柔化、描边前，主体内部和背景各一处固定像素的前景判定与参考遮罩一致。全黑图应返回 `no_subject`。
- **AC-10 置信度与不支持环境优雅降级**：面对纯色白墙/极暗模糊图（`maxV - minV < 1e-5` 或主体占比 `< 3%` / `> 94%`）、Web 预览或 iOS < 17 时，不报错阻塞流程，自动降级为统一纯白圆角拍立得贴纸卡片，且支持上传原图餐照。
  - 在与 API 同源的 Flutter Web 页面选一张 JPEG，确认能预览拍立得效果。让首次 POST 在送达前断网，恢复联网后在同一标签页重试。GET 显式返回 `{"photo":null}` 时，重传的 `requestId` 和 JPEG 字节摘要与首次一致，日记最终显示一张完整餐照。
- **AC-11 原图与贴纸双向可看且本地隔离**：
  - 「今日口袋」展示已绑定的白边贴纸效果，点击进入全屏查看器可查看高清原图并支持切换「原图 / 贴纸」；
  - 确认删除单张餐照后，仅移除该照片的贴纸。确认清空历史记录或退出登录后，该账号的贴纸和待传字节均已清理。切换账号后只能看到新账号的照片。**[真机]**
- **AC-12 模型懒加载、内存稳定与包体隔离**：
  - 应用冷启动时不初始化 ONNX 模型（日志无启动期模型加载耗时）；
  - 在 `PYB110` 连续拍摄/选图触发 10 次端侧抠图，无 OOM、无崩溃、无明显内存泄漏；
  - `u2netp.onnx` 仅存在于 `android/app/src/main/assets/models/`，不打入 Flutter 公共资产（iOS/Web 0 增量），且 `proguard-rules.pro` 保留 `ai.onnxruntime.**`。**[真机]**

### D. 会话、日期、清空与工程质量验收

- **AC-13 未来日期与清空记录保护**：
  - 未来日期视图禁止拍照、选图和上传餐照；
  - 在预处理、核对 GET、上传 POST 各自未返回时发起清空。清空期间禁止新上传/重试；延迟返回的旧操作不能发出后续 POST、恢复队列或写回缓存。清空成功后该账号贴纸缓存已清理并刷新日记。
  - 模拟清空明确失败和回包丢失：分别提示失败或结果待核对，均不自动重放旧上传。另模拟已送达服务端的照片晚于清空提交，验证重新读取后能显示服务端的实际结果。
- **AC-14 页面切换与取消安全**：上传进行中切换餐次或关闭拍记页不崩溃、不把 A 餐照片串写到 B 餐；重新回到「今日口袋」下拉刷新能如实反映服务端已保存的照片。
- **AC-15 视觉一致性与 Demo 离线可体验**：
  - 全部新增组件严格使用 `BodyTraceTokens`（无 `1px` 灰边框、`wash-yellow` 拍记氛围、炭黑胶囊按钮、390×844 与 `PYB110` 真机无 `RenderFlex overflow`）；
  - Demo 演示模式下支持模拟拍记/选图预览、贴纸展示、查看与删除，方便无网 UI 回归。
- **AC-16 静态检查、自动化测试与双端编译门禁**：
  - `flutter analyze`：**0 errors / 0 warnings / 0 infos**；
  - `flutter test`：原有 69 项测试 + 新增预处理/缓存测试、上传幂等状态机测试与 Widget 测试 **100% 通过**；
  - Android 执行 `flutter build apk --debug` 和 `flutter build apk --release`。将启用发布混淆规则的 Release APK 安装到 `PYB110`，完成 AC-09 离线推理，验证打包后的模型和 ORT JNI 均能加载，并完成其余 **[真机]** 验收。
  - 在 Mac 上执行 `flutter build ios --no-codesign` 验证 Runner 编译，使用已签名构建在 iOS 17+ iPhone 上完成 **[iOS 真机]** 验收。报告分别记录构建结果和真机结果。

## 7. 本次验收记录

| 环境 | 实测结果 |
| --- | --- |
| Flutter | `flutter analyze` 无问题，`flutter test` 100 项通过。覆盖两档压缩都超限、多选部分成功、空餐次首张失败、满额核对、删除最后一份食物后保留餐照、切日切账号、清空时的晚回包、贴纸重建，以及连续补拍或打开查看器时收起上一批照片的提示。 |
| Android 原生 | 3 项 JVM 测试通过。峰值为 64 的暗图在 Kotlin 生成的全部输入张量与同模型的参考输入逐字节一致。 |
| PYB110 连续抠图 | Profile 构建在持续动画中连续处理同一张咖啡照片 10 次，单次 332–617 毫秒。关闭 ORT 的内存模式缓存后，进程 RSS 在各轮结束时为 673–700 MiB，默认配置同项峰值为 990 MiB。275 个采样帧的构建与光栅化耗时均低于系统报告的 8.33 毫秒预算，两项 P95 分别为 0.81 和 1.41 毫秒，实际最大 VSYNC 间隔为 16.67 毫秒。512×512 PNG 的左、右、上、下透明留白分别为 19、19、35、36 像素，外缘有 1,299 个半透明白色像素。 |
| PYB110 离线发布包 | 最终 arm64 Release 在飞行模式、Wi-Fi 关闭下冷启动，从系统相册选择公开咖啡照片，首次推理返回 `android_onnx_u2netp / ok`，耗时 **557 毫秒**。同轮开发中也实测了离线批量选择 4 张图，逐张 274–347 毫秒，包含峰值为 64 的暗图。拍后可切换原图和贴纸。 |
| PYB110 相机权限 | 授权后取景框显示连续变化的实时画面。拒绝权限后显示「相机未就绪，可从相册选图」，仍可打开系统相册。 |
| PYB110 大图 | 从系统相册选择 4000×3000、37,818,789 字节的公开 PNG，发布包完成预处理，端侧抠图耗时 730 毫秒，上传后可从日记查看。随后在同一手机上将同一文件交给正式的预处理逻辑，得到 1600×1200、345,827 字节的完整 JPEG。 |
| PYB110 正常入口 | 历史加餐已有 4 张时再选 4 张，页面提示仅可添加 2 张，确认后显示 6/6。查看器可水平切换同餐照片，删除有二次确认，删除一张后恢复补拍入口。最终包复验了连续补拍和从日记进入查看器，上一批的提示已收起，轻点一次即可查看贴纸。 |
| PYB110 线上专用账号 | 对公开咖啡原图发起上传，故意丢弃服务端成功回包。客户端仅发一次 POST，事后 GET 找到原照片，日记只出现一次。按照片 ID 删除后，重新查询日记和本地贴纸缓存均已移除。连续 10 次原生抠图耗时 383–544 毫秒。 |
| Chrome 同源测试服务 | 真实选取 JPEG 和 PNG 后，预览可切换完整原图与拍立得效果。服务在首次上传入库前断开连接，页面保留待核对项。再次 GET 返回空后，原编号与相同 JPEG 字节仅保存一条记录。普通 Web 构建未包含 ONNX 模型。 |
| 正式网页同账号查看 | 按本次约定，AC-05 中登录正式网页查看同一张餐照的步骤待验。 |
| iOS | 已接入 Vision 并加入 Runner 编译目标。按本次约定，Xcode 编译与 iOS 17+ iPhone 实测待验。 |

首次运行 Profile 测试时，`flutter drive` 因版本号从 2001 降至 1，自动卸载并重装了手机应用，清除了原安装的登录态与本地缓存。线上账号历史保留。后续测试包和日常发布包使用同一版本号，并先用 `adb install -r` 确认可覆盖安装。[保留本机数据的安装步骤](../README.md#android-真机安装与恢复)

### 审查修复后的回归验证

- `flutter analyze` 通过，112 项 Flutter 测试和 4 项 Android JVM 测试通过。覆盖首张上传中断后的整批恢复、主动取消、丢失删除回包、按照片更新贴纸和纯色图降级。Android arm64 发布包构建通过，实际 `versionCode` 为 `2001`。
- 在 Android API 36 模拟器打开系统相册后切回桌面，结束已转入后台的应用进程，再回到原相册任务选图。同一 Demo 身份重新进入日记后可回到原日期的午餐预览，确认前为 `0/6`，点击「贴进午餐」后原日期的日记显示 1 张餐照。预处理后插件的临时副本已释放，系统相册中的源图仍可访问。
