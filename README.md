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
│       ├── supplements/             # 06 每日补剂（今日打卡/一键批次打完/14 天点阵月历/临时服用）
│       └── profile/                 # 07 我的与目标 & 08 档案与设置（本机 DeepSeek Key / 清空记录）
└── test/                            # 接口契约、时区/营养计算与全流程 Widget 测试
```

## 快速运行

```bash
# 1. 安装依赖
flutter pub get

# 2. 在浏览器预览（自动按手机宽度居中，适合在 Windows 快速看效果）
flutter run -d chrome

# 3. 连接主力 Android 真机（默认直连线上 https://www.aigcwe.com）
flutter run

# 如需改连本地开发机，可通过 dart-define 覆盖地址
flutter run --dart-define=BODYTRACE_API_URL=http://127.0.0.1:3000
```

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

## 后续阶段规划

- **阶段 2（一拍即贴 & 拍照上传）**：接入 `image_picker` / `camera` 与真实餐照 multipart 上传，并在 iOS（Vision `VNGenerateForegroundInstanceMaskRequest`）与 Android（ML Kit Subject Segmentation）原生层实现 `com.bodytrace/sticker_cutout` 通道。
- **阶段 2（AI 营养草稿）**：直连本机保存的 DeepSeek Key（`https://api.deepseek.com`）生成可核对营养草稿。
- **阶段 3（iOS 付费体验打磨）**：接入 `health`（Apple HealthKit / Android Health Connect）、`home_widget`（iOS WidgetKit 桌面与锁屏小组件）和 `purchases_flutter`（RevenueCat Apple IAP 订阅）。

## 验证命令

```bash
flutter analyze
flutter test
```

PYB110 真机验收需先在手机登录指向 `https://www.aigcwe.com` 的专用测试账号。以下命令会写入测试数据。

```bash
flutter drive -d <设备ID> --keep-app-running --driver=test_driver/slice_a_driver.dart --target=integration_test/slice_a_device_test.dart --dart-define=BODYTRACE_E2E_WRITE=true
```

执行 AC-18 会清空专用测试账号的全部历史记录。请先从该测试账号已确认的会话中获取 `GET /api/auth/get-session` 返回的 `user.id`，将下面两个参数一并追加到上述命令，并将示例值替换为实际 ID。脚本在写入测试数据前和清空前都会核对手机当前账号。

```bash
--dart-define=BODYTRACE_E2E_CLEAR=true --dart-define=BODYTRACE_E2E_EXPECTED_USER_ID=专用测试账号ID
```

验收结果写入 `build/integration_response_data.json`。结束后运行 `flutter run -d <设备ID> -t lib/main.dart` 覆盖安装日常版本，保留手机登录态。

2026-12-03 在 PYB110 对线上专用账号完成验收。125.5g 记餐的预览与实际入账一致。模拟丢失首次餐次复制响应后，原编号重试依次收到 HTTP 201 和 200，目标只有一份条目且没有复制照片。清空历史前后，个人食物 ID 集合一致，最近食物和历史餐次列表均已清空。
