import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 登录页与设置页支持的合规协议文档类型。
enum LegalDocType {
  privacy,
  terms;

  /// 对应服务端 `GET /api/v1/legal` 响应中的字段键名。
  String get apiKey => switch (this) {
    LegalDocType.privacy => 'privacy',
    LegalDocType.terms => 'terms',
  };

  /// 对应公开网页的相对路径。
  String get webPath => switch (this) {
    LegalDocType.privacy => LegalConstants.privacyPath,
    LegalDocType.terms => LegalConstants.termsPath,
  };

  /// 页面与入口展示的中文简称。
  String get shortTitle => switch (this) {
    LegalDocType.privacy => '隐私政策',
    LegalDocType.terms => '用户协议',
  };
}

/// 离线兜底协议、云端接口解析与网页链接复用的单一数据源合规常量。
class LegalConstants {
  const LegalConstants._();

  // TODO(pre-release): 正式上架前确认并替换最终运营主体名称与官方联系邮箱
  static const String operatorName = 'BodyTrace（aigcwe.com）';

  // TODO(pre-release): 正式上架前确认并替换最终运营主体名称与官方联系邮箱
  static const String contactEmail = 'xuwudi404@outlook.com';

  static const String privacyPath = '/privacy';
  static const String termsPath = '/terms';
  static const String apiPath = '/api/v1/legal';
  static const String defaultEffectiveDate = '2026-12-09';
  static const String defaultUpdatedAt = '2026-12-10';
}

/// 合规文档中的单个带标题章节。
@immutable
class LegalSection {
  const LegalSection({
    required this.heading,
    required this.paragraphs,
  });

  final String heading;
  final List<String> paragraphs;

  factory LegalSection.fromJson(Map<String, dynamic> json) {
    final rawHeading = json['heading'];
    final heading = rawHeading is String ? rawHeading.trim() : '';
    final rawParagraphs = json['paragraphs'];
    final paragraphs = <String>[];
    if (rawParagraphs is List) {
      for (final item in rawParagraphs) {
        if (item is String) {
          final trimmed = item.trim();
          if (trimmed.isNotEmpty) {
            paragraphs.add(trimmed);
          }
        }
      }
    }
    return LegalSection(
      heading: heading,
      paragraphs: List<String>.unmodifiable(paragraphs),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'heading': heading,
    'paragraphs': paragraphs,
  };
}

/// 合规协议文档的完整结构化内容。
@immutable
class LegalDocumentContent {
  const LegalDocumentContent({
    required this.title,
    required this.effectiveDate,
    required this.updatedAt,
    required this.operatorName,
    required this.contactEmail,
    required this.sections,
  });

  final String title;
  final String effectiveDate;
  final String updatedAt;
  final String operatorName;
  final String contactEmail;
  final List<LegalSection> sections;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'effectiveDate': effectiveDate,
    'updatedAt': updatedAt,
    'operatorName': operatorName,
    'contactEmail': contactEmail,
    'sections': [for (final section in sections) section.toJson()],
  };
}

/// `GET /api/v1/legal` 的本机离线兜底文案与防御性解析器，
/// 披露范围与 `ios/Runner/PrivacyInfo.xcprivacy` 及 Apple Guideline 5.1.3 严格对齐。
class LegalDocuments {
  const LegalDocuments._();

  /// 返回指定协议类型的本机内置离线兜底内容。
  static LegalDocumentContent fallback(LegalDocType type) {
    return switch (type) {
      LegalDocType.privacy => _privacyFallback,
      LegalDocType.terms => _termsFallback,
    };
  }

