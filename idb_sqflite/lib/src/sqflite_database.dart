// ignore_for_file: avoid_function_literals_in_foreach_calls
import 'dart:convert';
import 'dart:math';

import 'package:idb_shim/idb_client.dart';
import 'package:idb_sqflite/src/core_imports.dart';
import 'package:idb_sqflite/src/sqflite_constant.dart';
import 'package:idb_sqflite/src/sqflite_factory.dart';
import 'package:idb_sqflite/src/sqflite_index.dart';
import 'package:idb_sqflite/src/sqflite_object_store.dart';
import 'package:idb_sqflite/src/sqflite_transaction.dart';
import 'package:idb_sqflite/src/sqflite_utils.dart';
import 'package:sqflite_common/sqlite_api.dart' as sqflite;

import 'idb_import.dart';

/// Sanitize the database name
String sanitizeDbName(String name) => name;

/// Change event
class IdbVersionChangeEventSqflite extends IdbVersionChangeEventBase {
  /// Create a change event
  IdbVersionChangeEventSqflite(
    IdbDatabaseSqflite database,
    int? oldVersion,
    this.newVersion,
  ) //
  : oldVersion = oldVersion ?? 0 {
    // handle = too to catch programatical errors
    if (this.oldVersion >= newVersion) {
      throw StateError('cannot downgrade from $oldVersion to $newVersion');
    }
    request = OpenDBRequest(database, database.versionChangeTransaction!);
  }

  @override
  final int oldVersion;
  @override
  final int newVersion;

  /// The request
  late Request request;

  @override
  Object get target => request;

  @override
  Database get database => transaction.database;

  /// added for convenience
  @override
  Transaction get transaction => request.transaction;

  @override
  String toString() {
    return '$oldVersion => $newVersion';
  }
}

/// Database
class IdbDatabaseSqflite extends IdbDatabaseBase with DatabaseWithMetaMixin {
  /// Create a database
  IdbDatabaseSqflite(super.factory, String name)
    : _sqfliteIdbFactory = factory {
    meta.name = name;
  }

  /// The factory this database was created with, never a sandbox ([factory]
  /// is the sandbox of a database opened through a sandbox).
  final IdbFactory _sqfliteIdbFactory;

  /// The version change transaction
  IdbTransactionSqflite? versionChangeTransaction;

  /// The sqflite factory
  sqflite.DatabaseFactory get sqfliteDatabaseFactory =>
      (_sqfliteIdbFactory as IdbFactorySqflite).sqfliteDatabaseFactory;

  /// The configuration of the caller, run before ours at each open.
  sqflite.OnDatabaseConfigureFn? get _onConfigure =>
      (_sqfliteIdbFactory as IdbFactorySqflite).onConfigure;

  @override
  IdbDatabaseMeta meta = IdbDatabaseMeta();

  /// The sqflite database
  sqflite.Database? sqlDb;

  /// Whether the sqlite of this database has the json1 functions, null until
  /// probed. See `sqfliteSupportsJsonExtract`.
  bool? supportsJsonExtract;

