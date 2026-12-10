package com.aigcwe.bodytrace

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * Android 原生体感倾角与晃动通道处理器（基于 [SensorManager] 加速度计）。
 *
 * 将设备加速度换算为统一屏幕坐标系 `[fx, fy]`（单位 `g`，`+X` 向右、`+Y` 向下；
 * 竖屏静止正立约为 `[0.0, 1.0]`），在页面取消监听或引擎销毁时自动注销传感器。
 */
class MotionTiltHandler(
    context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler, SensorEventListener {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val accelerometer: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private var channel: EventChannel? = EventChannel(messenger, CHANNEL_NAME).apply {
        setStreamHandler(this@MotionTiltHandler)
    }
    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        sensorManager?.unregisterListener(this)
        val sensor = accelerometer ?: return
        sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
    }

    override fun onCancel(arguments: Any?) {
        sensorManager?.unregisterListener(this)
        eventSink = null
    }

    override fun onSensorChanged(event: SensorEvent?) {
        val values = event?.values ?: return
        if (values.size < 2) return
        val fx = (-values[0] / GRAVITY_EARTH).toDouble()
        val fy = (values[1] / GRAVITY_EARTH).toDouble()
        eventSink?.success(listOf(fx, fy))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    fun detach() {
        sensorManager?.unregisterListener(this)
        eventSink = null
        channel?.setStreamHandler(null)
        channel = null
    }

    private companion object {
        const val CHANNEL_NAME = "com.bodytrace/motion_tilt"
        const val GRAVITY_EARTH = 9.81f
    }
}
