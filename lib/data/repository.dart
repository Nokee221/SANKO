import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../domain/obracun.dart';
import '../domain/report.dart';
import '../domain/stats.dart';
import '../sync/remote_shift.dart';
import 'admin_data.dart';
import 'demo_items.dart';
import 'errors.dart';
import 'kasa.dart';
import 'models.dart';
import 'orders.dart';

export 'errors.dart';

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const _shiftSelect = '''
  SELECT s.*, w.name AS worker_name
  FROM shifts s JOIN workers w ON w.id = s.worker_id
''';

/// Jedini ulaz u lokalnu bazu. Javlja promjene preko [notifyListeners] nakon svakog upisa.
class Repository extends ChangeNotifier implements AdminData {
  Repository(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  int get _nowMs => _now().millisecondsSinceEpoch;

  // --- Radnici ---

  @override
  Future<List<Worker>> workers() async {
    final rows = await _db.query(
      'workers',
      where: 'active = 1',
      orderBy: 'name',
    );
    return rows.map(Worker.fromRow).toList();
  }

  Future<Worker?> workerByPin(String pin) async {
    final rows = await _db.query(
      'workers',
      where: 'active = 1 AND pin = ?',
      whereArgs: [pin],
    );
    return rows.isEmpty ? null : Worker.fromRow(rows.first);
  }

  @override
  Future<void> addWorker({
    required String name,
    required String pin,
    WorkerRole role = WorkerRole.konobar,
  }) async {
    if (name.trim().isEmpty) throw SankoException('Unesite ime radnika.');
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw SankoException('PIN mora imati tačno 4 cifre.');
    }
    if (await workerByPin(pin) != null) {
      throw SankoException('Taj PIN već koristi drugi radnik.');
    }
    await _db.insert('workers', {
      'id': _uuid.v4(),
      'name': name.trim(),
      'pin': pin,
      'created_at': _nowMs,
      'role': role.name,
    });
    notifyListeners();
  }

