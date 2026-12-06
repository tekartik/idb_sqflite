// sembast over jdb over idb_sqflite (sqflite_common_ffi): the sembast_test
// suites, as sembast_web runs them over the browser IndexedDB.
@TestOn('vm')
library;

import 'package:idb_shim/idb.dart';
import 'package:idb_shim/idb_jdb.dart';
import 'package:idb_sqflite/idb_client_sqflite.dart';
import 'package:sembast_test/all_jdb_test.dart' as all_jdb_test;
import 'package:sembast_test/all_test.dart';
import 'package:sembast_test/jdb_test_common.dart';
import 'package:sembast_test/test_common.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:test/test.dart';

Future<void> main() async {
  ffi.sqfliteFfiInit();
  var idbFactory = getIdbFactorySqflite(
    ffi.databaseFactoryFfi,
  ).sandbox(path: 'sembast_jdb');
  var testContext = DatabaseTestContextJdb()
    ..factory = DatabaseFactoryJdb(JdbFactoryIdb(idbFactory));

  group('sembast_jdb_sqflite_ffi', () {
    defineTests(testContext);
    all_jdb_test.defineJdbTests(testContext);
  });
}
