import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../ai/deepseek_config_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/profile_models.dart';
import '../../core/network/api_client.dart';
import '../../core/network/debug_log_store.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/debug_log_sheet.dart';
import '../../core/widgets/open_air_stat.dart';
import '../../core/widgets/segmented_pill.dart';
import '../../core/widgets/sticker_hero.dart';
import '../foods/food_library_screen.dart';
import '../workouts/workouts_screen.dart';

enum _ProfileView { goals, settings }

/// Screens 07 (我的与目标) & 08 (档案与设置) on `wash-lavender`.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  _ProfileView _view = _ProfileView.goals;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final user = state.user;
    final goals = state.goals;
    final profile = state.profile;

    return RefreshIndicator(
      color: tokens.charcoal,
      onRefresh: () =>
          ref.read(bodyTraceControllerProvider.notifier).refreshAll(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 118),
        children: [
          // Identity header with linen journal sticker
          Row(
            children: [
              const StickerHero(
                assetPath: StickerAssets.profile,
                size: 86,
                showSparkles: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.name ?? 'BodyTrace 用户',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      user?.displayAccountLabel ?? '未登录',
                      style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.card.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        state.isDemo ? '本地贴纸演示模式' : '已同步 BodyTrace 云端',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.lavender,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Center(
            child: SegmentedPill<_ProfileView>(
              selected: _view,
              onChanged: (next) => setState(() => _view = next),
              items: const [
                (_ProfileView.goals, '每日目标'),
                (_ProfileView.settings, '档案与设置'),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_view == _ProfileView.goals) ...[
            // Screen 07 · Daily goals card
            AiryCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    '每日热量目标（基础目标）',
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _RoundStepperButton(
                        icon: Icons.remove_rounded,
                        onTap: () => _stepCalories(goals, -50),
                      ),
                      const SizedBox(width: 22),
                      Column(
                        children: [
                          Text(
                            '${goals.calories}',
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                              fontFeatures: AppTheme.tabularNums,
                            ),
                          ),
                          Text(
                            'kcal / 天',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.inkMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 22),
                      _RoundStepperButton(
                        icon: Icons.add_rounded,
                        onTap: () => _stepCalories(goals, 50),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OpenAirStat(
                          label: '蛋白质',
                          value: '${goals.protein}g',
                          align: CrossAxisAlignment.center,
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '碳水',
                          value: '${goals.carbs}g',
                          align: CrossAxisAlignment.center,
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '脂肪',
                          value: '${goals.fat}g',
                          align: CrossAxisAlignment.center,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: () => _editMacroGoals(goals),
                    style: TextButton.styleFrom(
                      backgroundColor: tokens.pill,
                      foregroundColor: tokens.inkPrimary,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
                    child: const Text(
                      '调整三大营养素目标',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Body foundation card
            AiryCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '身体基础资料',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _editProfile(profile),
                        child: Text(
                          '编辑',
                          style: TextStyle(
                            fontSize: 13,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OpenAirStat(
                          label: '性别',
                          value: profile.genderLabel,
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '身高',
                          value: profile.heightCm == null
                              ? '未填写'
                              : '${NutritionMath.formatNumber(profile.heightCm!)} cm',
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: 'BMI',
                          value: profile.bmi == null
                              ? '未计算'
                              : profile.bmi!.toStringAsFixed(1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OpenAirStat(
                          label: '当前体重（同步测量）',
                          value: profile.weightKg == null
                              ? '未记录'
                              : '${profile.weightKg!.toStringAsFixed(1)} kg',
                        ),
                      ),
                      Expanded(
                        child: OpenAirStat(
                          label: '目标体重',
                          value: profile.targetWeightKg == null
                              ? '未设置'
                              : '${profile.targetWeightKg!.toStringAsFixed(1)} kg',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else ...[
            // Screen 08 · Settings (3 airy cards)
            AiryCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                children: [
                  if (kDebugMode) ...[
                    _SettingsRow(
                      title: 'BodyTrace 服务端地址',
                      subtitle: state.baseUrl,
                      onTap: () => _editServerUrl(state.baseUrl),
                    ),
                    const Divider(),
                  ] else if (state.baseUrl != AppConfig.defaultBaseUrl()) ...[
                    _SettingsRow(
                      title: '恢复默认服务端',
                      subtitle: state.baseUrl,
                      onTap: () => _saveServerUrl(AppConfig.defaultBaseUrl()),
                    ),
                    const Divider(),
                  ],
                  _SettingsRow(
                    title: 'DeepSeek 本机 API Key',
                    subtitle: state.deepSeekKeyConfigured
                        ? '已加密保存在本机 · 直连 DeepSeek 官方'
                        : '未配置 · 仅本机直连 api.deepseek.com',
                    onTap: _editDeepSeekKey,
                  ),
                  const Divider(),
                  _SettingsRow(
                    title: '我的食物库',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const FoodLibraryScreen()),
                    ),
                  ),
                  const Divider(),
                  _SettingsRow(title: '力量训练', onTap: () => openWorkouts(context)),
                ],
              ),
            ),
            const SizedBox(height: 12),

            AiryCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                children: [
                  const _SettingsRow(
                    title: '饮食业务时区',
                    subtitle: 'Asia/Shanghai（避免跨时区错位）',
                  ),
                  const Divider(),
                  const _SettingsRow(
                    title: '一拍即贴端侧抠图引擎',
                    subtitle: 'Android 使用本地 U²-Netp，iOS 17 及以上使用 Vision',
                  ),
                  if (kDebugMode) ...[
                    const Divider(),
                    ListenableBuilder(
                      listenable: DebugLogStore.instance,
                      builder: (ctx, _) => _SettingsRow(
                        title: '接口调试日志（Debug）',
                        subtitle:
                            '已记录 ${DebugLogStore.instance.entries.length} 条脱敏 HTTP 请求',
                        onTap: () => showDebugLogSheet(ctx),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            AiryCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Column(
                children: [
                  _SettingsRow(
                    title: '清空全部历史记录',
                    titleColor: tokens.coral,
                    subtitle: '保留个人食物库、补剂配置与每日目标',
                    onTap: _confirmClearRecords,
                  ),
                  const Divider(),
                  _SettingsRow(
                    title: state.isDemo ? '返回登录页（连接真实账号）' : '退出当前账号',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref.read(bodyTraceControllerProvider.notifier).signOut();
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _stepCalories(DailyGoals current, int delta) async {
    final nextCal = (current.calories + delta).clamp(500, 8000);
    HapticFeedback.selectionClick();
    try {
      await ref
          .read(bodyTraceControllerProvider.notifier)
          .saveGoals(current.copyWith(calories: nextCal));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存目标失败：$error')),
      );
    }
  }

  Future<void> _editMacroGoals(DailyGoals current) async {
    final tokens = context.tokens;
    final pCtrl = TextEditingController(text: '${current.protein}');
    final cCtrl = TextEditingController(text: '${current.carbs}');
    final fCtrl = TextEditingController(text: '${current.fat}');

    final updated = await showModalBottomSheet<DailyGoals>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '三大营养素每日目标',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: pCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '蛋白质',
                      suffixText: 'g',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: cCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '碳水',
                      suffixText: 'g',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: fCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '脂肪',
                      suffixText: 'g',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final p = int.tryParse(pCtrl.text.trim());
                final c = int.tryParse(cCtrl.text.trim());
                final f = int.tryParse(fCtrl.text.trim());
                if (p == null || c == null || f == null) return;
                Navigator.of(ctx).pop(
                  current.copyWith(
                    protein: p.clamp(0, 600),
                    carbs: c.clamp(0, 1200),
                    fat: f.clamp(0, 500),
                  ),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: tokens.charcoal,
                foregroundColor: tokens.inkOnDark,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: const StadiumBorder(),
              ),
              child: const Text('保存目标'),
            ),
          ],
        ),
      ),
    );

    if (updated == null || !mounted) return;
    await ref.read(bodyTraceControllerProvider.notifier).saveGoals(updated);
  }

  Future<void> _editProfile(UserProfile current) async {
    final tokens = context.tokens;
    var gender = current.gender;
    final formKey = GlobalKey<FormState>();
    var saving = false;
    String? saveError;
    var height = current.heightCm;
    var targetWeight = current.targetWeightKg;

    String? validateNumber(String? raw, int min, int max) {
      final text = raw?.trim() ?? '';
      if (text.isEmpty) return null;
      final value = double.tryParse(text);
      if (value == null || !value.isFinite || value < min || value > max) {
        return '请输入 $min–$max 的数值';
      }
      return null;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Form(
        key: formKey,
        child: StatefulBuilder(
          builder: (ctx, setModalState) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '编辑身体资料（留空表示未填写）',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (code, label) in const [
                      ('female', '女'),
                      ('male', '男'),
                      ('other', '其他'),
                      (null, '留空'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: gender == code,
                        showCheckmark: false,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        selectedColor: tokens.charcoal,
                        backgroundColor: tokens.pill,
                        labelStyle: TextStyle(
                          color: gender == code
                              ? tokens.inkOnDark
                              : tokens.inkPrimary,
                        ),
                        onSelected: saving
                            ? null
                            : (_) => setModalState(() => gender = code),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: current.heightCm?.toString() ?? '',
                        enabled: !saving,
                        validator: (raw) => validateNumber(raw, 50, 280),
                        onSaved: (raw) =>
                            height = double.tryParse(raw?.trim() ?? ''),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: '身高',
                          suffixText: 'cm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        initialValue: current.targetWeightKg?.toString() ?? '',
                        enabled: !saving,
                        validator: (raw) => validateNumber(raw, 20, 500),
                        onSaved: (raw) =>
                            targetWeight = double.tryParse(raw?.trim() ?? ''),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: '目标体重',
                          suffixText: 'kg',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (saveError != null)
                  Text(saveError!, style: TextStyle(color: tokens.coral)),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          formKey.currentState!.save();
                          final next = current.copyWith(
                            gender: gender,
                            heightCm: height,
                            targetWeightKg: targetWeight,
                          );
                          setModalState(() {
                            saving = true;
                            saveError = null;
                          });
                          try {
                            await ref
                                .read(bodyTraceControllerProvider.notifier)
                                .saveProfile(next);
                            if (ctx.mounted &&
                                ModalRoute.of(ctx)?.isCurrent == true) {
                              Navigator.of(ctx).pop();
                            }
                          } catch (error) {
                            if (!ctx.mounted) return;
                            setModalState(() {
                              saving = false;
                              saveError = error is ApiException
                                  ? error.message
                                  : '资料保存失败，请重试。';
                            });
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.charcoal,
                    foregroundColor: tokens.inkOnDark,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('保存资料'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editServerUrl(String current) async {
    final ctrl = TextEditingController(text: current);
    final tokens = context.tokens;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.card,
        title: const Text('BodyTrace 服务端地址'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://your-domain.com'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (saved == null || saved.isEmpty || !mounted) return;
    await _saveServerUrl(saved);
  }

  Future<void> _saveServerUrl(String url) async {
    final state = ref.read(bodyTraceControllerProvider);
    final target = AppConfig.serverUri(AppConfig.normalizeBaseUrl(url));
    if (state.isAuthenticated &&
        target != null &&
        target.origin != Uri.parse(state.baseUrl).origin) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: ctx.tokens.card,
          title: const Text('切换服务端？'),
          content: Text(
            '切换到 ${target.origin} 将退出当前账号，并清除本机 DeepSeek 密钥、贴纸缓存和待核对餐照的本地原图。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: ctx.tokens.coral),
              child: const Text('确认切换'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      await ref.read(bodyTraceControllerProvider.notifier).updateBaseUrl(url);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }

  Future<void> _editDeepSeekKey() => showDeepSeekConfig(context);

  Future<void> _confirmClearRecords() async {
    final tokens = context.tokens;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.card,
        title: const Text('清空全部历史记录？'),
        content: const Text(
          '将删除饮食记录、餐次照片、身体指标、补剂服用记录与力量训练打卡。个人食物库、补剂配置、训练动作清单、每日目标和基础资料会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: tokens.coral),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    late final ClearRecordsResult result;
    try {
      result = await ref.read(bodyTraceControllerProvider.notifier).clearAllRecords();
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '清空失败，请稍后重试。';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已清空：饮食 ${result.mealEntries} · 指标 ${result.measurements} · 补剂 ${result.supplementIntakes} · 训练 ${result.workoutLogs}',
        ),
      ),
    );
  }
}

class _RoundStepperButton extends StatelessWidget {
  const _RoundStepperButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: tokens.pill,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: tokens.inkPrimary),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    this.subtitle,
    this.titleColor,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Color? titleColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: titleColor ?? tokens.inkPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                    ),
                  ],
                ],
              ),
            ),
            if (onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: tokens.inkMuted,
              ),
          ],
        ),
      ),
    );
  }
}
