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
  group('onConfigure', () {
    var dir = normalize(
      absolute(join('.dart_tool', 'idb_sqflite_test', 'on_configure')),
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

    test('journal mode WAL, at each open', () async {
      var calls = 0;
      var factory = getIdbFactorySqflite(
        databaseFactoryFfi,
        onConfigure: (db) async {
          calls++;
          await db.setJournalMode('WAL');
        },
      ).sandbox(path: dir);
      const name = 'wal.db';
      await factory.deleteDatabase(name);

      var db = await open(factory, name);
      expect(calls, 1);
      expect(await pragma(db, 'journal_mode'), 'wal');
      var txn = db.transaction(storeName, idbModeReadWrite);
      await txn.objectStore(storeName).put('value', 'key');
      await txn.completed;
      db.close();

      db = await open(factory, name);
      expect(calls, 2);
      expect(await pragma(db, 'journal_mode'), 'wal');
      txn = db.transaction(storeName, idbModeReadOnly);
      expect(await txn.objectStore(storeName).getObject('key'), 'value');
      await txn.completed;
      db.close();
    });

    test('runs before the foreign keys are turned on', () async {
      Object? foreignKeysBefore;
      var factory = getIdbFactorySqflite(
        databaseFactoryFfi,
        onConfigure: (db) async {
          foreignKeysBefore = (await db.rawQuery(
            'PRAGMA foreign_keys',
          )).first.values.first;
          await db.execute('PRAGMA foreign_keys = OFF');
        },
      ).sandbox(path: dir);
      const name = 'foreign_keys.db';
      await factory.deleteDatabase(name);

      var db = await open(factory, name);
      expect(foreignKeysBefore, 0);
      expect(await pragma(db, 'foreign_keys'), 1);
      db.close();
    });

    test('an exception fails the open', () async {
      var failing = getIdbFactorySqflite(
        databaseFactoryFfi,
        onConfigure: (_) => throw StateError('onConfigure'),
      ).sandbox(path: dir);
      const name = 'failing.db';
      await failing.deleteDatabase(name);
      await expectLater(open(failing, name), throwsStateError);

      // The file opens again without it.
      var db = await open(
        getIdbFactorySqflite(databaseFactoryFfi),
        join(dir, name),
      );
      expect(db.objectStoreNames, [storeName]);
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
}
