# 饭搭子共享小组件 · Apple APNs 推送配置与真机联调指南

> 本指南用于为 `../bodytrace` 后端配置 Apple APNs `.p8` 推送密钥，以及在 Xcode 中完成真机签名与双人联调验收。

---

## 一、1 分钟生成 Apple APNs `.p8` 推送密钥

1. 使用你的付费 **Apple Developer** 账号登录 [Apple Developer 后台](https://developer.apple.com/account/resources/authkeys/list)（`Certificates, Identifiers & Profiles → Keys`）。
2. 点击左上角 **`+`** 创建新密钥：
   - **Key Name**：填 `BodyTrace APNs Key`；
   - 勾选 **Apple Push Notifications service (APNs)**；
   - 点击 **Continue → Register**。
3. 页面会展示你的 **Key ID（10 位字符）**，点击 **Download** 下载 `.p8` 私钥文件（例如 `AuthKey_ABC1234567.p8`）。
   - **注意**：苹果只允许下载一次，请妥善保存到你的服务器私密目录或密码管理器，**绝不要提交到 Git 仓库**。
4. 在后台右上角或 **Membership Details** 查看你的 **Team ID（10 位字符）**。

---

## 二、在 `../bodytrace` 服务端配置环境变量与数据库迁移

### 1. 执行新增数据库表迁移
```bash
cd ../bodytrace
npm run db:migrate
```
该命令会自动应用 `drizzle/mysql/0019_buddy_widget_and_apns.sql`，创建 `bodytrace_buddy_invite`、`bodytrace_buddy_link`、`bodytrace_buddy_member`、`bodytrace_buddy_nudge` 与 `bodytrace_device_token` 5 张表。

### 2. 配置 `.env`
在服务器的 `.env` 中填入以下 4 项（重启 Next.js 进程即刻自动启用真实 APNs 推送，无需改代码）：

```dotenv
APNS_KEY_ID=你的10位KeyID
APNS_TEAM_ID=你的10位TeamID
APNS_BUNDLE_ID=com.aigcwe.bodytrace
# 方式一（推荐服务器部署）：指向本机只读权限（chmod 600）的 .p8 文件路径
APNS_PRIVATE_KEY_PATH=/etc/bodytrace/AuthKey_XXXXXXXXXX.p8
# 方式二（容器/平台环境变量）：直接填 PEM 内容，换行写成 \n
# APNS_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----"
```

> **沙盒 / 生产自动路由说明**：iOS 客户端在 Xcode Debug 真机编译时自动向后端上报 `apnsEnvironment: "sandbox"`，TestFlight / App Store 正式包自动上报 `"production"`，后端 `src/lib/apns.ts` 会自动匹配 `api.sandbox.push.apple.com` 与 `api.push.apple.com`，不会出现 `BadDeviceToken` 错配。

---

## 三、Xcode 真机签名核对（首次真机运行前）

已在代码中预先配置好 `Runner.entitlements`、`BodyTraceWidgetExtension.entitlements` 和 `Info.plist`，在 Xcode 打开 `ios/Runner.xcworkspace` 仅需确认：

1. **`Runner` Target → Signing & Capabilities**：
   - Team 选择你的付费 Apple Developer Team，确认 **Automatically manage signing** 勾选；
   - 确认包含 **Push Notifications**、**Background Modes（勾选 Remote notifications）**、**App Groups（`group.com.aigcwe.bodytrace`）** 与 **Keychain Sharing（`com.aigcwe.bodytrace.buddy`）**。
2. **`BodyTraceWidgetExtension` Target → Signing & Capabilities**：
   - 勾选同一 Team；
   - 确认包含 **App Groups（`group.com.aigcwe.bodytrace`）** 与 **Keychain Sharing（`com.aigcwe.bodytrace.buddy`）**。

---

## 四、双人真机验收清单

1. **绑定闭环**：账号 A 在「今日食光」顶栏点 **「搭子」** → 生成 6 位口令 → 账号 B 输入口令绑定 → 账号 A 锁屏即刻收到 APNs 绑定通知。
2. **添加桌面小组件**：两台 iPhone 长按主屏幕 → `+` → 搜索 `BodyTrace` → 添加 **「饭搭子食光」**（Medium 4×2 双栏明信片 或 Large 4×4 双浮卡）。
3. **实时晒饭与缩略图刷新**：账号 A 拍一张午饭照片并记餐 → 账号 B 不打开 App，几秒内桌面小组件自动静默刷新并展示账号 A 的圆角餐照与进度丝线。
4. **桌面原位提醒打卡（iOS 17+）**：账号 B 直接在桌面点击 **「提醒 TA ✦」**（或 Large 底部 3 枚快捷胶囊）→ 按钮原位切换 `✓ 已提醒` → 账号 A 锁屏弹出 APNs 提醒横幅，点击横幅直达「饭搭子空间」。
5. **隐私与清场验收**：
   - 账号 A 在「饭搭子空间」关闭「共享餐照缩略图」→ 账号 B 桌面小组件自动删图并无缝回退为写实白边食物贴纸；
   - 任一方点击「解除绑定」或退出登录 → 双方桌面小组件立刻回到未绑定引导态或未登录占位态。
