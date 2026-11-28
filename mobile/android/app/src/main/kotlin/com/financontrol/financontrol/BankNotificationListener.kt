package com.financontrol.financontrol

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class BankNotificationListener : NotificationListenerService() {
    override fun onListenerConnected() {
        connected = true
        BankCaptureChannels.notifyChanged()
    }

    override fun onListenerDisconnected() {
        connected = false
        try {
            if (hasAccess(this)) requestRebindIfNeeded(this)
            else BankCaptureStore.discardUnimported(this)
        } catch (_: Exception) {
            // Storage and permission failures are exposed through the status channel.
        }
        BankCaptureChannels.notifyChanged()
    }

    override fun onDestroy() {
        connected = false
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val bank = CaptureBank.fromPackage(sbn.packageName) ?: return
        if (sbn.user != Process.myUserHandle()) return
        try {
            if (!connected || !hasAccess(this)) return
            val owner = BankCaptureStore.ownerFor(this, bank) ?: return
            val notification = sbn.notification
            if (notification.flags and Notification.FLAG_GROUP_SUMMARY != 0 ||
                notification.category == Notification.CATEGORY_PROMO || sbn.postTime !in BankCapture.acceptedDates
            ) return

            val operation = BankNotificationParsers.parse(bank, notificationFields(notification)) ?: return
            val capture = BankCapture.fromNotification(sbn.key, bank, operation, notification.`when`, sbn.postTime)
            if (BankCaptureStore.store(this, owner, capture)) BankCaptureChannels.notifyChanged()
        } catch (_: Exception) {
            // Dropping a failed capture prevents a raw payload from reaching logs or storage.
        }
    }

    private fun notificationFields(notification: Notification): List<String> {
        val extras = notification.extras ?: return emptyList()
        val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES).orEmpty()
        if (lines.size > 12) return emptyList()
        return listOfNotNull(
            extras.getCharSequence(Notification.EXTRA_TITLE),
            extras.getCharSequence(Notification.EXTRA_TITLE_BIG),
            extras.getCharSequence(Notification.EXTRA_TEXT),
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
            extras.getCharSequence(Notification.EXTRA_SUB_TEXT),
            extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT),
            extras.getCharSequence(Notification.EXTRA_INFO_TEXT),
            notification.tickerText,
        ).plus(lines.filterNotNull()).map(CharSequence::toString)
    }

    companion object {
        @Volatile
        var connected = false
            private set
        private var lastRebindAt: Long? = null

        fun hasAccess(context: Context): Boolean {
            val component = ComponentName(context, BankNotificationListener::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                return context.getSystemService(NotificationManager::class.java)
                    .isNotificationListenerAccessGranted(component)
            }
            return Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
                ?.split(':')?.any { ComponentName.unflattenFromString(it) == component } == true
        }

        @Synchronized
        fun requestRebindIfNeeded(context: Context) {
            if (connected) return
            val now = SystemClock.elapsedRealtime()
            if (lastRebindAt?.let { now - it < 5_000 } == true) return
            lastRebindAt = now
            requestRebind(ComponentName(context, BankNotificationListener::class.java))
        }
    }
}
