# 阶段 3B 开发计划与验收标准：iOS 真机全量验收与 TestFlight 内测发布

> **适用仓库**：`D:\code\bodytrace_flutter`（需在 **macOS + Xcode + iPhone 真机（推荐 iOS 17+）** 环境下执行）  
> **前置基线**：阶段 3A 完成（正式 Bundle ID、App Icon、LaunchScreen、`PrivacyInfo.xcprivacy`、账号注销与隐私政策就绪）  
> **核心目标**：打通 iOS 真机原生能力（尤其是从未在真机跑过的 `StickerCutoutPlugin.swift`），打磨苹果原生交互质感，并成功上传首个 **TestFlight 内测包**

---

## 1. Mac 环境与 Xcode 工程核查清单

首次切到 Mac 拉取仓库后，按顺序完成工程基线校准：

1. **工具链对齐**：
   - macOS 与 Windows 统一使用 Flutter `3.50.1` stable（Dart `3.14.0`），macOS 安装 Xcode 稳定版。
   - 在仓库根目录执行 `flutter pub get --enforce-lockfile`。iOS 插件依赖由 Swift Package Manager 在构建时解析。
2. **Xcode Runner 配置核对**：
   - **Deployment Target**：当前 `project.pbxproj` 为 `13.0`，建议统一提升至 **`iOS 15.0`**（或 `16.0`），避免 `camera_avfoundation` / `flutter_secure_storage` / 后续 `WidgetKit` / `health` 插件的旧系统 Pod 编译告警，同时继续保留 `@available(iOS 17, *)` 的 Vision 抠图守卫。
   - **Signing & Capabilities**：配置你的 Apple Developer Team，核对 `PRODUCT_BUNDLE_IDENTIFIER` 与 App Store Connect 一致，确保 Debug/Profile/Release 三个配置签名正确。
   - **Info.plist 核对**：
     - `CFBundleDisplayName` = `BodyTrace`；
     - `NSCameraUsageDescription` 与 `NSPhotoLibraryUsageDescription` 中文文案清晰明确（说明具体用途，避免 Apple 因权限文案敷衍拒审）；
     - `ITSAppUsesNonExemptEncryption` = `NO`（仅使用标准 HTTPS TLS，可免去每次上传 TestFlight 手填出口合规问卷）；
     - 确认 `PrivacyInfo.xcprivacy` 勾选了 `Target Membership: Runner`。
   - **包体隔离验证**：核对 `ios/` 产物中**绝对不含** Android 专用的 `u2netp.onnx` 模型文件（iOS 抠图 0 MB 模型增量）。

---

## 2. iOS 端专项代码审查与真机重点调优项

### 2.1 `StickerCutoutPlugin.swift` 真机专项验证与白边微调
当前 [StickerCutoutPlugin.swift](../ios/Runner/StickerCutoutPlugin.swift) 已完成静态编写，但尚未在真实 iPhone 上编译与目视检验，须重点核查 4 点：

1. **编译与真机离线推理**：
   - 核对 `VNGenerateForegroundInstanceMaskRequest` 在真实 iPhone（iOS 17 / 18+）**飞行模式**下正常工作，返回 `engine == "ios_vision"`，单张耗时 `< 1.5s`。
2. **白边轮廓圆润度核查（重点目视项）**：
   - 代码第 136 行使用 `CIMorphologyMaximum(radius: border)` 生成纯白描边；需在真机对**圆碗沙拉、方形三明治、咖啡杯**三类典型食物实拍检查白边效果：
   - 如果 `CIMorphologyMaximum` 在尖角处出现偏方的直角框感，优化为 **圆形形态学/高斯模糊后平滑阈值化**（先微柔化再 `CIColorClamp` / 圆形核膨胀），确保白边与 Android 端的 2D 欧氏距离变换同样圆润自然。
3. **HEIC 拍照与 EXIF 方向验证**：
   - iPhone 相册默认存 HEIC/HEIF 且带旋转 EXIF；重点验证拍照与相册选图在 **竖拍、横拍、俯拍** 下：
     - 端侧贴纸不倒置、不拉伸；
     - 经 `flutter_image_compress` 转 JPEG 后上传 `POST /api/v1/meal-photos` 正常返回 `201`，且在 Web 端查看方向完全正确。
4. **并发与内存稳定性**：
   - 快速连拍 10 张餐照，监控 Xcode Memory Gauge，验证 `autoreleasepool` + 共享 `CIContext` 无内存持续攀升或 OOM 闪退。

### 2.2 iOS 视觉手感与系统交互专项打磨
1. **安全区与异形屏适配**：
   - 覆盖 iPhone 灵动岛机型（14 Pro / 15 / 16 系列）与小屏机型（iPhone SE / mini）：顶部 `AmbientScaffold` 渐变自然延伸至状态栏背后，内容不撞灵动岛；底部 `FloatingDock` 在 Home Indicator 上方留距舒适、不与系统上滑手势冲突。