  /// apply schema changes
  ///
  /// The changes made since the last call (the last request of the version
  /// change transaction) are applied by name against the final meta, so that
  /// their order does not matter: a store or an index deleted then created
  /// again is dropped then created with its new definition, one created then
  /// deleted is never created.
  Future applySchemaChanges(IdbOpenTransactionSqflite tx) async {
    final txnMeta =
        tx.meta
            as IdbVersionChangeTransactionMeta; // .versionChangeTransaction;

    /// The stores created by these changes (empty, no index key to fill).
    var createdStoreNames = txnMeta.createdStores
        .map((store) => store.name)
        .toSet();

    Future createIndecies() async {
      for (var storeName in txnMeta.createdIndexes.keys) {
        var storeMeta = meta.getObjectStore(storeName);
        // Store deleted afterwards
        if (storeMeta == null) {
          continue;
        }
        var store = IdbObjectStoreSqflite(versionChangeTransaction!, storeMeta);
        var indexNames = txnMeta.createdIndexes[storeName]!
            .map((indexMeta) => indexMeta.name!)
            .toSet();
        for (var indexName in indexNames) {
          // Index deleted afterwards
          if (!storeMeta.indexNames.contains(indexName)) {
            continue;
          }
          var index = IdbIndexSqflite(store, storeMeta.index(indexName));
          await index.create();

          // if store was not created update the keys
          if (!createdStoreNames.contains(storeName)) {
            var rows = await store.transaction.query(
              store.sqlTableName,
              columns: [
                '$sqliteRowId as $primaryIdColumnName',
                valueColumnName,
              ],
            );
            if (rows.isNotEmpty) {
              await versionChangeTransaction!.batch((batch) {
                for (var row in rows) {
                  var value = decodeValue(row[valueColumnName]);
                  if (value is Map) {
                    // A generated key is not in the stored value, the
                    // primary key of an autoIncrement store is the row id.
                    if (store.autoIncrement) {
                      store.fixRecordValueWithPk(
                        row[primaryIdColumnName] as Object,
                        value,
                      );
                    }
                    var keyValue = mapValueAtKeyPath(value, index.keyPath);
                    index.insertKeyBatch(
                      batch,
                      (row[primaryIdColumnName]) as int?,
                      keyValue,
                    );
                  }
                }
              });
            }
          }
        }
      }
    }

    Future removeDeletedIndecies() async {
      for (var storeName in txnMeta.deletedIndexes.keys) {
        // Only the names are needed to drop the index tables, the store
        // might have been deleted afterwards.
        var store = IdbObjectStoreSqflite(
          versionChangeTransaction!,
          IdbObjectStoreMeta(storeName, null, false),
        );
        var indexMetas = txnMeta.deletedIndexes[storeName]!;
        for (var indexMeta in indexMetas) {
          var index = IdbIndexSqflite(store, indexMeta);
          await versionChangeTransaction!.batch(index.drop);
        }
      }
    }

    Future createObjectStores() async {
      for (var storeName in createdStoreNames) {
        // The final definition, null if deleted afterwards
        var storeMeta = meta.getObjectStore(storeName);
        if (storeMeta == null) {
          continue;
        }
        var store = IdbObjectStoreSqflite(versionChangeTransaction!, storeMeta);
        await store.create();
      }
    }

    Future updateObjectStores() async {
      var storeNames = txnMeta.updatedStores.map((store) => store.name).toSet();
      for (var storeName in storeNames) {
        // A created store has its final meta already, a deleted one is gone.
        if (createdStoreNames.contains(storeName)) {
          continue;
        }
        var storeMeta = meta.getObjectStore(storeName);
        if (storeMeta == null) {
          continue;
        }
        var store = IdbObjectStoreSqflite(versionChangeTransaction!, storeMeta);
        await store.update();
      }
    }

    Future removeDeletedObjectStores() async {
      for (var storeMeta in txnMeta.deletedStores) {
        var store = IdbObjectStoreSqflite(versionChangeTransaction!, storeMeta);
        await store.deleteTable(versionChangeTransaction!);
        var sqlDelete = 'DELETE FROM $storesTable WHERE name = ?';
        var sqlArgs = [store.name];
        await versionChangeTransaction!.execute(sqlDelete, sqlArgs);
      }
    }

    // Drop what was deleted first, a deleted store or index can be created
    // again with the same name.
    await removeDeletedIndecies();
    await removeDeletedObjectStores();
    await createObjectStores();
    await createIndecies();

    await updateObjectStores();

    // Remove pending meta change in case it is called again
    // Simply create another meta
    // txnMeta.clearChanges(); // TODO implement in idb_shim
    txnMeta.deletedIndexes.clear();
    txnMeta.createdIndexes.clear();
    txnMeta.createdStores.clear();
    txnMeta.deletedStores.clear();
    txnMeta.updatedStores.clear();
  }

  Future _upgrade(
    IdbTransactionSqflite tx,
    int? oldVersion,
    int newVersion,
    FutureOr<void> Function(VersionChangeEvent event) onUpgradeNeeded,
  ) async {
    versionChangeTransaction = tx;
    try {
      var event = IdbVersionChangeEventSqflite(this, oldVersion, newVersion);

      await onUpgradeNeeded(event);

      await applySchemaChanges(tx as IdbOpenTransactionSqflite);
    } finally {
      // nullify when done
      versionChangeTransaction = null;
    }
  }

