import 'package:flutter/material.dart';
import '../core/currency_format.dart';
import '../models/models.dart';

/// Severity/tone of a [SpendingCoachTip].
enum SpendingCoachSeverity {
  spendLess,
  headsUp,
  earnedMore,
  earnedLess,
  onTrack,
}

/// A single actionable spending insight grounded in category trends and transaction notes.
class SpendingCoachTip {
  final String badge;
  final String title;
  final String message;
  final String categoryId;
  final String categoryName;
  final String categoryIcon;
  final String? topNoteLabel;
  final SpendingCoachSeverity severity;
  final Color accentColor;
  final List<TransactionModel> matchingTransactions;

  const SpendingCoachTip({
    required this.badge,
    required this.title,
    required this.message,
    required this.categoryId,
    required this.categoryName,
    required this.categoryIcon,
    this.topNoteLabel,
    required this.severity,
    required this.accentColor,
    this.matchingTransactions = const [],
  });
}

class _NoteCluster {
  final String key;
  String displayLabel;
  double totalAmount = 0.0;
  final List<TransactionModel> transactions = [];

  _NoteCluster(this.key, this.displayLabel);
}

/// Analyzes monthly category spending against historical baselines and clusters
/// transaction notes (e.g. "McD", "Coffee") to generate actionable cut-back tips.
class SpendingCoachService {
  static final RegExp _punctuationRegex = RegExp(r'[^a-z0-9\s]');
  static final RegExp _multiSpaceRegex = RegExp(r'\s+');
  static const Set<String> _stopWords = {
    'at',
    'for',
    'from',
    'to',
    'in',
    'on',
    'with',
    'the',
    'a',
    'an',
    'paid',
    'pay',
    'bill',
    'bills',
    'order',
    'ordered',
    'bought',
    'purchase',
    'purchased',
  };