2. **原生级交互细节验证**：
   - 全站滚动均为 `BouncingScrollPhysics` 苹果回弹阻尼；
   - 二级页（`MealDetailScreen`、`FoodLibraryScreen`、`DietTrendsScreen`、`WorkoutsScreen`、`WorkoutExerciseDetailScreen`）支持标准 **左边缘右滑返回**；
   - 键盘行为：中文拼音九宫格/全键盘及系统听写弹起时，表单（自定义食物、补剂编辑、逐组训练录入、AI 对话）底部主按钮不被遮挡且下拉/点空白可自然收起键盘；
   - `Hero` 贴纸转场、`BackdropFilter` 悬浮底栏磨砂效果与 `HapticFeedback` 真机触感反馈调校。
3. **后台挂起与恢复**：
   - 切后台（如去微信回消息 1 分钟）再切回 App：相机预览正确恢复不黑屏死锁；Keychain（`flutter_secure_storage`）在锁屏解锁后正常读取会话；跨午夜切回自动刷新 `today` 业务日期。

---

## 3. TestFlight 打包与 App Store 提审准备清单

### 3.1 打包与上传流程
```bash
# 1. Mac 上验证分析、测试与无签名编译
flutter analyze
flutter test
flutter build ios --release --no-codesign

# 2. 构建正式签名 IPA（或在 Xcode Organizer 中 Product -> Archive 上传）
flutter build ipa --release --export-options-plist=ios/ExportOptions.plist
```

### 3.2 App Store 提审避坑清单（逐项核对）
1. **提审测试账号（极其关键！）**：
   - BodyTrace 默认登录是大陆 `+86` 短信验证码，Apple 欧美审核员无法接收国内短信；
   - 务必准备一个**专用邮箱 + 密码审核账号**（提前预置 2~3 天真实感饮食、餐照、身体指标、补剂和力量训练演示数据），在 App Store Connect 的 `App Review Information` 中写明：**切换到「邮箱登录」Tab，使用该测试邮箱与密码登录**。
2. **演示模式标注**：
   - 登录页的「先用贴纸演示数据逛逛」有助于审核员快速浏览，但需确保其展示的均为合法合成样例数据且无“测试中 / Coming Soon / 占位”文案（Apple 2.1 禁止出现占位未完成提示）。
3. **App Store 宣传元数据与截图**：
   - 准备 `6.9"` / `6.7"`（及 `6.5"`）iPhone 高清截图 5~6 张，沿用参考图那种「顶部粉彩大标题 + 黑色药丸副标 + 真机贴纸手账画面」构图：
     1. 一拍即贴，把美味装进口袋（今日食光 + 贴纸流）
     2. 随手一拍，本地秒变写实白边贴纸（相机确认态）
     3. 说句话就记好，AI 估算营养草稿（AI 补记）
     4. 身体变化与趋势，一眼看清长期节奏（身体变化 + 饮食趋势）
     5. 每日补剂与力量训练，轻松攒出好习惯（补剂点阵 + 力量周复盘）
4. **隐私标签核对**：确保 App Store Connect 后台勾选的数据类型与 `PrivacyInfo.xcprivacy` 及 `/privacy` 网页完全一致。

---

## 4. 验收标准（Acceptance Criteria）

> 全部条目须在 **macOS + 真实 iPhone（至少一台 iOS 17+ 设备）** 实测通过后勾选。

- **AC-01 Xcode 干净构建与包体隔离**：Mac 上 `flutter build ios --release --no-codesign` 与 `Archive` 零报错通过；检查 `.app` 包内容确认不含 `u2netp.onnx`，且 `PrivacyInfo.xcprivacy` 已正确打入 Bundle。
- **AC-02 iOS 17+ 离线 Vision 抠图验收**：真机开启飞行模式，对 3 种不同食物实拍/相册选图（含 HEIC 原图），均返回 `engine == "ios_vision"`，生成方向正确、白边圆润无锯齿、四边留白完整的透明 PNG 贴纸，单张耗时 `≤ 1.5s`；纯色白墙触发 `no_subject` 优雅降级拍立得。**[iOS 真机]**
- **AC-03 iOS 相机生命周期与内存稳定**：连续拍 10 张餐照并多次切后台/锁屏返回，相机预览不黑屏、不闪退，Xcode Memory Gauge 无持续上涨泄漏；拒绝相机权限时优雅降级引导相册选图。**[iOS 真机]**
- **AC-04 全模块线上联调（`https://www.aigcwe.com`）**：在 iPhone 上用真实账号完整走通：邮箱与手机登录、查库/参考库/14 天复用、拍餐照上传与删除（Web 同步可见且方向正确）、DeepSeek AI 估算与帮填、体重/体脂/血压记录、补剂打卡与增删改、饮食趋势、力量训练打卡与走势、退出/重登会话隔离。**[iOS 真机]**
- **AC-05 异形屏、键盘与手势质感**：灵动岛机型上顶部渐变通透、内容无遮挡、底部悬浮底栏安全区合理；二级页均支持边缘右滑返回；中文系统输入法与语音听写弹起不遮挡核心操作按钮；无明显掉帧或 `RenderFlex overflow`。**[iOS 真机]**
- **AC-06 TestFlight 成功分发与审核准备就绪**：IPA 成功上传 App Store Connect 且无 Missing Compliance / Missing Privacy Manifest 警告；在你的 iPhone 通过 TestFlight 安装运行正常；专用邮箱审核测试账号已验证可正常登录并包含完整示例数据。**[iOS 真机]**
