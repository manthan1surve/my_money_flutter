import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_money_flutter/models/models.dart';
import 'package:my_money_flutter/services/local_store.dart';

void main() {
  group('LocalStore Persistence Tests', () {
    test('Saves and loads accounts and categories', () async {
      SharedPreferences.setMockInitialValues({});
      final accounts = [
        Account(id: 'a1', name: 'Bank', balance: 2500.50, createdAt: 100),
      ];
      final categories = [
        CategoryModel(id: 'c1', name: 'Food', icon: '🍔', type: 'expense'),
      ];

      await LocalStore.saveAccounts(accounts);
      await LocalStore.saveCategories(categories);

      final loadedAccounts = await LocalStore.loadAccounts();
      final loadedCategories = await LocalStore.loadCategories();

      expect(loadedAccounts.length, 1);
      expect(loadedAccounts.first.name, 'Bank');
      expect(loadedAccounts.first.balance, 2500.50);
      expect(loadedCategories.length, 1);
      expect(loadedCategories.first.name, 'Food');
    });
  });
}
