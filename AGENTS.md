# BodyTrace Flutter 仓库协作约定

- 沟通、新增项目文档以及新增/修改的 Dart 代码文档注释（`///`）与关键逻辑行内注释（`//`）均使用清晰中文；Dart 代码标识符沿用英文命名。
- 视觉与组件规范（改动前必读 [docs/design.md](docs/design.md)）：
  - 严格遵守「去边框、顶部粉彩渐变、写实白边贴纸主角、空气感无框数字、克制炭黑胶囊」五条铁律；颜色、渐变与阴影统一从 `BodyTraceTokens` 读取（不硬编码散落色值），同时兼容浅色与暗夜模式。
  - 未上线的 Pro 占位入口统一受 `AppConfig.enableProPreview`（默认 `false`）门控，避免暴露「筹备中」占位。
- 架构与性能红线（对齐 [test/step12_architecture_and_rebuild_test.dart](test/step12_architecture_and_rebuild_test.dart)）：
  - `lib/core/state/` 与 `lib/features/` 单文件严格控制在 `<= 600` 行，页面按 `*_screen.dart`（编排层）+ `widgets/` + `sheets/` 拆分。
  - 禁止整对象 `ref.watch(bodyTraceControllerProvider)`，统一使用细粒度 `.select(...)`（严禁在 `.select` 内新建 `List`/`Map`/`Set` 字面量）或订阅 `session_lifecycle.dart` 中的业务域 `*SliceProvider`。
  - 外部服务（本地推送、离线缓存、小组件、健康同步）统一监听 `sessionLifecycleProvider`（`sessionEpoch` / `dataClearEpoch`）响应会话切换与清场。
- 接口、隐私与合规严格对齐同级后端仓库 `../bodytrace/docs/BodyTrace_API_Reference.md`：
  - 使用 `Authorization: Bearer <token>`，不伪造 `Origin` 头；业务日期统一使用 `BizDate`（`Asia/Shanghai` UTC+8），不直接拿设备本地时区拼日期，拒绝未来日期写入。
  - 身体指标写入保持 `kind` 字段互斥、带 UUID `requestId`，修改/删除携带 `version`（支持 `0 kg` 自重训练，缺失日期折线断开不补零）。
  - 个人资料 `PUT /api/v1/profile` 不回传只读/冲突的 `weightKg` 与 `deletionRestoredAt`；不展示 `.invalid` 内部占位邮箱。
  - AI API Key（DeepSeek 官方及兼容视觉端点 BYOK）仅存本机 `SecureKeyValueStore`，绝不上传 BodyTrace 服务端；登出 / 401 / 7 天冷静期注销（`DELETE /api/v1/account`）/ 切换服务端时必须同步清空本机 Token、AI Key、贴纸缓存、`LocalSnapshotCache` 离线快照与本地推送。
- 代码改动完成后必须通过 `flutter analyze` 与 `flutter test`。
