import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../ui/components/floating_action_button.dart';

class TransactionPrefill {
  final double amount;
  final String type; // 'expense', 'transfer', or 'income'
  final String note;
  final String accountHint;
  final DateTime date;

  const TransactionPrefill({
    required this.amount,
    required this.type,
    required this.note,
    required this.accountHint,
    required this.date,
  });

  factory TransactionPrefill.fromMap(Map<dynamic, dynamic> map) {
    final amountVal = (map['amount'] as num?)?.toDouble() ?? 0.0;
    final rawType = (map['type'] as String?) ?? 'expense';
    final type = (rawType == 'income' || rawType == 'transfer' || rawType == 'expense')
        ? rawType
        : 'expense';
    final note = (map['note'] as String?) ?? '';
    final accountHint = (map['accountHint'] as String?) ?? '';
    final dateMs = (map['dateMs'] as num?)?.toInt();

    return TransactionPrefill(
      amount: amountVal,
      type: type,
      note: note,
      accountHint: accountHint,
      date: dateMs != null && dateMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(dateMs)
          : DateTime.now(),
    );
  }
}

class BankAlertService {
  BankAlertService._();
  static final BankAlertService instance = BankAlertService._();

  static const MethodChannel _channel =
      MethodChannel('com.example.my_money_flutter/bank_alerts');

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) {
      await checkPendingTransaction();
      return;
    }
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPendingTransaction' && call.arguments is Map) {
        _dispatchPrefill(call.arguments as Map<dynamic, dynamic>);
      }
    });

    await checkPendingTransaction();
  }

  Future<void> checkPendingTransaction() async {
    try {
      final result = await _channel.invokeMethod<dynamic>('getPendingTransaction');
      if (result is Map) {
        _dispatchPrefill(result);
      }
    } catch (e) {
      debugPrint('BankAlertService.checkPendingTransaction error: $e');
    }
  }

  void _dispatchPrefill(Map<dynamic, dynamic> data) {
    final prefill = TransactionPrefill.fromMap(data);
    if (prefill.amount <= 0) return;
    FloatingActionButtonMorph.prefillNotifier.value = prefill;
  }

  Future<bool> hasNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasNotificationPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestNotificationPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isNotificationListenerEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('isNotificationListenerEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openNotificationListenerSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openNotificationListenerSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasSmsPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasSmsPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestSmsPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestSmsPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isBankAlertsEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('isBankAlertsEnabled') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setBankAlertsEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setBankAlertsEnabled', {'enabled': enabled});
    } catch (_) {}
  }
}