  /// 安全解析 `GET /api/v1/legal` 响应载荷：
  /// `{ updatedAt, operatorName, contactEmail, privacy: { title, effectiveDate, updatedAt, sections: [{ heading, paragraphs }] }, terms: { ... } }`。
  ///
  /// 当响应载荷或目标协议缺失、格式异常或章节为空时返回 `null`，以便 UI 平滑保留 [fallback]。
  static LegalDocumentContent? tryParseApiPayload(
    dynamic raw,
    LegalDocType type,
  ) {
    dynamic decoded = raw;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) return null;
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return null;
      }
    }
    if (decoded is! Map) return null;

    final docRaw = decoded[type.apiKey];
    if (docRaw is! Map) return null;

    final title = _nonEmptyString(docRaw['title']);
    if (title == null) return null;

    final sectionsRaw = docRaw['sections'];
    if (sectionsRaw is! List || sectionsRaw.isEmpty) return null;

    final sections = <LegalSection>[];
    for (final item in sectionsRaw) {
      if (item is! Map) return null;
      final section = LegalSection.fromJson(Map<String, dynamic>.from(item));
      if (section.heading.isEmpty || section.paragraphs.isEmpty) {
        return null;
      }
      sections.add(section);
    }
    if (sections.isEmpty) return null;

    final fallbackDoc = fallback(type);
    final topUpdatedAt = _nonEmptyString(decoded['updatedAt']);
    final docUpdatedAt = _nonEmptyString(docRaw['updatedAt']);
    final docEffectiveDate = _nonEmptyString(docRaw['effectiveDate']);

    final updatedAt = docUpdatedAt ??
        topUpdatedAt ??
        docEffectiveDate ??
        fallbackDoc.updatedAt;
    final effectiveDate = docEffectiveDate ?? updatedAt;
    final operatorName = _nonEmptyString(docRaw['operatorName']) ??
        _nonEmptyString(decoded['operatorName']) ??
        LegalConstants.operatorName;
    final contactEmail = _nonEmptyString(docRaw['contactEmail']) ??
        _nonEmptyString(decoded['contactEmail']) ??
        LegalConstants.contactEmail;

    return LegalDocumentContent(
      title: title,
      effectiveDate: effectiveDate,
      updatedAt: updatedAt,
      operatorName: operatorName,
      contactEmail: contactEmail,
      sections: List<LegalSection>.unmodifiable(sections),
    );
  }

  static String? _nonEmptyString(dynamic value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static const LegalDocumentContent _privacyFallback = LegalDocumentContent(
    title: 'BodyTrace 隐私政策',
    effectiveDate: LegalConstants.defaultEffectiveDate,
    updatedAt: LegalConstants.defaultUpdatedAt,
    operatorName: LegalConstants.operatorName,
    contactEmail: LegalConstants.contactEmail,
    sections: <LegalSection>[
      LegalSection(
        heading: '一、引言与适用范围',
        paragraphs: <String>[
          '欢迎使用 BodyTrace（以下简称“本应用”）。本应用由 ${LegalConstants.operatorName} 提供运营与技术支持。我们深知饮食、身体指标与生活记录属于高度私密的个人信息，始终遵循“最小必要、端侧优先、透明可控、绝不追踪广告”的原则保护您的隐私权益。',
          '本政策如实说明您在注册登录、记录饮食与餐次照片、追踪身体变化、连接 Apple HealthKit 与桌面/锁屏小组件、管理每日补剂与力量训练、以及使用自带密钥（BYOK）AI 营养估算功能时，我们如何收集、存储、使用与删除相关数据。本政策披露内容与 iOS 隐私清单（PrivacyInfo.xcprivacy）严格保持一致，本应用不进行任何跨应用或第三方广告追踪（NSPrivacyTracking 为 false）。',
        ],
      ),
      LegalSection(
        heading: '二、我们收集与处理的个人信息',
        paragraphs: <String>[
          '1. 账号与身份核验信息（手机号 / 电子邮箱）：当您使用中国大陆手机号短信验证码或电子邮箱密码注册登录时，我们会收集您的手机号码或邮箱地址及登录会话令牌（Bearer Token），仅用于身份认证、防刷限流与跨设备同步个人记录。手机号登录且未绑定真实邮箱的账号，系统内部生成的 .invalid 占位标识仅用于数据库唯一性校验，绝不对外展示或发送邮件。',
          '2. 饮食、营养与个人档案数据：包括您主动录入的餐次食物名称、食用克数、热量与宏量营养素快照、个人食物库、每日热量与宏量目标，以及昵称、性别、身高、目标体重等可选基础资料。所有业务日期统一按 Asia/Shanghai（UTC+8）规范化存储，避免跨时区旅行造成记录错位。',
          '3. 健康与运动健身数据（身体指标 / 补剂 / 力量训练）：包括您主动记录或确认导入的体重、体脂率、晨间与夜间收缩压/舒张压及脉搏、每日补剂清单与打卡状态、力量训练动作库及训练组数/重量/次数日志。上述健康与健身数据仅用于为您生成个人趋势折线与习惯统计，不会共享给任何广告商或数据经纪商。',
          '4. 演示模式说明：若您在登录页选择“先用贴纸演示数据逛逛”，所有操作仅保存在当前设备内存中，不会向服务端上传任何个人数据。',
        ],
      ),
      LegalSection(
        heading: '三、餐次照片、端侧离线抠图与云端对象存储',
        paragraphs: <String>[
          '1. 相机与相册权限：仅当您主动点击“一拍即贴”拍摄餐照或从系统相册挑选餐食图片时，本应用才会请求相机或照片访问权限；您可随时在系统设置中撤回授权，撤回后不影响文字记餐、搜库与身体记录功能。',
          '2. 端侧离线贴纸抠图：本应用标志性的“白边美食贴纸”完全在您的设备本机离线计算完成——iOS 设备调用系统原生 Apple Vision 框架，Android 设备运行内置离线 U²-Netp 模型。抠图过程无需将未确认原图发送至第三方视觉裁剪服务，生成的贴纸缓存按账号隔离保存在本机应用沙盒中。',
          '3. 云端加密存储与清理：您确认保存至餐次的压缩照片与缩略图通过 HTTPS 传输并存储于腾讯云对象存储（COS），仅通过与您账号绑定的受控访问链接供您本人查看。您可随时在应用内删除单张餐照，或通过“清空全部历史记录”一键同步清除云端照片对象。',
        ],
      ),
      LegalSection(
        heading: '四、本机加密 BYOK AI 密钥与模型直连说明',
        paragraphs: <String>[
          '1. 密钥仅存本机，绝不上传服务端：本应用的 AI 营养估算与看图估卡采用“自带 API Key（BYOK）”架构。您自行填写的 DeepSeek 官方 API Key 或 OpenAI 兼容多模态端点密钥，仅加密保存在当前设备的系统级安全存储（iOS Keychain / Android 安全存储，即 SecureKeyValueStore）中，绝不上传、中转、记录或备份至 BodyTrace 服务端，亦不会写入明文调试日志。',
          '2. 设备直连第三方模型服务：当您主动发起 AI 文字估卡或选择携带压缩参考餐照进行看图估卡时，网络请求由您的设备直接发送至您所配置的模型服务商（如 api.deepseek.com 或您指定的 HTTPS 兼容端点）。对应模型服务商对请求内容的处理适用其自身隐私政策；AI 返回的营养数据仅为待核对草稿，需经您确认后才会写入您的饮食手账。',
          '3. 登出即擦除：当您退出当前账号、切换服务端地址或提交账号注销申请时，本机安全存储中的 AI API Key 将被立即清除。',
        ],
      ),
      LegalSection(
        heading: '五、Apple HealthKit 健康同步（5.1.3 承诺）与桌面/锁屏小组件',
        paragraphs: <String>[
          '1. Apple HealthKit 只读健康数据接入：仅当您在 iOS 设备上主动开启健康同步并明确授予 Apple Health（HealthKit）读取权限后，本应用才会在设备本地只读访问：（1）活动与能量消耗数据（活动能量消耗、静息/基础能量消耗、步数及体能训练记录），仅在端侧结合当日饮食摄入计算并展示每日热量收支（缺口/平衡/盈余）参考；（2）身体测量数据（体重、体脂率、收缩压与舒张压），仅用于生成待导入预览，在您本人明确点击确认后才导入个人健康手账。您可随时在 iOS“设置 → 健康 → 数据访问与设备”中撤回授权。',
          '2. Apple App Store 5.1.3 专项隐私承诺：通过 Apple HealthKit 读取的所有健康与运动数据绝不用于广告宣传、精准营销或数据挖掘，绝不发送给第三方 AI 模型，也绝不出售或共享给任何第三方广告商及数据经纪商。',
          '3. iOS 桌面与锁屏小组件（WidgetKit & App Group）：桌面与锁屏小组件仅通过本机 App Group 本地共享沙盒存储非敏感的每日摘要数字（如当日热量进度、宏量营养素、补剂打卡进度、最新体重与热量收支摘要），绝不存储任何登录会话令牌（Token）或 AI API Key，并在您退出登录、会话失效、清空记录或提交注销申请时立即清空。',
          '4. 可选的 1 对 1「饭搭子」共享小组件与 Apple APNs 推送：当您主动通过 6 位邀请码绑定一位专属饭搭子后，双方仅在绑定期间互相共享当日饮食记录与餐次打卡状态，绝不共享体重、体脂率、血压、手机号、邮箱或 AI 密钥；您可随时单独关闭「餐照缩略图」或「具体热量数值」共享，或一键解除绑定。为实现「提醒打卡」通知横幅与桌面小组件静默刷新，服务端会通过苹果原生 APNs 通道向您已注册的 iOS 设备发送推送（不接入任何第三方商业推送画像 SDK），并向设备签发仅限搭子小组件使用的受限刷新凭证（加密存于 iOS Shared Keychain，绝不写入明文 UserDefaults）；在解绑、退出登录、会话失效或提交账号注销申请时，相关推送令牌、受限凭证与本机搭子缩略图缓存均会立即清空。',
        ],
      ),
      LegalSection(
        heading: '六、本地推送提醒、离线缓存与设备 API 访问',
        paragraphs: <String>[
          '1. 补剂本地通知：补剂昼夜提醒完全基于设备本机本地通知（Local Notifications）按您设定的时段在本地触发，不依赖营销推送通道。仅在您首次开启提醒开关时才会申请系统通知权限；退出登录或申请注销账号时，系统将立即取消全部已注册的本地提醒通知。',
          '2. 弱网离线只读快照：为保障地铁、地下室或飞行模式下的顺畅查阅，本应用会在私有沙盒目录按账号哈希隔离缓存近 7 天非敏感展示快照（缓存前自动剥离所有带签名的餐照 URL），并在登出、会话失效（HTTP 401）、清空记录或申请注销时彻底删除。',
          '3. 系统必需 API 声明：本应用访问系统偏好存储（UserDefaults / SharedPreferences）、文件时间戳（FileTimestamp）与系统启动时间（SystemBootTime），仅用于持久化浅色/深色外观、提醒偏好与桌面小组件脱敏摘要、维护本机贴纸缓存及计算本地请求耗时，不用于设备指纹识别。',
        ],
      ),
      LegalSection(
        heading: '七、数据自主管理与 7 天冷静期账号注销',
        paragraphs: <String>[
          '1. 查阅、修改与清空记录：您可随时在应用内编辑或删除单条饮食、餐照、身体指标、补剂与训练记录，也可在“设置与账号 → 清空全部历史记录”中一键清空全部历史流水（同时保留个人食物库、补剂配置与每日目标，并立即清空桌面/锁屏小组件摘要快照）。',
          '2. 账号注销与 7 天冷静期规则：您可在“设置与账号 → 注销账号”中随时提交注销申请，全程无人工审核阻碍：\n'
              '（1）即时下线与本机清场：提交注销申请后，服务端立即吊销您账号下的全部登录会话（所有历史 Token 即刻返回 401 失效），客户端同步退出登录并彻底清除本机登录凭证、本机 AI API Key、贴纸缓存、离线快照缓存、桌面/锁屏小组件（App Group）本地摘要及已调度的本地补剂提醒通知；\n'
              '（2）7 天注销冷静期与自动恢复：自提交申请起 7 天（168 小时）内为防误触冷静期，期间您的云端历史记录暂作锁定保留；若您在 7 天内使用原手机号或原邮箱重新登录，系统将自动撤销注销申请并完整恢复账号数据；\n'
              '（3）期满正式封存与号码释放：满 7 天未重新登录的，系统将正式完成账号封存注销，立即释放所绑定的手机号与邮箱、清除残余认证凭据，并自动解除好友/桌面小组件等关联绑定关系。此后使用同一手机号或邮箱再次登录将创建全新的独立账号，与已封存记录完全隔离。',
        ],
      ),
      LegalSection(
        heading: '八、非医疗健康参考声明与联系我们',
        paragraphs: <String>[
          '1. 非医疗用途提示：本应用内的食物热量与营养参考值、AI 估算草稿、TDEE 与每日热量收支参考、体重/体脂率/血压趋势折线与补剂提醒仅供日常健康生活自我记录参考，不构成任何医疗诊断、临床营养处方或治疗建议。如有疾病管理或特殊生理阶段需求，请遵从执业医师指导。',
          '2. 隐私联络与修订通知：如您对本隐私政策、个人信息查阅/更正/注销有任何疑问或申诉，请发送邮件至 ${LegalConstants.contactEmail} 与我们联系，我们将在核验身份后及时予以处理与回复。政策发生重要变更时，我们将通过应用内条款页更新生效日期并向您透明公示。',
        ],
      ),
    ],
  );

  static const LegalDocumentContent _termsFallback = LegalDocumentContent(
    title: 'BodyTrace 用户协议',
    effectiveDate: LegalConstants.defaultEffectiveDate,
    updatedAt: LegalConstants.defaultUpdatedAt,
    operatorName: LegalConstants.operatorName,
    contactEmail: LegalConstants.contactEmail,
    sections: <LegalSection>[
      LegalSection(
        heading: '一、协议确认与服务说明',
        paragraphs: <String>[
          '欢迎使用由 ${LegalConstants.operatorName} 开发并运营的 BodyTrace 个人饮食、补剂、身体指标与力量训练手账服务（以下简称“本服务”）。当您通过手机号验证码、邮箱密码登录或实际使用本服务时，即表示您已充分阅读、理解并同意遵守本《用户协议》及《BodyTrace 隐私政策》。',
          '本服务致力于提供克制、轻盈、无焦虑营销的日常健康生活记录工具，核心能力涵盖每日食光与餐照白边贴纸、个人食物库与中国食物成分表查询、自带密钥（BYOK）AI 营养草稿估算、每日补剂打卡与本地提醒、身体变化趋势及力量训练日志。',
        ],
      ),
      LegalSection(
        heading: '二、账号注册、使用安全与业务时区约定',
        paragraphs: <String>[
          '1. 账号资质与保管：您应使用本人合法持有的手机号或电子邮箱注册并登录本服务，妥善保管短信验证码、登录密码与设备解锁权限，不得冒用他人身份或恶意批量注册、调用验证码接口。因您自身保管不善导致的账号操作后果由您自行承担。',
          '2. 统一业务时区与防未来写入：为确保跨地域出行时的饮食、补剂打卡与身体测量连续准确，本服务所有日常业务日期统一以 Asia/Shanghai（UTC+8）为基准计算，且不支持预先写入未来业务日期的打卡或测量流水。',
        ],
      ),
      LegalSection(
        heading: '三、用户内容规范与餐照存储规则',
        paragraphs: <String>[
          '1. 内容所有权：您在本服务中原创录入的饮食流水、餐次照片、个人食物条目、身体指标与训练记录的知识产权与个人信息权益归您本人所有；您授权我们在提供跨设备同步、备份与端内展示所必需的范围内存储与处理上述数据。',
          '2. 合法合规使用：您不得利用餐次照片上传、食物命名或备注功能制作、上传、存储任何违反法律法规、侵犯他人合法权益、含有恶意代码或违背公序良俗的内容，亦不得对本服务接口实施逆向工程、自动化爬虫或拒绝服务攻击。',
        ],
      ),
      LegalSection(
        heading: '四、自带密钥（BYOK）AI 功能特别约定',
        paragraphs: <String>[
          '1. 第三方服务关系：本服务支持您在本机安全存储中配置属于您本人的 DeepSeek 官方或 OpenAI 兼容多模态模型 API Key。相关 API 调用额度、计费结算、速率限制及服务可用性均由您所选择的第三方模型服务商独立决定与提供，BodyTrace 不代收模型调用费用，亦不截留您的 API Key。',
          '2. AI 草稿核对责任：受限于烹饪方式、食材配比与拍摄光线差异，大语言模型与视觉模型生成的克数、热量及三大营养素数值仅作辅助录入草稿，可能存在估算偏差。请您在点击确认入账前结合实际情况审慎核对。',
        ],
      ),
      LegalSection(
        heading: '五、非医疗健康参考免责声明（重要）',
        paragraphs: <String>[
          '1. 非医疗器械与非诊疗意见：BodyTrace 并非医疗器械，亦不提供任何医疗诊疗服务。应用内展示的食物营养数据、TDEE 每日热量与宏量建议、体重/体脂率/晨夜间血压变化曲线、补剂服用提醒及力量训练统计，均仅供健康人群日常自我记录与生活方式参考，绝不能替代执业医师、临床营养师或药师的专业诊断与医嘱。',
          '2. 风险自担与就医提示：若您患有高血压、心血管疾病、糖尿病、肾脏疾病、进食障碍，或处于孕期、哺乳期、术后康复及未成年生长发育阶段，在调整热量摄入、服用膳食补充剂或开展力量训练前务必咨询专业医生。若出现血压异常波动、身体不适或运动损伤，请立即停止相关计划并及时线下就医。',
        ],
      ),
      LegalSection(
        heading: '六、账号注销、7 天冷静期与服务变更',
        paragraphs: <String>[
          '1. 自主注销与 7 天冷静期：您可随时在“设置与账号 → 注销账号”发起注销申请。提交申请后，当前账号全部会话即刻下线，本机存储的凭证、AI 密钥、缓存与本地提醒将立即清空，并进入 7 天注销冷静期：\n'
              '• 7 天内重新登录原账号的，视为撤回注销申请，账号及历史记录自动恢复；\n'
              '• 满 7 天未登录的，账号正式封存归档，所绑定的手机号与电子邮箱即刻释放，好友/小组件等关联绑定关系同步解除；此后以同一手机号或邮箱再次登录将生成全新账号，无法再找回原已封存账号的数据。',
          '2. 服务演进与协议更新：我们可能根据功能迭代或合规要求适时修订本协议，并在应用内更新“最近更新”日期。若您对本协议有任何意见或建议，欢迎随时联系 ${LegalConstants.contactEmail}。',
        ],
      ),
    ],
  );
}
