import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/legal/legal_documents.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';

/// Optional Riverpod injection hook allowing widget tests to supply a custom
/// [Dio] instance even when navigating via [openLegalDocument].
final legalDioOverrideProvider = Provider<Dio?>((ref) => null);

/// Pushes [LegalDocumentScreen] with a crisp selection haptic.
Future<void> openLegalDocument(
  BuildContext context,
  LegalDocType docType,
) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => LegalDocumentScreen(docType: docType),
    ),
  );
}

/// Editorial compliance reader (`wash-lavender` / `wash-green`) that renders
/// [LegalDocuments.fallback] immediately on frame 0 (offline-first, zero blank
/// screen) while quietly refreshing from `GET /api/v1/legal` with a 6s timeout.
class LegalDocumentScreen extends ConsumerStatefulWidget {
  const LegalDocumentScreen({
    super.key,
    required this.docType,
    this.dioOverride,
  });

  final LegalDocType docType;
  final Dio? dioOverride;

  @override
  ConsumerState<LegalDocumentScreen> createState() =>
      _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends ConsumerState<LegalDocumentScreen> {
  static const Duration _cloudTimeout = Duration(seconds: 6);

  late LegalDocumentContent _content;
  bool _isCloudSynced = false;
  Timer? _timeoutTimer;
  CancelToken? _cancelToken;
  Dio? _ownedDio;

  @override
  void initState() {
    super.initState();
    _content = LegalDocuments.fallback(widget.docType);
    unawaited(_fetchCloudDocument());
  }

  @override
  void didUpdateWidget(covariant LegalDocumentScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.docType != widget.docType ||
        oldWidget.dioOverride != widget.dioOverride) {
      _cancelActiveRequest();
      _content = LegalDocuments.fallback(widget.docType);
      _isCloudSynced = false;
      unawaited(_fetchCloudDocument());
    }
  }

  @override
  void dispose() {
    _cancelActiveRequest();
    super.dispose();
  }

