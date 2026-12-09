import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/models/meal_models.dart';
import '../../core/network/api_client.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../../core/widgets/journal_form_widgets.dart';
import '../../core/widgets/sticker_hero.dart';
import '../capture/quick_capture_screen.dart';
import 'meal_photo_image.dart';

void openMealPhotoViewer(BuildContext context, MealPhoto photo) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..removeCurrentSnackBar();
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => _MealPhotoViewer(photo: photo)),
  );
}

/// 56×56 sticker slot for a unified meal pouch: shows user meal photo cutouts
/// (stacked with a subtle count badge when 2+ photos exist), or falls back to
/// the default die-cut meal sticker when no photo is taken yet.
class MealPhotoHeroSlot extends StatelessWidget {
  const MealPhotoHeroSlot({
    super.key,
    required this.group,
    this.heroTag,
  });

  final MealGroup group;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final photos = group.photos;
    if (photos.isEmpty) {
      return SizedBox.square(
        dimension: 56,
        child: Center(
          child: StickerHero(
            assetPath: StickerAssets.forMealType(group.mealType.apiValue),
            size: 54,
            heroTag: heroTag,
            showSparkles: false,
          ),
        ),
      );
    }

    final first = photos.first;
    final content = photos.length == 1
        ? SizedBox.square(
            dimension: 56,
            child: _StoredPhoto(
              key: ValueKey(first.id),
              photo: first,
              sticker: true,
              thumbnail: true,
              autoRegenerate: true,
            ),
          )
        : SizedBox.square(
            dimension: 56,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  right: 0,
                  top: 0,
                  child: Transform.rotate(
                    angle: 0.11,
                    child: Opacity(
                      opacity: 0.9,
                      child: SizedBox.square(
                        dimension: 42,
                        child: _StoredPhoto(
                          key: ValueKey(photos[1].id),
                          photo: photos[1],
                          sticker: true,
                          thumbnail: true,
                          autoRegenerate: true,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  bottom: 0,
                  child: Transform.rotate(
                    angle: -0.09,
                    child: SizedBox.square(
                      dimension: 46,
                      child: _StoredPhoto(
                        key: ValueKey(first.id),
                        photo: first,
                        sticker: true,
                        thumbnail: true,
                        autoRegenerate: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.charcoal,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${photos.length}张',
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkOnDark,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );

    return Semantics(
      container: true,
      button: true,
      label: photos.length > 1
          ? '查看${group.label}餐照，共 ${photos.length} 张'
          : '查看${group.label}第 1 张照片',
      child: InkWell(
        onTap: () => openMealPhotoViewer(context, first),
        borderRadius: BorderRadius.circular(18),
        child: content,
      ),
    );
  }
}

/// Large sticker hero for Screen 04 (`MealDetailScreen`): displays the user's
/// real meal photo cutout when photos exist for that meal, and opens the
/// full-screen photo viewer on tap.
class MealDetailPhotoHero extends StatelessWidget {
  const MealDetailPhotoHero({
    super.key,
    required this.photos,
    required this.mealLabel,
    this.size = 168,
  });

  final List<MealPhoto> photos;
  final String mealLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final primary = photos.first;
    final caption = photos.length > 1
        ? '实拍餐照 ${photos.length} 张 · 轻点看大图'
        : '实拍餐照贴纸 · 轻点看大图';

    return Semantics(
      container: true,
      button: true,
      label: photos.length > 1
          ? '查看$mealLabel餐照，共 ${photos.length} 张'
          : '查看$mealLabel餐照大图',
      child: InkWell(
        key: const ValueKey('meal_detail_photo_hero'),
        onTap: () => openMealPhotoViewer(context, primary),
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: size,
                child: _StoredPhoto(
                  key: ValueKey(primary.id),
                  photo: primary,
                  sticker: true,
                  thumbnail: false,
                  autoRegenerate: true,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.card.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.photo_outlined,
                      size: 13,
                      color: tokens.inkSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      caption,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact frosted pill button to capture a meal photo (or show 6/6 full state).
class MealPhotoCapturePill extends ConsumerWidget {
  const MealPhotoCapturePill({
    super.key,
    required this.date,
    required this.group,
    this.compactLabel = true,
  });

  final String date;
  final MealGroup group;
  final bool compactLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final type = group.mealType;
    final pending = state.pendingPhotosFor(date, type);
    final busy = state.photosBusyFor(date, type) || state.photoClearing;
    final remaining = state.remainingPhotoCapacity(date, type);
    final future = BizDate.isFuture(date, referenceToday: state.today);
    final isFull = remaining == 0 && group.photos.length >= 6;
    final disabled = busy || future || remaining <= 0 || pending.isNotEmpty;
    final label = isFull
        ? '已满 6/6 张'
        : !compactLabel
        ? '拍一张'
        : group.photos.isNotEmpty
        ? '再拍'
        : '拍餐照';

    final style = TextButton.styleFrom(
      backgroundColor: disabled
          ? tokens.pill
          : tokens.card.withValues(alpha: 0.9),
      foregroundColor: tokens.inkSecondary,
      disabledForegroundColor: tokens.inkMuted,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      minimumSize: const Size(0, 28),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
    );
    final onPressed = disabled
        ? null
        : () {
            Navigator.of(context).push(
              MaterialPageRoute<bool>(
                builder: (_) => QuickCaptureScreen(
                  initialMealType: type,
                  initialMode: CaptureMode.camera,
                ),
              ),
            );
          };

    if (isFull) {
      return TextButton(
        onPressed: onPressed,
        style: style,
        child: Text(label),
      );
    }

    return TextButton.icon(
      onPressed: onPressed,
      style: style,
      icon: const Icon(Icons.photo_camera_outlined, size: 13.5),
      label: Text(label),
    );
  }
}

/// Pending upload reconciliation controls embedded inside a meal pouch or card.
class MealPendingPhotosNotice extends ConsumerWidget {
  const MealPendingPhotosNotice({
    super.key,
    required this.date,
    required this.group,
  });

  final String date;
  final MealGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(bodyTraceControllerProvider);
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final type = group.mealType;
    final pending = state.pendingPhotosFor(date, type);
    if (pending.isEmpty) return const SizedBox.shrink();
    final busy = state.photosBusyFor(date, type) || state.photoClearing;
    final future = BizDate.isFuture(date, referenceToday: state.today);
    final messages = pending
        .map((p) => p.message.trim())
        .where((m) => m.isNotEmpty)
        .toSet()
        .join('；');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          messages.isEmpty
              ? '待核对 ${pending.length} 张'
              : '待核对 ${pending.length} 张 · $messages',
          style: TextStyle(fontSize: 12, color: tokens.inkSecondary),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: busy || future
                  ? null
                  : () async {
                      final slot = controller.capturePhotoSlot(type);
                      try {
                        final result = await controller.retryMealPhotos(slot);
                        if (!context.mounted ||
                            !controller.isPhotoSlotCurrent(slot)) {
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              result.message ?? '已核对 ${result.saved} 张餐照',
                            ),
                          ),
                        );
                      } catch (error) {
                        if (context.mounted &&
                            controller.isPhotoSlotCurrent(slot)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                _photoErrorMessage(error, '核对失败，请稍后重试。'),
                              ),
                            ),
                          );
                        }
                      }
                    },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(busy ? '正在核对…' : '重试核对'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final slot = controller.capturePhotoSlot(type);
                      final confirmed = await _showPhotoConfirmSheet(
                        context,
                        title: '放弃待核对照片？',
                        description: '将移除本机待核对项，已经上传的餐照仍可在日记刷新查看。',
                        confirmLabel: '确认放弃',
                      );
                      if (confirmed == true &&
                          context.mounted &&
                          controller.isPhotoSlotCurrent(slot)) {
                        try {
                          await controller.discardPendingMealPhotos(slot);
                        } catch (error) {
                          if (context.mounted &&
                              controller.isPhotoSlotCurrent(slot)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  _photoErrorMessage(error, '放弃失败，请稍后重试。'),
                                ),
                              ),
                            );
                          }
                        }
                      }
                    },
              style: TextButton.styleFrom(
                foregroundColor: tokens.coral,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('放弃'),
            ),
          ],
        ),
      ],
    );
  }
}

