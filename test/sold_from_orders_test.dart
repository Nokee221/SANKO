import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/domain/obracun.dart';
import 'package:sanko/sync/waiter_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';

/// Prodano iz narudžbi: svaka narudžba od početka smjene skida sa stanja, artikal bez
/// narudžbi ostaje na istom stanju, a konobar na kraju samo pregleda.
void main() {
  late Database serverDb;
  late Database phoneDb;
  late Repository server;
  late Repository phone;
  late FakeBackend backend;
  late WaiterSync sync;
  late List<Order> orders;
  late Shift shift;
  late Map<String, String> ids;

  setUp(() async {
    serverDb = await openTestDb();
    server = Repository(serverDb);
    await server.addWorker(name: 'Amra', pin: '1111');
    await server.addWorker(name: 'Bakir', pin: '2222');
    await server.seedDemoItems();
    ids = {for (final i in await server.items()) i.name: i.id};
    orders = [];
    phoneDb = await openTestDb();
    phone = Repository(phoneDb);
    backend = FakeBackend(server, serverDb, orders: orders);
    sync = WaiterSync(phone, backend, autoSync: false);
    await sync.init();
    await sync.setVenueCode(testVenueCode);
    // Lokal radi u načinu kasa; telefon to sazna od servera.
    backend.kasa.salesFromOrders = true;
    final amra = await sync.login('1111');
    await sync.venueShift(amra);
    shift = await sync.startShift(amra);
  });

  tearDown(() async {
    await phoneDb.close();
    await serverDb.close();
  });

  Future<void> order(Map<String, int> items, {FakeBackend? from}) =>
      (from ?? backend).placeOrder(
        NewOrder(
          id: 'n${orders.length}',
          quantities: {for (final e in items.entries) ids[e.key]!: e.value},
        ),
      );

  Future<ObracunLine> line(String name) async => (await phone.obracunForShift(
    shift.id,
  )).lines.firstWhere((l) => l.name == name);

  test(
    'narudžbe sa svih telefona skidaju sa stanja, ostalo ostaje isto',
    () async {
      final kola = await line('KOLA');
      final kafa = await line('KAFA');
      await order({'KOLA': 3, 'KAFA': 4});
      await order({'KOLA': 2});
      // Drugi konobar sa svog telefona.
      final bakir = FakeBackend(server, serverDb, orders: orders);
      await bakir.login(testVenueCode, '2222');
      await order({'KOLA': 1}, from: bakir);

      expect(await sync.loadOrdered(shift.id), isNull);

      final o = await phone.obracunForShift(shift.id);
      expect(
        o.lines.where((l) => l.closing == null),
        isEmpty,
        reason: 'konobar ne mora ništa brojati',
      );
      expect((await line('KOLA')).consumed, 6);
      expect((await line('KOLA')).closing, kola.opening - 6);
      expect((await line('KAFA')).consumed, 4);
      expect((await line('KAFA')).closing, kafa.opening - 4 * kafa.portion);
      final ostali = o.lines.where((l) => l.name != 'KOLA' && l.name != 'KAFA');
      for (final l in ostali) {
        expect(l.consumed, 0, reason: l.name);
        expect(l.closing, l.opening, reason: l.name);
      }
      await phone.closeShift(shift.id);
    },
  );

  test(
    'ispravka konobara ostaje, brisanje vraća prodano iz narudžbi',
    () async {
      await order({'KOLA': 5});
      await sync.loadOrdered(shift.id);
      await phone.setSoldQty(shift.id, ids['KOLA']!, 8);
      await order({'KOLA': 2});
      await sync.loadOrdered(shift.id);
      expect((await line('KOLA')).consumed, 8);
      expect((await phone.orderedForShift(shift.id))[ids['KOLA']], (
        ordered: 7,
        manual: true,
      ));

      await phone.setSoldQty(shift.id, ids['KOLA']!, null);
      expect((await line('KOLA')).consumed, 7);
    },
  );

  test(
    'narudžba sa ovog telefona odmah skida sa stanja, bez otvaranja STANJA',
    () async {
      final amra = await sync.login('1111');
      await sync.placeOrder(
        amra,
        NewOrder(id: 'odmah', quantities: {ids['KOLA']!: 3}),
      );
      // Osvježavanje ide u pozadini; narudžba ga ne čeka.
      for (var i = 0; i < 50 && (await line('KOLA')).consumed != 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect((await line('KOLA')).consumed, 3);
      expect((await line('SPRITE')).consumed, 0);
    },
  );

  test('smjena koju je gazda obrisao nestaje sa telefona', () async {
    await order({'KOLA': 2});
    await serverDb.delete(
      'shift_lines',
      where: 'shift_id = ?',
      whereArgs: [shift.id],
    );
    await serverDb.delete('shifts', where: 'id = ?', whereArgs: [shift.id]);

    expect(await sync.loadOrdered(shift.id), contains('obrisao'));
    expect(await phone.openShift(), isNull);
    expect(sync.notice, contains('Započnite novu smjenu'));

    // Nova smjena odmah broji narudžbe.
    final amra = await sync.login('1111');
    final fresh = await sync.startShift(amra);
    await order({'KOLA': 3});
    await sync.loadOrdered(fresh.id);
    final kola = (await phone.obracunForShift(
      fresh.id,
    )).lines.firstWhere((l) => l.name == 'KOLA');
    expect(kola.consumed, 3);
  });

  test('naručeno više nego na stanju ostaje za konobara', () async {
    final dus = await line('ĐUS');
    // Na mreži server ne pušta takvu narudžbu; bez mreže prođe (kao drugi telefon
    // koji ju je poslao kad se vratio internet).
    backend.kasa.salesFromOrders = false;
    await order({'ĐUS': dus.opening + 1});
    backend.kasa.salesFromOrders = true;
    await sync.loadOrdered(shift.id);
    expect((await line('ĐUS')).closing, isNull);

    // Stigla je roba: prodano iz narudžbi se sada uklapa.
    await phone.setDraftReceiptQty(shift.id, ids['ĐUS']!, 24);
    await phone.closeDraftReceipt(shift.id);
    expect((await line('ĐUS')).consumed, dus.opening + 1);
    expect((await line('ĐUS')).closing, 23);
  });

  test('bez interneta ostaje prodano sa zadnjeg učitavanja', () async {
    await order({'KOLA': 2});
    await sync.loadOrdered(shift.id);
    await order({'KOLA': 3});
    backend.offline = true;
    expect(await sync.loadOrdered(shift.id), contains('Nema interneta'));
    expect((await line('KOLA')).consumed, 2);
  });

  test('narudžbe prije početka smjene se ne broje', () async {
    await order({'KOLA': 4});
    await sync.loadOrdered(shift.id);
    await phone.closeShift(shift.id);
    await sync.pushNow();
    final next = await sync.startShift((await phone.workerByPin('1111'))!);
    expect(next.id, isNot(shift.id));
    shift = next;
    await sync.loadOrdered(shift.id);
    expect((await line('KOLA')).consumed, 0);
  });

  test(
    'cijeli tok stanja: komad, grami i mililitri, dva telefona, ulaz, storno '
    'i prenos u sljedeću smjenu',
    () async {
      // Točeno piće dodaje gazda prije sljedeće smjene: 7 l, porcija 0,03 l.
      await sync.loadOrdered(shift.id);
      await phone.closeShift(shift.id);
      await sync.pushNow();
      await server.addItem(
        name: 'RAKIJA',
        kind: ItemKind.counter,
        price: 300,
        initialQty: 7000,
        portion: 30,
        unit: ItemUnit.ml,
      );
      ids = {for (final i in await server.items()) i.name: i.id};
      final amra = (await phone.workerByPin('1111'))!;
      await sync.refresh();
      shift = await sync.startShift(amra);

      final kola0 = await line('KOLA');
      final kafa0 = await line('KAFA');
      final rakija0 = await line('RAKIJA');
      expect(rakija0.opening, 7000);

      // Narudžbe sa dva telefona.
      await order({'KOLA': 3, 'KAFA': 2, 'RAKIJA': 4});
      final bakir = FakeBackend(server, serverDb, orders: orders);
      await bakir.login(testVenueCode, '2222');
      await order({'KOLA': 2, 'RAKIJA': 1}, from: bakir);
      // Pogrešno ukucano pa stornirano: ne skida sa stanja.
      await order({'KOLA': 10});
      orders[2] = orders[2].copyWith(
        cancelledAt: () => DateTime.now(),
        cancelReason: () => 'Pogrešno ukucano',
      );
      // Stigla roba: 12 KOLA.
      await phone.setDraftReceiptQty(shift.id, ids['KOLA']!, 12);
      await phone.closeDraftReceipt(shift.id);

      expect(await sync.loadOrdered(shift.id), isNull);
      final kola = await line('KOLA');
      final kafa = await line('KAFA');
      final rakija = await line('RAKIJA');
      expect(kola.consumed, 5, reason: 'storno se ne broji');
      expect(kola.closing, kola0.opening + 12 - 5);
      expect(kola.amount, 5 * kola.price);
      expect(kafa.consumed, 2);
      expect(kafa.closing, kafa0.opening - 2 * kafa0.portion);
      expect(rakija.consumed, 5);
      expect(rakija.closing, 7000 - 5 * 30);
      expect(rakija.amount, 5 * 300);

      // Zaključena smjena prenosi ostatak u sljedeću.
      await phone.closeShift(shift.id);
      await sync.pushNow();
      final closed = shift;
      shift = await sync.startShift(await sync.login('2222'));
      expect(shift.id, isNot(closed.id));
      expect((await line('KOLA')).opening, kola.closing);
      expect((await line('KAFA')).opening, kafa.closing);
      expect((await line('RAKIJA')).opening, rakija.closing);
      // Nova smjena ne broji narudžbe stare.
      await sync.loadOrdered(shift.id);
      expect((await line('KOLA')).consumed, 0);
    },
  );

  group('način rada obračun', () {
    setUp(() async {
      // Gazda (prodavac) je lokal prebacio na obračun; telefon to sazna od servera.
      backend.kasa.salesFromOrders = false;
      await sync.venueShift((await phone.workerByPin('1111'))!);
    });

    test('narudžbe ne skidaju sa stanja; konobar broji na kraju', () async {
      await order({'KOLA': 3, 'KAFA': 4});
      expect(await sync.loadOrdered(shift.id), isNull);
      expect((await line('KOLA')).closing, isNull);
      expect((await line('KAFA')).consumed, isNull);
      expect(await phone.orderedForShift(shift.id), isEmpty);
      expect(
        await sync.portionsLeft(),
        isEmpty,
        reason: 'ništa se ne provjerava',
      );
      // Server ne provjerava stanje: i više nego što ima prolazi.
      await order({'ĐUS': 999});
      expect(orders, hasLength(2));
    });

    test('telefon pamti način rada i bez interneta', () async {
      final again = WaiterSync(phone, backend, autoSync: false);
      await again.init();
      expect(await again.salesFromOrders(), isFalse);
      backend.kasa.salesFromOrders = true;
      await again.venueShift((await phone.workerByPin('1111'))!);
      backend.offline = true;
      final third = WaiterSync(phone, backend, autoSync: false);
      await third.init();
      expect(await third.salesFromOrders(), isTrue);
    });
  });
}
