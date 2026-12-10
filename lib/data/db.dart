import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config.dart';

// Ispravke zaključenih smjena; na telefonu se ne koriste, ali baza ima isti oblik svuda.
const _corrections = '''
  CREATE TABLE corrections (
    id TEXT PRIMARY KEY,
    shift_id TEXT NOT NULL REFERENCES shifts (id),
    item_name TEXT NOT NULL,
    field TEXT NOT NULL,
    old_value INTEGER,
    new_value INTEGER NOT NULL,
    note TEXT,
    corrected_at INTEGER NOT NULL
  )''';

// Stolovi lokala; na telefonu se ne koriste, ali lokalni admin u testovima ih uređuje.
const _tables = '''
  CREATE TABLE venue_tables (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    sort_order INTEGER NOT NULL,
    active INTEGER NOT NULL DEFAULT 1
  )''';

// Normativ jela: koliko koje namirnice ide u jedno jelo. Telefon ga ne koristi
// (namirnice skida server), ali lokalni admin u testovima ga uređuje.
const _recipes = '''
  CREATE TABLE recipe_lines (
    dish_id TEXT NOT NULL REFERENCES items (id),
    ingredient_id TEXT NOT NULL REFERENCES items (id),
    qty INTEGER NOT NULL,
    PRIMARY KEY (dish_id, ingredient_id)
  )''';

const _schema = [
  '''
  CREATE TABLE workers (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    pin TEXT NOT NULL,
    active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    role TEXT NOT NULL DEFAULT 'konobar'
  )''',
  '''
  CREATE TABLE items (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    price INTEGER NOT NULL,
    initial_qty INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    image_id TEXT,
    min_qty INTEGER,
    par_qty INTEGER,
    portion INTEGER NOT NULL DEFAULT 1,
    cost INTEGER,
    unit TEXT NOT NULL DEFAULT 'g',
    pack INTEGER
  )''',
  '''
  CREATE TABLE shifts (
    id TEXT PRIMARY KEY,
    worker_id TEXT NOT NULL REFERENCES workers (id),
    business_date TEXT NOT NULL,
    seq INTEGER NOT NULL,
    opened_at INTEGER NOT NULL,
    closed_at INTEGER,
    dirty INTEGER NOT NULL DEFAULT 0,
    kitchen INTEGER,
    cash INTEGER,
    card INTEGER,
    closed_by_admin INTEGER NOT NULL DEFAULT 0
  )''',
  'CREATE INDEX shifts_business_date_idx ON shifts (business_date)',
  // Naziv, vrsta i cijena se kopiraju pri otvaranju smjene,
  // da kasnija promjena cjenovnika ne mijenja stare obračune.
  '''
  CREATE TABLE shift_lines (
    shift_id TEXT NOT NULL REFERENCES shifts (id),
    item_id TEXT NOT NULL REFERENCES items (id),
    item_name TEXT NOT NULL,
    kind TEXT NOT NULL,
    price INTEGER NOT NULL,
    sort_order INTEGER NOT NULL,
    opening_qty INTEGER NOT NULL,
    closing_qty INTEGER,
    sold_qty INTEGER,
    portion INTEGER NOT NULL DEFAULT 1,
    cost INTEGER,
    unit TEXT NOT NULL DEFAULT 'g',
    pack INTEGER,
    ordered_qty INTEGER,
    sold_manual INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (shift_id, item_id)
  )''',
  // Jedan ulaz je jedna dostava: unosi se, pa zaključi. closed_at NULL znači da je još u unosu.
  '''
  CREATE TABLE receipts (
    id TEXT PRIMARY KEY,
    shift_id TEXT NOT NULL REFERENCES shifts (id),
    created_at INTEGER NOT NULL,
    closed_at INTEGER
  )''',
  '''
  CREATE TABLE receipt_lines (
    receipt_id TEXT NOT NULL REFERENCES receipts (id),
    item_id TEXT NOT NULL REFERENCES items (id),
    qty INTEGER NOT NULL,
    PRIMARY KEY (receipt_id, item_id)
  )''',
  '''
  CREATE TABLE expenses (
    id TEXT PRIMARY KEY,
    shift_id TEXT NOT NULL REFERENCES shifts (id),
    description TEXT NOT NULL,
    amount INTEGER NOT NULL,
    created_at INTEGER NOT NULL
  )''',
  // Podešavanja telefona: kod lokala i radnik za kojeg je uređaj prijavljen na serveru.
  'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)',
  // Slike artikala, sačuvane na uređaju da rade i bez interneta.
  'CREATE TABLE images (id TEXT PRIMARY KEY, name TEXT NOT NULL, data BLOB NOT NULL)',
  _corrections,
  _tables,
  _recipes,
];