class MealPhotoCard extends ConsumerWidget {
  const MealPhotoCard({super.key, required this.date, required this.group});
  final String date;
  final MealGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bodyTraceControllerProvider);
    final pending = state.pendingPhotosFor(date, group.mealType);
    return AiryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${group.label}餐照',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              MealPhotoCapturePill(
                date: date,
                group: group,
                compactLabel: false,
              ),
            ],
          ),
          if (group.photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final photo in group.photos)
                  Semantics(
                    container: true,
                    button: true,
                    label:
                        '查看${group.label}第 ${group.photos.indexOf(photo) + 1} 张照片',
                    child: InkWell(
                      onTap: () => openMealPhotoViewer(context, photo),
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox.square(
                        dimension: 76,
                        child: _StoredPhoto(
                          key: ValueKey(photo.id),
                          photo: photo,
                          sticker: true,
                          thumbnail: true,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 10),
            MealPendingPhotosNotice(date: date, group: group),
          ],
        ],
      ),
    );
  }
}

String _photoErrorMessage(Object error, String fallback) {
  if (error is ApiException) return error.message;
  if (error is FormatException) return error.message;
  return fallback;
}

Future<bool?> _showPhotoConfirmSheet(
  BuildContext context, {
  required String title,
  required String description,
  required String confirmLabel,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final tokens = sheetCtx.tokens;
      return BodyTraceSheetFrame(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ),
                BodyTraceSheetCloseButton(
                  onTap: () => Navigator.of(sheetCtx).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: tokens.pill,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(sheetCtx).pop(false),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Text(
                            '取消',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Material(
                    color: tokens.coralSoft,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        Navigator.of(sheetCtx).pop(true);
                      },
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Text(
                            confirmLabel,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: tokens.coral,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _StoredPhoto extends ConsumerWidget {
  const _StoredPhoto({
    super.key,
    required this.photo,
    required this.sticker,
    this.thumbnail = false,
    this.autoRegenerate = false,
    this.viewerSticker,
  });
  final MealPhoto photo;
  final bool sticker;
  final bool thumbnail;
  final bool autoRegenerate;
  final Future<Uint8List?>? viewerSticker;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(
      bodyTraceControllerProvider.select((s) => s.demoPhotoBytes[photo.id]),
    );
    final remoteUrl = (thumbnail ? photo.thumbUrl : photo.url).trim();
    final ImageProvider? original = bytes != null
        ? MemoryImage(bytes)
        : (remoteUrl.isNotEmpty ? NetworkImage(remoteUrl) : null);
    if (!sticker) {
      return MealPhotoImage(original: original, stickerMode: false);
    }
    if (viewerSticker == null) {
      final stickerAsync = ref.watch(mealStickerProvider(photo.id));
      if (autoRegenerate &&
          !kIsWeb &&
          stickerAsync.hasValue &&
          stickerAsync.value == null) {
        final controller = ref.read(bodyTraceControllerProvider.notifier);
        Future<void>.microtask(
          () => controller.enqueueStickerRegeneration(photo),
        );
      }
      return MealPhotoImage(
        original: original,
        sticker: stickerAsync.valueOrNull,
        thumbnail: thumbnail,
      );
    }
    return FutureBuilder<Uint8List?>(
      future: viewerSticker,
      builder: (context, snapshot) => MealPhotoImage(
        original: original,
        sticker: snapshot.data,
        thumbnail: thumbnail,
      ),
    );
  }
}

class _MealPhotoViewer extends ConsumerStatefulWidget {
  const _MealPhotoViewer({required this.photo});
  final MealPhoto photo;
  @override
  ConsumerState<_MealPhotoViewer> createState() => _MealPhotoViewerState();
}

class _MealPhotoViewerState extends ConsumerState<_MealPhotoViewer> {
  late final PageController _pages;
  late int _page;
  bool _sticker = false;
  bool _deleting = false;
  final _stickerPreviews = <String, Future<Uint8List?>>{};

  Future<Uint8List?> _viewerSticker(MealPhoto photo) {
    final existing = _stickerPreviews[photo.id];
    if (existing != null) return existing;
    late final Future<Uint8List?> task;
    task = () async {
      final controller = ref.read(bodyTraceControllerProvider.notifier);
      if (controller.photoOwner == null) return null;
      final slot = controller.capturePhotoSlot(photo.mealType);
      final cached = await controller.readMealSticker(photo.id);
      if (cached != null ||
          kIsWeb ||
          !mounted ||
          !controller.isPhotoSlotCurrent(slot)) {
        return cached;
      }
      return controller.regenerateMealSticker(
        photo,
        localJpeg: ref
            .read(bodyTraceControllerProvider)
            .demoPhotoBytes[photo.id],
      );
    }();
    _stickerPreviews[photo.id] = task;
    unawaited(
      task.then((bytes) {
        if (bytes == null && identical(_stickerPreviews[photo.id], task)) {
          _stickerPreviews.remove(photo.id);
        }
      }),
    );
    return task;
  }
  List<MealPhoto> _photos(BodyTraceState state) =>
      state.summary?.date != widget.photo.date
      ? []
      : state.summary!.byMeal
                .where((g) => g.mealType == widget.photo.mealType)
                .firstOrNull
                ?.photos ??
            [];
  @override
  void initState() {
    super.initState();
    _page = _photos(
      ref.read(bodyTraceControllerProvider),
    ).indexWhere((p) => p.id == widget.photo.id);
    if (_page < 0) _page = 0;
    _pages = PageController(initialPage: _page);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _delete(MealPhoto photo) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    MealPhotoSlot? slot;
    try {
      slot = controller.capturePhotoSlot(photo.mealType);
      final yes = await _showPhotoConfirmSheet(
        context,
        title: '删除这张餐照？',
        description: '删除照片不影响已记录的食物营养。',
        confirmLabel: '删除',
      );
      if (yes != true || !mounted || !controller.isPhotoSlotCurrent(slot)) {
        return;
      }
      await controller.deleteMealPhoto(photo);
      _stickerPreviews.remove(photo.id);
      if (!mounted ||
          !controller.isPhotoSlotCurrent(slot) ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final remaining = _photos(ref.read(bodyTraceControllerProvider));
      final messenger = ScaffoldMessenger.of(context);
      if (remaining.isEmpty) {
        Navigator.pop(context);
        messenger.showSnackBar(const SnackBar(content: Text('餐照已删除')));
        return;
      }
      final nextPage = _page.clamp(0, remaining.length - 1);
      setState(() => _page = nextPage);
      if (_pages.hasClients && _pages.page?.round() != nextPage) {
        _pages.jumpToPage(nextPage);
      }
      messenger.showSnackBar(const SnackBar(content: Text('餐照已删除')));
    } catch (error) {
      if (mounted && (slot == null || controller.isPhotoSlotCurrent(slot))) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_photoErrorMessage(error, '餐照删除失败，请稍后重试。')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final photos = _photos(ref.watch(bodyTraceControllerProvider));
    final activeIndex = photos.isEmpty ? 0 : _page.clamp(0, photos.length - 1);
    final current = photos.isEmpty ? null : photos[activeIndex];
    return AmbientScaffold(
      wash: widget.photo.mealType.wash,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                _ViewerCirclePillButton(
                  tooltip: '返回',
                  icon: Icons.arrow_back_ios_new_rounded,
                  iconSize: 16,
                  onTap: () => Navigator.pop(context),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${widget.photo.mealType.label}餐照',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      Text(
                        BizDate.displayMonthDay(widget.photo.date),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkMuted,
                          fontFeatures: AppTheme.tabularNums,
                        ),
                      ),
                    ],
                  ),
                ),
                _ViewerCirclePillButton(
                  tooltip: '删除餐照',
                  icon: Icons.delete_outline_rounded,
                  iconSize: 19,
                  foregroundColor: tokens.coral,
                  onTap: current == null || _deleting
                      ? null
                      : () => _delete(current),
                ),
              ],
            ),
          ),
          Expanded(
            child: photos.isEmpty
                ? Center(
                    child: Text(
                      '这张餐照已移除',
                      style: TextStyle(color: tokens.inkSecondary),
                    ),
                  )
                : PageView.builder(
                    controller: _pages,
                    onPageChanged: (index) => setState(() => _page = index),
                    itemCount: photos.length,
                    itemBuilder: (context, index) {
                      final photo = photos[index];
                      return Padding(
                        padding: const EdgeInsets.all(20),
                        child: InteractiveViewer(
                          key: ValueKey((photo.id, _sticker)),
                          minScale: 1,
                          maxScale: 5,
                          child: Center(
                            child: SizedBox.expand(
                              child: _StoredPhoto(
                                key: ValueKey(photo.id),
                                photo: photo,
                                sticker: _sticker,
                                viewerSticker: _sticker && index == activeIndex
                                    ? _viewerSticker(photo)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (current != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.card.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${activeIndex + 1} / ${photos.length}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                        fontFeatures: AppTheme.tabularNums,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  BodyTraceSoftChip(
                    key: const ValueKey('viewer_toggle_sticker_button'),
                    selected: _sticker,
                    backgroundColor: tokens.card.withValues(alpha: 0.92),
                    icon: _sticker
                        ? Icons.photo_outlined
                        : Icons.auto_awesome_rounded,
                    label: _sticker ? '查看原图' : '查看贴纸',
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    fontSize: 13,
                    onTap: () => setState(() => _sticker = !_sticker),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ViewerCirclePillButton extends StatelessWidget {
  const _ViewerCirclePillButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.iconSize = 18,
    this.foregroundColor,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final double iconSize;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fg = onTap == null
        ? tokens.inkMuted
        : (foregroundColor ?? tokens.inkPrimary);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: tokens.card.withValues(alpha: 0.9),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Center(
                child: Icon(icon, size: iconSize, color: fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
