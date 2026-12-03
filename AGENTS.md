# BodyTrace Flutter 仓库协作约定

- 沟通与新增项目文档默认使用中文，Dart 代码标识符沿用英文命名。
- 视觉与组件改动前先阅读 [docs/design.md](docs/design.md)，严格遵守「去边框、顶部粉彩渐变、写实白边贴纸主角、空气感无框数字、克制炭黑胶囊」五条铁律；颜色、渐变与阴影统一从 `BodyTraceTokens` 读取，不硬编码散落色值。
- 接口与数据结构严格对齐后端仓库 `d:\code\bodytrace\docs\BodyTrace_API_Reference.md`：
  - 使用 `Authorization: Bearer <token>`，不伪造 `Origin` 头。
  - 业务日期统一使用 `BizDate`（`Asia/Shanghai` UTC+8），不直接拿设备本地时区拼日期，拒绝未来日期写入。
  - 身体指标写入保持 `kind` 字段互斥、带 UUID `requestId`，修改/删除携带 `version`；缺失日期折线断开不补零。
  - 个人资料 `PUT /api/v1/profile` 不回传冲突的 `weightKg`；不展示 `.invalid` 内部占位邮箱。
  - DeepSeek API Key 仅保存在 `SecureKeyValueStore` 本机安全存储中，不上传 BodyTrace 服务端。
- 代码改动完成后必须通过 `flutter analyze` 与 `flutter test`。