  @override
  Future<void> setWorkerPin(String id, String pin) async {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw SankoException('PIN mora imati tačno 4 cifre.');
    }
    final other = await workerByPin(pin);
    if (other != null && other.id != id) {
      throw SankoException('Taj PIN već koristi drugi radnik.');
    }
    await _db.update('workers', {'pin': pin}, where: 'id = ?', whereArgs: [id]);
    notifyListeners();
  }

  @override
  Future<void> setWorkerRole(String id, WorkerRole role) async {
    await _db.update(
      'workers',
      {'role': role.name},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyListeners();
  }

  // --- Stolovi ---

  @override
  Future<List<VenueTable>> tables() async {
    final rows = await _db.query(
      'venue_tables',
      where: 'active = 1',
      orderBy: 'sort_order, name',
    );
    return [
      for (final r in rows)
        VenueTable(id: r['id'] as String, name: r['name'] as String),
    ];
  }

  @override
  Future<void> addTables(List<String> names) async {
    final clean = [
      for (final n in names)
        if (n.trim().isNotEmpty) n.trim(),
    ];
    if (clean.isEmpty) throw SankoException('Unesite naziv stola.');
    final last = await _db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), 0) AS n FROM venue_tables',
    );
    var order = last.first['n'] as int;
    await _db.transaction((txn) async {
      for (final name in clean) {
        await txn.insert('venue_tables', {
          'id': _uuid.v4(),
          'name': name,
          'sort_order': ++order,
        });
      }
    });
    notifyListeners();
  }

  @override
  Future<void> removeTable(String id) async {
    await _db.update(
      'venue_tables',
      {'active': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyListeners();
  }

  /// Radnik se samo isključuje, da stare smjene zadrže ime.
  @override
  Future<void> removeWorker(String id) async {
    final open = await openShift();
    if (open != null && open.workerId == id) {
      throw SankoException(
        'Radnik ima otvorenu smjenu. Prvo je treba zaključiti.',
      );
    }
    await _db.update(
      'workers',
      {'active': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyListeners();
  }

  // --- Artikli ---

  @override
  Future<List<Item>> items() async {
    final rows = await _db.query(
      'items',
      where: 'active = 1',
      orderBy: 'sort_order, name',
    );
    return rows.map(Item.fromRow).toList();
  }

  @override
  Future<bool> itemHasHistory(String id) async {
    final rows = await _db.query(
      'shift_lines',
      where: 'item_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<void> addItem({
    String? id,
    required String name,
    required ItemKind kind,
    required int price,
    int initialQty = 0,
    String? imageId,
    int? minQty,
    int? parQty,
    int portion = 1,
    int? cost,
    ItemUnit unit = ItemUnit.g,
    int? pack,
  }) async {
    if (name.trim().isEmpty) throw SankoException('Unesite naziv artikla.');
    if (portion <= 0) {
      throw SankoException('Količina porcije mora biti veća od nule.');
    }
    if (pack != null && pack <= 0) {
      throw SankoException('Veličina flaše mora biti veća od nule.');
    }
    await _db.transaction((txn) async {
      final next = await txn.rawQuery(
        'SELECT COALESCE(MAX(sort_order), 0) + 1 AS n FROM items',
      );
      final newId = id ?? _uuid.v4();
      final sortOrder = next.first['n'] as int;
      await txn.insert('items', {
        'id': newId,
        'name': name.trim(),
        'kind': kind.name,
        'price': price,
        'initial_qty': initialQty,
        'sort_order': sortOrder,
        'created_at': _nowMs,
        'image_id': imageId,
        'min_qty': minQty,
        'par_qty': parQty,
        'portion': portion,
        'cost': cost,
        'unit': unit.name,
        'pack': pack,
      });
      // Artikal dodan usred smjene ulazi odmah u nju, da ga konobar može primiti i prebrojati.
      final open = await txn.query('shifts', where: 'closed_at IS NULL');
      if (open.isNotEmpty && kind != ItemKind.jelo) {
        await txn.insert('shift_lines', {
          'shift_id': open.first['id'],
          'item_id': newId,
          'item_name': name.trim(),
          'kind': kind.name,
          'price': price,
          'sort_order': sortOrder,
          'opening_qty': initialQty,
          'portion': portion,
          'cost': cost,
          'unit': unit.name,
          'pack': pack,
        });
      }
    });
    notifyListeners();
  }

  /// Nova cijena i naziv važe od sljedeće smjene.
  @override
  Future<void> updateItem(Item item) async {
    if (item.name.trim().isEmpty) {
      throw SankoException('Unesite naziv artikla.');
    }
    await _db.update(
      'items',
      {
        'name': item.name.trim(),
        'kind': item.kind.name,
        'price': item.price,
        'initial_qty': item.initialQty,
        'image_id': item.imageId,
        'min_qty': item.minQty,
        'par_qty': item.parQty,
        'portion': item.portion,
        'cost': item.cost,
        'unit': item.unit.name,
        'pack': item.pack,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
    // Nabavna cijena i flaša važe i za smjenu koja je još otvorena; zaključene ostaju
    // kakve su.
    await _db.rawUpdate(
      'UPDATE shift_lines SET cost = ?, pack = ? WHERE item_id = ? '
      'AND shift_id IN (SELECT id FROM shifts WHERE closed_at IS NULL)',
      [item.cost, item.pack, item.id],
    );
    // Zaključena smjena bez nabavne cijene dobija naknadno upisanu, da i ranije
    // smjene pokažu zaradu; ona koja je već imala cijenu je zadržava.
    if (item.cost != null) {
      await _db.rawUpdate(
        'UPDATE shift_lines SET cost = ? WHERE item_id = ? AND cost IS NULL '
        'AND shift_id IN (SELECT id FROM shifts WHERE closed_at IS NOT NULL)',
        [item.cost, item.id],
      );
    }
    notifyListeners();
  }

  /// Lokalna baza (testovi) uvijek dozvoljava kuhinju; na serveru je uključuje prodavac.
  @override
  Future<bool> kitchenMode() async => true;

  @override
  Future<List<RecipeLine>> recipe(String dishId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT r.ingredient_id, r.qty FROM recipe_lines r
      JOIN items i ON i.id = r.ingredient_id
      WHERE r.dish_id = ? ORDER BY i.sort_order, i.name
      ''',
      [dishId],
    );
    return [
      for (final r in rows)
        RecipeLine(
          ingredientId: r['ingredient_id'] as String,
          qty: r['qty'] as int,
        ),
    ];
  }

  @override
  Future<void> setRecipe(String dishId, List<RecipeLine> lines) async {
    checkRecipe(lines);
    await _db.transaction((txn) async {
      await txn.delete(
        'recipe_lines',
        where: 'dish_id = ?',
        whereArgs: [dishId],
      );
      for (final l in lines) {
        await txn.insert('recipe_lines', {
          'dish_id': dishId,
          'ingredient_id': l.ingredientId,
          'qty': l.qty,
        });
      }
    });
    notifyListeners();
  }

  /// Artikal se samo isključuje; ostaje u otvorenoj smjeni i u starim obračunima.
  @override
  Future<void> removeItem(String id) async {
    await _db.update('items', {'active': 0}, where: 'id = ?', whereArgs: [id]);
    notifyListeners();
  }

  // --- Smjene ---

  Future<Shift?> openShift() async {
    final rows = await _db.rawQuery('$_shiftSelect WHERE s.closed_at IS NULL');
    return rows.isEmpty ? null : Shift.fromRow(rows.first);
  }

  Future<Shift> shiftById(String id) async {
    final rows = await _db.rawQuery('$_shiftSelect WHERE s.id = ?', [id]);
    return Shift.fromRow(rows.single);
  }

  @override
  Future<List<Shift>> shiftsOn(DateTime day) async {
    final rows = await _db.rawQuery(
      '$_shiftSelect WHERE s.business_date = ? ORDER BY s.seq',
      [_dateKey(day)],
    );
    return rows.map(Shift.fromRow).toList();
  }

  /// Otvara smjenu za radnika. Početno stanje svakog artikla je krajnje stanje
  /// iz zadnje zaključene smjene u kojoj je bio, inače početno stanje artikla.
  Future<Shift> startShift(String workerId) async {
    final id = _uuid.v4();
    await _db.transaction((txn) async {
      final open = await txn.rawQuery(
        '$_shiftSelect WHERE s.closed_at IS NULL',
      );
      if (open.isNotEmpty) {
        throw SankoException(
          'Smjenu još nije zaključio/la ${open.first['worker_name']}.',
        );
      }
      final now = _now();
      final date = _dateKey(now);
      final seq = await txn.rawQuery(
        'SELECT COALESCE(MAX(seq), 0) + 1 AS n FROM shifts WHERE business_date = ?',
        [date],
      );
      await txn.insert('shifts', {
        'id': id,
        'worker_id': workerId,
        'business_date': date,
        'seq': seq.first['n'],
        'opened_at': now.millisecondsSinceEpoch,
      });
      await txn.rawInsert(
        '''
        INSERT INTO shift_lines
          (shift_id, item_id, item_name, kind, price, sort_order, portion, cost, unit, pack,
           opening_qty)
        SELECT ?, i.id, i.name, i.kind, i.price, i.sort_order, i.portion, i.cost, i.unit,
          i.pack,
          COALESCE(
            (SELECT l.closing_qty
             FROM shift_lines l JOIN shifts s ON s.id = l.shift_id
             WHERE l.item_id = i.id AND s.closed_at IS NOT NULL
             ORDER BY s.opened_at DESC LIMIT 1),
            i.initial_qty)
        FROM items i
        WHERE i.active = 1 AND i.kind <> 'jelo'
        ''',
        [id],
      );
    });
    notifyListeners();
    return shiftById(id);
  }

  /// Upisuje prebrojano stanje artikla; null briše unos.
  Future<void> setClosingQty(String shiftId, String itemId, int? qty) async {
    await _requireOpen(shiftId);
    if (qty != null && qty < 0) {
      throw SankoException('Stanje ne može biti negativno.');
    }
    await _db.update(
      'shift_lines',
      {
        'closing_qty': qty,
        'sold_qty': null,
        'sold_manual': qty == null ? 0 : 1,
      },
      where: 'shift_id = ? AND item_id = ?',
      whereArgs: [shiftId, itemId],
    );
    await _changed(shiftId);
  }

  /// Upisuje koliko je konobar prodao; null briše unos. Ostatak se računa sam:
  /// ostatak prije + ulaz − prodano, a kod brojača prethodno stanje + prodano.
  /// Prodano se pamti, pa ga kasniji ulaz ne mijenja.
  Future<void> setSoldQty(String shiftId, String itemId, int? sold) async {
    await _requireOpen(shiftId);
    int? closing;
    if (sold != null) {
      if (sold < 0) throw SankoException('Prodano ne može biti negativno.');
      final line = (await _db.rawQuery(
        '''
        SELECT l.kind, l.unit, l.opening_qty, l.portion, $_receivedSql AS received
        FROM shift_lines l WHERE l.shift_id = ? AND l.item_id = ?
        ''',
        [shiftId, itemId],
      )).single;
      final portion = line['portion'] as int;
      final available =
          (line['opening_qty'] as int) + (line['received'] as int);
      // Kafa i točeno piće se vode u gramima ili mililitrima: svaka porcija skida
      // svoju količinu.
      closing = available - sold * portion;
      if (closing < 0) {
        throw SankoException(
          line['kind'] == ItemKind.counter.name
              ? 'Na zalihi je samo $available ${ItemUnit.parse(line['unit']).symbol}, '
                    'dovoljno za ${available ~/ portion} porcija. '
                    'Ako je stigla roba, prvo je unesite u ULAZ.'
              : 'Na šanku je bilo samo $available. Ako je stigla roba, prvo je unesite u ULAZ.',
        );
      }
    }
    // Ručni unos ostaje i kad stignu nove narudžbe; brisanje vraća prodano iz narudžbi.
    await _db.update(
      'shift_lines',
      {
        'closing_qty': closing,
        'sold_qty': sold,
        'sold_manual': sold == null ? 0 : 1,
      },
      where: 'shift_id = ? AND item_id = ?',
      whereArgs: [shiftId, itemId],
    );
    await _changed(shiftId);
  }

  /// Upisuje koliko je čega naručeno od početka smjene ([ordered] po artiklu; artikal
  /// kojeg nema nije naručen). Za artikle koje konobar nije ručno ispravio to postaje
  /// prodano, a ostatak stanje + ulaz − prodano; artikal bez narudžbi ostaje na istom
  /// stanju. Ako bi ostatak pao ispod nule, unos ostaje prazan da ga konobar riješi.
  Future<void> setOrdered(String shiftId, Map<String, int> ordered) async {
    if ((await shiftById(shiftId)).isClosed) return;
    var changed = false;
    await _db.transaction((txn) async {
      final lines = await txn.query(
        'shift_lines',
        columns: ['item_id', 'ordered_qty'],
        where: 'shift_id = ?',
        whereArgs: [shiftId],
      );
      for (final l in lines) {
        final qty = ordered[l['item_id']] ?? 0;
        if (l['ordered_qty'] == qty) continue;
        await txn.update(
          'shift_lines',
          {'ordered_qty': qty},
          where: 'shift_id = ? AND item_id = ?',
          whereArgs: [shiftId, l['item_id']],
        );
        changed = true;
      }
    });
    if (changed || await _applyOrdered(shiftId) > 0) await _changed(shiftId);
  }

  /// Prodano iz narudžbi za artikle bez ručnog unosa; vraća broj promijenjenih redova.
  Future<int> _applyOrdered(String shiftId) async {
    const t = 'shift_lines';
    const auto =
        '$t.shift_id = ? AND $t.ordered_qty IS NOT NULL AND $t.sold_manual = 0 AND '
        '(SELECT s.closed_at FROM shifts s WHERE s.id = $t.shift_id) IS NULL';
    final closing =
        '($t.opening_qty + ${_receivedOf(t)} - $t.ordered_qty * $t.portion)';
    final dropped = await _db.rawUpdate(
      'UPDATE $t SET closing_qty = NULL, sold_qty = NULL '
      'WHERE $auto AND $closing < 0 AND sold_qty IS NOT NULL',
      [shiftId],
    );
    final updated = await _db.rawUpdate(
      'UPDATE $t SET sold_qty = ordered_qty, closing_qty = $closing '
      'WHERE $auto AND $closing >= 0 '
      'AND (sold_qty IS NOT ordered_qty OR closing_qty IS NOT $closing)',
      [shiftId],
    );
    return dropped + updated;
  }

  /// Za narudžbu: koliko se komada ili porcija svakog artikla još može naručiti u
  /// smjeni, iz stanja na početku, ulaza i do sada naručenog. Nikad manje od nule.
  Future<Map<String, int>> portionsLeft(String shiftId) async {
    const t = 'shift_lines';
    final rows = await _db.rawQuery(
      'SELECT $t.item_id, $t.portion, '
      '$t.opening_qty + ${_receivedOf(t)} - COALESCE($t.ordered_qty, 0) * $t.portion AS qty '
      'FROM $t WHERE $t.shift_id = ?',
      [shiftId],
    );
    return {
      for (final r in rows)
        r['item_id'] as String: (r['qty'] as int) <= 0
            ? 0
            : (r['qty'] as int) ~/ (r['portion'] as int),
    };
  }

  /// Za ekran STANJE: koliko je naručeno i je li konobar prodano ispravio, po artiklu.
  /// Prazno dok narudžbe nisu učitane.
  Future<Map<String, ({int ordered, bool manual})>> orderedForShift(
    String shiftId,
  ) async {
    final rows = await _db.query(
      'shift_lines',
      columns: ['item_id', 'ordered_qty', 'sold_manual'],
      where: 'shift_id = ? AND ordered_qty IS NOT NULL',
      whereArgs: [shiftId],
    );
    return {
      for (final r in rows)
        r['item_id'] as String: (
          ordered: r['ordered_qty'] as int,
          manual: r['sold_manual'] == 1,
        ),
    };
  }

  /// Zaključeni ulazi artikla u smjeni; [t] je naziv ili oznaka tabele shift_lines.
  static String _receivedOf(String t) =>
      '(SELECT COALESCE(SUM(rl.qty), 0) '
      'FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id '
      'WHERE r.shift_id = $t.shift_id AND r.closed_at IS NOT NULL AND rl.item_id = $t.item_id)';

  static final _receivedSql = _receivedOf('l');

  /// Nakon promjene ulaza ili početnog stanja otvorene smjene ostatak se ponovo
  /// računa iz upisanog prodanog. Ako bi ostatak pao ispod nule, unos se briše da ga
  /// konobar ponovi. Vraća broj promijenjenih redova.
  Future<int> _recomputeFromSold(String shiftId) async {
    const t = 'shift_lines';
    final closing =
        '($t.opening_qty + ${_receivedOf(t)} - $t.sold_qty * $t.portion)';
    const open =
        '$t.shift_id = ? AND $t.sold_qty IS NOT NULL AND '
        '(SELECT s.closed_at FROM shifts s WHERE s.id = $t.shift_id) IS NULL';
    final dropped = await _db.rawUpdate(
      'UPDATE $t SET closing_qty = NULL, sold_qty = NULL '
      'WHERE $open AND $closing < 0',
      [shiftId],
    );
    final updated = await _db.rawUpdate(
      'UPDATE $t SET closing_qty = $closing '
      'WHERE $open AND closing_qty IS NOT $closing',
      [shiftId],
    );
    return dropped + updated;
  }

  /// Zaključuje smjenu sa kuhinjom i predajom novca. Nakon ovoga se smjena više
  /// ne može mijenjati.
  Future<void> closeShift(String shiftId, {Handover? handover}) async {
    await _db.transaction((txn) async {
      final shift = await txn.query(
        'shifts',
        where: 'id = ?',
        whereArgs: [shiftId],
      );
      if (shift.single['closed_at'] != null) return;
      // Namirnice se ne broje; ostatak im računa server po normativu.
      final missing = await txn.rawQuery(
        'SELECT COUNT(*) AS n FROM shift_lines WHERE shift_id = ? '
        "AND closing_qty IS NULL AND kind <> 'namirnica'",
        [shiftId],
      );
      if ((missing.first['n'] as int) > 0) {
        throw SankoException('Nije uneseno stanje za sve artikle.');
      }
      final draft = await txn.rawQuery(
        '''
        SELECT COUNT(*) AS n FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id
        WHERE r.shift_id = ? AND r.closed_at IS NULL
        ''',
        [shiftId],
      );
      if ((draft.first['n'] as int) > 0) {
        throw SankoException(
          'Imate ULAZ koji nije zaključen. Zaključite ga ili obrišite unose.',
        );
      }
      if (handover != null) _checkHandover(handover);
      await txn.update(
        'shifts',
        {
          'closed_at': _nowMs,
          'kitchen': handover?.kitchen,
          'cash': handover?.cash,
          'card': handover?.card,
        },
        where: 'id = ?',
        whereArgs: [shiftId],
      );
    });
    await _changed(shiftId);
  }

  void _checkHandover(Handover h) {
    if (h.kitchen < 0 || h.cash < 0 || h.card < 0) {
      throw SankoException('Iznos ne može biti negativan.');
    }
  }

  @override
  Future<void> setHandover(
    String shiftId,
    Handover handover, {
    String? note,
  }) async {
    _checkHandover(handover);
    final shift = (await _db.query(
      'shifts',
      where: 'id = ?',
      whereArgs: [shiftId],
    )).single;
    if (shift['closed_at'] == null) {
      throw SankoException(
        'Smjena još nije zaključena; predaju unosi konobar pri zaključenju.',
      );
    }
    final cleanNote = note?.trim().isEmpty ?? true ? null : note!.trim();
    await _db.transaction((txn) async {
      for (final (label, field, value) in [
        ('Kuhinja', CorrectionField.kitchen, handover.kitchen),
        ('Gotovina', CorrectionField.cash, handover.cash),
        ('Kartice', CorrectionField.card, handover.card),
      ]) {
        final old = shift[field.name] as int?;
        if (old == value) continue;
        await txn.insert('corrections', {
          'id': _uuid.v4(),
          'shift_id': shiftId,
          'item_name': label,
          'field': field.name,
          'old_value': old,
          'new_value': value,
          'note': cleanNote,
          'corrected_at': _nowMs,
        });
      }
      await txn.update(
        'shifts',
        {
          'kitchen': handover.kitchen,
          'cash': handover.cash,
          'card': handover.card,
        },
        where: 'id = ?',
        whereArgs: [shiftId],
      );
    });
    notifyListeners();
  }

  @override
  Future<List<ShiftSummary>> shiftSummaries(DateTime from, DateTime to) async {
    final rows = await _db.rawQuery(
      '$_shiftSelect WHERE s.closed_at IS NOT NULL AND s.business_date BETWEEN ? AND ? '
      'ORDER BY s.business_date, s.seq',
      [_dateKey(from), _dateKey(to)],
    );
    final summaries = <ShiftSummary>[];
    for (final r in rows) {
      final o = await obracunForShift(r['id'] as String);
      summaries.add(
        ShiftSummary(
          shiftId: r['id'] as String,
          businessDate: DateTime.parse(r['business_date'] as String),
          seq: r['seq'] as int,
          workerId: r['worker_id'] as String,
          workerName: r['worker_name'] as String,
          sank: o.sank,
          expenses: o.expenses,
          purchase: o.purchase,
          sankWithCost: o.lines.fold(
            0,
            (sum, l) => sum + (l.purchase == null ? 0 : l.amount ?? 0),
          ),
          missingCost: o.missingCost.length,
          kitchen: r['kitchen'] as int?,
          cash: r['cash'] as int?,
          card: r['card'] as int?,
          anomalies: [
            for (final l in o.lines)
              if (l.hasAnomaly) l.name,
          ],
        ),
      );
    }
    return summaries;
  }

  // Telegram radi samo kroz server; lokalna baza ga nema.
  @override
  Future<TelegramStatus> telegramStatus() async =>
      const TelegramStatus(bot: null, chats: []);

  @override
  Future<String> telegramLink() async =>
      throw SankoException('Telegram obavještenja rade samo uz server.');

  @override
  Future<void> telegramUnlink() async {}

  /// Povećava reviziju smjene, po kojoj sinhronizacija zna da ima šta poslati.
  Future<void> _changed(String shiftId) async {
    await _recomputeFromSold(shiftId);
    await _applyOrdered(shiftId);
    await _db.rawUpdate('UPDATE shifts SET dirty = dirty + 1 WHERE id = ?', [
      shiftId,
    ]);
    notifyListeners();
  }

  @override
  Future<List<StatLine>> statLines(DateTime from, DateTime to) async {
    final rows = await _db.rawQuery(
      '''
      SELECT l.item_id, l.item_name, l.kind, l.price, l.sort_order, l.portion,
        l.cost, l.unit, l.opening_qty, l.closing_qty,
        s.business_date, s.id AS shift_id, s.seq, w.name AS worker_name,
        (SELECT COALESCE(SUM(rl.qty), 0)
         FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id
         WHERE r.shift_id = s.id AND r.closed_at IS NOT NULL AND rl.item_id = l.item_id
        ) AS received
      FROM shifts s
      JOIN shift_lines l ON l.shift_id = s.id
      JOIN workers w ON w.id = s.worker_id
      WHERE s.closed_at IS NOT NULL AND s.business_date BETWEEN ? AND ?
      ORDER BY s.business_date, s.seq, l.sort_order
      ''',
      [_dateKey(from), _dateKey(to)],
    );
    return [
      for (final r in rows)
        StatLine(
          itemId: r['item_id'] as String,
          itemName: r['item_name'] as String,
          kind: ItemKind.values.byName(r['kind'] as String),
          sortOrder: r['sort_order'] as int,
          businessDate: DateTime.parse(r['business_date'] as String),
          shiftId: r['shift_id'] as String,
          seq: r['seq'] as int,
          workerName: r['worker_name'] as String,
          received: r['received'] as int,
          price: r['price'] as int,
          cost: r['cost'] as int?,
          portion: r['portion'] as int,
          unit: ItemUnit.parse(r['unit']),
          consumed: ObracunLine.forShift(
            itemId: r['item_id'] as String,
            name: r['item_name'] as String,
            kind: ItemKind.values.byName(r['kind'] as String),
            price: 0,
            opening: r['opening_qty'] as int,
            received: r['received'] as int,
            closing: r['closing_qty'] as int,
            portion: r['portion'] as int,
          ).consumed!,
        ),
    ];
  }

  @override
  Future<void> correctShift(
    String shiftId,
    List<ItemCorrection> changes, {
    String? note,
  }) async {
    final shift = await shiftById(shiftId);
    if (!shift.isClosed) {
      throw SankoException(
        'Smjena još nije zaključena; ispravljaju se samo zaključene smjene.',
      );
    }
    final cleanNote = note?.trim().isEmpty ?? true ? null : note!.trim();
    // Čita se prije transakcije; poziv baze izvan transakcije unutar nje bi je zaključao.
    final lines = await obracunForShift(shiftId);
    await _db.transaction((txn) async {
      for (final c in changes) {
        final line = lines.lines.where((l) => l.itemId == c.itemId).firstOrNull;
        if (line == null) throw SankoException('Artikal nije u ovoj smjeni');
        Future<void> record(String field, int oldValue, int newValue) =>
            txn.insert('corrections', {
              'id': _uuid.v4(),
              'shift_id': shiftId,
              'item_name': line.name,
              'field': field,
              'old_value': oldValue,
              'new_value': newValue,
              'note': cleanNote,
              'corrected_at': _nowMs,
            });

        final received = c.received;
        if (received != null && received != line.received) {
          final receiptId = _uuid.v4();
          await txn.insert('receipts', {
            'id': receiptId,
            'shift_id': shiftId,
            'created_at': _nowMs,
            'closed_at': _nowMs,
          });
          await txn.insert('receipt_lines', {
            'receipt_id': receiptId,
            'item_id': c.itemId,
            'qty': received - line.received,
          });
          await record('received', line.received, received);
        }

        final closing = c.closing;
        if (closing != null && closing != line.closing) {
          if (closing < 0) {
            throw SankoException('Ostatak ne može biti negativan.');
          }
          await txn.update(
            'shift_lines',
            {'closing_qty': closing},
            where: 'shift_id = ? AND item_id = ?',
            whereArgs: [shiftId, c.itemId],
          );
          await record('closing', line.closing!, closing);
          // Sljedeća smjena u kojoj je artikal bio počinje od ispravljenog ostatka.
          final next = await txn.rawQuery(
            '''
            SELECT l.shift_id, l.closing_qty FROM shifts s
            JOIN shift_lines l ON l.shift_id = s.id AND l.item_id = ?
            WHERE s.opened_at > ? ORDER BY s.opened_at LIMIT 1
            ''',
            [c.itemId, shift.openedAt.millisecondsSinceEpoch],
          );
          if (next.isNotEmpty) {
            await txn.update(
              'shift_lines',
              {'opening_qty': closing},
              where: 'shift_id = ? AND item_id = ?',
              whereArgs: [next.single['shift_id'], c.itemId],
            );
          }
        }
      }
    });
    notifyListeners();
  }

  /// Više konobara u smjeni postoji samo na serveru.
  @override
  Future<bool> multiWaiter() async => false;

  /// Prijave uređaja postoje samo na serveru.
  @override
  Future<int> logoutWorker(String id) async => 0;

  /// Šef smjene (kasa način) postoji samo na serveru.
  @override
  Future<void> setWorkerLead(String id, bool lead) async {}

  /// Više konobara u smjeni postoji samo na serveru.
  @override
  Future<Map<String, List<ShiftWorker>>> shiftWorkers(
    List<String> shiftIds,
  ) async => const {};

  /// Narudžbe se vode samo na serveru, pa lokalna baza nema statistike konobara.
  @override
  Future<WorkerStats> workerStats(
    String workerId,
    DateTime from,
    DateTime to,
  ) async => const WorkerStats();

  /// Narudžbe se vode samo na serveru, pa lokalna baza nema storna.
  @override
  Future<List<Order>> cancelledOrders(List<Shift> shifts) async => const [];

  /// Narudžbe se vode samo na serveru, pa lokalna baza nema historije artikla.
  @override
  Future<List<Order>> itemOrders(List<Shift> shifts, String itemId) async =>
      const [];

  /// Lokalna baza nema narudžbi.
  @override
  Future<Map<String, List<KitchenSale>>> kitchenSales(
    List<Shift> shifts,
  ) async => const {};

  @override
  Future<List<ShiftCorrection>> corrections(List<String> shiftIds) async {
    if (shiftIds.isEmpty) return const [];
    final rows = await _db.query(
      'corrections',
      where: 'shift_id IN (${List.filled(shiftIds.length, '?').join(', ')})',
      whereArgs: shiftIds,
      orderBy: 'corrected_at',
    );
    return [
      for (final r in rows)
        ShiftCorrection(
          shiftId: r['shift_id'] as String,
          itemName: r['item_name'] as String,
          field: CorrectionField.values.byName(r['field'] as String),
          oldValue: r['old_value'] as int?,
          newValue: r['new_value'] as int,
          note: r['note'] as String?,
          correctedAt: DateTime.fromMillisecondsSinceEpoch(
            r['corrected_at'] as int,
          ),
        ),
    ];
  }

  @override
  Future<void> addOpeningStock(String itemId, int qty) async {
    if (qty <= 0) throw SankoException('Količina mora biti veća od nule.');
    await _db.transaction((txn) async {
      final closed = await txn.rawQuery(
        'SELECT 1 FROM shift_lines l JOIN shifts s ON s.id = l.shift_id '
        'WHERE l.item_id = ? AND s.closed_at IS NOT NULL LIMIT 1',
        [itemId],
      );
      if (closed.isNotEmpty) {
        throw SankoException(
          'Artikal već ima zaključenu smjenu; osvježite stranicu i pokušajte ponovo.',
        );
      }
      await txn.rawUpdate(
        'UPDATE items SET initial_qty = initial_qty + ? WHERE id = ?',
        [qty, itemId],
      );
      await txn.rawUpdate(
        'UPDATE shift_lines SET opening_qty = opening_qty + ? WHERE item_id = ? '
        'AND shift_id IN (SELECT id FROM shifts WHERE closed_at IS NULL)',
        [qty, itemId],
      );
    });
    notifyListeners();
  }

  @override
  Future<List<StockLevel>> currentStock() async {
    final rows = await _db.rawQuery('''
      SELECT i.id, i.name, i.sort_order,
        COALESCE(
          (SELECT l.closing_qty FROM shift_lines l JOIN shifts s ON s.id = l.shift_id
           WHERE l.item_id = i.id AND s.closed_at IS NOT NULL
           ORDER BY s.opened_at DESC LIMIT 1),
          i.initial_qty)
        + COALESCE(
          (SELECT SUM(rl.qty) FROM receipt_lines rl
           JOIN receipts r ON r.id = rl.receipt_id
           JOIN shifts s ON s.id = r.shift_id
           WHERE rl.item_id = i.id AND s.closed_at IS NULL AND r.closed_at IS NOT NULL),
          0) AS stock
      FROM items i
      WHERE i.active = 1 AND i.kind IN ('stock', 'namirnica')
      ORDER BY i.sort_order
    ''');
    return [
      for (final r in rows)
        StockLevel(
          itemId: r['id'] as String,
          name: r['name'] as String,
          sortOrder: r['sort_order'] as int,
          stock: r['stock'] as int,
        ),
    ];
  }

  @override
  Future<PreviousStock> previousStock() async {
    final last = await _db.rawQuery(
      '$_shiftSelect WHERE s.closed_at IS NOT NULL ORDER BY s.closed_at DESC LIMIT 1',
    );
    final shift = last.isEmpty ? null : Shift.fromRow(last.first);
    final rows = await _db.rawQuery('''
      SELECT i.id, i.name, i.kind, i.portion, i.unit, i.image_id, i.price, i.cost,
        COALESCE(
          (SELECT l.closing_qty FROM shift_lines l JOIN shifts s ON s.id = l.shift_id
           WHERE l.item_id = i.id AND s.closed_at IS NOT NULL
           ORDER BY s.closed_at DESC LIMIT 1),
          i.initial_qty) AS qty
      FROM items i
      WHERE i.active = 1 AND i.kind <> 'jelo'
      ORDER BY i.sort_order, i.name
    ''');
    return PreviousStock(
      shift: shift,
      rows: [
        for (final r in rows)
          StockRow(
            itemId: r['id'] as String,
            name: r['name'] as String,
            kind: ItemKind.values.byName(r['kind'] as String),
            qty: r['qty'] as int,
            portion: r['portion'] as int,
            imageId: r['image_id'] as String?,
            unit: ItemUnit.parse(r['unit']),
            price: r['price'] as int,
            cost: r['cost'] as int?,
          ),
      ],
    );
  }

  @override
  Future<void> adminCloseShift(
    String shiftId,
    Map<String, int> counts, {
    Handover? handover,
  }) async {
    await _requireOpen(shiftId);
    await _db.transaction((txn) async {
      for (final e in counts.entries) {
        await txn.update(
          'shift_lines',
          {'closing_qty': e.value},
          where: 'shift_id = ? AND item_id = ?',
          whereArgs: [shiftId, e.key],
        );
      }
      // Ulaz koji konobar nije zaključio se odbacuje.
      await txn.rawDelete(
        '''
        DELETE FROM receipt_lines WHERE receipt_id IN
          (SELECT id FROM receipts WHERE shift_id = ? AND closed_at IS NULL)
        ''',
        [shiftId],
      );
      await txn.delete(
        'receipts',
        where: 'shift_id = ? AND closed_at IS NULL',
        whereArgs: [shiftId],
      );
    });
    await closeShift(shiftId, handover: handover);
    await _db.update(
      'shifts',
      {'closed_by_admin': 1},
      where: 'id = ?',
      whereArgs: [shiftId],
    );
  }

  Future<void> _requireOpen(String shiftId) async {
    final rows = await _db.query(
      'shifts',
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    if (rows.single['closed_at'] != null) {
      throw SankoException('Smjena je zaključena i ne može se mijenjati.');
    }
  }

  // --- Ulaz ---

  /// Količine u ulazu koji je još u unosu, po artiklu.
  Future<Map<String, int>> draftReceipt(String shiftId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT rl.item_id, rl.qty FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id
      WHERE r.shift_id = ? AND r.closed_at IS NULL
      ''',
      [shiftId],
    );
    return {for (final r in rows) r['item_id'] as String: r['qty'] as int};
  }

  /// Količina može biti negativna (povrat ili ispravka); null ili 0 briše unos.
  Future<void> setDraftReceiptQty(
    String shiftId,
    String itemId,
    int? qty,
  ) async {
    await _requireOpen(shiftId);
    await _db.transaction((txn) async {
      final draft = await txn.query(
        'receipts',
        where: 'shift_id = ? AND closed_at IS NULL',
        whereArgs: [shiftId],
      );
      var receiptId = draft.isEmpty ? null : draft.first['id'] as String;
      if (receiptId == null) {
        receiptId = _uuid.v4();
        await txn.insert('receipts', {
          'id': receiptId,
          'shift_id': shiftId,
          'created_at': _nowMs,
        });
      }
      if (qty == null || qty == 0) {
        await txn.delete(
          'receipt_lines',
          where: 'receipt_id = ? AND item_id = ?',
          whereArgs: [receiptId, itemId],
        );
      } else {
        await txn.insert('receipt_lines', {
          'receipt_id': receiptId,
          'item_id': itemId,
          'qty': qty,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
    await _changed(shiftId);
  }

  Future<void> closeDraftReceipt(String shiftId) async {
    await _requireOpen(shiftId);
    if ((await draftReceipt(shiftId)).isEmpty) {
      throw SankoException('Ulaz je prazan.');
    }
    await _db.update(
      'receipts',
      {'closed_at': _nowMs},
      where: 'shift_id = ? AND closed_at IS NULL',
      whereArgs: [shiftId],
    );
    await _changed(shiftId);
  }

  /// Broj zaključenih ulaza u smjeni.
  Future<int> closedReceiptCount(String shiftId) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM receipts WHERE shift_id = ? AND closed_at IS NOT NULL',
      [shiftId],
    );
    return rows.first['n'] as int;
  }

  // --- Rashod ---

  @override
  Future<List<Expense>> expenses(String shiftId) async {
    final rows = await _db.query(
      'expenses',
      where: 'shift_id = ?',
      whereArgs: [shiftId],
      orderBy: 'created_at',
    );
    return rows.map(Expense.fromRow).toList();
  }

  Future<void> addExpense(
    String shiftId, {
    required String description,
    required int amount,
  }) async {
    await _requireOpen(shiftId);
    if (description.trim().isEmpty) {
      throw SankoException('Unesite opis rashoda.');
    }
    if (amount <= 0) throw SankoException('Unesite iznos rashoda.');
    await _db.insert('expenses', {
      'id': _uuid.v4(),
      'shift_id': shiftId,
      'description': description.trim(),
      'amount': amount,
      'created_at': _nowMs,
    });
    await _changed(shiftId);
  }

  Future<void> deleteExpense(Expense expense) async {
    await _requireOpen(expense.shiftId);
    await _db.delete('expenses', where: 'id = ?', whereArgs: [expense.id]);
    await _changed(expense.shiftId);
  }

  // --- Obračun ---

  /// U primljeno ulaze samo zaključeni ulazi.
  @override
  /// Namirnice nisu u obračunu; [ingredients] ih uključuje (ULAZ ih prima).
  Future<Obracun> obracunForShift(
    String shiftId, {
    bool ingredients = false,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT l.*, $_receivedSql AS received
      FROM shift_lines l
      WHERE l.shift_id = ? AND (? OR l.kind <> 'namirnica')
      ORDER BY l.sort_order, l.item_name
      ''',
      [shiftId, ingredients ? 1 : 0],
    );
    final spent = await _db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS n FROM expenses WHERE shift_id = ?',
      [shiftId],
    );
    final handover = await _handover(shiftId);
    return Obracun(
      kitchen: handover['kitchen'] as int? ?? 0,
      cash: handover['cash'] as int?,
      card: handover['card'] as int?,
      lines: [
        for (final r in rows)
          ObracunLine.forShift(
            itemId: r['item_id'] as String,
            name: r['item_name'] as String,
            kind: ItemKind.values.byName(r['kind'] as String),
            price: r['price'] as int,
            opening: r['opening_qty'] as int,
            received: r['received'] as int,
            closing: r['closing_qty'] as int?,
            portion: r['portion'] as int,
            cost: r['cost'] as int?,
            unit: ItemUnit.parse(r['unit']),
            pack: r['pack'] as int?,
          ),
      ],
      expenses: spent.first['n'] as int,
    );
  }

  /// Kuhinja i predaja smjene, kako su upisane u bazi.
  Future<Map<String, Object?>> _handover(String shiftId) async =>
      (await _db.query(
        'shifts',
        columns: ['kitchen', 'cash', 'card'],
        where: 'id = ?',
        whereArgs: [shiftId],
      )).single;

  Future<Obracun> obracunForDay(DateTime day) async {
    final shifts = await shiftsOn(day);
    return Obracun.forDay([
      for (final s in shifts) await obracunForShift(s.id),
    ]);
  }

  // --- Primjer podataka ---

  @override
  Future<void> addItems(List<NewItem> items) async {
    for (final i in items) {
      await addItem(
        name: i.name,
        kind: i.kind,
        price: i.price,
        initialQty: i.initialQty,
        imageId: i.imageId,
        portion: i.portion,
        cost: i.cost,
        unit: i.unit,
      );
    }
  }

  /// Artikli i stanja iz primjera knjige šanka, za isprobavanje.
  @override
  Future<void> seedDemoItems() async {
    for (final (name, kind, price, qty) in demoItems) {
      await addItem(
        name: name,
        kind: kind,
        price: price,
        initialQty: qty,
        portion: demoPortions[name] ?? 1,
      );
    }
  }

  @override
  void refresh() => notifyListeners();

  // --- Sinhronizacija (telefon) ---

  Future<String?> meta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String? value) async {
    if (value == null) {
      await _db.delete('meta', where: 'key = ?', whereArgs: [key]);
    } else {
      await _db.insert('meta', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Pamti radnika nakon uspješne prijave na serveru, da se kasnije može prijaviti i bez mreže.
  Future<void> cacheWorker({
    required String id,
    required String name,
    required String pin,
    WorkerRole role = WorkerRole.konobar,
  }) async {
    await _db.update(
      'workers',
      {'active': 0},
      where: 'pin = ? AND id <> ?',
      whereArgs: [pin, id],
    );
    await _db.rawInsert(
      '''
      INSERT INTO workers (id, name, pin, active, created_at, role) VALUES (?, ?, ?, 1, ?, ?)
      ON CONFLICT (id) DO UPDATE SET
        name = excluded.name, pin = excluded.pin, active = 1, role = excluded.role
      ''',
      [id, name, pin, _nowMs, role.name],
    );
  }

  /// Server je odbio ovaj PIN, pa ne smije više važiti ni bez mreže.
  Future<void> forgetPin(String pin) async {
    await _db.update(
      'workers',
      {'active': 0},
      where: 'pin = ?',
      whereArgs: [pin],
    );
  }

  /// Cijelo stanje smjene, u obliku koji se šalje na server.
  Future<RemoteShift> exportShift(String shiftId) async {
    final shift = await shiftById(shiftId);
    final handover = await _handover(shiftId);
    final lines = await _db.rawQuery(
      '''
      SELECT l.*, i.image_id FROM shift_lines l JOIN items i ON i.id = l.item_id
      WHERE l.shift_id = ?
      ORDER BY l.sort_order, l.item_name
      ''',
      [shiftId],
    );
    final receipts = await _db.query(
      'receipts',
      where: 'shift_id = ?',
      whereArgs: [shiftId],
      orderBy: 'created_at',
    );
    final receiptLines = await _db.rawQuery(
      '''
      SELECT rl.* FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id
      WHERE r.shift_id = ?
      ''',
      [shiftId],
    );
    DateTime? time(Object? ms) =>
        ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);
    return RemoteShift(
      id: shift.id,
      workerId: shift.workerId,
      workerName: shift.workerName,
      businessDate: _dateKey(shift.businessDate),
      seq: shift.seq,
      openedAt: shift.openedAt,
      closedAt: shift.closedAt,
      kitchen: handover['kitchen'] as int?,
      cash: handover['cash'] as int?,
      card: handover['card'] as int?,
      lines: [
        for (final l in lines)
          RemoteLine(
            itemId: l['item_id'] as String,
            name: l['item_name'] as String,
            kind: l['kind'] as String,
            price: l['price'] as int,
            sortOrder: l['sort_order'] as int,
            openingQty: l['opening_qty'] as int,
            closingQty: l['closing_qty'] as int?,
            imageId: l['image_id'] as String?,
            portion: l['portion'] as int,
            unit: l['unit'] as String,
            pack: l['pack'] as int?,
          ),
      ],
      receipts: [
        for (final r in receipts)
          RemoteReceipt(
            id: r['id'] as String,
            createdAt: time(r['created_at'])!,
            closedAt: time(r['closed_at']),
            lines: {
              for (final l in receiptLines)
                if (l['receipt_id'] == r['id'])
                  l['item_id'] as String: l['qty'] as int,
            },
          ),
      ],
      expenses: [
        for (final e in await expenses(shiftId))
          RemoteExpense(
            id: e.id,
            description: e.description,
            amount: e.amount,
            createdAt: e.createdAt,
          ),
      ],
    );
  }

  /// Preuzima smjenu sa servera. Ako je telefon već ima, dodaje samo stavke koje nedostaju
  /// (artikal koji je gazda dodao usred smjene); lokalni unosi ostaju netaknuti.
  /// Sa [force] zaključena smjena sa servera zamjenjuje lokalnu i kad je telefon
  /// smatra zaključenom (gazda ju je zaključio prije nego što je stigla s telefona).
  Future<void> importShift(RemoteShift remote, {bool force = false}) async {
    var changed = false;
    var isNew = false;
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'shifts',
        where: 'id = ?',
        whereArgs: [remote.id],
      );
      isNew = existing.isEmpty;
      // Gazda je zaključio smjenu s desktopa: na telefonu od tada važi stanje sa servera.
      final adopt =
          !isNew &&
          (existing.single['closed_at'] == null || force) &&
          remote.closedAt != null;
      if (isNew) {
        await txn.rawInsert(
          'INSERT OR IGNORE INTO workers (id, name, pin, active, created_at) VALUES (?, ?, ?, 0, ?)',
          [remote.workerId, remote.workerName, '', _nowMs],
        );
        await txn.insert('shifts', {
          'id': remote.id,
          'worker_id': remote.workerId,
          'business_date': remote.businessDate,
          'seq': remote.seq,
          'opened_at': remote.openedAt.millisecondsSinceEpoch,
          'closed_at': remote.closedAt?.millisecondsSinceEpoch,
          'kitchen': remote.kitchen,
          'cash': remote.cash,
          'card': remote.card,
        });
        changed = true;
      }
      final known = {
        for (final r in await txn.query(
          'shift_lines',
          columns: ['item_id'],
          where: 'shift_id = ?',
          whereArgs: [remote.id],
        ))
          r['item_id'] as String,
      };
      for (final l in remote.lines.where((l) => !known.contains(l.itemId))) {
        await txn.rawInsert(
          '''
          INSERT OR IGNORE INTO items (id, name, kind, price, initial_qty, sort_order, created_at)
          VALUES (?, ?, ?, ?, 0, ?, ?)
          ''',
          [l.itemId, l.name, l.kind, l.price, l.sortOrder, _nowMs],
        );
        await txn.insert('shift_lines', {
          'shift_id': remote.id,
          'item_id': l.itemId,
          'item_name': l.name,
          'kind': l.kind,
          'price': l.price,
          'sort_order': l.sortOrder,
          'opening_qty': l.openingQty,
          'closing_qty': isNew ? l.closingQty : null,
          'portion': l.portion,
          'unit': l.unit,
          'pack': l.pack,
        });
        changed = true;
      }
      // Gazda je možda ispravio prethodnu smjenu, pa se mijenja početno stanje.
      if (!isNew) {
        for (final l in remote.lines) {
          final updated = await txn.rawUpdate(
            'UPDATE shift_lines SET opening_qty = ?, portion = ?, unit = ?, pack = ? '
            'WHERE shift_id = ? AND item_id = ? '
            'AND (opening_qty <> ? OR portion <> ? OR unit <> ? OR pack IS NOT ?)',
            [
              l.openingQty,
              l.portion,
              l.unit,
              l.pack,
              remote.id,
              l.itemId,
              l.openingQty,
              l.portion,
              l.unit,
              l.pack,
            ],
          );
          if (updated > 0) changed = true;
        }
      }
      // Gazda može naknadno promijeniti sliku artikla.
      for (final l in remote.lines) {
        final updated = await txn.rawUpdate(
          'UPDATE items SET image_id = ? WHERE id = ? AND image_id IS NOT ?',
          [l.imageId, l.itemId, l.imageId],
        );
        if (updated > 0) changed = true;
      }
      if (!isNew && !adopt) return;
      if (adopt) {
        await txn.rawDelete(
          'DELETE FROM receipt_lines WHERE receipt_id IN (SELECT id FROM receipts WHERE shift_id = ?)',
          [remote.id],
        );
        await txn.delete(
          'receipts',
          where: 'shift_id = ?',
          whereArgs: [remote.id],
        );
        await txn.delete(
          'expenses',
          where: 'shift_id = ?',
          whereArgs: [remote.id],
        );
        for (final l in remote.lines) {
          await txn.update(
            'shift_lines',
            {'closing_qty': l.closingQty},
            where: 'shift_id = ? AND item_id = ?',
            whereArgs: [remote.id, l.itemId],
          );
        }
        await txn.update(
          'shifts',
          {
            'closed_at': remote.closedAt!.millisecondsSinceEpoch,
            'dirty': 0,
            'kitchen': remote.kitchen,
            'cash': remote.cash,
            'card': remote.card,
          },
          where: 'id = ?',
          whereArgs: [remote.id],
        );
        changed = true;
      }
      for (final r in remote.receipts) {
        await txn.insert('receipts', {
          'id': r.id,
          'shift_id': remote.id,
          'created_at': r.createdAt.millisecondsSinceEpoch,
          'closed_at': r.closedAt?.millisecondsSinceEpoch,
        });
        for (final e in r.lines.entries) {
          await txn.insert('receipt_lines', {
            'receipt_id': r.id,
            'item_id': e.key,
            'qty': e.value,
          });
        }
      }
      for (final e in remote.expenses) {
        await txn.insert('expenses', {
          'id': e.id,
          'shift_id': remote.id,
          'description': e.description,
          'amount': e.amount,
          'created_at': e.createdAt.millisecondsSinceEpoch,
        });
      }
    });
    // Server ne čuva prodano, nego ostatak. Kod smjene koja je tek stigla na telefon
    // (npr. nastavak na novom telefonu) prodano se vraća iz ostatka, da kasniji ULAZ
    // poveća ostatak, a ne prodano.
    if (isNew && remote.closedAt == null) {
      const t = 'shift_lines';
      final used = '($t.opening_qty + ${_receivedOf(t)} - $t.closing_qty)';
      await _db.rawUpdate(
        'UPDATE $t SET sold_qty = $used / $t.portion '
        'WHERE $t.shift_id = ? AND $t.closing_qty IS NOT NULL AND $t.sold_qty IS NULL '
        'AND $used >= 0 AND $used % $t.portion = 0',
        [remote.id],
      );
    }
    // Gazda je možda promijenio početno stanje; prodano ostaje kako ga je konobar upisao.
    if (await _recomputeFromSold(remote.id) + await _applyOrdered(remote.id) >
        0) {
      await _changed(remote.id);
    } else if (changed) {
      notifyListeners();
    }
  }

  // --- Slike artikala ---

  @override
  Future<List<CatalogImage>> catalogImages() async {
    final rows = await _db.query('images', orderBy: 'name');
    return [
      for (final r in rows)
        CatalogImage(
          id: r['id'] as String,
          name: r['name'] as String,
          bytes: r['data'] as Uint8List,
        ),
    ];
  }

  /// Sve slike koje artikli koriste.
  Future<List<String>> usedImageIds() async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT image_id FROM items WHERE image_id IS NOT NULL',
    );
    return [for (final r in rows) r['image_id'] as String];
  }

  /// Slike koje artikli koriste, a telefon ih još nema.
  Future<List<String>> missingImageIds() async {
    final rows = await _db.rawQuery('''
      SELECT DISTINCT image_id FROM items
      WHERE image_id IS NOT NULL AND image_id NOT IN (SELECT id FROM images)
    ''');
    return [for (final r in rows) r['image_id'] as String];
  }

  Future<void> saveImages(List<CatalogImage> images) async {
    if (images.isEmpty) return;
    final batch = _db.batch();
    for (final image in images) {
      batch.insert('images', {
        'id': image.id,
        'name': image.name,
        'data': image.bytes,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    notifyListeners();
  }

  /// Slike artikala jedne smjene, po artiklu; samo one koje su već na uređaju.
  Future<Map<String, Uint8List>> lineImages(String shiftId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT l.item_id, im.data
      FROM shift_lines l
      JOIN items i ON i.id = l.item_id
      JOIN images im ON im.id = i.image_id
      WHERE l.shift_id = ?
      ''',
      [shiftId],
    );
    return {
      for (final r in rows) r['item_id'] as String: r['data'] as Uint8List,
    };
  }

  /// Slike iz kataloga koje telefon već ima, po oznaci slike.
  Future<Map<String, Uint8List>> imagesByIds(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return {};
    final rows = await _db.query(
      'images',
      columns: ['id', 'data'],
      where: 'id IN (${List.filled(list.length, '?').join(', ')})',
      whereArgs: list,
    );
    return {for (final r in rows) r['id'] as String: r['data'] as Uint8List};
  }

  /// Smjene radnika koje imaju izmjene neposlane na server, sa revizijom u trenutku
  /// čitanja, od najstarije.
  Future<Map<String, int>> dirtyShifts(String workerId) async {
    final rows = await _db.query(
      'shifts',
      columns: ['id', 'dirty'],
      where: 'dirty > 0 AND worker_id = ?',
      whereArgs: [workerId],
      orderBy: 'opened_at',
    );
    return {for (final r in rows) r['id'] as String: r['dirty'] as int};
  }

  /// Označava smjenu poslanom, osim ako je u međuvremenu opet mijenjana.
  Future<void> markClean(String shiftId, int revision) async {
    await _db.update(
      'shifts',
      {'dirty': 0},
      where: 'id = ? AND dirty = ?',
      whereArgs: [shiftId, revision],
    );
    notifyListeners();
  }

  Future<bool> hasUnsent() async {
    final rows = await _db.query('shifts', where: 'dirty > 0', limit: 1);
    return rows.isNotEmpty;
  }

  Future<bool> shiftHasUnsent(String shiftId) async {
    final rows = await _db.query(
      'shifts',
      where: 'id = ? AND dirty > 0',
      whereArgs: [shiftId],
    );
    return rows.isNotEmpty;
  }

  /// Briše smjenu sa telefona, npr. kad je radnik nastavi na drugom telefonu.
  Future<void> dropShift(String shiftId) async {
    await _db.transaction((txn) async {
      await txn.rawDelete(
        'DELETE FROM receipt_lines WHERE receipt_id IN (SELECT id FROM receipts WHERE shift_id = ?)',
        [shiftId],
      );
      for (final table in [
        'receipts',
        'expenses',
        'corrections',
        'shift_lines',
      ]) {
        await txn.delete(table, where: 'shift_id = ?', whereArgs: [shiftId]);
      }
      await txn.delete('shifts', where: 'id = ?', whereArgs: [shiftId]);
    });
    notifyListeners();
  }

  /// Ponovo otvara smjenu koju server nije primio kao zaključenu, da konobar unese
  /// ono što fali; predaja se unosi ponovo pri zaključenju.
  Future<void> reopenShift(String shiftId) async {
    await _db.update(
      'shifts',
      {'closed_at': null, 'kitchen': null, 'cash': null, 'card': null},
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    await _changed(shiftId);
  }

  /// Smjenu drugog radnika koju je gazda zaključio na serveru označava zaključenom i
  /// na telefonu, ali samo dok za nju nema neposlanih unosa. Vraća true ako je označena.
  Future<bool> markClosedOnServer(String shiftId, DateTime closedAt) async {
    final updated = await _db.update(
      'shifts',
      {'closed_at': closedAt.millisecondsSinceEpoch},
      where: 'id = ? AND closed_at IS NULL AND dirty = 0',
      whereArgs: [shiftId],
    );
    if (updated > 0) notifyListeners();
    return updated > 0;
  }
}
