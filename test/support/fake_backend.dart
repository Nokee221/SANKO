import 'package:sanko/data/db.dart';
import 'package:sanko/data/kasa.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/sync/remote_shift.dart';
import 'package:sanko/sync/waiter_backend.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

const testVenueCode = 'TEST01';

/// Zasebna baza u memoriji; svaki poziv daje novu.
Future<Database> openTestDb({bool isolate = true}) {
  sqfliteFfiInit();
  final factory = isolate ? databaseFactoryFfi : databaseFactoryFfiNoIsolate;
  return factory.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 1,
      singleInstance: false,
      onCreate: (db, _) => createSchema(db),
    ),
  );
}

/// Kasa način na serveru u testovima: dijele ga svi telefoni istog servera.
class FakeKasa {
  bool mode = false;

  /// Radnici koje je gazda označio kao šefove smjene; prazno: svi mogu.
  final leads = <String>{};

  /// Konobari koji su ušli u smjenu, po smjeni: worker id → ime i stanje.
  final members = <String, Map<String, ({String name, ShiftMember member})>>{};

  bool canLead(String workerId) => leads.isEmpty || leads.contains(workerId);

  /// Prijave na serveru: uređaj → radnik.
  final sessions = <String, String>{};

  /// Lokal ima šankera.
  bool hasBar = true;

  /// Način rada kasa: narudžbe skidaju sa stanja; zadano obračun, kao na serveru.
  bool salesFromOrders = false;
}

/// Server u testovima: druga lokalna baza koja igra ulogu Supabasea.
/// Jedan primjerak predstavlja vezu jednog telefona (jednu prijavu).
class FakeBackend implements WaiterBackend {
  FakeBackend(this.server, this.db, {List<Order>? orders, Set<String>? soldOut})
    : orders = orders ?? [],
      soldOut = soldOut ?? {};

  final Repository server;
  final Database db;

  /// Narudžbe na serveru; telefoni istog lokala dijele istu listu.
  final List<Order> orders;

  /// Simulira telefon bez mreže.
  bool offline = false;
  String? sessionWorkerId;

  static final _kasa = Expando<FakeKasa>();

  /// Kasa način lokala; isti za sve telefone ovog servera.
  FakeKasa get kasa => _kasa[server] ??= FakeKasa();

  Future<Worker> _me() async =>
      (await server.workers()).firstWhere((w) => w.id == sessionWorkerId);

  bool _inShift(Order o, Shift s) =>
      !o.createdAt.isBefore(s.openedAt) &&
      (s.closedAt == null || !o.createdAt.isAfter(s.closedAt!));

  /// Porcija ostalo po artiklu u smjeni, kao private.shift_portions_left.
  Future<Map<String, ({String name, int units, int portions})>> _left(
    Shift shift,
  ) async {
    final ordered = <String, int>{};
    for (final o in orders) {
      if (o.isCancelled || !_inShift(o, shift)) continue;
      for (final l in o.lines) {
        ordered[l.itemId] = (ordered[l.itemId] ?? 0) + l.qty;
      }
    }
    final lines = (await server.obracunForShift(shift.id)).lines;
    return {
      for (final l in lines)
        l.itemId: () {
          final units =
              l.opening + l.received - (ordered[l.itemId] ?? 0) * l.portion;
          return (
            name: l.name,
            units: units,
            portions: (units / l.portion).floor(),
          );
        }(),
    };
  }

  @override
  Future<VenueShift> fetchVenueShift() async {
    _requireNetwork();
    final open = await server.openShift();
    final lead = kasa.canLead(sessionWorkerId!);
    if (open == null) {
      return VenueShift(
        kasaMode: kasa.mode,
        canLead: lead,
        hasBar: kasa.hasBar,
        salesFromOrders: kasa.salesFromOrders,
      );
    }
    return VenueShift(
      kasaMode: kasa.mode,
      canLead: lead,
      hasBar: kasa.hasBar,
      salesFromOrders: kasa.salesFromOrders,
      shiftId: open.id,
      seq: open.seq,
      chiefName: open.workerName,
      openedAt: open.openedAt,
      chief: open.workerId == sessionWorkerId,
      member: kasa.members[open.id]?[sessionWorkerId]?.member,
    );
  }

