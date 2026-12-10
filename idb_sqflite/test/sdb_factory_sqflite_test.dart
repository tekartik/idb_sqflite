@TestOn('vm')
library;

import 'package:idb_sqflite/sdb_sqflite.dart';
import 'package:idb_sqflite/src/idb_import.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

//import '../idb_test_common.dart';

void main() {
  databaseFactory = databaseFactoryFfi;
  var factory = sdbFactorySqflite;

  group('sdb_sandbox_sqflite_ffi', () {
    var factory =
        sdbFactorySqflite.sandbox(path: 'sandbox') as SdbFactorySandbox;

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

  test('onConfigure', () async {
    var calls = 0;
    var dir = normalize(
      absolute(join('.dart_tool', 'idb_sqflite_test', 'sdb_on_configure')),
    );
    var sdbFactory = sdbFactoryFromSqflite(
      databaseFactoryFfi,
      onConfigure: (db) async {
        calls++;
        await db.setJournalMode('WAL');
      },
    ).sandbox(path: dir);
    const name = 'wal.db';
    await sdbFactory.deleteDatabase(name);
    var store = SdbStoreRef<int, SdbModel>('store');
    var db = await sdbFactory.openDatabase(
      name,
      options: SdbOpenDatabaseOptions(
        version: 1,
        schema: SdbDatabaseSchema(stores: [store.schema(autoIncrement: true)]),
      ),
    );
    expect(calls, 1);
    await store.add(db, {'some': 'data'});
    await db.close();

    // WAL is kept in the file.
    var sqlDb = await databaseFactoryFfi.openDatabase(join(dir, name));
    try {
      expect(
        (await sqlDb.rawQuery('PRAGMA journal_mode')).first.values.first,
        'wal',
      );
    } finally {
      await sqlDb.close();
    }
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
}
