# idb_sqflite limitations

What differs from IndexedDB in a browser (and from the idb_shim sembast backend). The API is the
idb_shim one.

## Names

Store and index names are used unquoted in SQL: the store table is `s__<store>`, an index table
`<store>__<index>`.

* Use a letter then letters, digits and `_`. A dash, a space or a dot (`'my-store'`,
  `'by-price'`) makes `open` fail with an SQLite syntax error, so does a store name starting with
  a digit once it has an index (`2024__i`).
* Avoid `__` in names: store `a` with index `b__c` and store `a__b` with index `c` share the table
  `a__b__c`.
* Names must differ by more than their case: SQLite table names ignore case, IndexedDB names do
  not. Stores `Notes` and `notes` share one table: creating `notes` in an upgrade deletes the
  records of `Notes`, and `notes.clear()` empties `Notes`; two indexes of a store whose names
  differ only by case make `open` fail.
* `objectStoreNames` and `indexNames` come in creation order, IndexedDB sorts them.

Field names (key paths) are not SQL names, any field name works.

## Keys

* `int` and `String` keys, and for an array `keyPath` (`keyPath: ['a', 'b']`) lists of those.
* An `autoIncrement` store only takes `int` keys: an explicit `String` or non integer key fails
  with the SQLite error `datatype mismatch` (IndexedDB accepts any valid key there).
* `double` keys are not supported (`supportsDoubleKey` is `false`): they are stored and ordered
  right in a store without `autoIncrement`, but fail in an `autoIncrement` one, and `NaN` is never
  a key. `DateTime` keys are not supported either: store a millisecond `int` or an ISO 8601
  string.
* A list is not a key outside an array `keyPath`: `getObject([1, 2])` on a store whose key path is
  not an array throws a `DataError`.

## Indexed values

IndexedDB does not index a value that is not a valid key, idb_sqflite:

* does not index `null` and maps (the record is written, not indexed),
* indexes a `bool` as the int `1` (`true`) or `0` (`false`): `index.get(1)` finds `true`,
* fails the write for a `DateTime`, an `Uint8List` or a list of strings in the field of an index
  that is not `multiEntry`.

A list of ints in the field of an index that is not `multiEntry` (or inside the array of a
`multiEntry` field) is not supported: the write succeeds but the list is indexed as bytes, each
item cut to 0..255 (`[1, 300]` is indexed as `[1, 44]`), and a lookup by the list throws a
`DataError`. Index an int or a string derived from it instead.

A `multiEntry` index with an array `keyPath` is not supported (`createIndex` throws).

## Values

The values are stored as JSON: `null`, `bool`, `num`, `String`, `List`, `Map` with `String` keys,
`DateTime` (read back in UTC) and `Uint8List`, at any depth. Anything else (a custom class, a
`Set`, a `Duration`) makes the write throw an `ArgumentError`.

Numbers must be finite: `NaN` or an infinity anywhere in a value makes the write fail
(`Converting object to an encodable object failed: NaN`), where a browser keeps them.

## Transactions and cursors

* Each transaction is one sqflite transaction, read-only ones too: the transactions of a database
  run one at a time.
* A transaction commits when no request is pending once the current event is done, like
  IndexedDB.
* A cursor reads every row of its range when it opens and walks that list: the whole range is in
  memory, and a change made in the transaction during the walk (other than through the cursor)
  is not seen.
* In `onUpgradeNeeded`, await each request made after a schema change
  (`await store.put(...)`): a request left pending after `createObjectStore` or `createIndex`
  makes the open fail (`UNIQUE constraint failed: __stores.name`, `table ... already exists`).

## Databases

* `getDatabaseNames()` throws `UnsupportedError`.
* Opening with a version lower than the stored one throws a `StateError` (`cannot downgrade`); use
  `openOnDowngradeDelete` (idb_shim) to start again instead.
* Close every `Database` of a name before `deleteDatabase(name)`.
* Two `Database` objects of one name open in a process share one SQLite connection: closing one
  closes the other, and the second `open` does not read the stored version, so its
  `onUpgradeNeeded` does not run (its `version` is the one asked). Open each name once and keep
  the `Database`. The same for `inMemoryDatabasePath`: there is one in-memory database per
  process while it is open, not one per `open`.
