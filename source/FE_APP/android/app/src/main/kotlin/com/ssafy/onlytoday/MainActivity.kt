package com.ssafy.onlytoday

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import kotlin.math.asin
import kotlin.math.atan2

class MainActivity : FlutterActivity() {
    private var orientationHandler: OrientationStreamHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        orientationHandler = OrientationStreamHandler(this)
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "stellarium/orientation"
        ).setStreamHandler(orientationHandler)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        orientationHandler?.dispose()
        orientationHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

private class OrientationStreamHandler(
    private val context: Context
) : EventChannel.StreamHandler, SensorEventListener {
    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val rotationSensor =
        sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    private var sink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        val sensor = rotationSensor
        if (sensor == null) {
            events.error(
                "SENSOR_UNAVAILABLE",
                "This device has no rotation-vector sensor.",
                null
            )
            return
        }
        sensorManager.registerListener(
            this,
            sensor,
            SensorManager.SENSOR_DELAY_GAME,
            20_000
        )
    }

    override fun onCancel(arguments: Any?) {
        sensorManager.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_ROTATION_VECTOR) return

        val rotation = FloatArray(9)
        val remapped = FloatArray(9)
        SensorManager.getRotationMatrixFromVector(rotation, event.values)

        val displayRotation =
            (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager)
                .defaultDisplay.rotation
        val axes = when (displayRotation) {
            Surface.ROTATION_90 -> Pair(SensorManager.AXIS_Y, SensorManager.AXIS_MINUS_X)
            Surface.ROTATION_180 -> Pair(SensorManager.AXIS_MINUS_X, SensorManager.AXIS_MINUS_Y)
            Surface.ROTATION_270 -> Pair(SensorManager.AXIS_MINUS_Y, SensorManager.AXIS_X)
            else -> Pair(SensorManager.AXIS_X, SensorManager.AXIS_Y)
        }
        SensorManager.remapCoordinateSystem(rotation, axes.first, axes.second, remapped)

        // 화면을 보면서 휴대폰 뒷면을 하늘로 향할 때의 device -Z를 사용한다.
        val east = -remapped[2].toDouble()
        val north = -remapped[5].toDouble()
        val up = -remapped[8].toDouble().coerceIn(-1.0, 1.0)
        var azimuth = Math.toDegrees(atan2(east, north))
        if (azimuth < 0) azimuth += 360.0
        val altitude = Math.toDegrees(asin(up))

        // 화면 위쪽(device +Y)이 월드에서 향하는 방향. 시선 축 기준의 비틀림은
        // Dart 가 이 벡터로 구한다.
        //
        // getOrientation() 의 roll 을 보내지 않는 이유: 그 값은 ±90도로 접히고,
        // 하늘을 올려다볼 때(pitch 90도 부근) 오일러 각이 짐벌락에 걸려 튄다.
        // 별 지도는 정확히 그 자세로 쓰는 화면이라 둘 다 치명적이다.
        sink?.success(
            mapOf(
                "azimuth" to azimuth,
                "altitude" to altitude,
                "upEast" to remapped[1].toDouble(),
                "upNorth" to remapped[4].toDouble(),
                "upZenith" to remapped[7].toDouble()
            )
        )
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    fun dispose() {
        sensorManager.unregisterListener(this)
        sink = null
    }
}
