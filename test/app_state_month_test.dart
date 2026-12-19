import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/app_state.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MonthDatabase implements Database {
  _MonthDatabase(this.db);
  final Database db;
  final readEntered = Completer<void>();
  final unblock = Completer<void>();
  bool block = true;
  bool failRead = false;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    if (block &&
        table == 'tx' &&
        where?.startsWith('occurred_at>=? AND occurred_at<?') == true &&
        whereArgs?.first == DateTime(2024, 2).millisecondsSinceEpoch) {
      block = false;
      readEntered.complete();
      await unblock.future;
      if (failRead) throw StateError('synthetic read failure');
    }
    return db.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) => db.transaction(action, exclusive: exclusive);

  @override
  Future<void> execute(String sql, [List<Object?>? args]) =>
      db.execute(sql, args);

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? args,
  ]) => db.rawQuery(sql, args);

  @override
  Future<int> rawUpdate(String sql, [List<Object?>? args]) =>
      db.rawUpdate(sql, args);

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) => db.insert(
    table,
    values,
    nullColumnHack: nullColumnHack,
    conflictAlgorithm: conflictAlgorithm,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(AppState, _MonthDatabase)> _fixture() async {
  final db = await databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  addTearDown(db.close);
  final delayedDb = _MonthDatabase(db);
  final state = AppState(await Repo.fromDb(delayedDb))
    ..month = DateTime(2024, 1);
  addTearDown(state.dispose);
  for (final month in [1, 2, 3]) {
    await db.insert('tx', {
      'id': 'synthetic-$month',
      'type': 'expense',
      'amount': month * 1000,
      'merchant': '테스트 $month',
      'category': '식비',
      'occurred_at': DateTime(2024, month, 10).millisecondsSinceEpoch,
      'source': 'manual',
    });
  }
  await state.refresh();
  expect(state.rows.single.id, 'synthetic-1');
  return (state, delayedDb);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'slow previous-month rows cannot overwrite latest month totals and rows',
    () async {
      final (state, delayedDb) = await _fixture();
      final slow = state.shiftMonth(1);
      await delayedDb.readEntered.future;
      try {
        await state.shiftMonth(1);
        expect(state.month, DateTime(2024, 3));
        expect(state.rows.single.id, 'synthetic-3');
        expect(state.summary.expense, 3000);
      } finally {
        delayedDb.unblock.complete();
        await slow;
      }
      expect(state.month, DateTime(2024, 3));
      expect(state.summary.expense, 3000);
      expect(state.rows.single.id, 'synthetic-3');
    },
  );

  test(
    'pending and failed navigation keep the last displayed month coherent',
    () async {
      final (state, delayedDb) = await _fixture();
      delayedDb.failRead = true;
      final failed = expectLater(state.shiftMonth(1), throwsStateError);
      await delayedDb.readEntered.future;
      try {
        expect(state.month, DateTime(2024, 1));
        expect(state.rows.single.id, 'synthetic-1');
        expect(state.summary.expense, 1000);
      } finally {
        delayedDb.unblock.complete();
        await failed;
      }
      expect(state.month, DateTime(2024, 1));
      expect(state.rows.single.id, 'synthetic-1');
      expect(state.summary.expense, 1000);

      await state.shiftMonth(1);
      expect(state.month, DateTime(2024, 2));
      expect(state.rows.single.id, 'synthetic-2');
      expect(state.summary.expense, 2000);
    },
  );
}
