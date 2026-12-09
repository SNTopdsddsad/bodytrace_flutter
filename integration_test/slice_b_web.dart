import 'package:bodytrace_flutter/core/media/sticker_cache_memory.dart';
import 'package:bodytrace_flutter/core/media/sticker_cache_store.dart';
import 'package:bodytrace_flutter/core/models/auth_models.dart';
import 'package:bodytrace_flutter/core/models/meal_models.dart';
import 'package:bodytrace_flutter/core/network/api_client.dart';
import 'package:bodytrace_flutter/core/network/secure_store.dart';
import 'package:bodytrace_flutter/core/state/app_state.dart';
import 'package:bodytrace_flutter/core/theme/app_theme.dart';
import 'package:bodytrace_flutter/features/journal/meal_photo_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 仅供 test_driver/slice_b_web.mjs 的本机同源浏览器验收。
void main() {
  if (Uri.base.host != '127.0.0.1') {
    throw StateError('浏览器餐照验收仅可在本机回环地址运行。');
  }
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.ensureSemantics();
  final cache = StickerCacheStore();
  if (cache is! MemoryStickerCacheStore) {
    throw StateError('Web 应使用平台默认的内存餐照缓存。');
  }
  final controller = _BrowserController(cache);
  runApp(
    ProviderScope(
      overrides: [bodyTraceControllerProvider.overrideWith((_) => controller)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, child) {
              final state = ref.watch(bodyTraceControllerProvider);
              final group = state.summary!.byMeal.single;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      MealPhotoHeroSlot(group: group),
                      const SizedBox(width: 12),
                      MealPhotoCapturePill(
                        date: state.selectedDate,
                        group: group,
                      ),
                    ],
                  ),
                  MealPendingPhotosNotice(
                    date: state.selectedDate,
                    group: group,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _BrowserController extends BodyTraceController {
  _BrowserController(StickerCacheStore cache)
    : super(
        autoBootstrap: false,
        secureStore: MemoryKeyValueStore(),
        apiClient: BodyTraceApiClient(baseUrl: Uri.base.origin)
          ..setBearerToken('loopback-fixture'),
        stickerCache: cache,
      ) {
    state = state.copyWith(
      mode: AppSessionMode.live,
      baseUrl: Uri.base.origin,
      user: const AuthUser(id: 'loopback-fixture', name: '浏览器验收'),
      summary: DailySummary.fromJson({
        'date': state.selectedDate,
        'byMeal': [
          {'mealType': 'lunch', 'entries': [], 'photos': []},
        ],
      }),
    );
  }
}
