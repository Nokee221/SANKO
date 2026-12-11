import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/admin_data.dart';
import 'package:sanko/data/db.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/domain/obracun.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late Repository repo;
  var now = DateTime(2025, 7, 30, 7);

  setUp(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => createSchema(db),
      ),
    );
    now = DateTime(2025, 7, 30, 7);
    repo = Repository(db, now: () => now);
    await repo.addWorker(name: 'Amra', pin: '1111');
    await repo.addWorker(name: 'Bakir', pin: '2222');
    await repo.addItem(
      name: 'KAFA',
      kind: ItemKind.counter,
      price: 250,
      initialQty: 145000,
      portion: 20,
    );
    await repo.addItem(
      name: 'KOLA',
      kind: ItemKind.stock,
      price: 350,
      initialQty: 77,
    );
    await repo.addItem(
      name: 'ĐUS',
      kind: ItemKind.stock,
      price: 350,
      initialQty: 56,
    );
  });

  tearDown(() => db.close());

  Future<Map<String, String>> itemIds() async => {
    for (final i in await repo.items()) i.name: i.id,
  };

  ObracunLine line(Obracun o, String name) =>
      o.lines.firstWhere((l) => l.name == name);

  test('konobar upisuje prodano; iznos je prodano puta cijena', () async {
    final ids = await itemIds();
    final amra = (await repo.workerByPin('1111'))!;
    final shift = await repo.startShift(amra.id);

    await repo.setSoldQty(shift.id, ids['KOLA']!, 5);
    await repo.setSoldQty(shift.id, ids['KAFA']!, 40);
    var o = await repo.obracunForShift(shift.id);
    expect(line(o, 'KOLA').consumed, 5);
    expect(line(o, 'KOLA').closing, 72);
    expect(line(o, 'KOLA').amount, 5 * 350);
    expect(line(o, 'KAFA').closing, 144200, reason: '40 kafa × 20 g');
    expect(line(o, 'KAFA').amount, 40 * 250);

    // Roba stigla nakon unosa: prodano ostaje 5, raste samo ostatak.
    await repo.setDraftReceiptQty(shift.id, ids['KOLA']!, 24);
    await repo.closeDraftReceipt(shift.id);
    o = await repo.obracunForShift(shift.id);
    expect(line(o, 'KOLA').consumed, 5);
    expect(line(o, 'KOLA').closing, 96);

    // Ne može se prodati više nego što je bilo na šanku.
    await expectLater(
      repo.setSoldQty(shift.id, ids['ĐUS']!, 57),
      throwsA(isA<SankoException>()),
    );
    await repo.setSoldQty(shift.id, ids['ĐUS']!, 56);
    o = await repo.obracunForShift(shift.id);
    expect(o.sank, 5 * 350 + 40 * 250 + 56 * 350);
  });

  test(
    'točeno piće: zaliha u mililitrima, ulaz na flaše, porcija od 0,03 l',
    () async {
      // Rakija: porcija 0,03 l po 2 KM, flaša 0,7 l po 14 KM litar; na šanku 1,5 l.
      await repo.addItem(
        name: 'RAKIJA',
        kind: ItemKind.counter,
        price: 200,
        initialQty: 1500,
        portion: 30,
        cost: 1400,
        unit: ItemUnit.ml,
        pack: 700,
      );
      final rakija = (await repo.items()).firstWhere((i) => i.name == 'RAKIJA');
      expect(rakija.unit, ItemUnit.ml);
      expect(rakija.pack, 700);

      final amra = (await repo.workerByPin('1111'))!;
      final shift = await repo.startShift(amra.id);
      // Stigle dvije flaše: u ulaz idu mililitri.
      await repo.setDraftReceiptQty(shift.id, rakija.id, 2 * 700);
      await repo.closeDraftReceipt(shift.id);
      await repo.setSoldQty(shift.id, rakija.id, 40);

      final o = await repo.obracunForShift(shift.id);
      final l = line(o, 'RAKIJA');
      expect(l.unit, ItemUnit.ml);
      expect(l.pack, 700);
      expect(l.received, 1400);
      expect(l.closing, 1500 + 1400 - 40 * 30, reason: '40 porcija × 30 ml');
      expect(l.consumed, 40);
      expect(l.amount, 40 * 200);
      // 40 × 0,03 l = 1,2 l po 14 KM litar.
      expect(l.purchase, 1680);

      // Ne može se prodati više porcija nego što ima rakije: ostalo 1,7 l = 56 porcija.
      await expectLater(
        repo.setSoldQty(shift.id, rakija.id, 40 + 57),
        throwsA(
          isA<SankoException>().having(
            (e) => e.message,
            'poruka',
            contains('ml'),
          ),
        ),
      );

      // Sljedeća smjena počinje od ostatka u mililitrima.
      for (final i in await repo.items()) {
        if (i.name != 'RAKIJA') await repo.setSoldQty(shift.id, i.id, 0);
      }
      await repo.closeShift(shift.id);
      final bakir = (await repo.workerByPin('2222'))!;
      final next = await repo.startShift(bakir.id);
      final n = line(await repo.obracunForShift(next.id), 'RAKIJA');
      expect(n.opening, 1700);
      expect(n.unit, ItemUnit.ml);
    },
  );

  test(
    'zarada je prodajna minus nabavna; kafa se nabavlja po kilogramu',
    () async {
      final items = {for (final i in await repo.items()) i.name: i};
      Item withCost(Item i, int? cost) => Item(
        id: i.id,
        name: i.name,
        kind: i.kind,
        price: i.price,
        initialQty: i.initialQty,
        portion: i.portion,
        cost: cost,
      );
      // KOLA 1,20 KM komad, KAFA 40 KM kilogram; ĐUS bez nabavne cijene.
      await repo.updateItem(withCost(items['KOLA']!, 120));
      await repo.updateItem(withCost(items['KAFA']!, 4000));
      final amra = (await repo.workerByPin('1111'))!;
      final shift = await repo.startShift(amra.id);
      await repo.setSoldQty(shift.id, items['KOLA']!.id, 5);
      await repo.setSoldQty(shift.id, items['KAFA']!.id, 40);
      await repo.setSoldQty(shift.id, items['ĐUS']!.id, 2);

      var o = await repo.obracunForShift(shift.id);
      expect(line(o, 'KOLA').purchase, 5 * 120);
      expect(line(o, 'KOLA').profit, 5 * 350 - 5 * 120);
      // Porcija 20 g od kafe po 40 KM/kg košta 0,80 KM.
      expect(line(o, 'KAFA').purchase, 40 * 80);
      expect(line(o, 'KAFA').profit, 40 * 250 - 40 * 80);
      expect(line(o, 'ĐUS').profit, isNull);
      expect(o.purchase, 600 + 3200);
      expect(o.profit, (1750 - 600) + (10000 - 3200));
      expect(o.missingCost.map((l) => l.name), ['ĐUS']);

      // Nabavna cijena upisana usred smjene važi i za tu smjenu.
      await repo.updateItem(withCost(items['ĐUS']!, 150));
      o = await repo.obracunForShift(shift.id);
      expect(line(o, 'ĐUS').profit, 2 * 350 - 2 * 150);
      expect(o.missingCost, isEmpty);

      await repo.setSoldQty(shift.id, items['ĐUS']!.id, 2);
      await repo.closeShift(shift.id);

      // Poskupljenje nabave ne mijenja zaključenu smjenu.
      await repo.updateItem(withCost(items['KOLA']!, 200));
      o = await repo.obracunForShift(shift.id);
      expect(line(o, 'KOLA').purchase, 5 * 120);

      final summary = (await repo.shiftSummaries(
        DateTime(2025, 7, 30),
        DateTime(2025, 7, 30),
      )).single;
      expect(summary.purchase, 600 + 3200 + 300);
      expect(summary.profit, o.profit);
      expect(summary.missingCost, 0);
      final stats = await repo.statLines(
        DateTime(2025, 7, 30),
        DateTime(2025, 7, 30),
      );
      expect(stats.firstWhere((l) => l.itemName == 'KAFA').purchase, 40 * 80);
    },
  );

  test(
    'nabavna cijena upisana poslije zaključenja dopuni smjenu koja je nije imala',
    () async {
      final items = {for (final i in await repo.items()) i.name: i};
      Item withCost(Item i, int? cost) => Item(
        id: i.id,
        name: i.name,
        kind: i.kind,
        price: i.price,
        initialQty: i.initialQty,
        portion: i.portion,
        cost: cost,
      );
      await repo.updateItem(withCost(items['KOLA']!, 120));
      final amra = (await repo.workerByPin('1111'))!;
      final shift = await repo.startShift(amra.id);
      await repo.setSoldQty(shift.id, items['KOLA']!.id, 5);
      await repo.setSoldQty(shift.id, items['ĐUS']!.id, 2);
      await repo.setSoldQty(shift.id, items['KAFA']!.id, 0);
      await repo.closeShift(shift.id);
      expect(line(await repo.obracunForShift(shift.id), 'ĐUS').profit, isNull);

      // Gazda tek sada upiše nabavnu za đus i promijeni je za kolu.
      await repo.updateItem(withCost(items['ĐUS']!, 150));
      await repo.updateItem(withCost(items['KOLA']!, 200));
      final o = await repo.obracunForShift(shift.id);
      expect(line(o, 'ĐUS').profit, 2 * 350 - 2 * 150);
      expect(line(o, 'KOLA').purchase, 5 * 120);
      expect(o.missingCost, isEmpty);
    },
  );

  group('gazda dodaje na stanje iz Artikala', () {
    test('artikal bez smjena dobija veće početno stanje', () async {
      final kola = (await repo.items()).firstWhere((i) => i.name == 'KOLA');
      await repo.addStock(kola, 10);
      final after = (await repo.items()).firstWhere((i) => i.name == 'KOLA');
      expect(after.initialQty, 87);
      expect(() => repo.addStock(after, 0), throwsA(isA<SankoException>()));
    });

    test('artikal dodan usred smjene dobija robu i u smjeni u toku', () async {
      final amra = (await repo.workerByPin('1111'))!;
      final open = await repo.startShift(amra.id);
      await repo.addItem(
        name: 'ESPRESSO DO 10',
        kind: ItemKind.counter,
        price: 150,
        portion: 7,
      );
      final espresso = (await repo.items()).firstWhere(
        (i) => i.name == 'ESPRESSO DO 10',
      );
      expect(
        line(await repo.obracunForShift(open.id), 'ESPRESSO DO 10').opening,
        0,
      );

      await repo.addStock(espresso, 1000);
      expect(
        line(await repo.obracunForShift(open.id), 'ESPRESSO DO 10').opening,
        1000,
      );
      final after = (await repo.items()).firstWhere((i) => i.id == espresso.id);
      expect(after.initialQty, 1000);
    });

    test('dodano se sabira sa ostatkom, a prodano ostaje isto', () async {
      final items = {for (final i in await repo.items()) i.name: i};
      final amra = (await repo.workerByPin('1111'))!;
      final first = await repo.startShift(amra.id);
      await repo.setSoldQty(first.id, items['KOLA']!.id, 5);
      await repo.setSoldQty(first.id, items['ĐUS']!.id, 0);
      await repo.setSoldQty(first.id, items['KAFA']!.id, 0);
      await repo.closeShift(first.id);

      // Bakir je već počeo smjenu kad stigne roba.
      now = now.add(const Duration(hours: 8));
      final bakir = (await repo.workerByPin('2222'))!;
      final open = await repo.startShift(bakir.id);
      expect(line(await repo.obracunForShift(open.id), 'KOLA').opening, 72);

      await repo.addStock(items['KOLA']!, 24);
      await repo.addStock(items['KAFA']!, 1000);

      final closed = await repo.obracunForShift(first.id);
      expect(line(closed, 'KOLA').received, 24);
      expect(line(closed, 'KOLA').closing, 96);
      expect(line(closed, 'KOLA').consumed, 5);
      expect(line(closed, 'KAFA').closing, 146000);
      expect(line(closed, 'KAFA').consumed, 0);
      final current = await repo.obracunForShift(open.id);
      expect(line(current, 'KOLA').opening, 96);
      expect(line(current, 'KAFA').opening, 146000);
      final notes = await repo.corrections([first.id]);
      expect(notes.map((c) => c.note).toSet(), {addStockNote});
    });
  });

  test('obračun smjene odgovara primjeru iz knjige šanka', () async {
    final ids = await itemIds();
    final amra = (await repo.workerByPin('1111'))!;
    final shift = await repo.startShift(amra.id);

    await repo.setDraftReceiptQty(shift.id, ids['KOLA']!, 24);
    await repo.setDraftReceiptQty(shift.id, ids['ĐUS']!, -12);
    await repo.closeDraftReceipt(shift.id);
    await repo.addExpense(
      shift.id,
      description: 'Konzum, mlijeko',
      amount: 300,
    );
    await repo.addExpense(shift.id, description: 'Kafa na Bakira', amount: 250);

    await repo.setClosingQty(shift.id, ids['KAFA']!, 136920);
    await repo.setClosingQty(shift.id, ids['KOLA']!, 88);
    await repo.setClosingQty(shift.id, ids['ĐUS']!, 35);
    await repo.closeShift(shift.id);

    final o = await repo.obracunForShift(shift.id);
    expect(line(o, 'KAFA').consumed, 404);
    expect(line(o, 'KAFA').amount, 101000);
    expect(line(o, 'KOLA').total, 101);
    expect(line(o, 'KOLA').consumed, 13);
    expect(line(o, 'KOLA').amount, 4550);
    expect(line(o, 'ĐUS').total, 44);
    expect(line(o, 'ĐUS').consumed, 9);
    expect(o.sank, 101000 + 4550 + 3150);
    expect(o.expenses, 550);
    expect(o.total, o.sank - 550);
  });

  test(
    'druga smjena preuzima stanje prve, a dnevni obračun ih spaja',
    () async {
      final ids = await itemIds();
      final amra = (await repo.workerByPin('1111'))!;
      final bakir = (await repo.workerByPin('2222'))!;

      final first = await repo.startShift(amra.id);
      await repo.setClosingQty(first.id, ids['KAFA']!, 141000);
      await repo.setClosingQty(first.id, ids['KOLA']!, 70);
      await repo.setClosingQty(first.id, ids['ĐUS']!, 50);
      await repo.closeShift(first.id);

      now = DateTime(2025, 7, 30, 15);
      final second = await repo.startShift(bakir.id);
      expect(second.seq, 2);
      await repo.setDraftReceiptQty(second.id, ids['KOLA']!, 24);
      await repo.closeDraftReceipt(second.id);
      await repo.setClosingQty(second.id, ids['KAFA']!, 136920);
      await repo.setClosingQty(second.id, ids['KOLA']!, 82);
      await repo.setClosingQty(second.id, ids['ĐUS']!, 47);
      await repo.closeShift(second.id);

      final o2 = await repo.obracunForShift(second.id);
      expect(line(o2, 'KOLA').opening, 70);
      expect(line(o2, 'KAFA').opening, 141000);

      final day = await repo.obracunForDay(DateTime(2025, 7, 30));
      expect(line(day, 'KAFA').opening, 145000);
      expect(line(day, 'KAFA').closing, 136920);
      expect(line(day, 'KAFA').consumed, 404);
      expect(line(day, 'KOLA').received, 24);
      expect(line(day, 'KOLA').consumed, 7 + 12);
      expect(line(day, 'ĐUS').consumed, 6 + 3);
      expect(day.sank, 404 * 250 + 19 * 350 + 9 * 350);
      expect(
        (await repo.shiftsOn(DateTime(2025, 7, 30))).map((s) => s.workerName),
        ['Amra', 'Bakir'],
      );
    },
  );

  test(
    'smjena se ne može zaključiti bez svih stanja ni sa nezaključenim ulazom',
    () async {
      final ids = await itemIds();
      final shift = await repo.startShift((await repo.workerByPin('1111'))!.id);
      await repo.setClosingQty(shift.id, ids['KAFA']!, 144740);
      await repo.setClosingQty(shift.id, ids['KOLA']!, 70);
      await expectLater(
        repo.closeShift(shift.id),
        throwsA(isA<SankoException>()),
      );

      await repo.setClosingQty(shift.id, ids['ĐUS']!, 50);
      await repo.setDraftReceiptQty(shift.id, ids['KOLA']!, 24);
      await expectLater(
        repo.closeShift(shift.id),
        throwsA(isA<SankoException>()),
      );

      // Nezaključen ulaz ne ulazi u obračun.
      expect(line(await repo.obracunForShift(shift.id), 'KOLA').received, 0);

      await repo.setDraftReceiptQty(shift.id, ids['KOLA']!, null);
      await repo.closeShift(shift.id);
      expect((await repo.shiftById(shift.id)).isClosed, isTrue);
    },
  );

  test('zaključena smjena se ne može mijenjati', () async {
    final ids = await itemIds();
    final shift = await repo.startShift((await repo.workerByPin('1111'))!.id);
    for (final e in {'KAFA': 144740, 'KOLA': 70, 'ĐUS': 50}.entries) {
      await repo.setClosingQty(shift.id, ids[e.key]!, e.value);
    }
    await repo.closeShift(shift.id);

    await expectLater(
      repo.setClosingQty(shift.id, ids['KOLA']!, 77),
      throwsA(isA<SankoException>()),
    );
    await expectLater(
      repo.setDraftReceiptQty(shift.id, ids['KOLA']!, 5),
      throwsA(isA<SankoException>()),
    );
    await expectLater(
      repo.addExpense(shift.id, description: 'x', amount: 100),
      throwsA(isA<SankoException>()),
    );
  });

  test('samo jedna smjena može biti otvorena', () async {
    await repo.startShift((await repo.workerByPin('1111'))!.id);
    await expectLater(
      repo.startShift((await repo.workerByPin('2222'))!.id),
      throwsA(
        isA<SankoException>().having(
          (e) => e.message,
          'message',
          contains('Amra'),
        ),
      ),
    );
  });

  test(
    'kafa se ne može prodati preko zalihe, a višak na zalihi se označava',
    () async {
      final ids = await itemIds();
      final shift = await repo.startShift((await repo.workerByPin('1111'))!.id);
      // 145.000 g je dovoljno za 7.250 kafa od 20 g.
      await expectLater(
        repo.setSoldQty(shift.id, ids['KAFA']!, 7251),
        throwsA(isA<SankoException>()),
      );
      await repo.setSoldQty(shift.id, ids['KAFA']!, 7250);
      await repo.setClosingQty(shift.id, ids['KOLA']!, 80);
      expect(
        line(await repo.obracunForShift(shift.id), 'KOLA').hasAnomaly,
        isTrue,
      );
    },
  );

  test('gazda daje novi PIN radniku koji je zaboravio svoj', () async {
    final amra = (await repo.workerByPin('1111'))!;
    await expectLater(
      repo.setWorkerPin(amra.id, '2222'),
      throwsA(isA<SankoException>()),
      reason: 'PIN drugog radnika',
    );
    await repo.setWorkerPin(amra.id, '5678');
    expect(await repo.workerByPin('1111'), isNull);
    expect((await repo.workerByPin('5678'))!.id, amra.id);
  });

  test('PIN je jedinstven i oslobađa se brisanjem radnika', () async {
    await expectLater(
      repo.addWorker(name: 'Ceca', pin: '1111'),
      throwsA(isA<SankoException>()),
    );
    await expectLater(
      repo.addWorker(name: 'Ceca', pin: '12a4'),
      throwsA(isA<SankoException>()),
    );
    await repo.removeWorker((await repo.workerByPin('1111'))!.id);
    expect(await repo.workerByPin('1111'), isNull);
    await repo.addWorker(name: 'Ceca', pin: '1111');
    expect((await repo.workers()).map((w) => w.name), ['Bakir', 'Ceca']);
  });

  test(
    'artikal dodan usred smjene ulazi u nju, obrisan ostaje u njoj',
    () async {
      final ids = await itemIds();
      final shift = await repo.startShift((await repo.workerByPin('1111'))!.id);
      await repo.addItem(
        name: 'FANTA',
        kind: ItemKind.stock,
        price: 350,
        initialQty: 42,
      );
      await repo.removeItem(ids['ĐUS']!);

      final o = await repo.obracunForShift(shift.id);
      expect(o.lines.map((l) => l.name), ['KAFA', 'KOLA', 'ĐUS', 'FANTA']);
      expect(line(o, 'FANTA').opening, 42);
      expect((await repo.items()).map((i) => i.name), [
        'KAFA',
        'KOLA',
        'FANTA',
      ]);
    },
  );

  test(
    'predaja: manjak se računa, gazda ga ispravlja i ispravka se zapisuje',
    () async {
      final ids = await itemIds();
      final amra = (await repo.workerByPin('1111'))!;
      final shift = await repo.startShift(amra.id);
      await repo.addExpense(shift.id, description: 'Mlijeko', amount: 300);
      await repo.setClosingQty(shift.id, ids['KAFA']!, 143000);
      await repo.setClosingQty(shift.id, ids['KOLA']!, 67);
      await repo.setClosingQty(shift.id, ids['ĐUS']!, 56);
      await expectLater(
        repo.closeShift(
          shift.id,
          handover: const Handover(kitchen: -1, cash: 0, card: 0),
        ),
        throwsA(isA<SankoException>()),
      );
      // 100 kafa i 10 kola = 285,00; kuhinja 40,00; rashod 3,00.
      await repo.closeShift(
        shift.id,
        handover: const Handover(kitchen: 4000, cash: 25000, card: 6200),
      );

      var o = await repo.obracunForShift(shift.id);
      expect(o.sank, 28500);
      expect(o.total, 28500 + 4000 - 300);
      expect(o.handedOver, 31200);
      expect(o.difference, -1000);

      await repo.setHandover(
        shift.id,
        const Handover(kitchen: 4000, cash: 26000, card: 6200),
        note: 'Donio ostatak',
      );
      o = await repo.obracunForShift(shift.id);
      expect(o.difference, 0);
      final corrections = await repo.corrections([shift.id]);
      expect(corrections.single.field, CorrectionField.cash);
      expect(corrections.single.oldValue, 25000);
      expect(corrections.single.newValue, 26000);

      final summary = (await repo.shiftSummaries(
        DateTime(2025, 7, 1),
        DateTime(2025, 7, 31),
      )).single;
      expect(summary.revenue, 28500 + 4000);
      expect(summary.difference, 0);
      expect(summary.workerName, 'Amra');
    },
  );

  test(
    'smjena bez predaje nema razliku, a dan sabira samo smjene s predajom',
    () async {
      final ids = await itemIds();
      final amra = (await repo.workerByPin('1111'))!;
      final bakir = (await repo.workerByPin('2222'))!;
      final first = await repo.startShift(amra.id);
      await repo.setClosingQty(first.id, ids['KAFA']!, 143000);
      await repo.setClosingQty(first.id, ids['KOLA']!, 77);
      await repo.setClosingQty(first.id, ids['ĐUS']!, 56);
      await repo.closeShift(first.id);
      expect((await repo.obracunForShift(first.id)).difference, isNull);

      now = DateTime(2025, 7, 30, 15);
      final second = await repo.startShift(bakir.id);
      await repo.setClosingQty(second.id, ids['KAFA']!, 141000);
      await repo.setClosingQty(second.id, ids['KOLA']!, 77);
      await repo.setClosingQty(second.id, ids['ĐUS']!, 56);
      await repo.closeShift(
        second.id,
        handover: const Handover(kitchen: 0, cash: 24000, card: 0),
      );

      final day = await repo.obracunForDay(DateTime(2025, 7, 30));
      expect(day.sank, 50000);
      expect(day.handedOver, 24000);
      // Bakir je predao 10 KM manje od svojih 250 KM; Amrina smjena nema predaju.
      expect(day.difference, -1000);
    },
  );
}
