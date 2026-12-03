import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/models/models.dart';
import 'package:my_money_flutter/services/financial_ai_assistant.dart';
import 'package:my_money_flutter/services/spending_coach_service.dart';

void main() {
  final currency = CurrencyModel(code: 'INR', symbol: '₹', name: 'Indian Rupee');
  final categories = [
    CategoryModel(id: 'c_food', name: 'Food', icon: '🍔', type: 'expense'),
    CategoryModel(id: 'c_travel', name: 'Travel', icon: '🚗', type: 'expense'),
    CategoryModel(id: 'c_salary', name: 'Salary', icon: '💼', type: 'income'),
  ];
  final fixedNow = DateTime(2026, 9, 25);

  group('SpendingCoachService Tests', () {
    test('Flags Food spike and identifies McD note cluster', () {
      final txs = [
        // Baseline: Jul & Aug Food = 1500/mo avg
        TransactionModel(
          id: 'b1',
          amount: 1500,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Groceries',
          date: DateTime(2026, 7, 10).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'b2',
          amount: 1500,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Groceries',
          date: DateTime(2026, 8, 12).millisecondsSinceEpoch,
        ),
        // Sep Food = 3000 (+100% vs avg), mostly McD (2100 across 3 orders)
        TransactionModel(
          id: 'c1',
          amount: 700,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'McD',
          date: DateTime(2026, 9, 3).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'c2',
          amount: 800,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'mcd burger',
          date: DateTime(2026, 9, 10).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'c3',
          amount: 600,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Paid at McD',
          date: DateTime(2026, 9, 18).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'c4',
          amount: 900,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Groceries',
          date: DateTime(2026, 9, 20).millisecondsSinceEpoch,
        ),
      ];

      final tips = SpendingCoachService.generateTips(
        transactions: txs,
        categories: categories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(tips, isNotEmpty);
      final first = tips.first;
      expect(first.severity, SpendingCoachSeverity.spendLess);
      expect(first.categoryName, 'Food');
      expect(first.topNoteLabel?.toLowerCase(), 'mcd');
      expect(first.title, contains('Spend less on'));
      expect(first.message, contains('3 purchases'));
      expect(first.matchingTransactions.length, 3);
    });

    test('Returns ON TRACK tip when spending is below baseline', () {
      final txs = [
        TransactionModel(
          id: 'b1',
          amount: 4000,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Dining',
          date: DateTime(2026, 8, 10).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'c1',
          amount: 1200,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Groceries',
          date: DateTime(2026, 9, 10).millisecondsSinceEpoch,
        ),
      ];

      final tips = SpendingCoachService.generateTips(
        transactions: txs,
        categories: categories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(tips.length, 1);
      expect(tips.first.severity, SpendingCoachSeverity.onTrack);
      expect(tips.first.accentColor, const Color(0xFF00FE06));
    });

    test('Integrates with FinancialAiAssistant for "Where should I spend less?"', () {
      final txs = [
        TransactionModel(
          id: 'b1',
          amount: 1000,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Snacks',
          date: DateTime(2026, 8, 5).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'c1',
          amount: 2000,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'McD',
          date: DateTime(2026, 9, 5).millisecondsSinceEpoch,
        ),
      ];

      final res = FinancialAiAssistant.processQuery(
        query: 'Where should I spend less?',
        transactions: txs,
        categories: categories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(res.title, contains('McD'));
      expect(res.insights.first, contains('Food'));
      expect(res.matchedTransactions.length, 1);
    });

    test('Does not flag trivial ₹6 expense as TOP SPEND when no income yet', () {
      final txs = [
        TransactionModel(
          id: 't_small',
          amount: 6.0,
          type: 'expense',
          categoryId: 'c_food',
          accountId: 'a1',
          note: 'Printing',
          date: DateTime(2026, 9, 2).millisecondsSinceEpoch,
        ),
      ];

      final tips = SpendingCoachService.generateTips(
        transactions: txs,
        categories: categories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(tips.length, 1);
      expect(tips.first.severity, SpendingCoachSeverity.onTrack);
      expect(tips.first.badge, 'ON TRACK');
    });

    test('Detects EARNED MORE in Grants with note "mom gave"', () {
      final grantCategories = [
        ...categories,
        CategoryModel(id: 'c_grants', name: 'Grants', icon: '🎓', type: 'income'),
      ];
      final txs = [
        TransactionModel(
          id: 'g_b1',
          amount: 1000.0,
          type: 'income',
          categoryId: 'c_grants',
          accountId: 'a1',
          note: 'Stipend',
          date: DateTime(2026, 7, 10).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'g_b2',
          amount: 1000.0,
          type: 'income',
          categoryId: 'c_grants',
          accountId: 'a1',
          note: 'Stipend',
          date: DateTime(2026, 8, 10).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'g_c1',
          amount: 2500.0,
          type: 'income',
          categoryId: 'c_grants',
          accountId: 'a1',
          note: 'mom gave',
          date: DateTime(2026, 9, 5).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 'g_c2',
          amount: 1500.0,
          type: 'income',
          categoryId: 'c_grants',
          accountId: 'a1',
          note: 'mom gave',
          date: DateTime(2026, 9, 12).millisecondsSinceEpoch,
        ),
      ];

      final tips = SpendingCoachService.generateTips(
        transactions: txs,
        categories: grantCategories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(tips.any((t) => t.severity == SpendingCoachSeverity.earnedMore), isTrue);
      final grantTip = tips.firstWhere((t) => t.severity == SpendingCoachSeverity.earnedMore);
      expect(grantTip.badge, 'EARNED MORE');
      expect(grantTip.title, contains('Grants'));
      expect(grantTip.title.toLowerCase(), contains('mom gave'));
      expect(grantTip.matchingTransactions.length, 2);
    });

    test('Detects EARNED LESS after mid-month but skips early-month false alarm', () {
      final txs = [
        TransactionModel(
          id: 's_b1',
          amount: 10000.0,
          type: 'income',
          categoryId: 'c_salary',
          accountId: 'a1',
          note: 'Salary',
          date: DateTime(2026, 8, 15).millisecondsSinceEpoch,
        ),
        TransactionModel(
          id: 's_c1',
          amount: 4000.0,
          type: 'income',
          categoryId: 'c_salary',
          accountId: 'a1',
          note: 'Partial salary',
          date: DateTime(2026, 9, 5).millisecondsSinceEpoch,
        ),
      ];

      final tips = SpendingCoachService.generateTips(
        transactions: txs,
        categories: categories,
        currency: currency,
        referenceDate: fixedNow,
      );

      expect(tips.any((t) => t.severity == SpendingCoachSeverity.earnedLess), isTrue);
      final lessTip = tips.firstWhere((t) => t.severity == SpendingCoachSeverity.earnedLess);
      expect(lessTip.badge, 'EARNED LESS');
      expect(lessTip.title, contains('Salary'));

      // Early in the current calendar month (day 3): should NOT trigger EARNED LESS
      final now = DateTime.now();
      final earlyMonth = DateTime(now.year, now.month, 3);
      final prevMonth = DateTime(now.year, now.month - 1, 15);
      final earlyTxs = [
        TransactionModel(
          id: 'e_b1',
          amount: 10000.0,
          type: 'income',
          categoryId: 'c_salary',
          accountId: 'a1',
          note: 'Salary',
          date: prevMonth.millisecondsSinceEpoch,
        ),
      ];
      final earlyTips = SpendingCoachService.generateTips(
        transactions: earlyTxs,
        categories: categories,
        currency: currency,
        referenceDate: earlyMonth,
      );
      expect(earlyTips.any((t) => t.severity == SpendingCoachSeverity.earnedLess), isFalse);
    });
  });
}
