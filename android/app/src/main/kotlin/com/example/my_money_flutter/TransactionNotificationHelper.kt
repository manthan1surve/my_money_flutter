package com.example.my_money_flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import java.text.NumberFormat
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger

object TransactionNotificationHelper {
    const val CHANNEL_ID = "bank_transaction_alerts"
    private const val CHANNEL_NAME = "Bank Transaction Alerts"
    private const val CHANNEL_DESC = "Quick-add notifications when debit, sent, or received messages arrive"
    private const val PREFS_NAME = "ducat_bank_alerts_prefs"
    private const val KEY_ALERTS_ENABLED = "bank_alerts_enabled"

    const val EXTRA_PENDING_TX = "pending_bank_tx"
    const val EXTRA_AMOUNT = "tx_amount"
    const val EXTRA_TYPE = "tx_type"
    const val EXTRA_NOTE = "tx_note"
    const val EXTRA_ACCOUNT_HINT = "tx_account_hint"
    const val EXTRA_DATE_MS = "tx_date_ms"

    private val notificationIdGenerator = AtomicInteger(2000)

    fun isAlertsEnabled(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_ALERTS_ENABLED, true)
    }

    fun setAlertsEnabled(context: Context, enabled: Boolean) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_ALERTS_ENABLED, enabled).apply()
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = manager.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = CHANNEL_DESC
                    enableVibration(true)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }

    fun hasNotificationPermission(context: Context): Boolean {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val runtimeGranted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            return runtimeGranted && manager.areNotificationsEnabled()
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            return manager.areNotificationsEnabled()
        }
        return true
    }

    fun showTransactionNotification(context: Context, parsed: ParsedBankMessage) {
        if (!hasNotificationPermission(context)) return
        ensureChannel(context)

        val notifId = notificationIdGenerator.incrementAndGet()
        val formattedAmount = formatInr(parsed.amount)

        val title = when (parsed.kind) {
            "sent" -> "Sent $formattedAmount"
            "received" -> "Received $formattedAmount"
            else -> "Debited $formattedAmount"
        }

        val subtitleParts = mutableListOf<String>()
        if (parsed.accountHint.isNotEmpty()) {
            subtitleParts.add("A/C ${parsed.accountHint}")
        }
        if (parsed.note.isNotEmpty()) {
            subtitleParts.add(parsed.note)
        }
        val body = if (subtitleParts.isNotEmpty()) {
            "${subtitleParts.joinToString(" • ")} • Tap to add"
        } else {
            "Tap to add transaction to Ducat"
        }

        val contentPendingIntent = createLaunchIntent(
            context = context,
            requestCode = notifId * 10,
            parsed = parsed,
            transactionType = parsed.defaultTransactionType
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val smallIconRes = context.resources.getIdentifier("ic_launcher", "mipmap", context.packageName)
            .takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info

        builder
            .setSmallIcon(smallIconRes)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(contentPendingIntent)

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            builder.setPriority(Notification.PRIORITY_HIGH)
        }

        // Action buttons tailored to message type:
        // debit -> Expense | sent -> Expense or Transfer | received -> Income
        when (parsed.kind) {
            "sent" -> {
                builder.addAction(
                    buildAction(
                        context = context,
                        requestCode = notifId * 10 + 1,
                        label = "Add Expense",
                        parsed = parsed,
                        transactionType = "expense"
                    )
                )
                builder.addAction(
                    buildAction(
                        context = context,
                        requestCode = notifId * 10 + 2,
                        label = "Add Transfer",
                        parsed = parsed,
                        transactionType = "transfer"
                    )
                )
            }
            "received" -> {
                builder.addAction(
                    buildAction(
                        context = context,
                        requestCode = notifId * 10 + 1,
                        label = "Add Income",
                        parsed = parsed,
                        transactionType = "income"
                    )
                )
            }
            else -> {
                builder.addAction(
                    buildAction(
                        context = context,
                        requestCode = notifId * 10 + 1,
                        label = "Add Expense",
                        parsed = parsed,
                        transactionType = "expense"
                    )
                )
            }
        }

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notifId, builder.build())
    }

    private fun buildAction(
        context: Context,
        requestCode: Int,
        label: String,
        parsed: ParsedBankMessage,
        transactionType: String
    ): Notification.Action {
        val intent = createLaunchIntent(context, requestCode, parsed, transactionType)
        return Notification.Action.Builder(null, label, intent).build()
    }

    private fun createLaunchIntent(
        context: Context,
        requestCode: Int,
        parsed: ParsedBankMessage,
        transactionType: String
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_PENDING_TX, true)
            putExtra(EXTRA_AMOUNT, parsed.amount)
            putExtra(EXTRA_TYPE, transactionType)
            putExtra(EXTRA_NOTE, parsed.note)
            putExtra(EXTRA_ACCOUNT_HINT, parsed.accountHint)
            putExtra(EXTRA_DATE_MS, parsed.timestampMs)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun formatInr(amount: Double): String {
        val format = NumberFormat.getNumberInstance(Locale("en", "IN")).apply {
            minimumFractionDigits = if (amount % 1.0 == 0.0) 0 else 2
            maximumFractionDigits = 2
        }
        return "₹${format.format(amount)}"
    }
}
