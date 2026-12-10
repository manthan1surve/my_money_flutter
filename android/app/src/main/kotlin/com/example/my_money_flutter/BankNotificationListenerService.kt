package com.example.my_money_flutter

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class BankNotificationListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!TransactionNotificationHelper.isAlertsEnabled(applicationContext)) return

        // Never react to notifications posted by Ducat itself.
        if (sbn.packageName == packageName) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""

        val body = if (bigText.length >= text.length) bigText else text
        val combined = "$title\n$body".trim()
        if (combined.isEmpty()) return

        val parsed = BankMessageParser.parse(combined, sbn.postTime) ?: return
        if (BankMessageParser.isDuplicateAndMark(applicationContext, parsed)) return

        TransactionNotificationHelper.showTransactionNotification(applicationContext, parsed)
    }
}
