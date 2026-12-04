# BodyTrace Flutter（iOS & Android 移动端）

BodyTrace 独立移动端仓库，采用 **「极简写实贴纸手账风（v2）」**（完整规范见 [docs/design.md](docs/design.md)），直连 BodyTrace 现有 Next.js + MySQL 后端的 `/api/v1` 与 Better Auth Bearer 接口。

## 目录结构

```text
bodytrace_flutter/
├── assets/stickers/                 # 6 枚 512×512 透明底写实白边 PNG 贴纸
├── docs/design.md                   # v2 极简贴纸手账视觉规范与令牌
├── lib/
│   ├── main.dart                    # 应用入口（Riverpod + 轻柔无边框主题）
│   ├── core/
│   │   ├── config/app_config.dart   # 服务端地址、Asia/Shanghai 业务日期与营养折算
│   │   ├── models/                  # 与 BodyTrace API 严格对齐的不可变 DTO
│   │   ├── native/                  # 阶段 2 端侧自动抠图 MethodChannel 契约
│   │   ├── network/                 # Dio 客户端（Bearer 认证、无 Origin 头、统一错误解析）与安全存储
│   │   ├── repositories/            # Better Auth 与 /api/v1 全模块仓库
│   │   ├── state/app_state.dart     # Riverpod 状态（支持真实后端 + 本地贴纸演示双模式）
│   │   ├── theme/                   # BodyTraceTokens（17 色 + 6 套顶部粉彩渐变 + 柔投影）
│   │   └── widgets/                 # AmbientScaffold / FloatingDock / SegmentedPill / StickerHero 等
│   └── features/
│       ├── auth/                    # 手机号验证码 + 邮箱密码登录 + 一键演示预览
│       ├── shell/                   # 4 Tab 壳体与中央炭黑 + 悬浮底栏
│       ├── journal/                 # 01 今日口袋 & 04 餐食贴纸详情（含 Hero 转场与克数重算）
│       ├── capture/                 # 相机预览、查库记餐、历史复用与手动快照
│       ├── foods/                   # 个人食物管理、参考库搜索与份量确认
│       ├── body/                    # 05 身体变化（体重/体脂率/血压，缺失日折线断开不补零）
│       ├── supplements/             # 06 每日补剂（时段与按需打卡/补剂库/14 与 30 天点阵）
│       ├── trends/                  # 饮食趋势（7 / 30 / 90 天及当日回看）
│       └── profile/                 # 07 我的与目标 & 08 档案与设置（本机 DeepSeek Key / 清空记录）
└── test/                            # 接口契约、时区/营养计算与全流程 Widget 测试
```

## 快速运行

Windows 和 macOS 开发环境统一使用 Flutter 3.50.1 stable（自带 Dart 3.14.0）。运行 `flutter --version` 可核对版本。

```bash
# 1. 安装依赖
flutter pub get --enforce-lockfile

# 2. 在浏览器预览（自动按手机宽度居中，适合在 Windows 快速看效果）
flutter run -d chrome

# 3. 在 Android 模拟器或尚未安装 BodyTrace 的开发机上启动
flutter run

# 如需改连本地开发机，可通过 dart-define 覆盖地址
flutter run --dart-define=BODYTRACE_API_URL=http://127.0.0.1:3000
```