  /// Open the database
  Future open(int? newVersion, OnUpgradeNeededFunction? onUpgradeNeeded) async {
    int? oldVersion;

    /// Open the sqflite database
    /// When done oldVersion is initialized
    Future<sqflite.Database> openSqlDb(String name) {
      /// Init the database
      /// Set oldVersion to 0
      Future initDatabase(sqflite.Database db) async {
        await db.execute('DROP TABLE IF EXISTS $versionTable'); //

        await db.execute(
          'CREATE TABLE $versionTable ($versionField INT, $signatureField TEXT)',
        );
        await db.insert(versionTable, <String, Object?>{
          versionField: 0,
          signatureField: internalSignature,
        });
        await db.execute('DROP TABLE IF EXISTS $storesTable');
        await db.execute(
          'CREATE TABLE $storesTable ' //
          '($nameField TEXT UNIQUE, $metaField TEXT)',
        );
        oldVersion = 0;
      }

      var path = sanitizeDbName(name);

      return sqfliteDatabaseFactory.openDatabase(
        path,
        options: sqflite.OpenDatabaseOptions(
          version: internalVersion,
          onConfigure: (db) async {
            // The caller's first: an encryption key must be the first
            // statement, and our foreign keys stay on whatever it sets.
            await _onConfigure?.call(db);
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, _) async {
            await initDatabase(db);
          },
          onDowngrade: sqflite.onDatabaseDowngradeDelete,
          onOpen: (db) async {
            if (oldVersion == null) {
              try {
                var list = await db.query(
                  versionTable,
                  columns: [versionField, signatureField],
                );
                if (list.length != 1) {
                  throw StateError('1 record expected in $versionTable');
                }
                var row = list.first;
                var signature = row[signatureField]?.toString();
                if (signature != internalSignature) {
                  throw StateError('unexpected signature $signature');
                }
                oldVersion = row[versionField] as int?;
                if (oldVersion == null) {
                  throw StateError('null version');
                }
              } catch (e) {
                if (isDebug) {
                  // ignore: avoid_print
                  print(e);
                }
                await initDatabase(db);
              }
            }
          },
        ),
      );
    }

    // Set right away needed from transaction
    sqlDb = await openSqlDb(meta.name);

    Future checkVersion(IdbTransactionSqflite transaction) async {
      var upgrading = false;
      // devPrint('_checkVersion $oldVersion $newVersion');

      // No version and the sqflite database already open in this process
      // (one instance per path): onOpen did not read the stored version, open
      // at the stored version as IndexedDB does (it opened at version 1).
      if (newVersion == null && oldVersion == null) {
        var list = await transaction.query(
          versionTable,
          columns: [versionField],
        );
        var storedVersion = list.isEmpty
            ? null
            : list.first[versionField] as int?;
        newVersion = max(storedVersion ?? 0, 1);
      }

      // Special first open case if new version is not specified
      newVersion ??= max(oldVersion ?? 0, 1);

      // Wrap in init block so that last one win

      // Prevent upgrading when opening twice the database
      // oldVersion is only null if the database was already opened
      oldVersion ??= newVersion;

      // Set the version right away it used
      meta.version = newVersion;

      //print('$oldVersion vs $newVersion');
      if (oldVersion != newVersion) {
        if (oldVersion! > newVersion!) {
          // cannot downgrade
          throw StateError('cannot downgrade from $oldVersion to $newVersion');
        } else {
          upgrading = true;

          Future updateVersion() async {
            // return initBlock(() {
            await transaction.update(versionTable, {
              versionField: newVersion,
            }) //
            ;
          }

          //return initBlock(() {
          await _loadStores(transaction);
          if (onUpgradeNeeded != null) {
            await meta.onUpgradeNeeded(() async {
              var oldMeta = transaction.meta;
              try {
                transaction.meta = meta.versionChangeTransaction;
                await _upgrade(
                  transaction,
                  oldVersion,
                  newVersion!,
                  onUpgradeNeeded,
                );
              } finally {
                transaction.meta = oldMeta;
              }
            });
          }
          await updateVersion();
        }
      }

      if (!upgrading) {
        await _loadStores(transaction);
      }

      // The stores meta is loaded either way at this point.
      await _ensureIndexPrimaryIdIndexes(transaction);
    }

    // Special transaction without store
    var txnMeta = meta.transaction(null, idbModeReadWrite);
    var transaction = IdbOpenTransactionSqflite(this, txnMeta);
    try {
      try {
        await transaction.run(() async {
          await checkVersion(transaction);
        });
      } catch (_) {
        // A failed upgrade must not commit what it did before the error:
        // roll back, the next open runs it again from the old version.
        transaction.abort();
        try {
          await transaction.completed;
        } catch (_) {}
        rethrow;
      }
      await transaction.completed;
    } catch (e) {
      // On error close
      // devPrint('open exception $e');
      close();
      rethrow;
    }
  }

