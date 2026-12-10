import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:my_money_flutter/models/models.dart';
import 'package:my_money_flutter/services/local_store.dart';

void main() {
  sqfliteFfiInit();

  tearDownAll(() async {
    await LocalStore.resetForTest();
  });

  Future<void> initFreshStore({
    Map<String, Object> prefs = const {},
    Future<File?> Function()? legacyTransactionsFileProvider,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await LocalStore.resetForTest(
      customDb: db,
      legacyTransactionsFileProvider: legacyTransactionsFileProvider,
    );
  }

  group('LocalStore SQLite Persistence Tests', () {
    test('Saves and loads accounts and categories', () async {
      await initFreshStore();
      final accounts = [
        Account(id: 'a1', name: 'Bank', balance: 2500.50, createdAt: 100, position: 0),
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

    test('Saves and loads debts', () async {
      await initFreshStore();
      final debts = [
        DebtModel(
          id: 'd1',
          personName: 'Rahul',
          amount: 1000.0,
          paidAmount: 400.0,
          type: 'lent',
          note: 'Dinner split',
          date: 1700000000000,
        ),
      ];

      await LocalStore.saveDebts(debts);
      final loadedDebts = await LocalStore.loadDebts();

      expect(loadedDebts.length, 1);
      expect(loadedDebts.first.personName, 'Rahul');
      expect(loadedDebts.first.remainingAmount, 600.0);
      expect(loadedDebts.first.isSettled, isFalse);
    });

    test('Supports single-row upsert and delete operations', () async {
      await initFreshStore();

      final tx1 = TransactionModel(
        id: 't1',
        amount: 120.0,
        type: 'expense',
        categoryId: 'c1',
        accountId: 'a1',
        note: 'Coffee',
        date: 1700000001000,
      );
      final tx2 = TransactionModel(
        id: 't2',
        amount: 500.0,
        type: 'income',
        categoryId: 'c2',
        accountId: 'a1',
        note: 'Bonus',
        date: 1700000002000,
      );

      await LocalStore.upsertTransaction(tx1);
      await LocalStore.upsertTransaction(tx2);

      var loadedTx = await LocalStore.loadTransactions();
      expect(loadedTx.length, 2);
      // Sorted descending by date
      expect(loadedTx.first.id, 't2');

      // Update existing transaction
      final tx1Updated = TransactionModel(
        id: 't1',
        amount: 150.0,
        type: 'expense',
        categoryId: 'c1',
        accountId: 'a1',
        note: 'Coffee + snack',
        date: 1700000001000,
      );
      await LocalStore.upsertTransaction(tx1Updated);
      loadedTx = await LocalStore.loadTransactions();
      expect(loadedTx.length, 2);
      expect(loadedTx.last.amount, 150.0);
      expect(loadedTx.last.note, 'Coffee + snack');

      await LocalStore.deleteTransaction('t2');
      loadedTx = await LocalStore.loadTransactions();
      expect(loadedTx.length, 1);
      expect(loadedTx.first.id, 't1');

      // Single-row account, category, debt upserts & deletes
      await LocalStore.upsertAccounts([
        Account(id: 'a1', name: 'Main', balance: 900, createdAt: 10, position: 1),
        Account(id: 'a2', name: 'Cash', balance: 100, createdAt: 20, position: 0),
      ]);
      var loadedAcc = await LocalStore.loadAccounts();
      expect(loadedAcc.map((a) => a.id).toList(), ['a2', 'a1']);

      await LocalStore.deleteAccount('a2');
      loadedAcc = await LocalStore.loadAccounts();
      expect(loadedAcc.length, 1);
      expect(loadedAcc.first.id, 'a1');

      await LocalStore.upsertCategory(
        CategoryModel(id: 'c1', name: 'Groceries', icon: '🛒', type: 'expense'),
      );
      expect((await LocalStore.loadCategories()).length, 1);
      await LocalStore.deleteCategory('c1');
      expect((await LocalStore.loadCategories()), isEmpty);

      final debt = DebtModel(
        id: 'd1',
        personName: 'Sam',
        amount: 300,
        type: 'borrowed',
        date: 1700000000000,
      );
      await LocalStore.upsertDebt(debt);
      expect((await LocalStore.loadDebts()).length, 1);
      await LocalStore.deleteDebt('d1');
      expect((await LocalStore.loadDebts()), isEmpty);

      await LocalStore.clearAll();
      expect(await LocalStore.loadTransactions(), isEmpty);
      expect(await LocalStore.loadAccounts(), isEmpty);
    });

    test('Migrates legacy JSON and SharedPreferences safely and preserves pending deltas', () async {
      final tempDir = await Directory.systemTemp.createTemp('ducat_sqlite_mig_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final legacyTxFile = File('${tempDir.path}/transactions_store.json');
      final legacyTxPayload = [
        {
          'id': 'tx_legacy_1',
          'amount': 425.75,
          'type': 'expense',
          'categoryId': 'cat_1',
          'accountId': 'acc_1',
          'toAccountId': '',
          'note': 'Legacy lunch',
          'date': 1700000500000,
        },
      ];
      await legacyTxFile.writeAsString(json.encode(legacyTxPayload));

      const pendingDeltaJson =
          '[{"col":"transactions","docId":"tx_legacy_1","op":"set","data":{"amount":425.75}}]';

      await initFreshStore(
        prefs: {
          'ls_accounts': json.encode([
            {
              'id': 'acc_1',
              'name': 'NKGSB',
              'balance': 2000.0,
              'createdAt': 1000,
              'position': 0,
            }
          ]),
          'ls_categories': json.encode([
            {
              'id': 'cat_1',
              'name': 'Food',
              'icon': '🍔',
              'type': 'expense',
            }
          ]),
          'ls_debts': json.encode([
            {
              'id': 'debt_1',
              'personName': 'Aai',
              'amount': 500.0,
              'paidAmount': 100.0,
              'type': 'lent',
              'accountId': 'acc_1',
              'note': 'Tea',
              'date': 1700000100000,
            }
          ]),
          'ls_pending_deltas': pendingDeltaJson,
        },
        legacyTransactionsFileProvider: () async => legacyTxFile,
      );

      final accounts = await LocalStore.loadAccounts();
      final categories = await LocalStore.loadCategories();
      final debts = await LocalStore.loadDebts();
      final txs = await LocalStore.loadTransactions();

      expect(accounts.length, 1);
      expect(accounts.first.name, 'NKGSB');
      expect(categories.length, 1);
      expect(categories.first.name, 'Food');
      expect(debts.length, 1);
      expect(debts.first.personName, 'Aai');
      expect(txs.length, 1);
      expect(txs.first.note, 'Legacy lunch');

      // Legacy file should be removed after verified migration, and pending deltas preserved.
      expect(await legacyTxFile.exists(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('ls_sqlite_migrated'), isTrue);
      expect(prefs.getString('ls_accounts'), isNull);
      expect(prefs.getString('ls_categories'), isNull);
      expect(prefs.getString('ls_debts'), isNull);
      expect(prefs.getString('ls_pending_deltas'), pendingDeltaJson);
    });
  });
}
