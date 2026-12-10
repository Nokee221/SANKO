// Kuhinja (grana kuhinja): jela sa normativom, namirnice koje se ne broje, kartica
// „Kuhinja” na telefonu i iznos kuhinje iz kucanih jela.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/app.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/sync/waiter_sync.dart';
import 'package:sanko/data/kasa.dart';
import 'package:sanko/ui/admin/items_page.dart';
import 'package:sanko/ui/admin/obracun_page.dart';
import 'package:sanko/ui/admin/stanje_page.dart';
import 'package:sanko/ui/admin/scope.dart';
import 'package:sanko/ui/format.dart';
import 'package:sanko/waiter_app.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';
import 'support/shots.dart';

/// Meso u gramima, lepinje na komad i ćevapi (250 g mesa + 1 lepinja) po 12 KM.
Future<Map<String, String>> addKitchen(Repository repo) async {
  await repo.addItem(
    name: 'MESO',
    kind: ItemKind.namirnica,
    price: 0,
    initialQty: 5000,
    cost: 1800,
    unit: ItemUnit.g,
  );
  await repo.addItem(
    name: 'LEPINJA',
    kind: ItemKind.namirnica,
    price: 0,
    initialQty: 40,
    cost: 50,
    unit: ItemUnit.kom,
  );
  await repo.addItem(
    id: 'cevapi',
    name: 'ĆEVAPI 10',
    kind: ItemKind.jelo,
    price: 1200,
  );
  final ids = {for (final i in await repo.items()) i.name: i.id};
  await repo.setRecipe('cevapi', [
    RecipeLine(ingredientId: ids['MESO']!, qty: 250),
    RecipeLine(ingredientId: ids['LEPINJA']!, qty: 1),
  ]);
  return ids;
}