Future<void> createSchema(Database db) async {
  for (final statement in _schema) {
    await db.execute(statement);
  }
}

Future<Database> openAppDatabase() async {
  final options = OpenDatabaseOptions(
    version: 13,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, _) => createSchema(db),
    onUpgrade: (db, from, _) async {
      if (from < 2) {
        await db.execute(
          'ALTER TABLE shifts ADD COLUMN dirty INTEGER NOT NULL DEFAULT 0',
        );
        await db.execute(
          'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)',
        );
      }
      if (from < 3) {
        await db.execute('ALTER TABLE items ADD COLUMN image_id TEXT');
        await db.execute(
          'CREATE TABLE images (id TEXT PRIMARY KEY, name TEXT NOT NULL, data BLOB NOT NULL)',
        );
      }
      if (from < 4) await db.execute(_corrections);
      if (from < 5) {
        // Kuhinja i predaja novca uz smjenu, minimum i narudžba uz artikal.
        for (final column in ['kitchen', 'cash', 'card']) {
          await db.execute('ALTER TABLE shifts ADD COLUMN $column INTEGER');
        }
        for (final column in ['min_qty', 'par_qty']) {
          await db.execute('ALTER TABLE items ADD COLUMN $column INTEGER');
        }
        // Ispravka predaje stare smjene nema staru vrijednost.
        if (from >= 4) {
          await db.execute('ALTER TABLE corrections RENAME TO corrections_old');
          await db.execute(_corrections);
          await db.execute(
            'INSERT INTO corrections SELECT * FROM corrections_old',
          );
          await db.execute('DROP TABLE corrections_old');
        }
      }
      if (from < 6) {
        // Konobar upisuje prodano; ostatak se iz njega računa.
        await db.execute('ALTER TABLE shift_lines ADD COLUMN sold_qty INTEGER');
      }
      if (from < 7) {
        // Uloga radnika i stolovi za narudžbe.
        await db.execute(
          "ALTER TABLE workers ADD COLUMN role TEXT NOT NULL DEFAULT 'konobar'",
        );
        await db.execute(_tables);
      }
      if (from < 8) {
        // Kafa u gramima: grama po porciji uz artikal i uz stavku smjene.
        await db.execute(
          'ALTER TABLE items ADD COLUMN portion INTEGER NOT NULL DEFAULT 1',
        );
        await db.execute(
          'ALTER TABLE shift_lines ADD COLUMN portion INTEGER NOT NULL DEFAULT 1',
        );
      }
      if (from < 9) {
        // Smjena koju je zaključio gazda, kao na serveru.
        await db.execute(
          'ALTER TABLE shifts ADD COLUMN closed_by_admin INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (from < 10) {
        // Nabavna cijena uz artikal i uz stavku smjene.
        await db.execute('ALTER TABLE items ADD COLUMN cost INTEGER');
        await db.execute('ALTER TABLE shift_lines ADD COLUMN cost INTEGER');
      }
      if (from < 11) {
        // Točeno piće u mililitrima i veličina flaše, uz artikal i uz stavku smjene.
        for (final table in ['items', 'shift_lines']) {
          await db.execute(
            "ALTER TABLE $table ADD COLUMN unit TEXT NOT NULL DEFAULT 'g'",
          );
          await db.execute('ALTER TABLE $table ADD COLUMN pack INTEGER');
        }
      }
      if (from < 12) {
        // Prodano iz narudžbi: koliko je naručeno i je li konobar prodano ispravio.
        await db.execute(
          'ALTER TABLE shift_lines ADD COLUMN ordered_qty INTEGER',
        );
        await db.execute(
          'ALTER TABLE shift_lines ADD COLUMN sold_manual INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (from < 13) await db.execute(_recipes);
    },
  );
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    final dir = await getApplicationSupportDirectory();
    return databaseFactoryFfi.openDatabase(
      p.join(dir.path, localDbName),
      options: options,
    );
  }
  return databaseFactory.openDatabase(
    p.join(await getDatabasesPath(), localDbName),
    options: options,
  );
}
