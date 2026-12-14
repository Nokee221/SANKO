import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sanko/data/db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sanko_baza');
    path = p.join(dir.path, 'sanko.db');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Database> open(int version, {bool old = false}) =>
      databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: version,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, _) => createSchema(db),
          onUpgrade: old ? null : (db, from, _) => upgradeSchema(db, from),
        ),
      );

  // Stari build ne zna za novu bazu: samo joj vrati broj verzije na svoj.
  for (var old = 1; old < schemaVersion; old++) {
    test('baza se otvara i poslije starog builda sa šemom $old', () async {
      var db = await open(schemaVersion);
      await db.insert('workers', {
        'id': 'w',
        'name': 'Amra',
        'pin': '',
        'created_at': 1,
      });
      await db.insert('shifts', {
        'id': 's',
        'worker_id': 'w',
        'business_date': '2026-12-11',
        'seq': 1,
        'opened_at': 1,
        'closed_at': 2,
        'cash': 700,
        'dirty': 1,
      });
      await db.insert('corrections', {
        'id': 'c',
        'shift_id': 's',
        'item_name': 'Kafa',
        'field': 'cash',
        'new_value': 5,
        'corrected_at': 3,
      });
      final tables = await db.query('sqlite_master', orderBy: 'name');
      await db.close();

      db = await open(old, old: true);
      expect(await db.getVersion(), old);
      await db.close();

      db = await open(schemaVersion);
      expect(await db.getVersion(), schemaVersion);
      expect(
        (await db.query(
          'sqlite_master',
          orderBy: 'name',
        )).map((t) => t['name']),
        tables.map((t) => t['name']),
      );
      final shift = (await db.query('shifts')).single;
      expect(shift['cash'], 700);
      expect(shift['dirty'], 1);
      expect(await db.query('corrections'), hasLength(1));
      await db.close();
    });
  }
}
