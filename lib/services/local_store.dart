import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';

/// Persists app data locally in SQLite (`ducat.db`) for O(1) mutations and
/// indexed queries, with atomic one-time migration from legacy JSON /
/// SharedPreferences stores.
class LocalStore {
  static const _dbName = 'ducat.db';
  static const _dbVersion = 1;

  static const _keyAccounts = 'ls_accounts';
  static const _keyTransactions = 'ls_transactions';
  static const _keyCategories = 'ls_categories';
  static const _keyDebts = 'ls_debts';
  static const _keyLastSynced = 'ls_last_synced';
  static const _keyPendingSync = 'ls_pending_sync';
  static const _keyPendingDeltas = 'ls_pending_deltas';
  static const _keySqliteMigrated = 'ls_sqlite_migrated';
  static const _transactionsFileName = 'transactions_store.json';

  static SharedPreferences? _prefs;
  static Database? _db;
  static Future<Database>? _dbOpeningFuture;
  static Future<File?> Function()? _legacyTransactionsFileProvider;

  static Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  static Future<Database> _getDb() {
    if (_db != null && _db!.isOpen) return Future.value(_db!);
    return _dbOpeningFuture ??= _openAndMigrateDb();
  }

  /// Test helper to reset cached handles and optionally inject an in-memory DB
  /// or custom legacy JSON file path during unit tests.
  @visibleForTesting
  static Future<void> resetForTest({
    Database? customDb,
    Future<File?> Function()? legacyTransactionsFileProvider,
  }) async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = customDb;
    _dbOpeningFuture = null;
    _prefs = null;
    _legacyTransactionsFileProvider = legacyTransactionsFileProvider;
    if (customDb != null) {
      await _createSchema(customDb);
      await _migrateLegacyDataIfNeeded(customDb);
    }
  }

  static Future<Database> _openAndMigrateDb() async {
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      final db = await openDatabase(
        dbPath,
        version: _dbVersion,
        onCreate: (db, version) async => _createSchema(db),
      );
      await _migrateLegacyDataIfNeeded(db);
      _db = db;
      return db;
    } catch (e) {
      _dbOpeningFuture = null;
      rethrow;
    }
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        balance REAL NOT NULL,
        createdAt INTEGER NOT NULL,
        position INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        type TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        categoryId TEXT NOT NULL,
        accountId TEXT NOT NULL,
        toAccountId TEXT NOT NULL,
        note TEXT NOT NULL,
        date INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS debts (
        id TEXT PRIMARY KEY,
        personName TEXT NOT NULL,
        amount REAL NOT NULL,
        paidAmount REAL NOT NULL,
        type TEXT NOT NULL,
        accountId TEXT NOT NULL,
        note TEXT NOT NULL,
        date INTEGER NOT NULL,
        dueDate INTEGER
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(date DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_cat_date ON transactions(categoryId, date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_debts_date ON debts(date DESC)',
    );
  }

  static Future<File?> _resolveLegacyTransactionsFile() async {
    if (_legacyTransactionsFileProvider != null) {
      return _legacyTransactionsFileProvider!();
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_transactionsFileName');
    } catch (_) {
      return null;
    }
  }

  /// Idempotent atomic migration from legacy SharedPreferences + JSON file
  /// into SQLite. Runs once and verifies counts before cleaning up old files.
  static Future<void> _migrateLegacyDataIfNeeded(Database db) async {
    final prefs = await _getPrefs();
    if (prefs.getBool(_keySqliteMigrated) == true) return;

    final rawAccounts = prefs.getString(_keyAccounts);
    final rawCategories = prefs.getString(_keyCategories);
    final rawDebts = prefs.getString(_keyDebts);
    final legacyRawTxPrefs = prefs.getString(_keyTransactions);
    final txFile = await _resolveLegacyTransactionsFile();

    // Crash recovery for legacy temp file if primary was missing/empty.
    if (txFile != null) {
      try {
        final tempFile = File('${txFile.path}.tmp');
        if ((!await txFile.exists() || (await txFile.length()) == 0) &&
            await tempFile.exists() &&
            (await tempFile.length()) > 0) {
          if (await txFile.exists()) await txFile.delete();
          await tempFile.rename(txFile.path);
        }
      } catch (e) {
        debugPrint('[LocalStore] Temp recovery during migration skipped: $e');
      }
    }

    String? rawTransactions;
    if (txFile != null && await txFile.exists()) {
      final content = await txFile.readAsString();
      if (content.isNotEmpty) rawTransactions = content;
    } else if (legacyRawTxPrefs != null && legacyRawTxPrefs.isNotEmpty) {
      rawTransactions = legacyRawTxPrefs;
    }

    final accounts = <Account>[];
    if (rawAccounts != null && rawAccounts.isNotEmpty) {
      final List<dynamic> list = json.decode(rawAccounts);
      for (final m in list) {
        final map = Map<String, dynamic>.from(m);
        accounts.add(Account.fromMap(map['id'] as String, map));
      }
    }

    final categories = <CategoryModel>[];
    if (rawCategories != null && rawCategories.isNotEmpty) {
      final List<dynamic> list = json.decode(rawCategories);
      for (final m in list) {
        final map = Map<String, dynamic>.from(m);
        categories.add(CategoryModel.fromMap(map['id'] as String, map));
      }
    }

    final debts = <DebtModel>[];
    if (rawDebts != null && rawDebts.isNotEmpty) {
      final List<dynamic> list = json.decode(rawDebts);
      for (final m in list) {
        final map = Map<String, dynamic>.from(m);
        debts.add(DebtModel.fromMap(map['id'] as String, map));
      }
    }

    final transactions = <TransactionModel>[];
    if (rawTransactions != null && rawTransactions.isNotEmpty) {
      final decoded = await compute(_parseTransactionsInBackground, rawTransactions);
      transactions.addAll(decoded);
    }

    final hasLegacyData = accounts.isNotEmpty ||
        categories.isNotEmpty ||
        debts.isNotEmpty ||
        transactions.isNotEmpty;

    if (hasLegacyData) {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final c in categories) {
          batch.insert(
            'categories',
            {'id': c.id, ...c.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final d in debts) {
          batch.insert(
            'debts',
            {'id': d.id, ...d.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        for (final t in transactions) {
          batch.insert(
            'transactions',
            {'id': t.id, ...t.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });

      // Verify counts before marking migrated and cleaning up old files.
      final accCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM accounts'),
          ) ??
          0;
      final catCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM categories'),
          ) ??
          0;
      final debtCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM debts'),
          ) ??
          0;
      final txCount = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM transactions'),
          ) ??
          0;

      if (accCount < accounts.length ||
          catCount < categories.length ||
          debtCount < debts.length ||
          txCount < transactions.length) {
        throw StateError('SQLite migration verification count mismatch');
      }
    }

    await prefs.setBool(_keySqliteMigrated, true);

    // Cleanup legacy blobs after verified migration (never delete pending deltas!).
    await prefs.remove(_keyAccounts);
    await prefs.remove(_keyCategories);
    await prefs.remove(_keyDebts);
    await prefs.remove(_keyTransactions);
    if (txFile != null) {
      try {
        if (await txFile.exists()) await txFile.delete();
        final tempFile = File('${txFile.path}.tmp');
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
    }
  }

  // ── Accounts ─────────────────────────────────────────────────────────────

  static Future<void> saveAccounts(List<Account> accounts) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('accounts');
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('[LocalStore] saveAccounts error: $e');
    }
  }

  static Future<void> upsertAccount(Account account) async {
    try {
      final db = await _getDb();
      await db.insert(
        'accounts',
        {'id': account.id, ...account.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[LocalStore] upsertAccount error: $e');
    }
  }

  static Future<void> upsertAccounts(List<Account> accounts) async {
    if (accounts.isEmpty) return;
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final a in accounts) {
          batch.insert(
            'accounts',
            {'id': a.id, ...a.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('[LocalStore] upsertAccounts error: $e');
    }
  }

  static Future<void> deleteAccount(String id) async {
    try {
      final db = await _getDb();
      await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      debugPrint('[LocalStore] deleteAccount error: $e');
    }
  }

  static Future<List<Account>> loadAccounts() async {
    try {
      final db = await _getDb();
      final rows = await db.query('accounts', orderBy: 'position ASC, createdAt ASC');
      return rows
          .map((m) => Account.fromMap(m['id'] as String, m))
          .toList();
    } catch (e) {
      debugPrint('[LocalStore] loadAccounts error: $e');
      return [];
    }
  }

  // ── Transactions ─────────────────────────────────────────────────────────

  static Future<void> saveTransactions(List<TransactionModel> transactions) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('transactions');
        final batch = txn.batch();
        for (final t in transactions) {
          batch.insert(
            'transactions',
            {'id': t.id, ...t.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('[LocalStore] saveTransactions error: $e');
    }
  }

  static Future<void> upsertTransaction(TransactionModel tx) async {
    try {
      final db = await _getDb();
      await db.insert(
        'transactions',
        {'id': tx.id, ...tx.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[LocalStore] upsertTransaction error: $e');
    }
  }

  static Future<void> deleteTransaction(String id) async {
    try {
      final db = await _getDb();
      await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      debugPrint('[LocalStore] deleteTransaction error: $e');
    }
  }

  static Future<List<TransactionModel>> loadTransactions() async {
    try {
      final db = await _getDb();
      final rows = await db.query('transactions', orderBy: 'date DESC');
      return rows
          .map((m) => TransactionModel.fromMap(m['id'] as String, m))
          .toList();
    } catch (e) {
      debugPrint('[LocalStore] loadTransactions error: $e');
      return [];
    }
  }

  // ── Categories ───────────────────────────────────────────────────────────

  static Future<void> saveCategories(List<CategoryModel> categories) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('categories');
        final batch = txn.batch();
        for (final c in categories) {
          batch.insert(
            'categories',
            {'id': c.id, ...c.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('[LocalStore] saveCategories error: $e');
    }
  }

  static Future<void> upsertCategory(CategoryModel cat) async {
    try {
      final db = await _getDb();
      await db.insert(
        'categories',
        {'id': cat.id, ...cat.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[LocalStore] upsertCategory error: $e');
    }
  }

  static Future<void> deleteCategory(String id) async {
    try {
      final db = await _getDb();
      await db.delete('categories', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      debugPrint('[LocalStore] deleteCategory error: $e');
    }
  }

  static Future<List<CategoryModel>> loadCategories() async {
    try {
      final db = await _getDb();
      final rows = await db.query('categories');
      return rows
          .map((m) => CategoryModel.fromMap(m['id'] as String, m))
          .toList();
    } catch (e) {
      debugPrint('[LocalStore] loadCategories error: $e');
      return [];
    }
  }

  // ── Debts (Lent & Borrowed) ──────────────────────────────────────────────

  static Future<void> saveDebts(List<DebtModel> debts) async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('debts');
        final batch = txn.batch();
        for (final d in debts) {
          batch.insert(
            'debts',
            {'id': d.id, ...d.toMap()},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('[LocalStore] saveDebts error: $e');
    }
  }

  static Future<void> upsertDebt(DebtModel debt) async {
    try {
      final db = await _getDb();
      await db.insert(
        'debts',
        {'id': debt.id, ...debt.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('[LocalStore] upsertDebt error: $e');
    }
  }

  static Future<void> deleteDebt(String id) async {
    try {
      final db = await _getDb();
      await db.delete('debts', where: 'id = ?', whereArgs: [id]);
    } catch (e) {
      debugPrint('[LocalStore] deleteDebt error: $e');
    }
  }

  static Future<List<DebtModel>> loadDebts() async {
    try {
      final db = await _getDb();
      final rows = await db.query('debts', orderBy: 'date DESC');
      return rows
          .map((m) => DebtModel.fromMap(m['id'] as String, m))
          .toList();
    } catch (e) {
      debugPrint('[LocalStore] loadDebts error: $e');
      return [];
    }
  }

  // ── Sync metadata & Offline Delta Queue ──────────────────────────────────

  static Future<DateTime?> getLastSyncedAt() async {
    try {
      final prefs = await _getPrefs();
      final ms = prefs.getInt(_keyLastSynced);
      return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setLastSyncedAt(DateTime dt) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setInt(_keyLastSynced, dt.millisecondsSinceEpoch);
    } catch (_) {}
  }

  static Future<bool> getPendingSync() async {
    try {
      final prefs = await _getPrefs();
      return prefs.getBool(_keyPendingSync) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setPendingSync(bool value) async {
    try {
      final prefs = await _getPrefs();
      await prefs.setBool(_keyPendingSync, value);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> loadPendingDeltas() async {
    try {
      final prefs = await _getPrefs();
      final raw = prefs.getString(_keyPendingDeltas);
      if (raw == null || raw.isEmpty) return [];
      final List<dynamic> decoded = json.decode(raw);
      return decoded.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (e) {
      debugPrint('[LocalStore] loadPendingDeltas error: $e');
      return [];
    }
  }

  static Future<void> savePendingDeltas(List<Map<String, dynamic>> deltas) async {
    try {
      final prefs = await _getPrefs();
      if (deltas.isEmpty) {
        await prefs.remove(_keyPendingDeltas);
      } else {
        await prefs.setString(_keyPendingDeltas, json.encode(deltas));
      }
    } catch (e) {
      debugPrint('[LocalStore] savePendingDeltas error: $e');
    }
  }

  // ── Clear (on logout) ────────────────────────────────────────────────────

  static Future<void> clearAll() async {
    try {
      final db = await _getDb();
      await db.transaction((txn) async {
        await txn.delete('accounts');
        await txn.delete('transactions');
        await txn.delete('categories');
        await txn.delete('debts');
      });

      final prefs = await _getPrefs();
      await prefs.remove(_keyAccounts);
      await prefs.remove(_keyTransactions);
      await prefs.remove(_keyCategories);
      await prefs.remove(_keyDebts);
      await prefs.remove(_keyLastSynced);
      await prefs.remove(_keyPendingSync);
      await prefs.remove(_keyPendingDeltas);
      _prefs = null;

      final file = await _resolveLegacyTransactionsFile();
      if (file != null) {
        try {
          if (await file.exists()) await file.delete();
          final tempFile = File('${file.path}.tmp');
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[LocalStore] clearAll error: $e');
    }
  }
}

List<TransactionModel> _parseTransactionsInBackground(String raw) {
  final List<dynamic> list = json.decode(raw);
  return list
      .map((m) => TransactionModel.fromMap(m['id'] as String, Map<String, dynamic>.from(m)))
      .toList();
}