手机已有 BodyTrace 时，按下方流程保留登录态并安装。[Android 真机安装与恢复](#android-真机安装与恢复)

> 也可以直接点登录页底部的 **「先用贴纸演示数据逛逛」**，无需启动后端即可交互体验全部页面；在登录页或「档案与设置」中随时可修改服务端地址并切换真实账号。

## 与 BodyTrace 后端对接的关键约定

1. **认证方式**：通过 Better Auth `/api/auth/phone-number/verify` 或 `/api/auth/sign-in/email` 获取会话 `token`，加密存于 `flutter_secure_storage`，所有业务请求自动携带 `Authorization: Bearer <token>` 且**不附加浏览器 `Origin` / `Cookie` 头**。
2. **隐私与脱敏**：手机注册用户的内部 `.invalid` 占位邮箱永不展示；不在日志中输出验证码、token 或完整手机号。
3. **写操作严谨性**：
   - `POST /api/v1/measurements` 按 `kind`（`weight` / `bodyFat` / `bloodPressure`）发送互斥字段并携带 UUID `requestId`；更新与删除传递乐观锁 `version`。
   - `PUT /api/v1/profile` 提交可空的 `gender` / `heightCm` / `targetWeightKg` 并省略 `weightKg`，避免与测量体重产生 `409` 冲突。
   - `POST /api/v1/meal-photos` 携带 UUID `requestId`、省略顶层 `type` 字段，结果未知时先用 `GET /api/v1/meal-photos?requestId=` 核对。
   - `POST /api/v1/supplements/intakes/batch` 自动按每批 ≤ 30 条切片幂等提交。
4. **业务日期**：统一按 `Asia/Shanghai`（UTC+8）计算 `YYYY-MM-DD`，禁止记录未来日期。

## 食物库与历史餐次复用

- 点底部中央 **＋ → 输入 → 查库记餐**，可从最近吃过的 12 种食物、收藏或全部食物中选择。克数默认取常用份量，可输入小数并预览营养。输入关键词也会搜索《中国食物成分表》，同一参考条目再次记餐时会复用个人库中匹配的副本。
- 从查库页的 **管理** 或 **我的 → 档案与设置 → 我的食物库** 新建、编辑、收藏或删除食物。历史饮食保留入账时的名称和营养快照。
- 今日食光中的空餐次可直接复用最近一次同餐次。“复用历史”还能选近 14 天其他餐次，包括同日的其他餐次。复制只包含饮食条目，照片保留在原餐次。
- 复用时如果网络中断，可点 **刷新核对** 检查原目标日期的餐卡，或点 **用原编号重试**。即使第一次操作已在服务端生效，重试也只会保留一份记录。

验收范围与接口规则见[阶段 2 切片 A 开发文档](docs/phase2_slice_a_food_library_and_meal_reuse.md)。

## 真机餐照与本地贴纸

在日记选择日期，点中央 `+` 或餐次卡上的「拍一张」。拍摄或从相册选图后，可切换查看完整餐照和白边贴纸，确认后逐张上传。每餐最多 6 张。上传结果待核对时，即使手机进程中断，用同一账号重新进入也可在原日期的餐次卡重试或放弃。在 Android 系统相册选图期间遇到进程中断，返回后可点「继续预览」，确认日期和餐次后再提交。

服务端保存长边不超过 1600 像素的完整 JPEG。Android 用随包分发的 U²-Netp 模型生成贴纸，iOS 17 及以上用 Vision。浏览器及抠图失败的设备显示拍立得预览。手机保留本次上传的固定 JPEG，浏览器在当前标签页保留同一份字节。

演示模式内置一张咖啡餐照，可离线体验拍记、贴纸和删除。原图由 Rachel Michetti 在 Pikolo Espresso Bar 拍摄，以 CC0 发布；演示贴纸使用同一张照片生成。[图片出处](https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.coffee)

切片 B 的真机脚本默认只用本地样图，记录十轮抠图耗时、动画帧、进程内存和贴纸白边。专用测试账号已登录时，在构建命令上添加 `--dart-define=BODYTRACE_E2E_WRITE=true` 会额外上传一张咖啡样图，模拟回包丢失，再核对并删除该图。大图实测可将 PNG 放入 Android 应用专用外部文件目录，命名为 `slice-b-large-input.png`，添加 `--dart-define=BODYTRACE_E2E_LARGE_FIXTURE=true` 即可记录输出像素和字节数。[切片 B 验收记录](docs/phase2_slice_b_meal_photos_and_sticker_cutout.md#7-本次验收记录)

### Android 真机安装与恢复

单架构 APK 的实际 `versionCode` 可能是 2001，而项目默认值是 1。`flutter run` 和 `flutter drive` 可能在覆盖安装失败后卸载原应用。以下 PowerShell 命令从仓库根目录运行。测试包和恢复用的日常包都使用查到的版本号，以 profile 模式和同一开发签名构建通用 APK。覆盖安装适用于同一开发签名的测试设备。若手机已安装正式签名的版本，`adb install -r` 会报错并保留原应用和数据。

```powershell
$device = '<设备ID>'
$package = 'com.aigcwe.bodytrace'
$packages = adb -s $device shell pm list packages $package
if ($LASTEXITCODE -ne 0) { throw '无法读取手机应用列表' }
$alreadyInstalled = $packages -contains "package:$package"
$version = '1'
if ($alreadyInstalled) {
    $details = adb -s $device shell dumpsys package $package
    $match = $details | Select-String 'versionCode=(\d+)' | Select-Object -First 1
    if ($LASTEXITCODE -ne 0 -or -not $match) { throw '无法读取已安装版本号' }
    $version = $match.Matches[0].Groups[1].Value
}
$testApk = 'build/app/outputs/flutter-apk/app-profile.apk'
$dailyApk = 'build/bodytrace-daily-profile.apk'
flutter build apk --profile --build-number=$version --target=lib/main.dart
if ($LASTEXITCODE -ne 0) { throw '日常版本构建失败' }
Copy-Item -LiteralPath $testApk -Destination $dailyApk -Force -ErrorAction Stop
```

如只需安装日常版本，执行下面两行即可。首次安装并准备执行线上验收时，也先执行这两行，在手机打开 BodyTrace，登录专用测试账号。

```powershell
adb -s $device install -r $dailyApk
if ($LASTEXITCODE -ne 0) { throw '日常版本安装失败，请核对签名与版本号' }
```

测试使用同一个 PowerShell 会话。默认运行切片 B 本地抠图。按需要设置 `$target` 和 `$defines` 再执行构建。测试完成或报错后，`finally` 会覆盖安装前面构建的日常包，保留手机上的应用数据。

```powershell
$target = 'integration_test/slice_b_device_test.dart'
$defines = @()
flutter build apk --profile --build-number=$version --target=$target @defines
if ($LASTEXITCODE -ne 0) { throw '测试包构建失败' }
adb -s $device install -r $testApk
if ($LASTEXITCODE -ne 0) { throw '无法保留本机数据覆盖安装，请检查版本号与签名' }
try {
    flutter drive --profile -d $device --keep-app-running --use-application-binary=$testApk --driver=test_driver/slice_a_driver.dart --target=$target
    if ($LASTEXITCODE -ne 0) { throw '真机验收失败' }
} finally {
    adb -s $device install -r $dailyApk
    if ($LASTEXITCODE -ne 0) { throw '日常版本恢复失败，请核对签名与版本号' }
}
```

本机 Web 验收使用 Chrome 和 Node.js 22+。测试服务主动断开首次上传连接，记录重试前后的编号与 JPEG 摘要。结果写入 `build/slice_b_web_result.json`。

```bash
flutter build web --no-pub --no-web-resources-cdn -t integration_test/slice_b_web.dart -o build/slice_b_web_site
node test_driver/slice_b_web.mjs
```

## AI 营养估算与食物帮填

在「档案与设置」或「输入 → AI 估算」配置自己的 DeepSeek Key。密钥只存入本机安全存储，退出账号时清除。估算会把饮食描述、最近的对话及匹配的食物资料发送到 DeepSeek 官方接口。网页搜索有结果按次计费，模型按 token 计费。

输入餐食后可追问、调整克数和每 100g 营养值，核对后再单条或批量记餐。遇到「食物保存待核对」先查看个人库，遇到「记餐结果待核对」先查看原日期和餐次的日记。新建或编辑自定义食物时，「AI 帮填」只回填等待期间未手改的栏位。演示模式使用本机示例，无需密钥。详见[切片 C 开发与验收标准](docs/phase2_slice_c_deepseek_ai_estimation.md)。

切片 C 的 PYB110 脚本为 `integration_test/slice_c_device_test.dart`，沿用上面的同版本覆盖安装与恢复步骤。默认仅运行本机演示。在手机登录并配置 Key 后，加 `--dart-define=BODYTRACE_E2E_LIVE=true` 可验证官方探测、估算、追问和帮填。专用测试账号可再加 `--dart-define=BODYTRACE_E2E_WRITE=true` 验证四种记餐路径，脚本按本轮唯一名称清理测试条目。

切片 D1 使用 `integration_test/slice_d1_device_test.dart`，沿用同版本号测试包与日常包恢复流程。脚本使用内存 Demo 账号，覆盖模板与分时建库、按需打卡与撤销、暂停恢复、保留历史快照、月历和趋势选日。

力量训练入口位于「身体变化」和「档案与设置」。在「周复盘」选择过去的日期即可补录，动作详情可切换单次总容量与最大重量走势。D2 真机脚本为 `integration_test/slice_d2_device_test.dart`，默认使用隔离 Demo。已登录专用测试账号时，可在构建测试包时加入 `--dart-define=BODYTRACE_E2E_WRITE=true` 验证正式接口，脚本按本轮创建的动作和记录清理测试数据。

## 后续阶段规划

- **阶段 3（iOS 付费体验打磨）**：接入 `health`（Apple HealthKit / Android Health Connect）、`home_widget`（iOS WidgetKit 桌面与锁屏小组件）和 `purchases_flutter`（RevenueCat Apple IAP 订阅）。

## 验证命令

```bash
flutter analyze
flutter test
```

切片 A 使用相同的安装和恢复步骤。先在 PYB110 上登录指向 `https://www.aigcwe.com` 的专用测试账号，再将测试代码块开头的两项替换如下。此配置会写入切片 A 的测试数据。[Android 真机安装与恢复](#android-真机安装与恢复)

```powershell
$target = 'integration_test/slice_a_device_test.dart'
$defines = @('--dart-define=BODYTRACE_E2E_WRITE=true')
```

执行 AC-18 会清空专用测试账号的全部历史记录。先从该测试账号已确认的会话中获取 `GET /api/auth/get-session` 返回的 `user.id`，用实际 ID 替换示例值，在构建前追加下面两项。脚本在写入测试数据前和清空前都会核对手机当前账号。

```powershell
$defines += '--dart-define=BODYTRACE_E2E_CLEAR=true'
$defines += '--dart-define=BODYTRACE_E2E_EXPECTED_USER_ID=专用测试账号ID'
```

验收结果写入 `build/integration_response_data.json`。

2026-12-03 在 PYB110 对线上专用账号完成验收。125.5g 记餐的预览与实际入账一致。模拟丢失首次餐次复制响应后，原编号重试依次收到 HTTP 201 和 200，目标只有一份条目且没有复制照片。清空历史前后，个人食物 ID 集合一致，最近食物和历史餐次列表均已清空。
