package com.example.my_money_flutter

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class SmsBroadcastReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!TransactionNotificationHelper.isAlertsEnabled(context.applicationContext)) return

        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages.isNullOrEmpty()) return

        val fullBody = StringBuilder()
        var timestampMs = System.currentTimeMillis()
        for (sms in messages) {
            sms.messageBody?.let { fullBody.append(it) }
            if (sms.timestampMillis > 0) {
                timestampMs = sms.timestampMillis
            }
        }

        val parsed = BankMessageParser.parse(fullBody.toString(), timestampMs) ?: return
        if (BankMessageParser.isDuplicateAndMark(context, parsed)) return

        TransactionNotificationHelper.showTransactionNotification(context.applicationContext, parsed)
    }
}
