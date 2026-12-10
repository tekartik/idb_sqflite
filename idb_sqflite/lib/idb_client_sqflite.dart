/// [getIdbFactorySqflite] and [idbFactorySqflite] only, for a file that
/// already imports `package:idb_shim/idb_shim.dart`.
library;

import 'package:idb_shim/idb.dart';
import 'package:idb_sqflite/src/sqflite_factory.dart';
import 'package:sqflite_common/sqflite.dart' as sqflite;

/// Builds an [IdbFactory] storing each database in a SQLite file opened by
/// [factory] (a sqflite `DatabaseFactory`).
///
/// A relative database name is a file in the databases folder of [factory]
/// (`getDatabasesPath()`), an absolute path is used as is and
/// `inMemoryDatabasePath` is a private database in memory. Create it once and
/// keep it.
///
/// [onConfigure], when given, is called with the sqflite database each time
/// [factory] opens a SQLite file (once while it stays open in the process,
/// sqflite keeping one instance per path), the sandboxes of the returned
/// factory included. It runs first, before idb_sqflite turns the foreign keys
/// on and reads its tables, outside any transaction: the place for the
/// connection settings, the journal mode (`db.setJournalMode('WAL')`), the key
/// of an encrypted database (`PRAGMA key`, which must be the first
/// statement), `PRAGMA busy_timeout` or `PRAGMA synchronous`. It must not
/// change the tables, which idb_sqflite owns; foreign keys turned off there
/// are turned back on. An exception it throws fails the open.
IdbFactory getIdbFactorySqflite(
  sqflite.DatabaseFactory factory, {
  sqflite.OnDatabaseConfigureFn? onConfigure,
}) => IdbFactorySqfliteImpl(factory, onConfigure: onConfigure);

/// The [IdbFactory] on the global sqflite `databaseFactory`.
///
/// Built the first time it is read, with the global factory of that time
/// (the sqflite plugin on Flutter Android, iOS and macOS): reading it before
/// the global factory is set throws a `StateError`. Prefer
/// [getIdbFactorySqflite] with an explicit factory.
IdbFactory idbFactorySqflite = getIdbFactorySqflite(sqflite.databaseFactory);
