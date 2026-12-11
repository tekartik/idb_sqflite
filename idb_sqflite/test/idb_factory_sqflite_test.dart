@TestOn('vm')
library;

import 'package:idb_sqflite/sdb_sqflite.dart';
import 'package:idb_sqflite/src/idb_import.dart';
import 'package:idb_sqflite/src/sqflite_database.dart' show IdbDatabaseSqflite;
import 'package:idb_sqflite/src/sqflite_factory.dart' show IdbFactorySqflite;
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

//import '../idb_test_common.dart';

void main() {
  databaseFactory = databaseFactoryFfi;
  var factory = idbFactorySqflite;

  group('sandbox_sqflite_ffi', () {
    var factory =
        idbFactorySqflite.sandbox(path: 'sandbox') as IdbFactorySandbox;

    test('delegatePath', () async {
      expect(
        factory.delegatePath('test.db'),
        endsWith(join('sandbox', 'test.db')),
      );
      expect(factory.delegatePath(inMemoryDatabasePath), inMemoryDatabasePath);
    });

    test('inMemoryDatabasesPath', () async {
      expect(
        await factory.getDatabaseFullPath(inMemoryDatabasePath),
        inMemoryDatabasePath,
      );
    });
    test('full path', () async {
      expect(
        await factory.getDatabaseFullPath('test.db'),
        endsWith(join('sandbox', 'test.db')),
      );
    });
  });
  group('sdb_factory_io', () {
    test('getDatabaseFullPath()', () async {
      expect(
        await factory.getDatabaseFullPath(inMemoryDatabasePath),
        inMemoryDatabasePath,
      );
      var databasesPath = await databaseFactory.getDatabasesPath();
      expect(
        canonicalize(await factory.getDatabaseFullPath('test.db')),
        canonicalize(join(databasesPath, 'test.db')),
      );

      expect(
        canonicalize(
          await factory.sandbox(path: 'sub').getDatabaseFullPath('test.db'),
        ),
        canonicalize(join(databasesPath, 'sub', 'test.db')),
      );
    });
    test('sqflite database path', () async {
      var databasesPath = await databaseFactory.getDatabasesPath();
      try {
        var here = normalize(
          absolute(join('.dart_tool', 'idb_sqflite_test', 'db_path')),
        );
        await databaseFactory.setDatabasesPath(here);

        expect(
          await factory.getDatabaseFullPath('test.db'),
          join(here, 'test.db'),
        );
      } finally {
        await databaseFactory.setDatabasesPath(databasesPath);
      }
    });
  });
  test('sandbox database path', () async {
    var here = normalize(
      absolute(join('.dart_tool', 'idb_sqflite_test', 'db_path')),
    );
    var sanboxed = factory.sandbox(path: here);

    expect(
      await sanboxed.getDatabaseFullPath('test.db'),
      join(here, 'test.db'),
    );
  });
  test('isImmutableDatabaseName()', () {
    var base = factory as IdbFactoryBase;
    expect(base.isImmutableDatabaseName('test'), isFalse);
    expect(base.isImmutableDatabaseName(':memory:'), isTrue);
    expect(base.isImmutableDatabaseName(inMemoryDatabasePath), isTrue);
  });
  group('supportsDatabaseNames', () {
    test('dbName', () async {
      var idbFactorySqflite = factory as IdbFactorySqflite;
      // ignore: deprecated_member_use
      expect(idbFactorySqflite.supportsDatabaseNames, isFalse);
      var sandboxed = factory.sandbox(path: 'sub');
      // ignore: deprecated_member_use
      expect(sandboxed.supportsDatabaseNames, isFalse);
    });
  });

  // The settings of the SQLite files come from the sqflite factory given
  // (README, 'WAL mode and SQLite settings').
  group('sqflite factory settings', () {
    var dir = normalize(
      absolute(join('.dart_tool', 'idb_sqflite_test', 'sqflite_factory')),
    );
    const storeName = 'store';

    /// Opens [name] of [factory] with one store, at version 1.
    Future<IdbDatabaseSqflite> open(IdbFactory factory, String name) async =>
        await factory.open(
              name,
              version: 1,
              onUpgradeNeeded: (event) =>
                  event.database.createObjectStore(storeName),
            )
            as IdbDatabaseSqflite;

    /// The value of the pragma [name] in the SQLite connection of [db].
    Future<Object?> pragma(IdbDatabaseSqflite db, String name) async =>
        (await db.sqlDb!.rawQuery('PRAGMA $name')).first.values.first;

    test('databaseFactoryFfiWal', () async {
      var factory = getIdbFactorySqflite(
        databaseFactoryFfiWal,
      ).sandbox(path: dir);
      const name = 'wal.db';
      await factory.deleteDatabase(name);

      var db = await open(factory, name);
      expect(await pragma(db, 'journal_mode'), 'wal');
      var txn = db.transaction(storeName, idbModeReadWrite);
      await txn.objectStore(storeName).put('value', 'key');
      await txn.completed;
      db.close();

      // At each open.
      db = await open(factory, name);
      expect(await pragma(db, 'journal_mode'), 'wal');
      txn = db.transaction(storeName, idbModeReadOnly);
      expect(await txn.objectStore(storeName).getObject('key'), 'value');
      await txn.completed;
      db.close();
    });

    test('withDefaultOpenOptions, before idb_sqflite configures', () async {
      var calls = 0;
      Object? foreignKeysBefore;
      var factory = getIdbFactorySqflite(
        databaseFactoryFfi.withDefaultOpenOptions(
          DefaultOpenDatabaseOptions(
            onConfigure: (db) async {
              calls++;
              foreignKeysBefore = (await db.rawQuery(
                'PRAGMA foreign_keys',
              )).first.values.first;
              await db.setJournalMode('WAL');
              await db.execute('PRAGMA synchronous = NORMAL');
            },
          ),
        ),
      ).sandbox(path: dir);
      const name = 'default_open_options.db';
      await factory.deleteDatabase(name);

      var db = await open(factory, name);
      expect(calls, 1);
      // Called first: idb_sqflite turns the foreign keys on after it.
      expect(foreignKeysBefore, 0);
      expect(await pragma(db, 'foreign_keys'), 1);
      expect(await pragma(db, 'journal_mode'), 'wal');
      expect(await pragma(db, 'synchronous'), 1);
      db.close();

      db = await open(factory, name);
      expect(calls, 2);
      db.close();
    });

    test('default, no WAL', () async {
      var factory = getIdbFactorySqflite(databaseFactoryFfi).sandbox(path: dir);
      const name = 'default.db';
      await factory.deleteDatabase(name);
      var db = await open(factory, name);
      expect(await pragma(db, 'journal_mode'), 'delete');
      db.close();
    });
  });
}
