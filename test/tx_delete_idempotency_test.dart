import 'package:flutter_test/flutter_test.dart';
import 'package:jumeoni/data/repo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'repeated deletion from a stale list never rewrites either paired row',
    () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(db.close);
      final repo = await Repo.fromDb(db);
      final day = DateTime(2027, 4, 11);
      await repo.addManual(
        type: 'expense',
        amount: 1000,
        title: '합성 출금',
        at: day,
      );
      await repo.addManual(
        type: 'income',
        amount: 1000,
        title: '합성 입금',
        at: day,
      );
      final rows = await repo.monthTx(day);
      final a = rows.first.id, b = rows.last.id;
      await db.update('tx', {'pair_id': b}, where: 'id=?', whereArgs: [a]);
      await db.update('tx', {'pair_id': a}, where: 'id=?', whereArgs: [b]);
      await db.execute('CREATE TABLE delete_writes (row_id TEXT NOT NULL)');
      await db.execute('''
      CREATE TRIGGER tx_delete_audit AFTER UPDATE OF deleted_at ON tx
      BEGIN INSERT INTO delete_writes (row_id) VALUES (NEW.id); END
    ''');

      await repo.delete(a);
      await repo.delete(a); // Same stale row reopened.
      await repo.delete(b); // Paired stale row reopened.
      final writes = await db.query('delete_writes');
      expect(writes.length, 2);
      expect(
        writes.map((row) => row['row_id']),
        unorderedEquals([a, b]),
      );
      expect(await repo.monthTx(day), isEmpty);
    },
  );
}
