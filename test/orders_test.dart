import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/sync/waiter_sync.dart';
import 'package:sanko/ui/format.dart';
import 'package:sanko/ui/waiter/item_tile.dart';
import 'package:sanko/waiter_app.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';
import 'support/shots.dart';

void main() {
  setUpAll(() async {
    if (shotsEnabled) await loadShotFonts();
  });

  late Database serverDb;
  late Database phoneDb;
  late Repository server;
  late Repository phone;
  late FakeBackend backend;
  late WaiterSync sync;
  late List<Order> orders;

  Future<void> setUpPhone(WidgetTester tester) async {
    await tester.runAsync(() async {
      serverDb = await openTestDb(isolate: false);
      server = Repository(serverDb);
      await server.addWorker(name: 'Amra', pin: '1111');
      await server.addWorker(name: 'Bakir', pin: '2222', role: WorkerRole.sank);
      await server.seedDemoItems();
      orders = [];
      phoneDb = await openTestDb(isolate: false);
      phone = Repository(phoneDb);
      backend = FakeBackend(server, serverDb, orders: orders);
      sync = WaiterSync(phone, backend, autoSync: false);
      await sync.init();
      await sync.setVenueCode(testVenueCode);
    });
    addTearDown(() async {
      await phoneDb.close();
      await serverDb.close();
    });
    addTearDown(tester.view.reset);
    phoneScreen(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> login(
    WidgetTester tester,
    String pin, {
    bool orders = true,
  }) async {
    await tester.pumpWidget(
      WaiterApp(repo: phone, sync: sync, orders: orders),
    );
    await tester.pumpAndSettle();
    for (final d in pin.split('')) {
      await tapText(tester, d);
    }
  }

  /// Narudžba kao da ju je Amra poslala sa svog telefona.
  Future<void> placeFromOtherPhone(
    WidgetTester tester,
    String id, {
    String? table,
    Map<String, int> items = const {'KAFA': 2},
    String? note,
  }) async {
    await tester.runAsync(() async {
      final amra = FakeBackend(server, serverDb, orders: orders);
      await amra.login(testVenueCode, '1111');
      final ids = {for (final i in await server.items()) i.name: i.id};
      final tableId = table == null
          ? null
          : (await server.tables()).firstWhere((t) => t.name == table).id;
      await amra.placeOrder(
        NewOrder(
          id: id,
          tableId: tableId,
          note: note,
          quantities: {for (final e in items.entries) ids[e.key]!: e.value},
        ),
      );
    });
  }

  testWidgets('konobar bira sto, kuca artikle i šalje narudžbu na šank', (
    tester,
  ) async {
    await setUpPhone(tester);
    await tester.runAsync(() => server.addTables(['Sto 1', 'Sto 2']));
    await login(tester, '1111');

    // Bez započete smjene nema ni narudžbe ni obračuna.
    expect(find.text('NARUDŽBA'), findsNothing);
    await shot('30_pocetak_smjene');
    await tapText(tester, 'Započni smjenu');
    expect(find.text('NARUDŽBA'), findsOneWidget);
    await shot('31_konobar_pocetna');
    expect(find.text('OBRAČUN'), findsOneWidget);
    await tapText(tester, 'NARUDŽBA');
    expect(find.text('Izaberite sto'), findsOneWidget);
    expect(find.text('Bez stola'), findsOneWidget);
    await shot('32_izbor_stola');
    await tapText(tester, 'Sto 2');

    // Kafa: prvo dužina, pa mlijeko.
    await tapText(tester, 'KAFA');
    expect(find.text('1/2'), findsOneWidget);
    await shot('36_kafa_izbor');
    await tapText(tester, 'Duža');
    expect(find.text('2/2'), findsOneWidget);
    await tapText(tester, 'Sa mlijekom');
    await tapText(tester, 'KAFA');
    await tapText(tester, 'Kraća');
    await tapText(tester, 'Bez mlijeka');
    // Odustajanje ne dodaje ništa.
    await tapText(tester, 'KAFA');
    await tapText(tester, 'Odustani');
    expect(find.text('Naruči · 2 kom · ${fmtKm(500)}'), findsOneWidget);
    expect(find.text('1× KAFA · Duža, Sa mlijekom'), findsOneWidget);
    await tapText(tester, 'KOLA');
    await tester.longPress(find.text('KOLA'));
    await tester.pumpAndSettle();
    expect(find.text('Naruči · 2 kom · ${fmtKm(500)}'), findsOneWidget);
    await tapText(tester, 'KOLA');
    expect(find.text('Naruči · 3 kom · ${fmtKm(850)}'), findsOneWidget);

    await tapText(tester, 'Napomena');
    await tester.enterText(find.byType(TextField), 'kafa bez šećera');
    await tapText(tester, 'Spremi');
    await shot('33_narudzba');
    await tapText(tester, 'Naruči · 3 kom · ${fmtKm(850)}');
    expect(find.text('Poslano na šank: Sto 2'), findsOneWidget);
    expect(find.text('Izaberite sto'), findsOneWidget, reason: 'sljedeći sto');
    expect(orders.single.tableName, 'Sto 2');
    expect(orders.single.note, 'kafa bez šećera');
    expect(orders.single.lines.map((l) => '${l.qty}× ${l.label}'), [
      '1× KAFA (Duža, Sa mlijekom)',
      '1× KAFA (Kraća, Bez mlijeka)',
      '1× KOLA',
    ]);

    // Bez interneta narudžba ostaje u korpi; ponovljeno slanje ne pravi duplikat.
    await tapText(tester, 'Bez stola');
    await tapText(tester, 'ČAJ');
    await tapText(tester, 'Menta');
    backend.offline = true;
    await tapText(tester, 'Naruči · 1 kom · ${fmtKm(300)}');
    expect(find.textContaining('Narudžba možda nije stigla'), findsOneWidget);
    await tapText(tester, 'U redu');
    // Dok nije jasno je li stigla, korpa se ne mijenja: dodatak bi se tiho izgubio.
    await tapText(tester, 'KOLA');
    expect(find.text('Naruči · 1 kom · ${fmtKm(300)}'), findsOneWidget);
    backend.offline = false;
    await tapText(tester, 'Naruči · 1 kom · ${fmtKm(300)}');
    expect(find.text('Poslano na šank: Narudžba 2'), findsOneWidget);
    expect(orders, hasLength(2));

    await tapText(tester, 'Moje');
    expect(find.text('Danas 2 narudžbe · ${fmtKm(1150)}'), findsOneWidget);
    expect(find.text('Šank sprema'), findsNWidgets(2));
    await shot('34_moje_narudzbe');
  });

  testWidgets('lokal bez stolova kuca odmah artikle', (tester) async {
    await setUpPhone(tester);
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'NARUDŽBA');
    expect(find.text('Izaberite sto'), findsNothing);
    await tapText(tester, 'KOLA');
    await tapText(tester, 'Naruči · 1 kom · ${fmtKm(350)}');
    expect(find.text('Poslano na šank: Narudžba 1'), findsOneWidget);
  });

  testWidgets('artikal kojeg nema na stanju ne može se naručiti', (
    tester,
  ) async {
    await setUpPhone(tester);
    await tester.runAsync(() async {
      await server.addItem(
        name: 'LIMUNADA',
        kind: ItemKind.stock,
        price: 300,
        initialQty: 0,
      );
      await server.addItem(
        name: 'GUSTI SOK',
        kind: ItemKind.stock,
        price: 300,
        initialQty: 1,
      );
    });
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'NARUDŽBA');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('LIMUNADA'), 200);
    expect(find.text('Nema na stanju'), findsOneWidget);
    await tapText(tester, 'LIMUNADA');
    expect(find.text('LIMUNADA: nema na stanju.'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('GUSTI SOK'), 200);
    await tapText(tester, 'GUSTI SOK');
    await tapText(tester, 'GUSTI SOK');
    expect(find.text('GUSTI SOK: na stanju je još samo 1.'), findsOneWidget);
    expect(find.text('Naruči · 1 kom · ${fmtKm(300)}'), findsOneWidget);
  });

  testWidgets('STANJE odmah pokaže naručeno, a artikli bez narudžbe 0', (
    tester,
  ) async {
    await setUpPhone(tester);
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'NARUDŽBA');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    await tapText(tester, 'KOLA');
    await tapText(tester, 'KOLA');
    await tapText(tester, 'Naruči · 2 kom · ${fmtKm(700)}');
    expect(find.text('Poslano na šank: Narudžba 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, 'OBRAČUN');
    await tapText(tester, 'STANJE');
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }
    final kola = find.ancestor(
      of: find.text('KOLA'),
      matching: find.byType(ItemTile),
    );
    expect(
      find.descendant(of: kola, matching: find.text('2')),
      findsOneWidget,
    );
    final sprite = find.ancestor(
      of: find.text('SPRITE'),
      matching: find.byType(ItemTile),
    );
    expect(
      find.descendant(of: sprite, matching: find.text('0')),
      findsOneWidget,
    );
    expect(find.textContaining('Još '), findsNothing);
  });

  testWidgets('iz obračuna konobar se vraća na narudžbu', (tester) async {
    await setUpPhone(tester);
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'OBRAČUN');
    expect(find.text('RASHOD'), findsOneWidget);
    await tester.tap(find.byTooltip('Nazad na narudžbu'));
    await tester.pumpAndSettle();
    expect(find.text('NARUDŽBA'), findsOneWidget);
    expect(find.text('RASHOD'), findsNothing);
  });

  testWidgets('šank vidi narudžbe, otvara ih i povlačenjem završava', (
    tester,
  ) async {
    await setUpPhone(tester);
    await tester.runAsync(() => server.addTables(['Sto 2']));
    await placeFromOtherPhone(
      tester,
      'n1',
      table: 'Sto 2',
      items: {'KAFA': 2, 'KOLA': 1},
      note: 'kafa bez šećera',
    );
    await placeFromOtherPhone(tester, 'n2', items: {'ČAJ': 1});

    await login(tester, '2222');
    expect(find.text('NARUDŽBA'), findsNothing, reason: 'šank ne kuca');
    expect(find.text('Šank · 2 narudžbe čekaju'), findsOneWidget);
    expect(find.text('Sto 2'), findsOneWidget);
    expect(find.text('Narudžba 2'), findsOneWidget);
    expect(find.text('Amra · 3 artikla · napomena'), findsOneWidget);

    // Zatvorena kartica ne pokazuje stavke; tap je otvara.
    expect(find.text('KOLA'), findsNothing);
    await tapText(tester, 'Sto 2');
    expect(find.text('KOLA'), findsOneWidget);
    expect(find.text('2×'), findsOneWidget);
    expect(find.text('kafa bez šećera'), findsOneWidget);
    await shot('35_sank');

    await tester.drag(find.text('Sto 2'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Gotovo: Sto 2'), findsOneWidget);
    expect(orders.first.isDone, isTrue);
    expect(find.text('Šank · 1 narudžba čeka'), findsOneWidget);

    // Povučeno greškom: vraća se na listu.
    await tapText(tester, 'Poništi');
    expect(orders.first.isDone, isFalse);
    expect(find.text('Šank · 2 narudžbe čekaju'), findsOneWidget);

    // Nova narudžba se pojavi sama.
    await placeFromOtherPhone(tester, 'n3', items: {'KOLA': 1});
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Narudžba 3'), findsOneWidget);
    // Obavještenje na vrhu; tap otvara narudžbu.
    expect(find.text('Nova narudžba · Narudžba 3'), findsOneWidget);
    await tapText(tester, 'Nova narudžba · Narudžba 3');
    expect(find.text('Šank · 3 narudžbe čekaju'), findsOneWidget);
  });

  testWidgets('bez narudžbi i konobar i šank idu pravo na obračun', (
    tester,
  ) async {
    await setUpPhone(tester);
    await login(tester, '2222', orders: false);
    expect(find.textContaining('narudžb'), findsNothing);
    await tapText(tester, 'Započni smjenu');
    expect(find.text('NARUDŽBA'), findsNothing);
    expect(find.text('ULAZ'), findsNothing);
    expect(find.text('RASHOD'), findsOneWidget);
    expect(find.text('STANJE'), findsOneWidget);
  });
}
