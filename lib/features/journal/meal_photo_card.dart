import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/media/meal_sticker_regeneration.dart';
import '../../core/models/meal_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/bodytrace_tokens.dart';
import '../../core/widgets/ambient_scaffold.dart';
import '../capture/quick_capture_screen.dart';
import 'meal_photo_image.dart';

class MealPhotoCard extends ConsumerWidget {
  const MealPhotoCard({super.key, required this.date, required this.group});
  final String date;
  final MealGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bodyTraceControllerProvider);
    final controller = ref.read(bodyTraceControllerProvider.notifier);
    final type = group.mealType;
    final pending = state.pendingPhotosFor(date, type);
    final busy = state.photosBusyFor(date, type) || state.photoClearing;
    final remaining = state.remainingPhotoCapacity(date, type);
    final future = BizDate.isFuture(date, referenceToday: state.today);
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
              TextButton.icon(
                onPressed:
                    busy || future || remaining <= 0 || pending.isNotEmpty
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute<bool>(
                            builder: (_) =>
                                QuickCaptureScreen(initialMealType: type),
                          ),
                        );
                      },
                icon: const Icon(Icons.add_a_photo_outlined, size: 16),
                label: Text(
                  remaining == 0 && group.photos.length >= 6
                      ? '已满 6/6 张'
                      : '拍一张',
                ),
              ),
            ],
          ),
          if (group.photos.isNotEmpty)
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
                      onTap: () {
                        ScaffoldMessenger.of(context)
                          ..clearSnackBars()
                          ..removeCurrentSnackBar();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => _MealPhotoViewer(photo: photo),
                          ),
                        );
                      },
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
          if (pending.isNotEmpty) ...[
            Text(
              '待核对 ${pending.length} 张 · ${pending.map((p) => p.message).whereType<String>().toSet().join("；")}',
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: busy || future
                      ? null
                      : () async {
                          final slot = controller.capturePhotoSlot(type);
                          try {
                            final result = await controller.retryMealPhotos(
                              slot,
                            );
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
                                SnackBar(content: Text('核对失败：$error')),
                              );
                            }
                          }
                        },
                  child: Text(busy ? '正在核对…' : '重试核对'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final slot = controller.capturePhotoSlot(type);
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('放弃待核对照片？'),
                              content: const Text(
                                '将移除本机待核对项，已经上传的餐照仍可在日记刷新查看。',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('确认放弃'),
                                ),
                              ],
                            ),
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
                                  SnackBar(content: Text('放弃失败：$error')),
                                );
                              }
                            }
                          }
                        },
                  child: const Text('放弃'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

final _cachedSticker = FutureProvider.autoDispose.family<Uint8List?, String>((
  ref,
  id,
) {
  ref.watch(
    bodyTraceControllerProvider.select(
      (state) => (state.baseUrl, state.user?.id, state.photoGeneration),
    ),
  );
  return ref.read(bodyTraceControllerProvider.notifier).readMealSticker(id);
});

class _StoredPhoto extends ConsumerWidget {
  const _StoredPhoto({
    super.key,
    required this.photo,
    required this.sticker,
    this.thumbnail = false,
    this.viewerSticker,
  });
  final MealPhoto photo;
  final bool sticker;
  final bool thumbnail;
  final Future<Uint8List?>? viewerSticker;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(
      bodyTraceControllerProvider.select((s) => s.demoPhotoBytes[photo.id]),
    );
    final ImageProvider original = bytes != null
        ? MemoryImage(bytes)
        : NetworkImage(thumbnail ? photo.thumbUrl : photo.url);
    if (!sticker) {
      return MealPhotoImage(original: original, stickerMode: false);
    }
    if (viewerSticker == null) {
      return MealPhotoImage(
        original: original,
        sticker: ref.watch(_cachedSticker(photo.id)).valueOrNull,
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

  Future<Uint8List?> _viewerSticker(MealPhoto photo) =>
      _stickerPreviews.putIfAbsent(photo.id, () async {
        final controller = ref.read(bodyTraceControllerProvider.notifier);
        final slot = controller.capturePhotoSlot(photo.mealType);
        final cached = await controller.readMealSticker(photo.id);
        if (cached != null ||
            kIsWeb ||
            !mounted ||
            !controller.isPhotoSlotCurrent(slot)) {
          return cached;
        }
        final png = await controller.regenerateMealSticker(
          photo,
          localJpeg: ref
              .read(bodyTraceControllerProvider)
              .demoPhotoBytes[photo.id],
        );
        if (png != null && mounted) ref.invalidate(_cachedSticker(photo.id));
        return png;
      });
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
    final slot = controller.capturePhotoSlot(photo.mealType);
    try {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('删除这张餐照？'),
          content: const Text('删除照片不影响已记录的食物营养。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('删除', style: TextStyle(color: ctx.tokens.coral)),
            ),
          ],
        ),
      );
      if (yes != true || !mounted || !controller.isPhotoSlotCurrent(slot)) {
        return;
      }
      await controller.deleteMealPhoto(photo);
      if (!mounted ||
          !controller.isPhotoSlotCurrent(slot) ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('餐照已删除')));
    } catch (error) {
      if (mounted && controller.isPhotoSlotCurrent(slot)) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('删除失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos(ref.watch(bodyTraceControllerProvider));
    final current = photos.isEmpty
        ? null
        : photos[_page.clamp(0, photos.length - 1)];
    return AmbientScaffold(
      wash: AmbientWash.yellow,
      body: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Text(
                  '${widget.photo.mealType.label}餐照',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: '删除餐照',
                onPressed: current == null || _deleting
                    ? null
                    : () => _delete(current),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          Expanded(
            child: photos.isEmpty
                ? const Center(child: Text('这张餐照已移除'))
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
                                viewerSticker: _sticker && index == _page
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
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('${photos.indexOf(current) + 1} / ${photos.length}'),
                  const SizedBox(width: 16),
                  FilledButton.tonal(
                    onPressed: () => setState(() => _sticker = !_sticker),
                    child: Text(_sticker ? '查看原图' : '查看贴纸'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