  /// Generates up to 3 [SpendingCoachTip]s for [referenceDate]'s calendar month.
  static List<SpendingCoachTip> generateTips({
    required List<TransactionModel> transactions,
    required List<CategoryModel> categories,
    required CurrencyModel currency,
    DateTime? referenceDate,
  }) {
    final now = referenceDate ?? DateTime.now();
    final sym = currency.symbol;
    final catMap = {for (final c in categories) c.id: c};

    final curMonthStart = DateTime(now.year, now.month, 1);
    final curMonthEnd = DateTime(now.year, now.month + 1, 0, 23, 59, 59, 999);
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final isCurrentCalendarMonth =
        now.year == DateTime.now().year && now.month == DateTime.now().month;
    final daysElapsed = isCurrentCalendarMonth ? now.day.clamp(1, daysInMonth) : daysInMonth;

    // 3-month baseline window before curMonthStart
    final baselineStart = DateTime(now.year, now.month - 3, 1);

    final Map<String, double> curCatSpend = {};
    final Map<String, List<TransactionModel>> curCatTxs = {};
    final Map<String, Map<String, double>> baselineCatMonths = {};

    final Map<String, double> curIncomeCatTotal = {};
    final Map<String, List<TransactionModel>> curIncomeCatTxs = {};
    final Map<String, Map<String, double>> baselineIncomeCatMonths = {};

    double curTotalExpense = 0.0;
    double curTotalIncome = 0.0;

    for (final t in transactions) {
      final d = DateTime.fromMillisecondsSinceEpoch(t.date);
      final inCurMonth = !d.isBefore(curMonthStart) && !d.isAfter(curMonthEnd);

      if (inCurMonth) {
        if (t.type == 'expense') {
          curTotalExpense += t.amount;
          curCatSpend[t.categoryId] = (curCatSpend[t.categoryId] ?? 0.0) + t.amount;
          curCatTxs.putIfAbsent(t.categoryId, () => []).add(t);
        } else if (t.type == 'income') {
          curTotalIncome += t.amount;
          curIncomeCatTotal[t.categoryId] =
              (curIncomeCatTotal[t.categoryId] ?? 0.0) + t.amount;
          curIncomeCatTxs.putIfAbsent(t.categoryId, () => []).add(t);
        }
      } else if (!d.isBefore(baselineStart) && d.isBefore(curMonthStart)) {
        final mKey = '${d.year}-${d.month.toString().padLeft(2, '0')}';
        if (t.type == 'expense') {
          baselineCatMonths
              .putIfAbsent(t.categoryId, () => {})
              .update(mKey, (v) => v + t.amount, ifAbsent: () => t.amount);
        } else if (t.type == 'income') {
          baselineIncomeCatMonths
              .putIfAbsent(t.categoryId, () => {})
              .update(mKey, (v) => v + t.amount, ifAbsent: () => t.amount);
        }
      }
    }

    if (curCatSpend.isEmpty &&
        curIncomeCatTotal.isEmpty &&
        baselineIncomeCatMonths.isEmpty) {
      return const [];
    }

    final expenseTips = <SpendingCoachTip>[];
    final flaggedCatIds = <String>{};

    // Rank categories by overspend ratio vs baseline (or total spend if no baseline)
    final catEntries = curCatSpend.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    for (final entry in catEntries) {
      if (expenseTips.length >= 2) break;
      final catId = entry.key;
      final curSpend = entry.value;
      final cat = catMap[catId];
      if (cat == null) continue;

      final monthMap = baselineCatMonths[catId];
      final hasBaseline = monthMap != null && monthMap.isNotEmpty;
      final baselineAvg = hasBaseline
          ? monthMap.values.fold<double>(0.0, (s, v) => s + v) / monthMap.length
          : 0.0;

      // Pace-adjusted projection for the current month
      final projectedSpend = (curSpend / daysElapsed) * daysInMonth;
      final effectiveSpend = curSpend >= baselineAvg ? curSpend : projectedSpend;

      const double minMeaningfulSpend = 100.0;
      final bool isSpike = hasBaseline &&
          baselineAvg > 0 &&
          effectiveSpend >= baselineAvg * 1.20 &&
          curSpend >= minMeaningfulSpend;

      final bool isTopDrainWithoutBaseline = !hasBaseline &&
          expenseTips.isEmpty &&
          curSpend >= minMeaningfulSpend &&
          ((curTotalIncome > 0 && curTotalExpense > curTotalIncome * 0.7) ||
              (curTotalIncome <= 0 && curTotalExpense >= 500.0));

      if (!isSpike && !isTopDrainWithoutBaseline) continue;

      flaggedCatIds.add(catId);
      final txs = curCatTxs[catId] ?? const [];
      final clusters = _clusterNotes(txs);
      final topCluster = clusters.isNotEmpty ? clusters.first : null;

      final pctOver = hasBaseline && baselineAvg > 0
          ? (((effectiveSpend - baselineAvg) / baselineAvg) * 100).round()
          : 0;

      final String message;
      final String title;
      if (topCluster != null && topCluster.totalAmount > 0) {
        final sharePct = ((topCluster.totalAmount / curSpend) * 100).round();
        final count = topCluster.transactions.length;
        final orderWord = count == 1 ? 'purchase' : 'purchases';
        title = 'Spend less on ${topCluster.displayLabel} in ${cat.name}';
        if (isSpike) {
          message =
              '${cat.icon} ${cat.name} is up $pctOver% vs your avg ($sym${curSpend.formatIndianCurrency()}). '
              '${topCluster.displayLabel} makes up $sharePct% ($sym${topCluster.totalAmount.formatIndianCurrency()} across $count $orderWord).';
        } else {
          message =
              '${cat.icon} ${cat.name} is your top expense ($sym${curSpend.formatIndianCurrency()}). '
              'Cutting back on ${topCluster.displayLabel} ($sym${topCluster.totalAmount.formatIndianCurrency()}, $count $orderWord) could save the most.';
        }
      } else {
        title = 'Spend less on ${cat.name}';
        message = isSpike
            ? '${cat.icon} ${cat.name} spending is $sym${curSpend.formatIndianCurrency()} ($pctOver% above your $sym${baselineAvg.formatIndianCurrency()} avg).'
            : '${cat.icon} ${cat.name} is your highest expense this month at $sym${curSpend.formatIndianCurrency()}.';
      }

      expenseTips.add(
        SpendingCoachTip(
          badge: isSpike ? 'SPEND LESS' : 'TOP SPEND',
          title: title,
          message: message,
          categoryId: cat.id,
          categoryName: cat.name,
          categoryIcon: cat.icon,
          topNoteLabel: topCluster?.displayLabel,
          severity: isSpike
              ? SpendingCoachSeverity.spendLess
              : SpendingCoachSeverity.headsUp,
          accentColor: isSpike
              ? const Color(0xFFFE0000)
              : const Color(0xFFFF9800),
          matchingTransactions:
              topCluster != null ? topCluster.transactions : txs,
        ),
      );
    }

    // Also surface a repeat-purchase habit tip if a single note appears >= 3 times
    // in a category not already flagged, or as a second tip
    if (expenseTips.length < 2) {
      for (final entry in catEntries) {
        if (expenseTips.length >= 2) break;
        final catId = entry.key;
        if (flaggedCatIds.contains(catId)) continue;
        final cat = catMap[catId];
        if (cat == null) continue;

        final clusters = _clusterNotes(curCatTxs[catId] ?? const []);
        final repeat = clusters
            .where((c) => c.transactions.length >= 3 && c.totalAmount >= 100.0)
            .toList();
        if (repeat.isEmpty) continue;

        final top = repeat.first;
        final halfSave = top.totalAmount / 2;
        expenseTips.add(
          SpendingCoachTip(
            badge: 'HABIT',
            title: 'Frequent ${top.displayLabel} in ${cat.name}',
            message:
                '${cat.icon} You spent $sym${top.totalAmount.formatIndianCurrency()} on ${top.displayLabel} (${top.transactions.length} times). Cutting back by half saves $sym${halfSave.formatIndianCurrency()}.',
            categoryId: cat.id,
            categoryName: cat.name,
            categoryIcon: cat.icon,
            topNoteLabel: top.displayLabel,
            severity: SpendingCoachSeverity.headsUp,
            accentColor: const Color(0xFFFF9800),
            matchingTransactions: top.transactions,
          ),
        );
      }
    }

    // ── Income Insights (Earned More / Earned Less) ──────────────────────────
    final incomeTips = _buildIncomeTips(
      catMap: catMap,
      curIncomeCatTotal: curIncomeCatTotal,
      curIncomeCatTxs: curIncomeCatTxs,
      baselineIncomeCatMonths: baselineIncomeCatMonths,
      isCurrentCalendarMonth: isCurrentCalendarMonth,
      daysElapsed: daysElapsed,
      sym: sym,
    );

    final tips = <SpendingCoachTip>[
      ...expenseTips,
      ...incomeTips,
    ];

    // Positive reinforcement if no cut-back warnings or income changes were triggered
    if (tips.isEmpty && catEntries.isNotEmpty) {
      final topEntry = catEntries.first;
      final cat = catMap[topEntry.key];
      if (cat != null) {
        final txs = curCatTxs[cat.id] ?? const [];
        final clusters = _clusterNotes(txs);
        final topNote = clusters.isNotEmpty ? clusters.first : null;
        tips.add(
          SpendingCoachTip(
            badge: 'ON TRACK',
            title: 'Spending looks balanced',
            message: topNote != null
                ? 'Your categories are within your normal range. Top item: ${topNote.displayLabel} in ${cat.icon} ${cat.name} ($sym${topNote.totalAmount.formatIndianCurrency()}).'
                : 'Your spending is within your normal monthly range ($sym${curTotalExpense.formatIndianCurrency()} total).',
            categoryId: cat.id,
            categoryName: cat.name,
            categoryIcon: cat.icon,
            topNoteLabel: topNote?.displayLabel,
            severity: SpendingCoachSeverity.onTrack,
            accentColor: const Color(0xFF00FE06),
            matchingTransactions: topNote != null ? topNote.transactions : txs,
          ),
        );
      }
    }

    return tips.take(4).toList();
  }

