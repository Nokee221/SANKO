// Kuhinja, korak 3: uloga kuhar. Jela iz narudžbe idu na ekran kuhinje, pića na
// šank; narudžba je gotova kad su gotovi i šank i kuhinja. Bez kuhara sve ide na
// šank, kao do sada.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/sync/waiter_sync.dart';
import 'package:sanko/ui/format.dart';
import 'package:sanko/waiter_app.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';
import 'support/kitchen.dart';
import 'support/shots.dart';

void main() {
  setUpAll(() async {
    if (shotsEnabled) await loadShotFonts();
  });

  late Database serverDb;
  late Repository server;
  late List<Order> orders;
  late Set<String> soldOut;
  late Map<String, String> ids;

  Future<void> setUpServer({bool cook = true}) async {
    serverDb = await openTestDb(isolate: false);
    server = Repository(serverDb);
    await server.addWorker(name: 'Amra', pin: '1111');
    await server.addWorker(name: 'Bakir', pin: '2222', role: WorkerRole.sank);
    if (cook) {
      await server.addWorker(name: 'Kemo', pin: '3333', role: WorkerRole.kuhar);
    }
    await server.seedDemoItems();
    await addKitchen(server);
    ids = {for (final i in await server.items()) i.name: i.id};
    orders = [];
    soldOut = {};
  }

  Future<FakeBackend> phone(String pin) async {
    final b = FakeBackend(server, serverDb, orders: orders, soldOut: soldOut);
    await b.login(testVenueCode, pin);
    return b;
  }

  NewOrder kolaAndCevapi(String id) =>
      NewOrder(id: id, quantities: {ids['KOLA']!: 2, ids['ĆEVAPI 10']!: 1});

  test('jela idu kuhinji, pića šanku; gotovo je kad su oba gotova', () async {
    await setUpServer();
    addTearDown(serverDb.close);
    final amra = await phone('1111');
    final bar = await phone('2222');
    final kitchen = await phone('3333');
    await amra.placeOrder(kolaAndCevapi('o1'));

    final atBar = (await bar.fetchOrders(mine: false)).single;
    expect(atBar.lines.map((l) => l.name), ['KOLA']);
    final inKitchen = (await kitchen.fetchKitchenOrders()).single;
    expect(inKitchen.lines.map((l) => l.name), ['ĆEVAPI 10']);

    // Šank završi pića: narudžba još čeka kuhinju.
    await bar.setOrderDone('o1', done: true);
    expect(await bar.fetchOrders(mine: false), isEmpty);
    var mine = (await amra.fetchOrders(mine: true)).single;
    expect(mine.isDone, isFalse);
    expect(mine.barDoneAt, isNotNull);
    expect(await kitchen.fetchKitchenOrders(), hasLength(1));

    // Kuhinja završi jela: cijela narudžba je gotova.
    await kitchen.setKitchenDone('o1', done: true);
    expect(await kitchen.fetchKitchenOrders(), isEmpty);
    mine = (await amra.fetchOrders(mine: true)).single;
    expect(mine.isDone, isTrue);
  });

  test('narudžba samo sa jelima ne ide na šank', () async {
    await setUpServer();
    addTearDown(serverDb.close);
    final amra = await phone('1111');
    final bar = await phone('2222');
    final kitchen = await phone('3333');
    await amra.placeOrder(
      NewOrder(id: 'o1', quantities: {ids['ĆEVAPI 10']!: 2}),
    );
    expect(await bar.fetchOrders(mine: false), isEmpty);
    await kitchen.setKitchenDone('o1', done: true);
    expect((await amra.fetchOrders(mine: true)).single.isDone, isTrue);
  });

  test('bez kuhara sve ide na šank, kao do sada', () async {
    await setUpServer(cook: false);
    addTearDown(serverDb.close);
    final amra = await phone('1111');
    final bar = await phone('2222');
    await amra.placeOrder(kolaAndCevapi('o1'));
    final atBar = (await bar.fetchOrders(mine: false)).single;
    expect(atBar.lines.map((l) => l.name), containsAll(['KOLA', 'ĆEVAPI 10']));
    expect(await bar.fetchKitchenOrders(), isEmpty);
    await bar.setOrderDone('o1', done: true);
    expect((await amra.fetchOrders(mine: true)).single.isDone, isTrue);
  });

  /// Telefon sa aplikacijom, prijavljen PIN-om.
  Future<(Database, WaiterSync)> openPhone(
    WidgetTester tester,
    String pin,
  ) async {
    late Database db;
    late WaiterSync sync;
    await tester.runAsync(() async {
      db = await openTestDb(isolate: false);
      final repo = Repository(db);
      final backend = FakeBackend(
        server,
        serverDb,
        orders: orders,
        soldOut: soldOut,
      );
      sync = WaiterSync(repo, backend, autoSync: false);
      await sync.init();
      await sync.setVenueCode(testVenueCode);
      await tester.pumpWidget(WaiterApp(repo: repo, sync: sync));
    });
    addTearDown(() => tester.runAsync(db.close));
    await tester.pumpAndSettle();
    for (final d in pin.split('')) {
      await tester.tap(find.text(d).last);
      await tester.pumpAndSettle();
    }
    await settle(tester);
    return (db, sync);
  }

  testWidgets('kuhar vidi samo jela, završava ih i isključuje „Nema danas”', (
    tester,
  ) async {
    await tester.runAsync(setUpServer);
    addTearDown(() => tester.runAsync(serverDb.close));
    await tester.runAsync(() async {
      final amra = await phone('1111');
      await amra.placeOrder(kolaAndCevapi('o1'));
    });
    addTearDown(tester.view.reset);
    phoneScreen(tester);
    await openPhone(tester, '3333');

    expect(find.text('Kuhinja · 1 narudžba čeka'), findsOneWidget);
    await tester.tap(find.text('Narudžba 1'));
    await settle(tester);
    expect(find.textContaining('ĆEVAPI 10'), findsWidgets);
    expect(find.textContaining('KOLA'), findsNothing);
    // Kuhinja ne preuzima narudžbe kao šankeri.
    expect(find.text('Preuzimam'), findsNothing);
    await shot('kuhar_ekran');

    await tester.tap(find.text('Gotovo').last);
    await settle(tester);
    expect(orders.single.kitchenDoneAt, isNotNull);
    expect(find.text('Kuhinja · nema narudžbi na čekanju'), findsOneWidget);

    await tester.tap(find.text('Nema danas'));
    await settle(tester);
    await tester.tap(find.byType(Switch));
    await settle(tester);
    expect(soldOut, {ids['ĆEVAPI 10']});
    await shot('kuhar_nema_danas');
  });

  testWidgets(
    'konobar čuje kad je jelo gotovo, a jelo koje kuhinja nema ne može kucati',
    (tester) async {
      await tester.runAsync(setUpServer);
      addTearDown(() => tester.runAsync(serverDb.close));
      await tester.runAsync(() async {
        await server.addItem(
          name: 'PLJESKAVICA',
          kind: ItemKind.jelo,
          price: 1000,
        );
        ids = {for (final i in await server.items()) i.name: i.id};
      });
      soldOut.add(ids['PLJESKAVICA']!);
      addTearDown(tester.view.reset);
      phoneScreen(tester);
      await openPhone(tester, '1111');
      await tester.tap(find.text('Započni smjenu'));
      await settle(tester);
      await tester.tap(find.text('Nova narudžba'));
      await settle(tester);
      await tester.tap(find.text('Kuhinja'));
      await settle(tester);
      expect(find.text('Nema danas'), findsOneWidget);
      await tester.tap(find.text('PLJESKAVICA'));
      await tester.pumpAndSettle();
      expect(
        find.text('PLJESKAVICA: kuhinja ovo jelo danas nema.'),
        findsOneWidget,
      );
      await tester.tap(find.text('ĆEVAPI 10'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Naruči · 1 kom · ${fmtKm(1200)}'));
      await settle(tester);
      await tester.tap(find.byType(BackButton));
      await settle(tester);

      // Kuhinja završi jelo; početni ekran to javi pri sljedećoj provjeri.
      await tester.runAsync(() async {
        final kitchen = await phone('3333');
        await kitchen.setKitchenDone(orders.single.id, done: true);
      });
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(
        find.text('Jelo gotovo: Narudžba 1 · 1× ĆEVAPI 10'),
        findsOneWidget,
      );
      await shot('kuhar_jelo_gotovo');
    },
  );
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }
}
