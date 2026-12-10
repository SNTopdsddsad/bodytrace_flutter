/// Step 10 · 身体变化页「每日热量差 & Apple 健康同步」无边框呼吸卡片。
///
/// 架构与性能红线：
/// - 将 `healthSyncControllerProvider` 的细粒度 `.select(...)` 订阅完全隔离在本子组件内部，
///   确保父级 `BodyScreen`（`BodyScreen.debugBuildCount`）及其他 3 个保活根 Tab 在记餐或
///   刷新健康数据时保持 **0 次无关重建**；
/// - 不支持 HealthKit 的设备直接返回 `const SizedBox.shrink()`；
/// - 遵循 `docs/design.md` 五条视觉铁律：去边框浮卡、等宽无框数字、克制炭黑胶囊，
///   热量盈余使用柔和暖蜜金/蜜桃胶囊（绝不使用刺眼红色）。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/health/health_sync_provider.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/bodytrace_tokens.dart';
import '../../../core/widgets/ambient_scaffold.dart';
import '../../../core/widgets/journal_form_widgets.dart';
import '../sheets/health_import_preview_sheet.dart';

/// 卡片内部通过 `.select` 订阅的窄状态切片（仅含标量与稳定不可变引用，零集合字面量分配）。
typedef _EnergyCardSlice = ({
  bool supported,
  bool connected,
  bool loading,
  CalorieBalanceSummary? balance,
  List<HealthMeasurementCandidate> candidates,
  String? errorMessage,
  DateTime? lastSyncedAt,
});

/// 挂载在 `BodyScreen` 内的 Apple 健康热量收支与新指标导入提示卡片。
class BodyEnergyBalanceCard extends ConsumerWidget {
  const BodyEnergyBalanceCard({super.key});

  /// 为千位以上整数添加千分位逗号（例如 `7840 -> '7,840'`）。
  static String formatThousands(int value) {
    final absStr = value.abs().toString();
    if (absStr.length <= 3) return value.toString();
    final buf = StringBuffer();
    if (value < 0) buf.write('-');
    for (var i = 0; i < absStr.length; i++) {
      if (i > 0 && (absStr.length - i) % 3 == 0) buf.write(',');
      buf.write(absStr[i]);
    }
    return buf.toString();
  }

  /// 将 UTC 同步时间格式化为 `Asia/Shanghai` 业务时区 `HH:mm` 短时间戳。
  static String formatShanghaiTime(DateTime utcTime) {
    final sh = utcTime.toUtc().add(AppConfig.appUtcOffset);
    final hh = sh.hour.toString().padLeft(2, '0');
    final mm = sh.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Future<void> _handleConnect(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact();
    final ok = await ref.read(healthSyncControllerProvider.notifier).connect();
    if (context.mounted && ok) {
      showBodyTraceToast(context, '已关联 Apple 健康，热量差将随饮食记录实时更新');
    }
  }

  /// 手动点击刷新图标：等待原生查询完成后按最新健康状态给出即时胶囊提示。
  Future<void> _handleManualRefresh(BuildContext context, WidgetRef ref) async {
    await ref.read(healthSyncControllerProvider.notifier).refresh();
    if (!context.mounted) return;
    final latest = ref.read(healthSyncControllerProvider);
    final latestBalance = latest.selectedDateBalance ?? latest.todayBalance;
    if (latest.errorMessage != null) {
      showBodyTraceToast(context, latest.errorMessage!, isError: true);
    } else if (latestBalance != null && !latestBalance.hasActivityData) {
      showBodyTraceToast(
        context,
        '暂未读到消耗数据，请检查系统「设置 → 健康 → BodyTrace」读取权限',
      );
    } else {
      showBodyTraceToast(context, '已同步 Apple 健康最新消耗与步数');
    }
  }

  Future<void> _handleOpenImportSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    HapticFeedback.selectionClick();
    final count = await showHealthImportPreviewSheet(context: context);
    if (!context.mounted) return;
    ref.read(healthSyncControllerProvider.notifier).clearError();
    if (count != null && count > 0) {
      showBodyTraceToast(context, '已从 Apple 健康导入 $count 条记录');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final _EnergyCardSlice slice = ref.watch(
      healthSyncControllerProvider.select(
        (s) => (
          supported: s.supported,
          connected: s.connected,
          loading: s.loading,
          balance: s.selectedDateBalance,
          candidates: s.pendingImportCandidates,
          errorMessage: s.errorMessage,
          lastSyncedAt: s.lastSyncedAt,
        ),
      ),
    );
    if (!slice.supported) return const SizedBox.shrink();

    final today = ref.watch(bodyTraceControllerProvider.select((s) => s.today));
    final tokens = context.tokens;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: !slice.connected
          ? _DisconnectedConnectCard(
              tokens: tokens,
              loading: slice.loading,
              errorMessage: slice.errorMessage,
              onConnect: () => _handleConnect(context, ref),
            )
          : _ConnectedBalanceCard(
              tokens: tokens,
              today: today,
              loading: slice.loading,
              balance: slice.balance,
              candidateCount: slice.candidates.length,
              errorMessage: slice.errorMessage,
              lastSyncedAt: slice.lastSyncedAt,
              onRefresh: () => _handleManualRefresh(context, ref),
              onOpenImport: () => _handleOpenImportSheet(context, ref),
            ),
    );
  }
}