  static List<SpendingCoachTip> _buildIncomeTips({
    required Map<String, CategoryModel> catMap,
    required Map<String, double> curIncomeCatTotal,
    required Map<String, List<TransactionModel>> curIncomeCatTxs,
    required Map<String, Map<String, double>> baselineIncomeCatMonths,
    required bool isCurrentCalendarMonth,
    required int daysElapsed,
    required String sym,
  }) {
    const double minMeaningfulIncome = 100.0;
    final incomeTips = <SpendingCoachTip>[];
    final allIncomeCatIds = <String>{
      ...curIncomeCatTotal.keys,
      ...baselineIncomeCatMonths.keys,
    };

    // Sort by current income descending, then baseline average descending
    final sortedIds = allIncomeCatIds.toList()
      ..sort((a, b) {
        final curCmp = (curIncomeCatTotal[b] ?? 0.0)
            .compareTo(curIncomeCatTotal[a] ?? 0.0);
        if (curCmp != 0) return curCmp;
        final bAvg = baselineIncomeCatMonths[b]?.values
                .fold<double>(0.0, (s, v) => s + v) ??
            0.0;
        final aAvg = baselineIncomeCatMonths[a]?.values
                .fold<double>(0.0, (s, v) => s + v) ??
            0.0;
        return bAvg.compareTo(aAvg);
      });

    for (final catId in sortedIds) {
      if (incomeTips.length >= 2) break;
      final cat = catMap[catId];
      if (cat == null) continue;

      final curIncome = curIncomeCatTotal[catId] ?? 0.0;
      final monthMap = baselineIncomeCatMonths[catId];
      final hasBaseline = monthMap != null && monthMap.isNotEmpty;
      if (!hasBaseline) continue;

      final baselineAvg =
          monthMap.values.fold<double>(0.0, (s, v) => s + v) / monthMap.length;
      if (baselineAvg <= 0) continue;

      final txs = curIncomeCatTxs[catId] ?? const [];
      final clusters = _clusterNotes(txs);
      final topCluster = clusters.isNotEmpty ? clusters.first : null;

      if (curIncome >= baselineAvg * 1.20 &&
          curIncome >= minMeaningfulIncome) {
        final pctMore = (((curIncome - baselineAvg) / baselineAvg) * 100).round();
        final String title;
        final String message;
        if (topCluster != null && topCluster.totalAmount > 0) {
          final count = topCluster.transactions.length;
          final entryWord = count == 1 ? 'entry' : 'entries';
          title = 'Earned more in ${cat.name} (${topCluster.displayLabel})';
          message =
              '${cat.icon} ${cat.name} is up $pctMore% vs your avg ($sym${curIncome.formatIndianCurrency()}) — led by ${topCluster.displayLabel} ($sym${topCluster.totalAmount.formatIndianCurrency()} across $count $entryWord).';
        } else {
          title = 'Earned more in ${cat.name}';
          message =
              '${cat.icon} ${cat.name} income is $sym${curIncome.formatIndianCurrency()} ($pctMore% above your $sym${baselineAvg.formatIndianCurrency()} avg).';
        }

        incomeTips.add(
          SpendingCoachTip(
            badge: 'EARNED MORE',
            title: title,
            message: message,
            categoryId: cat.id,
            categoryName: cat.name,
            categoryIcon: cat.icon,
            topNoteLabel: topCluster?.displayLabel,
            severity: SpendingCoachSeverity.earnedMore,
            accentColor: const Color(0xFF00FE06),
            matchingTransactions:
                topCluster != null ? topCluster.transactions : txs,
          ),
        );
      } else if ((!isCurrentCalendarMonth || daysElapsed >= 15) &&
          baselineAvg >= minMeaningfulIncome &&
          curIncome <= baselineAvg * 0.80) {
        final pctLess = (((baselineAvg - curIncome) / baselineAvg) * 100).round();
        final title = 'Earned less in ${cat.name}';
        final message = topCluster != null && curIncome > 0
            ? '${cat.icon} ${cat.name} is down $pctLess% vs your avg ($sym${curIncome.formatIndianCurrency()} vs $sym${baselineAvg.formatIndianCurrency()} avg). Top source: ${topCluster.displayLabel} ($sym${topCluster.totalAmount.formatIndianCurrency()}).'
            : '${cat.icon} ${cat.name} is down $pctLess% vs your avg ($sym${curIncome.formatIndianCurrency()} vs $sym${baselineAvg.formatIndianCurrency()} avg).';

        incomeTips.add(
          SpendingCoachTip(
            badge: 'EARNED LESS',
            title: title,
            message: message,
            categoryId: cat.id,
            categoryName: cat.name,
            categoryIcon: cat.icon,
            topNoteLabel: topCluster?.displayLabel,
            severity: SpendingCoachSeverity.earnedLess,
            accentColor: const Color(0xFFFF9800),
            matchingTransactions: txs,
          ),
        );
      }
    }

    return incomeTips;
  }