  @override
  ObjectStore createObjectStore(
    String name, {
    Object? keyPath,
    bool? autoIncrement = false,
  }) {
    var storeMeta = IdbObjectStoreMeta(name, keyPath, autoIncrement);
    meta.createObjectStore(storeMeta);

    var store = IdbObjectStoreSqflite(versionChangeTransaction!, storeMeta);
    return store;
  }

  /// Create the index on the record id column of every index table missing it.
  ///
  /// It is what deleting or updating a record needs to find its index rows
  /// (instead of scanning the whole index table), and what a native join walks
  /// to reach the index key of a record. Index tables created before it was
  /// added get it here, on the first open; afterwards this costs one select.
  Future<void> _ensureIndexPrimaryIdIndexes(
    IdbTransactionSqflite transaction,
  ) async {
    // Index table of each wanted index, by index name.
    var wanted = <String, String>{};
    for (var storeName in meta.objectStoreNames) {
      var storeMeta = meta.getObjectStore(storeName);
      if (storeMeta == null) {
        continue;
      }
      var store = IdbObjectStoreSqflite(transaction, storeMeta);
      for (var indexMeta in storeMeta.indecies) {
        var index = IdbIndexSqflite(store, indexMeta);
        wanted[index.sqlPrimaryIdIndexName] = index.sqlIndexTableName;
      }
    }
    if (wanted.isEmpty) {
      return;
    }
    var rows = await transaction.rawQuery(
      "SELECT $nameField FROM sqlite_master WHERE type = 'index'",
      null,
    );
    var existing = rows.map((row) => row[nameField]).toSet();
    var missing = wanted.keys
        .where((name) => !existing.contains(name))
        .toList();
    if (missing.isEmpty) {
      return;
    }
    await transaction.batch((batch) {
      for (var name in missing) {
        batch.execute(
          'CREATE INDEX IF NOT EXISTS $name ON ${wanted[name]} ($primaryIdColumnName)',
        );
      }
    });
  }

  /// Load stores meta data
  Future _loadStores(IdbTransactionSqflite transaction) async {
    var list = await transaction.query(
      storesTable,
      columns: [nameField, metaField],
    );
    list.forEach((row) {
      var map = (jsonDecode(row['meta'] as String) as Map)
          .cast<String, Object?>();
      var storeMeta = IdbObjectStoreMeta.fromMap(map);
      meta.putObjectStore(storeMeta);
    });
  }

  @override
  Transaction transaction(storeNameOrStoreNames, String mode) {
    var txnMeta = meta.transaction(storeNameOrStoreNames, mode);

    return IdbTransactionSqflite(this, txnMeta);
  }

  @override
  Transaction transactionList(List<String> stores, String mode) {
    var txnMeta = meta.transaction(stores, mode);
    return IdbTransactionSqflite(this, txnMeta);
  }

  @override
  void close() {
    sqlDb?.close();
    sqlDb = null;
    onVersionChangeCtlr?.close();
  }

  /// Only created when we asked for it
  /// singleton
  StreamController<VersionChangeEvent>? onVersionChangeCtlr;

  @override
  Stream<VersionChangeEvent> get onVersionChange {
    // only fired when a new call is made!
    if (onVersionChangeCtlr != null) {
      throw UnsupportedError('onVersionChange should be called only once');
    }
    // sync needed in testing to make sure we receive the onCloseEvent before the
    // new database is actually open (test: websql database one keep open then one)
    onVersionChangeCtlr = StreamController(sync: true);
    return onVersionChangeCtlr!.stream;
  }
}