/// 尚未关联 Apple 健康时的无边框轻盈引导卡片。
class _DisconnectedConnectCard extends StatelessWidget {
  const _DisconnectedConnectCard({
    required this.tokens, required this.loading,
    required this.errorMessage, required this.onConnect,
  });

  final BodyTraceTokens tokens;
  final bool loading;
  final String? errorMessage;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final topTint = tokens.ambientGradient(AmbientWash.sage).colors.first;
    return AiryCard(
      key: const ValueKey('health-onboarding-card'),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.48, 1.0],
        colors: [topTint, Color.lerp(topTint, tokens.card, 0.68)!, tokens.card],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: tokens.sageSoft, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(Icons.favorite_rounded, size: 15, color: tokens.sage),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '关联 Apple 健康 · 解锁每日热量差',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tokens.inkPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '自动读取今日运动与消耗热量，对比饮食摄入计算每日热量缺口，并支持一键导入体脂秤与血压记录',
            style: TextStyle(fontSize: 12.5, height: 1.48, color: tokens.inkSecondary),
          ),
          if (errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(errorMessage!, style: TextStyle(fontSize: 11.5, color: tokens.coral)),
          ],
          const SizedBox(height: 14),
          Semantics(
            button: true,
            enabled: !loading,
            label: '关联 Apple 健康',
            child: Material(
              color: loading ? tokens.pillMuted : tokens.charcoal,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('health-connect-btn'),
                onTap: loading ? null : onConnect,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    loading ? '正在关联…' : '关联 Apple 健康',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: loading ? tokens.inkMuted : tokens.inkOnDark,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 具备圆形水波纹触感与 360° 顺滑旋转反馈的健康刷新按钮（无 `Future.delayed` 悬挂定时器）。
class _HealthRefreshButton extends StatefulWidget {
  const _HealthRefreshButton({
    required this.tokens,
    required this.loading,
    required this.onRefresh,
  });

  final BodyTraceTokens tokens;
  final bool loading;
  final Future<void> Function() onRefresh;

  @override
  State<_HealthRefreshButton> createState() => _HealthRefreshButtonState();
}

class _HealthRefreshButtonState extends State<_HealthRefreshButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final Animation<double> _turns = CurvedAnimation(
    parent: _spinController,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  void _onTap() {
    if (widget.loading) return;
    HapticFeedback.lightImpact();
    // 即使本机 HealthKit 在 4ms 内返回，仍完整播放一次 360° 轻盈顺滑旋转动画。
    _spinController.forward(from: 0);
    widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    return Semantics(
      button: true,
      enabled: !widget.loading,
      label: '刷新健康数据',
      child: Tooltip(
        message: '刷新健康数据',
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(
            child: Material(
              color: tokens.pill,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('health-refresh-btn'),
                customBorder: const CircleBorder(),
                onTap: widget.loading ? null : _onTap,
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Center(
                    child: RotationTransition(
                      turns: _turns,
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 15.5,
                        color: widget.loading ? tokens.inkMuted : tokens.inkSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 已关联 Apple 健康后的「今日热量差」主角摘要与新指标导入提示卡。
class _ConnectedBalanceCard extends StatelessWidget {
  const _ConnectedBalanceCard({
    required this.tokens, required this.today, required this.loading,
    required this.balance, required this.candidateCount,
    required this.errorMessage, required this.lastSyncedAt,
    required this.onRefresh, required this.onOpenImport,
  });

  final BodyTraceTokens tokens;
  final String today;
  final bool loading;
  final CalorieBalanceSummary? balance;
  final int candidateCount;
  final String? errorMessage;
  final DateTime? lastSyncedAt;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenImport;

  (Color bg, Color fg) _toneColors(CalorieBalanceTone tone) => switch (tone) {
    CalorieBalanceTone.deficit => (tokens.sageSoft, tokens.sage),
    CalorieBalanceTone.balanced => (tokens.pill, tokens.inkSecondary),
    CalorieBalanceTone.surplus => (tokens.honeySoft, tokens.peach),
  };

  @override
  Widget build(BuildContext context) {
    final summary = balance;
    final isToday = summary == null || summary.date.isEmpty || summary.date == today;
    final title = isToday ? '今日热量差' : '${BizDate.displayMonthDay(summary.date)}热量差';
    final badgeLabel = lastSyncedAt == null
        ? 'Apple 健康'
        : 'Apple 健康 · ${BodyEnergyBalanceCard.formatShanghaiTime(lastSyncedAt!)}';

    return AiryCard(
      key: const ValueKey('health-balance-card'),
      padding: const EdgeInsets.fromLTRB(18, 14, 15, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tokens.inkPrimary),
              ),
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: tokens.pill, borderRadius: BorderRadius.circular(999)),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkSecondary,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              const Spacer(),
              _HealthRefreshButton(
                tokens: tokens,
                loading: loading,
                onRefresh: onRefresh,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (summary == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                loading ? '正在同步今日能量消耗…' : '轻点右上角刷新今日能量消耗',
                style: TextStyle(fontSize: 12.5, color: tokens.inkMuted),
              ),
            )
          else
            _buildSummaryBody(summary),
          if (errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(errorMessage!, style: TextStyle(fontSize: 11.5, color: tokens.coral)),
          ],
          if (candidateCount > 0) ...[
            const SizedBox(height: 12),
            Material(
              color: tokens.sageSoft,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('health-import-banner'),
                onTap: onOpenImport,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
                  child: Row(
                    children: [
                      Icon(Icons.sync_rounded, size: 15, color: tokens.sage),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '发现 $candidateCount 条 Apple 健康新指标 · 预览并导入 ›',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.sage,
                            fontFeatures: AppTheme.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryBody(CalorieBalanceSummary summary) {
    if (!summary.hasActivityData) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '饮食摄入 ${summary.consumedKcal} kcal · 暂未读取到消耗读数',
            style: TextStyle(
              fontSize: 12.5, fontWeight: FontWeight.w500,
              color: tokens.inkSecondary, fontFeatures: AppTheme.tabularNums,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '请在系统「健康」开启读取权限；补充身高体重后可估算全天基础代谢。',
            style: TextStyle(fontSize: 11.5, height: 1.45, color: tokens.inkMuted),
          ),
        ],
      );
    }

    final sign = summary.calorieBalanceKcal > 0 ? '+' : '';
    final (pillBg, pillFg) = _toneColors(summary.tone);
    final hasChips = summary.steps > 0 || summary.workouts.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$sign${summary.calorieBalanceKcal}',
                    style: TextStyle(
                      fontSize: 29, height: 1.08, fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary, fontFeatures: AppTheme.tabularNums,
                    ),
                  ),
                  TextSpan(
                    text: ' kcal',
                    style: TextStyle(fontSize: 13, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(999)),
              child: Text(
                summary.statusLabel,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pillFg),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '饮食摄入 ${summary.consumedKcal} kcal · 基础代谢 ${summary.basalKcal} + 运动动态 ${summary.activeKcal} kcal',
          style: TextStyle(fontSize: 12, color: tokens.inkSecondary, fontFeatures: AppTheme.tabularNums),
        ),
        if (summary.basalKcal == 0) ...[
          const SizedBox(height: 5),
          Text('补充身高体重后可估算全天基础代谢', style: TextStyle(fontSize: 11.5, color: tokens.inkMuted)),
        ],
        if (hasChips) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              if (summary.steps > 0)
                _buildMicroChip(
                  '🚶 ${BodyEnergyBalanceCard.formatThousands(summary.steps)} 步',
                  tokens.inkSecondary,
                ),
              for (final w in summary.workouts)
                _buildMicroChip(w.chipText, tokens.inkPrimary),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildMicroChip(String text, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: tokens.pill, borderRadius: BorderRadius.circular(999)),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5, fontWeight: FontWeight.w500, color: fg, fontFeatures: AppTheme.tabularNums,
      ),
    ),
  );
}