  void _cancelActiveRequest() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    _cancelToken?.cancel();
    _cancelToken = null;
    _ownedDio?.close(force: true);
    _ownedDio = null;
  }

  Future<void> _fetchCloudDocument() async {
    final baseUrl = AppConfig.normalizeBaseUrl(
      ref.read(bodyTraceControllerProvider).baseUrl,
    );
    final injectedDio =
        widget.dioOverride ?? ref.read(legalDioOverrideProvider);
    final Dio dio;
    if (injectedDio != null) {
      dio = injectedDio;
    } else {
      final created = Dio(
        BaseOptions(
          connectTimeout: _cloudTimeout,
          receiveTimeout: _cloudTimeout,
          headers: const <String, String>{'Accept': 'application/json'},
        ),
      );
      _ownedDio = created;
      dio = created;
    }

    final token = CancelToken();
    _cancelToken = token;
    final abort = Completer<Response<dynamic>?>();
    final timer = Timer(_cloudTimeout, () {
      if (!token.isCancelled) {
        token.cancel('timeout');
      }
      if (!abort.isCompleted) {
        abort.complete(null);
      }
    });
    _timeoutTimer = timer;

    try {
      final requestFuture = dio
          .get<dynamic>(
            '$baseUrl${LegalConstants.apiPath}',
            cancelToken: token,
            options: Options(
              headers: const <String, String>{'Accept': 'application/json'},
            ),
          )
          .then<Response<dynamic>?>((res) => res, onError: (_) => null);
      final response = await Future.any<Response<dynamic>?>([
        requestFuture,
        abort.future,
      ]);
      if (!mounted ||
          token.isCancelled ||
          !identical(_cancelToken, token) ||
          response == null) {
        return;
      }
      final parsed = LegalDocuments.tryParseApiPayload(
        response.data,
        widget.docType,
      );
      if (parsed != null) {
        setState(() {
          _content = parsed;
          _isCloudSynced = true;
        });
      }
    } catch (_) {
      // Offline, timeout, or unparseable response cleanly retains fallback.
    } finally {
      timer.cancel();
      if (identical(_timeoutTimer, timer)) {
        _timeoutTimer = null;
      }
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
      if (injectedDio == null) {
        dio.close();
        if (identical(_ownedDio, dio)) {
          _ownedDio = null;
        }
      }
    }
  }

  Future<void> _copyText(String text, {required String toastMessage}) async {
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showBodyTraceToast(context, toastMessage, aboveDock: false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final rawBaseUrl = ref.watch(
      bodyTraceControllerProvider.select((s) => s.baseUrl),
    );
    final baseUrl = AppConfig.normalizeBaseUrl(rawBaseUrl);
    final webUrl = '$baseUrl${widget.docType.webPath}';
    final wash = widget.docType == LegalDocType.privacy
        ? AmbientWash.lavender
        : AmbientWash.green;
    final topFadeColor = tokens.ambientGradient(wash).colors.first;

    return AmbientScaffold(
      wash: wash,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(
                  BodyTraceTokens.pagePaddingH,
                  10,
                  BodyTraceTokens.pagePaddingH,
                  36,
                ),
                children: [
                  // Top Navigation Header matching ProfileSettingsScreen
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: '返回',
                        child: Material(
                          color: tokens.card.withValues(alpha: 0.78),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey('legal-back-button'),
                            onTap: () => Navigator.of(context).maybePop(),
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                Icons.chevron_left_rounded,
                                size: 22,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _content.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _LegalSyncPill(isCloudSynced: _isCloudSynced),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Editorial Document Metadata & Copyable Web URL Card
                  AiryCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: [
                            _MetaTag(
                              label: '生效日期',
                              value: _content.effectiveDate,
                            ),
                            _MetaTag(
                              label: '最近更新',
                              value: _content.updatedAt,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 12),
                        _MetaLine(
                          label: '运营主体',
                          value: _content.operatorName,
                        ),
                        const SizedBox(height: 6),
                        _MetaLine(
                          label: '联系邮箱',
                          value: _content.contactEmail,
                          onCopy: () => _copyText(
                            _content.contactEmail,
                            toastMessage: '已复制联系邮箱：${_content.contactEmail}',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Semantics(
                          button: true,
                          label: '复制网页版链接 $webUrl',
                          child: Material(
                            color: tokens.pill,
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const ValueKey('legal-copy-url-button'),
                              onTap: () => _copyText(
                                webUrl,
                                toastMessage: '已复制网页链接：$webUrl',
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.language_rounded,
                                      size: 15,
                                      color: tokens.inkSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        webUrl,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: tokens.inkSecondary,
                                          fontFeatures: AppTheme.tabularNums,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 13.5,
                                      color: tokens.inkMuted,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '复制链接',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.inkPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Borderless Editorial Content Sections
                  for (final section in _content.sections) ...[
                    const SizedBox(height: BodyTraceTokens.sectionGap),
                    AiryCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.heading,
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.38,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          for (var i = 0;
                              i < section.paragraphs.length;
                              i++) ...[
                            if (i > 0) const SizedBox(height: 9),
                            SelectableText(
                              section.paragraphs[i],
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.65,
                                fontWeight: FontWeight.w400,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),

              // Top 12pt soft ambient dissolve matching ProfileSettingsScreen
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          topFadeColor,
                          topFadeColor.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LegalSyncPill extends StatelessWidget {
  const _LegalSyncPill({required this.isCloudSynced});

  final bool isCloudSynced;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final label = isCloudSynced ? '云端同步' : '本机内置';
    return Container(
      key: const ValueKey('legal-sync-status-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isCloudSynced ? tokens.sageSoft : tokens.pill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(
              color: isCloudSynced ? tokens.sage : tokens.inkMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isCloudSynced ? tokens.sage : tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label：',
          style: TextStyle(
            fontSize: 12,
            color: tokens.inkMuted,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
            fontFeatures: AppTheme.tabularNums,
          ),
        ),
      ],
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.label,
    required this.value,
    this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '$label：',
          style: TextStyle(
            fontSize: 12.5,
            color: tokens.inkMuted,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: tokens.inkPrimary,
            ),
          ),
        ),
        if (onCopy != null)
          Icon(
            Icons.copy_rounded,
            size: 13,
            color: tokens.inkMuted,
          ),
      ],
    );
    if (onCopy == null) return row;
    return InkWell(
      onTap: onCopy,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      ),
    );
  }
}
