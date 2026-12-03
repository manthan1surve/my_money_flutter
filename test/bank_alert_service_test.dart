import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/services/bank_alert_service.dart';

void main() {
  group('TransactionPrefill & BankAlertService Safety Tests', () {
    test('TransactionPrefill.fromMap handles empty and malformed payloads safely', () {
      final empty = TransactionPrefill.fromMap({});
      expect(empty.amount, 0.0);
      expect(empty.type, 'expense');
      expect(empty.note, '');
      expect(empty.accountHint, '');

      final invalidType = TransactionPrefill.fromMap({
        'amount': 450,
        'type': 'unknown_type',
        'note': 'UPI payment',
        'accountHint': 'HDFC',
        'dateMs': -1,
      });
      expect(invalidType.amount, 450.0);
      expect(invalidType.type, 'expense');
      expect(invalidType.note, 'UPI payment');
      expect(invalidType.accountHint, 'HDFC');
    });
  });
}