  /// Normalizes and clusters transaction notes (e.g. "McD", "mcd burger" -> "McD").
  static List<_NoteCluster> _clusterNotes(List<TransactionModel> txs) {
    final Map<String, _NoteCluster> exactMap = {};

    for (final t in txs) {
      final raw = t.note.trim();
      if (raw.isEmpty) continue;
      final normalized = _normalizeNote(raw);
      if (normalized.isEmpty) continue;

      final cluster = exactMap.putIfAbsent(
        normalized,
        () => _NoteCluster(normalized, _formatDisplayLabel(raw, normalized)),
      );
      cluster.totalAmount += t.amount;
      cluster.transactions.add(t);
    }

    // Merge clusters that share the same primary token (e.g. "mcd" and "mcd burger")
    final clusters = exactMap.values.toList()
      ..sort((a, b) => a.key.length.compareTo(b.key.length));
    final List<_NoteCluster> merged = [];

    for (final c in clusters) {
      final firstToken = c.key.split(' ').first;
      _NoteCluster? parent;
      for (final m in merged) {
        if (m.key == firstToken ||
            (firstToken.length >= 3 && m.key.split(' ').first == firstToken)) {
          parent = m;
          break;
        }
      }
      if (parent != null) {
        parent.totalAmount += c.totalAmount;
        parent.transactions.addAll(c.transactions);
      } else {
        merged.add(c);
      }
    }

    merged.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
    return merged;
  }

  static String _normalizeNote(String raw) {
    final cleaned = raw
        .toLowerCase()
        .replaceAll(_punctuationRegex, ' ')
        .replaceAll(_multiSpaceRegex, ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    final tokens = cleaned
        .split(' ')
        .where((w) => w.isNotEmpty && !_stopWords.contains(w))
        .toList();
    return tokens.isEmpty ? cleaned : tokens.join(' ');
  }

  static String _formatDisplayLabel(String raw, String normalized) {
    // Preserve short/uppercase brand casing like "McD" or "KFC" if raw is concise
    final trimmed = raw.trim();
    if (trimmed.length <= 18 && !trimmed.contains(RegExp(r'\s{2,}'))) {
      return trimmed;
    }
    return normalized
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}
