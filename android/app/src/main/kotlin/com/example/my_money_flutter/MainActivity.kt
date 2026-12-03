package com.example.my_money_flutter

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.TextUtils
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.example.my_money_flutter/bank_alerts"
        private const val REQ_POST_NOTIFICATIONS = 1001
        private const val REQ_RECEIVE_SMS = 1002
    }

    private var methodChannel: MethodChannel? = null
    private var pendingTransaction: Map<String, Any>? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPermissionRequestCode: Int = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighRefreshRate()
        TransactionNotificationHelper.ensureChannel(this)
        captureTransactionFromIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureTransactionFromIntent(intent)
        pendingTransaction?.let { tx ->
            methodChannel?.invokeMethod("onPendingTransaction", tx)
            pendingTransaction = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingTransaction" -> {
                    val tx = pendingTransaction
                    pendingTransaction = null
                    result.success(tx)
                }
                "isBankAlertsEnabled" -> {
                    result.success(TransactionNotificationHelper.isAlertsEnabled(this))
                }
                "setBankAlertsEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    TransactionNotificationHelper.setAlertsEnabled(this, enabled)
                    result.success(enabled)
                }
                "isNotificationListenerEnabled" -> {
                    result.success(isNotificationServiceEnabled())
                }
                "openNotificationListenerSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "hasNotificationPermission" -> {
                    result.success(TransactionNotificationHelper.hasNotificationPermission(this))
                }
                "requestNotificationPermission" -> {
                    if (TransactionNotificationHelper.hasNotificationPermission(this)) {
                        result.success(true)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        pendingPermissionResult?.success(false)
                        pendingPermissionResult = result
                        pendingPermissionRequestCode = REQ_POST_NOTIFICATIONS
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS
                        )
                    } else {
                        openAppNotificationSettings()
                        result.success(false)
                    }
                }
                "hasSmsPermission" -> {
                    val granted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }
                "requestSmsPermission" -> {
                    val granted = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.RECEIVE_SMS
                    ) == PackageManager.PERMISSION_GRANTED
                    if (!granted) {
                        pendingPermissionResult?.success(false)
                        pendingPermissionResult = result
                        pendingPermissionRequestCode = REQ_RECEIVE_SMS
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECEIVE_SMS),
                            REQ_RECEIVE_SMS
                        )
                    } else {
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == pendingPermissionRequestCode && pendingPermissionResult != null) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (!granted &&
                requestCode == REQ_POST_NOTIFICATIONS &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                !ActivityCompat.shouldShowRequestPermissionRationale(
                    this,
                    Manifest.permission.POST_NOTIFICATIONS
                )
            ) {
                // Permission was permanently denied or suppressed by Android; open app notification settings.
                openAppNotificationSettings()
            }
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            pendingPermissionRequestCode = 0
        }
    }

    private fun openAppNotificationSettings() {
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = android.net.Uri.fromParts("package", packageName, null)
                }
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
        } catch (_: Exception) {}
    }

    private fun captureTransactionFromIntent(intent: Intent?) {
        if (intent == null) return
        if (!intent.getBooleanExtra(TransactionNotificationHelper.EXTRA_PENDING_TX, false)) return

        val amount = intent.getDoubleExtra(TransactionNotificationHelper.EXTRA_AMOUNT, 0.0)
        val type = intent.getStringExtra(TransactionNotificationHelper.EXTRA_TYPE) ?: "expense"
        val note = intent.getStringExtra(TransactionNotificationHelper.EXTRA_NOTE) ?: ""
        val accountHint = intent.getStringExtra(TransactionNotificationHelper.EXTRA_ACCOUNT_HINT) ?: ""
        val dateMs = intent.getLongExtra(TransactionNotificationHelper.EXTRA_DATE_MS, System.currentTimeMillis())

        if (amount > 0.0) {
            pendingTransaction = mapOf(
                "amount" to amount,
                "type" to type,
                "note" to note,
                "accountHint" to accountHint,
                "dateMs" to dateMs
            )
        }
        intent.removeExtra(TransactionNotificationHelper.EXTRA_PENDING_TX)
    }

    private fun isNotificationServiceEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        if (TextUtils.isEmpty(flat)) return false
        val names = flat.split(":")
        val myComponent = ComponentName(this, BankNotificationListenerService::class.java).flattenToString()
        return names.any { it.equals(myComponent, ignoreCase = true) }
    }

    private fun enableHighRefreshRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Android 11+ (API 30+)
            val currentDisplay = display ?: return
            val modes = currentDisplay.supportedModes
            val highestMode = modes.maxByOrNull { it.refreshRate }
            if (highestMode != null && highestMode.refreshRate >= 90.0f) {
                val params = window.attributes
                params.preferredDisplayModeId = highestMode.modeId
                window.attributes = params
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            // Android 6.0 - 10 (API 23 - 29)
            @Suppress("DEPRECATION")
            val currentDisplay = windowManager.defaultDisplay
            val modes = currentDisplay.supportedModes
            val highestMode = modes.maxByOrNull { it.refreshRate }
            if (highestMode != null && highestMode.refreshRate >= 90.0f) {
                val params = window.attributes
                params.preferredDisplayModeId = highestMode.modeId
                window.attributes = params
            }
        }

        // Android 15+ (API 35+) frame rate category via safe reflection (compatible with any compileSdk)
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                val method = window.javaClass.getMethod("setFrameRateCategory", Int::class.javaPrimitiveType)
                method.invoke(window, 2 /* WINDOW_FRAME_RATE_CATEGORY_HIGH */)
            } catch (_: Throwable) {}
        }
    }
}
