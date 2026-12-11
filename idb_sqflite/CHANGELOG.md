# 1.5.4+1

* Depends on idb_shim 2.11.5 and sqflite_common 2.5.18, which require dart 3.12

# 1.5.3+3

* Opening a database without a version while it is already open in the process
  opens it at its current version (it opened at version 1, the next request
  failed with 'database upgraded from 1 to 2'); fixes sembast `databaseExists`
  over idb_sqflite
* Fix schema changes made with no request between them in an upgrade: a store
  or an index deleted then created again (`open` failed), created then deleted
  (it came back or `open` failed)
* A failed upgrade (`onUpgradeNeeded` throwing) is rolled back: the next open
  runs it again (the database could not be opened any more)
* A transaction on a closed database fails instead of never completing, an
  aborted transaction nobody waits for is no longer an uncaught error
* sdb: a row update in a read-only `iterate` fails (it wrote)
* An indexed field holding null or a map (or such multiEntry items) is not
  indexed, like IndexedDB, instead of failing the write
* Documentation: getting started per platform, limitations checked against
  the code, dartdoc, skill; names differing only by case (`Notes` and `notes`
  share one table), `autoIncrement` stores take `int` keys only, lists of
  ints in a non `multiEntry` index, finite numbers only, one `Database` per
  name in a process, await each request after a schema change in an upgrade

# 1.5.2

* Fix the generated key of an autoIncrement keyPath store missing from the
  values read by cursors, `getAll` (store and index) and joins, and from an
  index created later on an existing store (it was only in the value of a
  `get`). The rows already stored are read the same way.
* A database opened through a sandbox factory (idb_shim 2.11.2) has the name
  opened in the sandbox and the sandbox as factory, it is still an
  `IdbDatabaseSqflite`.
* Requires idb_shim 2.11.2.

# 1.5.1

* `clear()` also deletes the index rows of the store (they were left, then
  matched to the records reusing their row id). A database cleared by an older
  version keeps those rows; deleting and recreating the index in an upgrade
  removes them.
* `add()` of an existing key fails with a ConstraintError on a store with an
  array `keyPath`.
* On an `autoIncrement` store, string keys never match the number keys in
  `getObject`, `getKey`, `count`, `delete`, `getAll`, cursors and key ranges
  (sqlite converted `'1'` to `1`). Its keys are still integers only: a `put`
  or `add` with a text number key such as `'2'` stores the number `2`, other
  keys fail.
* An index cursor `update` no longer skips the next entry of the record (in a
  multiEntry index), and `update`/`delete` handle the other entries of a
  record with an array primary key.
* A failed cursor query ends the cursor stream with its error (it never
  completed).
* Array keys are only supported as the items of an array `keyPath`: an array
  key or key range bound for a store or an index without one fails with a
  DataError (it gave wrong results or bad sql). A `List<int>` index value is
  still stored as a binary.
* Key range bounds of another length than an array `keyPath`, or a single key
  bound, follow the IndexedDB key order (they failed).
* A `Uint8List` key is a binary key, not an array.
* Cursor `update` and `delete` in a readonly transaction fail with a
  ReadOnlyError; cursor `update` of a value whose in-line key is another key
  fails with a DataError.
* `getAll`/`getAllKeys` with a count of 0 return every record, like IndexedDB.
* A map with a single key starting with `@` has its values converted too (a
  `DateTime` in it failed).

# 1.5.0

* Requests of a transaction run one at a time, in the order they are made,
  like IndexedDB: a cursor opened right after an unawaited `put` sees the
  record and its index keys (a `put` of a new key could run its insert after
  the cursor query).
* Records sharing an index key are ordered by primary key (in the direction of
  the query), like IndexedDB: index cursors, `getAll`, `getAllKeys`, `get`,
  `getKey`, sdb paged queries and native joins (they used to follow the
  insertion order).
* `Index.get` and `Index.getKey` accept a `KeyRange`.
* `Index.getKey` returns the whole primary key of a store with an array
  `keyPath` (it returned its first item only).
* `delete()` on a key cursor (`openKeyCursor`) fails, like IndexedDB and the
  memory implementation.

# 1.4.6

* Implement `IdbJoinQuerySupport` on stores and indexes, resolving an sdb join
  natively as a single sql `LEFT JOIN`/`INNER JOIN` (per chunk) instead of one
  query per distinct join key. The join key is read from an index when the
  join key path is indexed, from the stored value (`json_extract`) otherwise,
  or from the record/index key itself when there is no join key path; the
  joined side is the target store or the view of its index.
* Create an index on the record id column of every index table (backfilled on
  first open of an older database), used to find a record's index rows without
  scanning the index table, and by a native join to reach the index key of a
  record from an index-sourced join key.
* Depends on idb_shim 2.9.10-1+

# 1.4.5

* Add `idb-sqflite-setup` agent skill in `skills/`, installable with `dart run skills@ get`
* Apply the offset and the limit of an sdb query in sql (`LIMIT`/`OFFSET`) instead
  of reading the whole table through a cursor, for `findRecords`, `findRecordKeys`,
  `streamRecords`, `iterate` and `delete` on stores and indexes.
* Depends on idb_shim 2.9.8-1+

# 1.4.4

* Support sandbox
* Remove support for `getDatabaseNames()`

# 1.4.3

* Override `getDatabaseFullPath()`

# 1.4.2

* require dart 3.12

# 1.4.1+1

* Depends on idb_shim 2.9.1+
* idb: Remove invalid warning when deleting an object that does not exist

# 1.4.0

* fix cursor stack overflow issue.

# 1.3.6+3

* require dart 3.10

## 1.3.5

* Fix `Sdb.delete` with boundaries, limit, offset and descending.

## 1.3.4

* Requires dart 3.7

## 1.3.3+7

* sdb (Simple db) support.
* add idbFactorySqflite (using default sqflite factory)
* Check whether a database exists before adding it to the global store database

## 1.3.2+1

* cursor utils support

## 1.3.1

* Dart 3 support

## 1.3.0

* Support strict-casts mode
 
## 1.2.0+1

* Add support for store composite keyPath.

## 1.1.1

* Fix #11, stack overflow when dealing with large dataset

## 1.1.0

* Requires dart sdk 2.15

## 1.0.1

* dart 2.14 lints

## 1.0.0

* `nnbd` support, breaking change

## 0.3.2+2

* Add support for `Transaction.abort`

## 0.3.1+1

* Supports `ObjectStore.getAll/getAllKeys` and `Index.getAll/getAllKeys`
* Bump idb_shim dependency to 1.12.1+1

## 0.3.0+1

* No longer depends on flutter, sqflite must be explicitly added as a dependency.
* Add support for `DateTime` and `Uint8List`

## 0.2.0

* deprecate idbFactorySqflite to allow non-flutter support in the future

## 0.1.0+6

* Initial revision
