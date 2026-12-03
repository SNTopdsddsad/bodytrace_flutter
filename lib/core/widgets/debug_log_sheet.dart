import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../network/debug_log_store.dart';
import '../theme/app_theme.dart';
import '../theme/bodytrace_tokens.dart';

Future<void> showDebugLogSheet(BuildContext context) {
  final tokens = context.tokens;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tokens.canvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _DebugLogSheet(),
  );
}

class _DebugLogSheet extends StatelessWidget {
  const _DebugLogSheet();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final store = DebugLogStore.instance;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, scrollController) {
        return ListenableBuilder(
          listenable: store,
          builder: (ctx, _) {
            final entries = store.entries;
            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.pillMuted,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                  child: Row(
                    children: [
                      Text(
                        '接口调试日志（${entries.length}）',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: entries.isEmpty
                            ? null
                            : () async {
                                await Clipboard.setData(
                                  ClipboardData(text: store.exportAllText()),
                                );
                                if (!ctx.mounted) return;
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text('已复制脱敏后的全部接口日志。'),
                                  ),
                                );
                              },
                        child: const Text('复制'),
                      ),
                      TextButton(
                        onPressed: entries.isEmpty ? null : store.clear,
                        child: Text(
                          '清空',
                          style: TextStyle(color: tokens.coral),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: entries.isEmpty
                      ? Center(
                          child: Text(
                            '还没有 HTTP 请求记录\n点击登录或刷新后这里会实时显示脱敏日志',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.6,
                              color: tokens.inkMuted,
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, index) =>
                              _LogEntryCard(entry: entries[index]),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _LogEntryCard extends StatelessWidget {
  const _LogEntryCard({required this.entry});

  final ApiLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final badgeBg = entry.isError ? const Color(0xFFFCEBE8) : tokens.sageSoft;
    final badgeFg = entry.isError ? tokens.coral : tokens.sage;
    final statusLabel = entry.statusCode?.toString() ?? entry.dioErrorType ?? 'ERR';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: BorderRadius.circular(18),
        boxShadow: BodyTraceTokens.airyCardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                    fontFeatures: AppTheme.tabularNums,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                entry.method,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '${entry.timeLabel} · ${entry.durationMs}ms',
                style: TextStyle(
                  fontSize: 11,
                  color: tokens.inkMuted,
                  fontFeatures: AppTheme.tabularNums,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            entry.url,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: tokens.inkPrimary,
            ),
          ),
          if (entry.requestBody != null && entry.requestBody!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _CodeBlock(label: 'Req', text: entry.requestBody!),
          ],
          if (entry.responseHeaders.isNotEmpty) ...[
            const SizedBox(height: 6),
            _CodeBlock(
              label: 'ResHeaders',
              text: entry.responseHeaders.entries
                  .map((e) => '${e.key}: ${e.value}')
                  .join('\n'),
            ),
          ],
          if (entry.responseBody != null && entry.responseBody!.isNotEmpty) ...[
            const SizedBox(height: 6),
            _CodeBlock(label: 'ResBody', text: entry.responseBody!),
          ],
          if (entry.underlyingError != null &&
              entry.underlyingError!.isNotEmpty) ...[
            const SizedBox(height: 6),
            _CodeBlock(
              label: 'Error',
              text: entry.underlyingError!,
              isError: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({
    required this.label,
    required this.text,
    this.isError = false,
  });

  final String label;
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isError ? const Color(0xFFFDF1EF) : tokens.pill,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SelectableText(
        '$label: $text',
        style: TextStyle(
          fontSize: 11,
          height: 1.45,
          fontFamily: 'monospace',
          color: isError ? tokens.coral : tokens.inkSecondary,
        ),
      ),
    );
  }
}
