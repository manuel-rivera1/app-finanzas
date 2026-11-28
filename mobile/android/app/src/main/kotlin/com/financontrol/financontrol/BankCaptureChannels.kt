package com.financontrol.financontrol

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class BankCaptureChannels(private val activity: Activity, messenger: BinaryMessenger) {
    private val methodChannel = MethodChannel(messenger, "financontrol/bank_capture")
    private val eventChannel = EventChannel(messenger, "financontrol/bank_capture_events")
    private var eventSink: EventChannel.EventSink? = null

    init {
        methodChannel.setMethodCallHandler(::handle)
        eventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                eventSink = events
                active = this@BankCaptureChannels
            }

            override fun onCancel(arguments: Any?) = clearSink()
        })
    }

    fun dispose() {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        clearSink()
    }

    private fun clearSink() {
        eventSink = null
        if (active === this) active = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getStatus" -> {
                    val permitted = BankNotificationListener.hasAccess(activity)
                    if (permitted) BankNotificationListener.requestRebindIfNeeded(activity)
                    else BankCaptureStore.discardUnimported(activity)
                    result.success(BankCaptureStore.status(activity) + mapOf(
                        "permissionGranted" to permitted,
                        "listenerConnected" to (permitted && BankNotificationListener.connected),
                    ))
                }
                "openSettings" -> result.success(openSettings())
                "configure" -> {
                    require(call.hasArgument("ownerId"))
                    val ownerId = call.argument<String>("ownerId")?.also(::validateOwner)
                    val banks = call.argument<List<String>>("enabledBanks")?.map {
                        requireNotNull(CaptureBank.fromId(it))
                    }?.toSet()
                    BankCaptureStore.configure(activity, ownerId, banks)
                    result.success(null)
                }
                "drain" -> {
                    val ownerId = requireNotNull(call.argument<String>("ownerId")).also(::validateOwner)
                    if (!BankNotificationListener.hasAccess(activity)) {
                        BankCaptureStore.discardUnimported(activity)
                        result.success(emptyList<Any>())
                    } else {
                        result.success(BankCaptureStore.drain(activity, ownerId))
                    }
                }
                "ack" -> {
                    val ownerId = requireNotNull(call.argument<String>("ownerId")).also(::validateOwner)
                    val ids = requireNotNull(call.argument<List<String>>("captureIds"))
                    require(ids.size <= 200 && ids.all(captureId::matches))
                    BankCaptureStore.acknowledge(activity, ownerId, ids.toSet())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: IllegalArgumentException) {
            result.error("invalid_argument", "Argumentos de captura no válidos.", null)
        } catch (_: ClassCastException) {
            result.error("invalid_argument", "Argumentos de captura no válidos.", null)
        } catch (_: Exception) {
            result.error("capture_unavailable", "La captura bancaria no está disponible.", null)
        }
    }

    private fun validateOwner(value: String) {
        require(value.isNotBlank() && value.length <= 200)
    }

    private fun openSettings(): Boolean = try {
        activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        private val captureId = Regex("[a-f0-9]{64}")
        private val handler = Handler(Looper.getMainLooper())
        private var active: BankCaptureChannels? = null

        fun notifyChanged() {
            handler.post { active?.eventSink?.success(null) }
        }
    }
}