  @override
  Future<VenueShift> joinShift() async {
    _requireNetwork();
    if (!kasa.mode) {
      throw SankoException('Ovaj lokal radi sa jednim konobarom u smjeni.');
    }
    final open = await server.openShift();
    if (open == null) {
      throw SankoException('Nema otvorene smjene. Šef smjene je prvo otvara.');
    }
    if (open.workerId != sessionWorkerId) {
      final me = await _me();
      final members = kasa.members[open.id] ??= {};
      final m = members[me.id];
      // Ponovni ulazak poslije „Završi moju smjenu” je vraća (kao join_shift).
      members[me.id] = (
        name: me.name,
        member: ShiftMember(joinedAt: m?.member.joinedAt ?? DateTime.now()),
      );
    }
    return fetchVenueShift();
  }

  @override
  Future<void> memberFinish(String shiftId) async {
    _requireNetwork();
    final members = kasa.members[shiftId];
    final m = members?[sessionWorkerId];
    if (m == null) throw SankoException('Niste u ovoj smjeni.');
    members![sessionWorkerId!] = (
      name: m.name,
      member: ShiftMember(
        joinedAt: m.member.joinedAt,
        finishedAt: m.member.finishedAt ?? DateTime.now(),
      ),
    );
  }

  @override
  Future<void> takeOverShift(String shiftId) async {
    _requireNetwork();
    final shift = await server.shiftById(shiftId);
    if (shift.closedAt != null) {
      throw SankoException('Smjena više nije otvorena.');
    }
    if (shift.workerId == sessionWorkerId) return;
    if (!kasa.canLead(sessionWorkerId!)) {
      throw SankoException(
        'Šefa smjene može preuzeti samo radnik kojeg je gazda označio kao šefa.',
      );
    }
    final members = kasa.members[shiftId] ??= {};
    members.putIfAbsent(
      shift.workerId,
      () => (
        name: shift.workerName,
        member: ShiftMember(joinedAt: shift.openedAt),
      ),
    );
    members.remove(sessionWorkerId);
    await db.update(
      'shifts',
      {'worker_id': sessionWorkerId},
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    await _takeOver(shiftId);
  }

  @override
  Future<List<Order>> fetchMyShiftOrders(String shiftId) async {
    _requireNetwork();
    final shift = await server.shiftById(shiftId);
    final me = await _me();
    return [
      for (final o in orders.reversed)
        if (o.workerName == me.name && _inShift(o, shift)) o,
    ];
  }

  @override
  Future<List<ShiftWorker>> fetchShiftWorkers(String shiftId) async {
    _requireNetwork();
    final shift = await server.shiftById(shiftId);
    int sold(String name) => orders
        .where(
          (o) => o.workerName == name && !o.isCancelled && _inShift(o, shift),
        )
        .fold(0, (sum, o) => sum + o.total);
    return [
      ShiftWorker(
        workerId: shift.workerId,
        name: shift.workerName,
        chief: true,
        sold: sold(shift.workerName),
      ),
      for (final e in (kasa.members[shiftId] ?? const {}).entries)
        ShiftWorker(
          workerId: e.key,
          name: e.value.name,
          chief: false,
          sold: sold(e.value.name),
          finishedAt: e.value.member.finishedAt,
        ),
    ];
  }

  @override
  Future<Map<String, int>> fetchStock() async {
    _requireNetwork();
    final open = await server.openShift();
    if (!kasa.salesFromOrders || open == null) return const {};
    return {
      for (final e in (await _left(open)).entries)
        e.key: e.value.portions < 0 ? 0 : e.value.portions,
    };
  }

  void _requireNetwork() {
    if (offline) throw const OfflineException();
  }

  @override
  Future<LoginResult> login(String venueCode, String pin) async {
    _requireNetwork();
    if (locked) {
      return const LoginResult.rejected(
        'Previše pogrešnih pokušaja. Pokušajte ponovo za 15 minuta.',
        code: 'locked',
      );
    }
    final worker = venueCode == testVenueCode
        ? await server.workerByPin(pin)
        : null;
    if (worker == null) {
      return const LoginResult.rejected(
        'Pogrešan kod lokala ili PIN.',
        code: 'wrong_pin',
      );
    }
    // Kasa način: radnik u otvorenoj smjeni ne smije biti prijavljen na dva uređaja.
    if (kasa.mode && await _inOpenShift(worker.id)) {
      final elsewhere = kasa.sessions.entries.any(
        (e) => e.key != deviceId && e.value == worker.id,
      );
      if (elsewhere) {
        throw SankoException(
          'Već ste prijavljeni u ovoj smjeni na drugom uređaju. Odjavite se tamo, '
          'ili neka gazda u Radnicima klikne „Odjavi sa uređaja”.',
        );
      }
    }
    kasa.sessions[deviceId] = worker.id;
    sessionWorkerId = worker.id;
    return LoginResult.ok(
      workerId: worker.id,
      workerName: worker.name,
      venueName: 'Centar',
      role: worker.role,
    );
  }

  Future<bool> _inOpenShift(String workerId) async {
    final open = await server.openShift();
    if (open == null) return false;
    if (open.workerId == workerId) return true;
    final m = kasa.members[open.id]?[workerId];
    return m != null && !m.member.finished;
  }

  @override
  Future<void> logout() async {
    _requireNetwork();
    kasa.sessions.remove(deviceId);
    sessionWorkerId = null;
  }

  /// Oznaka ovog telefona; smjenu vodi telefon koji ju je zadnji otvorio ili nastavio.
  final String deviceId = const Uuid().v4();

  /// Zaključava prijavu kao kad lokal ima previše pogrešnih pokušaja.
  bool locked = false;

  Future<void> _takeOver(String shiftId) =>
      server.setMeta('owner:$shiftId', deviceId);

  @override
  Future<RemoteShift> startShift(String newShiftId) async {
    _requireNetwork();
    final open = await server.openShift();
    if (open != null) {
      if (open.workerId == sessionWorkerId) {
        await _takeOver(open.id);
        return server.exportShift(open.id);
      }
      throw SankoException('Smjenu još nije zaključio/la ${open.workerName}.');
    }
    if (kasa.mode && !kasa.canLead(sessionWorkerId!) && !_standIn) {
      throw SankoException(
        'Smjenu otvara šef smjene. Sačekajte da je otvori, pa uđite u nju.',
      );
    }
    final shift = await server.startShift(sessionWorkerId!);
    await _takeOver(shift.id);
    return server.exportShift(shift.id);
  }

  /// Zamjena šefa: kao startShift, ali i radnik koji nije označen kao šef.
  @override
  Future<RemoteShift> startShiftStandIn(String newShiftId) async {
    _standIn = true;
    try {
      return await startShift(newShiftId);
    } finally {
      _standIn = false;
    }
  }

  bool _standIn = false;

  @override
  Future<RemoteShift> fetchShift(String shiftId) async {
    _requireNetwork();
    final rows = await db.query(
      'shifts',
      columns: ['worker_id'],
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    // Kao fetch_shift: samo smjena prijavljenog radnika.
    if (rows.isEmpty || rows.single['worker_id'] != sessionWorkerId) {
      throw SankoException('Smjena ne postoji ili nije vaša', code: '42501');
    }
    return server.exportShift(shiftId);
  }

  @override
  Future<List<Order>> fetchCancelledSince(DateTime since) async {
    _requireNetwork();
    return [
      for (final o in orders)
        if (o.cancelledAt != null && o.cancelledAt!.isAfter(since)) o,
    ];
  }

  @override
  Future<bool> shiftOnThisDevice(String shiftId) async {
    _requireNetwork();
    final rows = await db.query(
      'shifts',
      columns: ['worker_id', 'closed_at'],
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    if (rows.isEmpty ||
        rows.single['worker_id'] != sessionWorkerId ||
        rows.single['closed_at'] != null) {
      return true;
    }
    final owner = await server.meta('owner:$shiftId');
    return owner == null || owner == deviceId;
  }

  @override
  Future<bool> shiftExists(String shiftId) async {
    _requireNetwork();
    final rows = await db.query(
      'shifts',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    return rows.isNotEmpty;
  }

  @override
  Future<DateTime?> shiftClosedAt(String shiftId) async {
    _requireNetwork();
    final rows = await db.query(
      'shifts',
      columns: ['closed_at'],
      where: 'id = ?',
      whereArgs: [shiftId],
    );
    if (rows.isEmpty) return DateTime.now();
    final ms = rows.single['closed_at'] as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<List<CatalogImage>> fetchImages(List<String> ids) async {
    _requireNetwork();
    return [
      for (final image in await server.catalogImages())
        if (ids.contains(image.id)) image,
    ];
  }

  @override
  Future<void> pushShift(Map<String, Object?> payload) async {
    _requireNetwork();
    final id = payload['id'] as String;
    final shift = await db.query('shifts', where: 'id = ?', whereArgs: [id]);
    if (shift.isEmpty || shift.single['worker_id'] != sessionWorkerId) {
      throw SankoException('Smjena ne postoji ili nije vaša', code: '42501');
    }
    if (shift.single['closed_by_admin'] == 1) {
      throw ShiftConflictException(
        ShiftConflict.closedByAdmin,
        'Smjenu je zaključio gazda.',
      );
    }
    final owner = await server.meta('owner:$id');
    if (owner != null && owner != deviceId) {
      throw ShiftConflictException(
        ShiftConflict.takenOver,
        'Ova smjena je nastavljena na drugom telefonu.',
      );
    }
    if (shift.single['closed_at'] != null) return;
    if (payload['closed_at'] != null) {
      final counted = {
        for (final c
            in (payload['counts'] as List).cast<Map<String, Object?>>())
          c['item_id'],
      };
      final lines = await db.query(
        'shift_lines',
        columns: ['item_id', 'item_name'],
        where: 'shift_id = ?',
        whereArgs: [id],
      );
      final missing = [
        for (final l in lines)
          if (!counted.contains(l['item_id'])) l['item_name'],
      ];
      if (missing.isNotEmpty) {
        throw ShiftConflictException(
          ShiftConflict.missingCounts,
          'Nije uneseno stanje za: ${missing.join(', ')}. '
          'Unesite ga i ponovo zaključite smjenu.',
        );
      }
    }

    int? ms(Object? iso) => iso == null
        ? null
        : DateTime.parse(iso as String).millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.rawDelete(
        'DELETE FROM receipt_lines WHERE receipt_id IN (SELECT id FROM receipts WHERE shift_id = ?)',
        [id],
      );
      await txn.delete('receipts', where: 'shift_id = ?', whereArgs: [id]);
      for (final r
          in (payload['receipts'] as List).cast<Map<String, Object?>>()) {
        await txn.insert('receipts', {
          'id': r['id'],
          'shift_id': id,
          'created_at': ms(r['created_at']),
          'closed_at': ms(r['closed_at']),
        });
        for (final l in (r['lines'] as List).cast<Map<String, Object?>>()) {
          await txn.insert('receipt_lines', {
            'receipt_id': r['id'],
            'item_id': l['item_id'],
            'qty': l['qty'],
          });
        }
      }
      await txn.delete('expenses', where: 'shift_id = ?', whereArgs: [id]);
      for (final e
          in (payload['expenses'] as List).cast<Map<String, Object?>>()) {
        await txn.insert('expenses', {
          'id': e['id'],
          'shift_id': id,
          'description': e['description'],
          'amount': e['amount'],
          'created_at': ms(e['created_at']),
        });
      }
      await txn.update(
        'shift_lines',
        {'closing_qty': null},
        where: 'shift_id = ?',
        whereArgs: [id],
      );
      for (final c
          in (payload['counts'] as List).cast<Map<String, Object?>>()) {
        await txn.update(
          'shift_lines',
          {'closing_qty': c['closing_qty']},
          where: 'shift_id = ? AND item_id = ?',
          whereArgs: [id, c['item_id']],
        );
      }
      await txn.update(
        'shifts',
        {
          'kitchen': payload['kitchen'],
          'cash': payload['cash'],
          'card': payload['card'],
          if (payload['closed_at'] != null)
            'closed_at': ms(payload['closed_at']),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    server.refresh();
  }

  @override
  Future<Menu> fetchMenu() async {
    _requireNetwork();
    return Menu(
      items: [
        // Kao server: namirnice se ne prodaju.
        for (final i in await server.items())
          if (i.kind != ItemKind.namirnica)
            MenuItem(
              id: i.id,
              name: i.name,
              price: i.price,
              kind: i.kind,
              imageId: i.imageId,
            ),
      ],
      tables: await server.tables(),
    );
  }

  @override
  Future<Order> placeOrder(NewOrder order) async {
    _requireNetwork();
    final existing = orders.where((o) => o.id == order.id).firstOrNull;
    if (existing != null) return existing;
    final payload = order.toPayload();
    final lines = (payload['lines'] as List).cast<Map<String, Object?>>();
    if (lines.isEmpty) throw SankoException('Narudžba je prazna.');
    final items = {for (final i in await server.items()) i.id: i};
    final worker = (await server.workers()).firstWhere(
      (w) => w.id == sessionWorkerId,
    );
    // Način rada kasa: narudžba bez otvorene smjene se ne prima (SK021).
    if (kasa.salesFromOrders && await server.openShift() == null) {
      throw SankoException(
        'Smjena je zaključena, narudžba nije primljena. Započnite novu smjenu, '
        'pa pošaljite narudžbu ponovo.',
        code: 'SK021',
      );
    }
    // Kasa način: kuca samo šef ili konobar koji je u smjeni i nije je završio.
    if (kasa.mode) {
      final open = await server.openShift();
      if (open != null && open.workerId != worker.id) {
        final m = kasa.members[open.id]?[worker.id];
        if (m == null) {
          throw SankoException(
            'Prvo uđite u smjenu koju vodi ${open.workerName}.',
          );
        }
        if (m.member.finished) {
          throw SankoException(
            'Završili ste svoju smjenu; narudžbe više ne možete kucati.',
          );
        }
      }
    }
    final table = order.tableId == null
        ? null
        : (await server.tables()).firstWhere((t) => t.id == order.tableId);
    final routed = (await server.workers()).any(
      (w) => w.role == WorkerRole.kuhar,
    );
    final placed = Order(
      id: order.id,
      number: orders.length + 1,
      workerName: worker.name,
      tableName: table?.name,
      note: order.note,
      createdAt: DateTime.now(),
      lines: [
        for (final l in lines)
          OrderLine(
            itemId: l['item_id'] as String,
            name: items[l['item_id']]!.name,
            price: items[l['item_id']]!.price,
            qty: l['qty'] as int,
            variant: l['variant'] as String? ?? '',
            // Kao server: jelo ide u kuhinju kad lokal ima kuhara.
            kitchen: routed && items[l['item_id']]!.kind == ItemKind.jelo,
          ),
      ],
    );
    orders.add(placed);
    // Način rada kasa: kao server, narudžba ne smije spustiti stanje ispod nule.
    final open = kasa.salesFromOrders ? await server.openShift() : null;
    if (open != null) {
      final left = await _left(open);
      final ids = {for (final l in placed.lines) l.itemId};
      final short = [
        for (final id in ids)
          if (left[id] case final l? when l.units < 0)
            '${l.name} (još ${l.portions + placed.lines.where((x) => x.itemId == id).fold(0, (s, x) => s + x.qty)})',
      ];
      if (short.isNotEmpty) {
        orders.remove(placed);
        throw SankoException('Nema dovoljno na stanju: ${short.join(', ')}.');
      }
    }
    return placed;
  }

  @override
  Future<List<Order>> fetchOrders({required bool mine}) async {
    _requireNetwork();
    if (!mine) {
      // Šank: samo ono što ide na šank.
      return [
        for (final o in orders)
          if (!o.isBarDone && !o.isCancelled && o.hasBarLines)
            o.copyWith(
              lines: [
                for (final l in o.lines)
                  if (!l.kitchen) l,
              ],
            ),
      ];
    }
    final name = (await server.workers())
        .firstWhere((w) => w.id == sessionWorkerId)
        .name;
    return [
      for (final o in orders.reversed)
        if (o.workerName == name) o,
    ];
  }

  @override
  Future<Map<String, int>> fetchShiftOrdered(String shiftId) async {
    _requireNetwork();
    // Kao server: smjena koju je gazda obrisao javlja grešku.
    if (!await shiftExists(shiftId)) throw SankoException('Smjena ne postoji.');
    final shift = await server.shiftById(shiftId);
    final totals = <String, int>{};
    for (final o in orders) {
      if (o.isCancelled) continue;
      if (o.createdAt.isBefore(shift.openedAt)) continue;
      if (shift.closedAt != null && o.createdAt.isAfter(shift.closedAt!)) {
        continue;
      }
      for (final l in o.lines) {
        totals[l.itemId] = (totals[l.itemId] ?? 0) + l.qty;
      }
    }
    return totals;
  }

  @override
  Future<void> setOrderDone(String orderId, {required bool done}) async {
    _requireNetwork();
    final i = orders.indexWhere((o) => o.id == orderId);
    final o = orders[i];
    final now = DateTime.now();
    orders[i] = o.copyWith(
      barDoneAt: () => done ? now : null,
      doneAt: () =>
          done && (!o.hasKitchen || o.kitchenDoneAt != null) ? now : null,
    );
  }

  /// Jela koja kuhinja danas nema; telefoni istog lokala dijele isti skup.
  final Set<String> soldOut;

  @override
  Future<List<Order>> fetchKitchenOrders() async {
    _requireNetwork();
    return [
      for (final o in orders)
        if (!o.isKitchenDone && !o.isCancelled && o.hasKitchen)
          o.copyWith(
            lines: [
              for (final l in o.lines)
                if (l.kitchen) l,
            ],
          ),
    ];
  }

  @override
  Future<void> setKitchenDone(String orderId, {required bool done}) async {
    _requireNetwork();
    final i = orders.indexWhere((o) => o.id == orderId);
    final o = orders[i];
    final now = DateTime.now();
    orders[i] = o.copyWith(
      kitchenDoneAt: () => done ? now : null,
      doneAt: () =>
          done && (!o.hasBarLines || o.barDoneAt != null) ? now : null,
    );
  }

  @override
  Future<Set<String>> fetchSoldOut() async {
    _requireNetwork();
    return {...soldOut};
  }

  @override
  Future<void> setSoldOut(String itemId, {required bool soldOut}) async {
    _requireNetwork();
    soldOut ? this.soldOut.add(itemId) : this.soldOut.remove(itemId);
  }

  @override
  Future<Order> cancelOrder(String orderId, String reason) async {
    _requireNetwork();
    final i = orders.indexWhere((o) => o.id == orderId);
    final o = orders[i];
    if (o.isCancelled) return o;
    final me = (await server.workers()).firstWhere(
      (w) => w.id == sessionWorkerId,
    );
    // Kao cancel_order: samo iz otvorene smjene; šef smjene i tuđu i poslije „Gotovo”.
    final open = await server.openShift();
    if (open == null || o.createdAt.isBefore(open.openedAt)) {
      throw SankoException(
        'Smjena te narudžbe je zaključena. Storno sada može uraditi samo gazda '
        'ispravkom obračuna.',
      );
    }
    final chief = open.workerId == me.id;
    if (o.workerName != me.name && !chief) {
      throw SankoException(
        'Stornirati može samo konobar koji je narudžbu kucao ili šef smjene.',
        code: '42501',
      );
    }
    if (o.isDone && !chief) {
      throw SankoException(
        'Narudžba je već poslužena. Stornirati je može samo šef smjene.',
      );
    }
    if (reason.trim().isEmpty) throw SankoException('Upišite razlog storna.');
    orders[i] = o.copyWith(
      cancelledAt: () => DateTime.now(),
      cancelReason: () => reason.trim(),
    );
    return orders[i];
  }

  @override
  Future<Order> claimOrder(String orderId, {required bool claim}) async {
    _requireNetwork();
    final i = orders.indexWhere((o) => o.id == orderId);
    final o = orders[i];
    final me = (await server.workers()).firstWhere(
      (w) => w.id == sessionWorkerId,
    );
    // Kao server: tuđu preuzetu narudžbu nije moguće preuzeti.
    if (claim && o.isClaimed && o.claimedById != me.id) {
      throw SankoException('Narudžbu već sprema ${o.claimedByName}.');
    }
    if (claim) {
      orders[i] = o.copyWith(
        claimedById: () => me.id,
        claimedByName: () => me.name,
      );
    } else if (o.claimedById == me.id) {
      orders[i] = o.copyWith(
        claimedById: () => null,
        claimedByName: () => null,
      );
    }
    return orders[i];
  }
}
