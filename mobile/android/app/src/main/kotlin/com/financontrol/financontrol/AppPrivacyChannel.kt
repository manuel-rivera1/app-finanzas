package com.financontrol.financontrol

import android.app.Activity
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class AppPrivacyChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "financontrol/app_privacy")
    private var pendingAuthentication: ((Boolean) -> Unit)? = null
    private var cancellation: CancellationSignal? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        val prompt = cancellation
        finishAuthentication(false)
        prompt?.cancel()
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode == deviceCredentialRequest) {
            finishAuthentication(resultCode == Activity.RESULT_OK)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getSettings" -> result.success(settings())
                "unlock" -> authenticate(result::success)
                "setLock" -> {
                    val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                    authenticate { accepted ->
                        if (!accepted) {
                            result.success(false)
                        } else {
                            try {
                                save(lockKey, enabled)
                                result.success(true)
                            } catch (_: Exception) {
                                result.error("privacy_unavailable", "No se pudo guardar el bloqueo.", null)
                            }
                        }
                    }
                }
                "setAutoLockSeconds" -> {
                    val seconds = requireNotNull(call.argument<Int>("seconds"))
                    require(seconds in allowedDelays)
                    if (!preferences(activity).getBoolean(lockKey, false)) {
                        result.success(false)
                    } else {
                        authenticate { accepted ->
                            if (!accepted) result.success(false)
                            else try {
                                check(preferences(activity).edit().putInt(delayKey, seconds).commit())
                                result.success(true)
                            } catch (_: Exception) {
                                result.error("privacy_unavailable", "No se pudo guardar el tiempo de bloqueo.", null)
                            }
                        }
                    }
                }
                "setHideScreen" -> {
                    save(hideScreenKey, requireNotNull(call.argument<Boolean>("enabled")))
                    result.success(null)
                }
                "openSecuritySettings" -> result.success(openSecuritySettings())
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("privacy_unavailable", "La protección de Android no está disponible.", null)
        }
    }

    private fun settings(): Map<String, Any> {
        val preferences = preferences(activity)
        return mapOf(
            "lockEnabled" to preferences.getBoolean(lockKey, false),
            "hideScreen" to preferences.getBoolean(hideScreenKey, false),
            "deviceSecure" to keyguard().isDeviceSecure,
            "autoLockSeconds" to preferences.getInt(delayKey, 0).let { if (it in allowedDelays) it else 0 },
        )
    }

    private fun save(key: String, enabled: Boolean) {
        check(preferences(activity).edit().putBoolean(key, enabled).commit())
        applyScreenProtection(activity)
    }

    private fun keyguard() = checkNotNull(activity.getSystemService(KeyguardManager::class.java))

    private fun authenticate(onFinished: (Boolean) -> Unit) {
        if (pendingAuthentication != null || !keyguard().isDeviceSecure || activity.isFinishing) {
            onFinished(false)
            return
        }
        pendingAuthentication = onFinished
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val signal = CancellationSignal()
                cancellation = signal
                val prompt = BiometricPrompt.Builder(activity)
                    .setTitle("Desbloquear FinanControl")
                    .setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                    ).build()
                prompt.authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (cancellation === signal) finishAuthentication(true)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        if (cancellation === signal) finishAuthentication(false)
                    }
                })
            } else {
                openDeviceCredential()
            }
        } catch (_: Exception) {
            finishAuthentication(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun openDeviceCredential() {
        val intent = keyguard().createConfirmDeviceCredentialIntent(
            "Desbloquear FinanControl", "Confirma la protección de tu dispositivo.",
        )
        if (intent == null) finishAuthentication(false)
        else activity.startActivityForResult(intent, deviceCredentialRequest)
    }

    private fun finishAuthentication(accepted: Boolean) {
        val current = pendingAuthentication
        pendingAuthentication = null
        cancellation = null
        current?.invoke(accepted)
    }

    private fun openSecuritySettings(): Boolean = try {
        activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        private const val lockKey = "lock_enabled"
        private const val hideScreenKey = "hide_screen"
        private const val delayKey = "auto_lock_seconds"
        private val allowedDelays = setOf(0, 30, 60, 300)
        private const val deviceCredentialRequest = 0x4FC

        private fun preferences(context: Context) =
            context.getSharedPreferences("app_privacy", Context.MODE_PRIVATE)

        fun applyScreenProtection(activity: Activity) {
            val preferences = preferences(activity)
            val protected = preferences.getBoolean(hideScreenKey, false) || preferences.getBoolean(lockKey, false)
            val flag = WindowManager.LayoutParams.FLAG_SECURE
            if (protected) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.setRecentsScreenshotEnabled(!protected)
            }
        }
    }
}
