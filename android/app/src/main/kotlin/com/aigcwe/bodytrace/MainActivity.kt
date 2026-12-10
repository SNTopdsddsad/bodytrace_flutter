package com.aigcwe.bodytrace

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Android 主入口 Activity：
 * - 注册离线贴纸抠图处理器 [StickerCutoutHandler]；
 * - 为国产 Android ROM（如缺少 Google Health Connect 的机型）与桌面小组件桥接提供优雅的空实现（No-Op），
 *   确保跨平台调用绝不抛出 `MissingPluginException`。
 */
class MainActivity : FlutterActivity() {
    private var cutout: StickerCutoutHandler? = null
    private var motionTilt: MotionTiltHandler? = null
    private var healthSyncChannel: MethodChannel? = null
    private var widgetBridgeChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        cutout = StickerCutoutHandler(applicationContext, messenger)
        motionTilt = MotionTiltHandler(applicationContext, messenger)

        // 健康同步通道：在 Android 端优雅回退为 supported = false，前端据此无感收起健康卡片
        healthSyncChannel = MethodChannel(messenger, "com.aigcwe.bodytrace/health_sync").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAvailability" -> result.success(
                        mapOf(
                            "supported" to false,
                            "platform" to "android",
                            "reason" to "unavailable",
                        ),
                    )
                    "requestReadAuthorization" -> result.success(
                        mapOf("requested" to false),
                    )
                    "readDailyActivity" -> {
                        val args = call.arguments as? Map<*, *>
                        val date = args?.get("date") as? String ?: ""
                        result.success(
                            mapOf(
                                "date" to date,
                                "activeEnergyKcal" to 0.0,
                                "basalEnergyKcal" to 0.0,
                                "steps" to 0,
                                "workouts" to emptyList<Map<String, Any>>(),
                            ),
                        )
                    }
                    "readRecentMeasurements" -> result.success(
                        mapOf("samples" to emptyList<Map<String, Any>>()),
                    )
                    else -> result.notImplemented()
                }
            }
        }

        // 桌面小组件桥接通道：Android 端暂未启用桌面小组件，返回安全空响应
        widgetBridgeChannel = MethodChannel(messenger, "com.aigcwe.bodytrace/widget_bridge").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateSnapshot" -> result.success(false)
                    "clearSnapshot" -> result.success(false)
                    "consumeInitialDeepLink" -> result.success(null)
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        cutout?.detach()
        cutout = null
        motionTilt?.detach()
        motionTilt = null
        healthSyncChannel?.setMethodCallHandler(null)
        healthSyncChannel = null
        widgetBridgeChannel?.setMethodCallHandler(null)
        widgetBridgeChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