void main() {
  setUpAll(() async {
    if (shotsEnabled) await loadShotFonts();
  });

  test(
    'jelo nema stavku smjene, a namirnice se ne broje na kraju smjene',
    () async {
      final db = await openTestDb(isolate: false);
      addTearDown(db.close);
      final repo = Repository(db);
      await repo.addWorker(name: 'Amra', pin: '1111');
      await repo.addItem(
        name: 'KOLA',
        kind: ItemKind.stock,
        price: 350,
        initialQty: 10,
      );
      final ids = await addKitchen(repo);

      expect(
        (await repo.recipe('cevapi')).map((l) => (l.ingredientId, l.qty)),
        [(ids['MESO'], 250), (ids['LEPINJA'], 1)],
      );
      await expectLater(
        repo.setRecipe('cevapi', [
          RecipeLine(ingredientId: ids['MESO']!, qty: 0),
        ]),
        throwsA(isA<Exception>()),
      );

      final amra = (await repo.workerByPin('1111'))!;
      final shift = await repo.startShift(amra.id);
      // Obračun i STANJE: samo piće; jelo nema stanje, a namirnice se ne broje.
      final obracun = await repo.obracunForShift(shift.id);
      expect(obracun.lines.map((l) => l.name), ['KOLA']);
      // ULAZ prima i namirnice.
      final ulaz = await repo.obracunForShift(shift.id, ingredients: true);
      expect(ulaz.lines.map((l) => l.name), containsAll(['MESO', 'LEPINJA']));
      expect(ulaz.lines.map((l) => l.name), isNot(contains('ĆEVAPI 10')));

      await repo.setClosingQty(shift.id, ids['KOLA']!, 8);
      await repo.closeShift(shift.id);
      expect((await repo.shiftById(shift.id)).closedAt, isNotNull);
    },
  );

  testWidgets('gazda dodaje namirnicu i jelo sa normativom', (tester) async {
    late Database db;
    late Repository repo;
    await tester.runAsync(() async {
      db = await openTestDb(isolate: false);
      repo = Repository(db);
      await repo.addItem(name: 'KOLA', kind: ItemKind.stock, price: 350);
      await repo.addItem(
        name: 'MESO',
        kind: ItemKind.namirnica,
        price: 0,
        cost: 1800,
      );
    });
    addTearDown(() => tester.runAsync(db.close));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminScope(
        data: repo,
        child: const SankoMaterialApp(home: Scaffold(body: ItemsPage())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Šank'), findsOneWidget);
    expect(find.text('Namirnice'), findsOneWidget);

    // Namirnica na komad.
    await tester.tap(find.text('Novi artikal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Naziv'), 'LEPINJA');
    await tester.tap(find.text('Namirnica'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Komadi').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Početno stanje (komada)'),
      '40',
    );
    await tester.tap(find.text('Sačuvaj'));
    await tester.pumpAndSettle();

    // Jelo sa normativom: 250 g mesa i jedna lepinja.
    await tester.tap(find.text('Novi artikal'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Naziv'),
      'ĆEVAPI 10',
    );
    await tester.tap(find.text('Jelo'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Prodajna cijena'),
      '12',
    );
    for (final (i, name, qty) in [(0, 'MESO', '250'), (1, 'LEPINJA', '1')]) {
      await tester.tap(find.text('Dodaj namirnicu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('namirnica-$i')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(ValueKey('kolicina-$i')), qty);
      await tester.pumpAndSettle();
    }
    // 250 g po 18 KM/kg = 4,50 KM, lepinja 0 KM (bez cijene).
    expect(
      find.textContaining('Namirnice koštaju ${fmtKm(450)}'),
      findsOneWidget,
    );
    await shot('kuhinja_jelo_normativ');
    await tester.tap(find.text('Sačuvaj'));
    await tester.pumpAndSettle();

    expect(find.text('Jela'), findsOneWidget);
    expect(find.text('Jelo · ${fmtKm(1200)}'), findsOneWidget);
    final items = (await tester.runAsync(repo.items))!;
    final dish = items.singleWhere((i) => i.kind == ItemKind.jelo);
    final lepinja = items.singleWhere((i) => i.name == 'LEPINJA');
    expect(lepinja.unit, ItemUnit.kom);
    expect(lepinja.initialQty, 40);
    final recipe = (await tester.runAsync(() => repo.recipe(dish.id)))!;
    expect(recipe.map((l) => l.qty), [250, 1]);
  });

  testWidgets(
    'konobar kuca jelo na kartici Kuhinja, a predaja sama računa kuhinju',
    (tester) async {
      late Database serverDb;
      late Database phoneDb;
      late Repository server;
      late Repository phone;
      late WaiterSync sync;
      final orders = <Order>[];
      await tester.runAsync(() async {
        serverDb = await openTestDb(isolate: false);
        server = Repository(serverDb);
        await server.addWorker(name: 'Amra', pin: '1111');
        await server.seedDemoItems();
        await addKitchen(server);
        phoneDb = await openTestDb(isolate: false);
        phone = Repository(phoneDb);
        final backend = FakeBackend(server, serverDb, orders: orders);
        sync = WaiterSync(phone, backend, autoSync: false);
        await sync.init();
        await sync.setVenueCode(testVenueCode);
      });
      addTearDown(
        () => tester.runAsync(() async {
          await phoneDb.close();
          await serverDb.close();
        }),
      );
      addTearDown(tester.view.reset);
      phoneScreen(tester);

      Future<void> tap(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pumpAndSettle();
        }
      }

      await tester.pumpWidget(WaiterApp(repo: phone, sync: sync));
      await tester.pumpAndSettle();
      for (final d in '1111'.split('')) {
        await tap(d);
      }
      await settle();
      await tap('Započni smjenu');
      await settle();
      await tap('Nova narudžba');
      await settle();

      // Pića su prva; jela su na kartici Kuhinja, a namirnice se ne nude.
      expect(find.text('KOLA'), findsOneWidget);
      expect(find.text('ĆEVAPI 10'), findsNothing);
      await tap('Kuhinja');
      expect(find.text('KOLA'), findsNothing);
      expect(find.text('MESO'), findsNothing);
      await tap('ĆEVAPI 10');
      await tap('ĆEVAPI 10');
      expect(find.text('Kuhinja (2)'), findsOneWidget);
      await shot('kuhinja_narudzba');
      await tap('Naruči · 2 kom · ${fmtKm(2400)}');
      await settle();
      expect(orders.single.lines.single.qty, 2);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await settle();
      // Početni ekran odmah zna za novu narudžbu, bez čekanja na provjeru.
      expect(find.text('1 narudžba'), findsOneWidget);
      expect(find.text(fmtKm(2400)), findsOneWidget);

      // Kraj smjene: piće je prebrojano, a kuhinja se ne upisuje.
      await tester.runAsync(() async {
        final shift = (await phone.openShift())!;
        for (final l in (await phone.obracunForShift(shift.id)).lines) {
          await phone.setClosingQty(shift.id, l.itemId, l.total);
        }
      });
      await tap('Obračun');
      await tap('Stanje');
      await settle();
      await tap('Dalje: predaja');
      await settle();
      expect(find.text('Kuhinja (kucana jela)'), findsOneWidget);
      expect(find.text(fmtKm(2400)), findsWidgets);
      expect(find.widgetWithText(TextField, 'Kuhinja'), findsNothing);
      // Konobar vidi i koja je jela prodao.
      expect(find.text('2× ĆEVAPI 10'), findsOneWidget);
      await shot('kuhinja_predaja');
    },
  );

  testWidgets('Stanje: šank i namirnice odvojeno, jela nema', (tester) async {
    late Database db;
    late Repository repo;
    await tester.runAsync(() async {
      if (shotsEnabled) await loadShotFonts();
      db = await openTestDb(isolate: false);
      repo = Repository(db);
      await repo.addItem(
        name: 'KOLA',
        kind: ItemKind.stock,
        price: 350,
        initialQty: 10,
        cost: 150,
      );
      await addKitchen(repo);
    });
    addTearDown(() => tester.runAsync(db.close));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminScope(
        data: repo,
        child: const SankoMaterialApp(home: Scaffold(body: StanjePage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ĆEVAPI 10'), findsNothing);
    expect(find.text('Šank'), findsOneWidget);
    expect(find.text('Kuhinja · namirnice'), findsOneWidget);
    // 5 kg mesa po 18 KM/kg + 40 lepinja po 0,50 KM.
    expect(find.text('Roba u kuhinji: ${fmtKm(9000 + 2000)}'), findsOneWidget);
    expect(find.text('Vrijednost robe'), findsOneWidget);
    // Zbir na vrhu je samo za piće šanka: 10 kola.
    expect(find.text(fmtKm(3500)), findsWidgets);
    await shot('kuhinja_stanje');
  });

  testWidgets('Obračun: prodana jela i razlika samo za šank', (tester) async {
    late Database db;
    late _Kitchen repo;
    late Shift shift;
    await tester.runAsync(() async {
      if (shotsEnabled) await loadShotFonts();
      db = await openTestDb(isolate: false);
      repo = _Kitchen(db);
      await repo.addWorker(name: 'Kenan', pin: '1111');
      await repo.addItem(
        name: 'COCA COLA',
        kind: ItemKind.stock,
        price: 300,
        initialQty: 10,
        cost: 120,
      );
      final ids = await addKitchen(repo);
      final kenan = (await repo.workerByPin('1111'))!;
      shift = await repo.startShift(kenan.id);
      await repo.setClosingQty(shift.id, ids['COCA COLA']!, 8);
      await repo.closeShift(shift.id);
      const pizza = KitchenSale(
        itemId: 'cevapi',
        name: 'ĆEVAPI 10',
        qty: 3,
        amount: 3600,
      );
      repo.sales = {
        shift.id: [pizza],
      };
      // Kucano: 3 porcije ćevapa i 3 kole, a po brojanju fale samo 2 kole.
      repo.byShift = {
        shift.id: [
          ShiftWorker(
            workerId: kenan.id,
            name: 'Kenan',
            chief: true,
            sold: 3600 + 900,
            orders: 2,
            items: [
              const WorkerItem(
                itemId: 'cevapi',
                name: 'ĆEVAPI 10',
                qty: 3,
                amount: 3600,
              ),
              WorkerItem(
                itemId: ids['COCA COLA']!,
                name: 'COCA COLA',
                qty: 3,
                amount: 900,
              ),
            ],
          ),
        ],
      };
    });
    addTearDown(() => tester.runAsync(db.close));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminScope(
        data: repo,
        child: const SankoMaterialApp(home: Scaffold(body: ObracunPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kuhinja · prodana jela'), findsOneWidget);
    expect(
      find.text('Šank ${fmtKm(900)} · kuhinja ${fmtKm(3600)}'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Razlika na šanku ${fmtKm(300)}: konobari su kucali pića za ${fmtKm(900)}, '
        'a po brojanju stanja prodano je za ${fmtKm(600)}. '
        'Provjerite brojanje i ulaz robe.',
      ),
      findsOneWidget,
    );
    await shot('kuhinja_obracun');
  });

  testWidgets('forma: lokal sa kuhinjom prvo bira Piće, Jelo ili Namirnicu', (
    tester,
  ) async {
    late Database db;
    late Repository repo;
    await tester.runAsync(() async {
      if (shotsEnabled) await loadShotFonts();
      db = await openTestDb(isolate: false);
      repo = Repository(db);
    });
    addTearDown(() => tester.runAsync(db.close));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminScope(
        data: repo,
        child: const SankoMaterialApp(home: Scaffold(body: ItemsPage())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novi artikal'));
    await tester.pumpAndSettle();
    // Piće je zadano: vidi se kako se vodi, cijena i zaliha.
    expect(find.text('Piće'), findsOneWidget);
    expect(find.text('KAKO SE VODI'), findsOneWidget);
    expect(find.text('ZALIHA'), findsOneWidget);
    await shot('kuhinja_forma_pice');
    await tester.tap(find.text('Namirnica'));
    await tester.pumpAndSettle();
    expect(find.text('KAKO SE VODI'), findsNothing);
    expect(find.text('VODI SE U'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Naziv namirnice'), findsOneWidget);
    await tester.tap(find.text('Jelo'));
    await tester.pumpAndSettle();
    expect(find.text('NORMATIV: ŠTA IDE U JEDNU PORCIJU'), findsOneWidget);
    await shot('kuhinja_forma_jelo');
  });
}

/// Lokalna baza nema narudžbi; prodana jela i konobare daje test, kao server.
class _Kitchen extends Repository {
  _Kitchen(super.db);

  Map<String, List<KitchenSale>> sales = {};
  Map<String, List<ShiftWorker>> byShift = {};

  @override
  Future<Map<String, List<KitchenSale>>> kitchenSales(
    List<Shift> shifts,
  ) async => sales;

  @override
  Future<Map<String, List<ShiftWorker>>> shiftWorkers(
    List<String> shiftIds,
  ) async => byShift;
}
