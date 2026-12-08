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
import 'package:uuid/uuid.dart';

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
      // Narudžbe skidaju sa stanja samo u načinu rada kasa.
      backend.kasa.salesFromOrders = true;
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
    await tester.pumpWidget(WaiterApp(repo: phone, sync: sync, orders: orders));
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
      // Način rada kasa: narudžba ide u otvorenu smjenu; Amra je otvori ako nema.
      if (await server.openShift() == null) {
        await amra.startShift(const Uuid().v4());
      }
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
    expect(find.text('Nova narudžba'), findsNothing);
    await shot('30_pocetak_smjene');
    await tapText(tester, 'Započni smjenu');
    expect(find.text('Nova narudžba'), findsOneWidget);
    await shot('31_konobar_pocetna');
    expect(find.text('Obračun'), findsOneWidget);
    await tapText(tester, 'Nova narudžba');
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
    expect(find.text('U toku (2)'), findsOneWidget);
    expect(find.text('Čeka na šanku'), findsNWidgets(2));
    await shot('34_moje_narudzbe');
  });

  testWidgets(
    'Bug 19: moja prodaja zbraja po artiklu, a storno je pod Gotove/storno',
    (tester) async {
      await setUpPhone(tester);
      await login(tester, '1111');
      await tapText(tester, 'Započni smjenu');
      await tapText(tester, 'Nova narudžba');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      await tapText(tester, 'KOLA');
      await tapText(tester, 'KOLA');
      await tapText(tester, 'Naruči · 2 kom · ${fmtKm(700)}');
      await tapText(tester, 'KOLA');
      await tapText(tester, 'Naruči · 1 kom · ${fmtKm(350)}');
      // Šank je prvu narudžbu završio.
      orders[0] = orders[0].copyWith(doneAt: () => DateTime.now());

      await tapText(tester, 'Moje');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('U toku (1)'), findsOneWidget);
      expect(find.text('Gotove/storno (1)'), findsOneWidget);

      await tapText(tester, 'Moja prodaja');
      expect(find.text('KOLA'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text(fmtKm(1050)), findsOneWidget);
      await shot('38_moja_prodaja');

      // Druga KOLA je greška: storno sa razlogom.
      await tapText(tester, 'U toku (1)');
      await tapText(tester, 'Storniraj');
      expect(find.text('Storniraj'), findsNWidgets(2));
      final button = find.widgetWithText(FilledButton, 'Storniraj');
      expect(
        tester.widget<FilledButton>(button).onPressed,
        isNull,
        reason: 'bez razloga nema storna',
      );
      await tapText(tester, 'Pogrešno ukucano');
      await shot('39_storno');
      await tester.tap(button);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(orders[1].isCancelled, isTrue);
      expect(orders[1].cancelReason, 'Pogrešno ukucano');
      expect(find.text('U toku (0)'), findsOneWidget);
      expect(find.text('Gotove/storno (2)'), findsOneWidget);

      await tapText(tester, 'Moja prodaja');
      expect(find.text('2'), findsOneWidget);
      expect(find.text(fmtKm(700)), findsOneWidget);
      expect(find.textContaining('Stornirano: 1 narudžba'), findsOneWidget);

      // STANJE: prodano je samo 2 KOLE, treća se vratila na stanje.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Obračun');
      await tapText(tester, 'Stanje');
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
    },
  );

  testWidgets('lokal bez stolova kuca odmah artikle', (tester) async {
    await setUpPhone(tester);
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'Nova narudžba');
    expect(find.text('Izaberite sto'), findsNothing);
    await tapText(tester, 'KOLA');
    await tapText(tester, 'Naruči · 1 kom · ${fmtKm(350)}');
    expect(find.text('Poslano na šank: Narudžba 1'), findsOneWidget);
  });

  testWidgets(
    'Bug 17: artikal kojeg nema na stanju ne može se naručiti, a poslije narudžbe posivi',
    (tester) async {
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
      await tapText(tester, 'Nova narudžba');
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

      // Bug 17: poslije narudžbe pločica odmah posivi.
      await tapText(tester, 'Naruči · 1 kom · ${fmtKm(300)}');
      await tester.scrollUntilVisible(find.text('GUSTI SOK'), 200);
      expect(find.text('Nema na stanju'), findsNWidgets(2));
    },
  );

  testWidgets('STANJE odmah pokaže naručeno, a artikli bez narudžbe 0', (
    tester,
  ) async {
    await setUpPhone(tester);
    await login(tester, '1111');
    await tapText(tester, 'Započni smjenu');
    await tapText(tester, 'Nova narudžba');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    await tapText(tester, 'KOLA');
    await tapText(tester, 'KOLA');
    await tapText(tester, 'Naruči · 2 kom · ${fmtKm(700)}');
    expect(find.text('Poslano na šank: Narudžba 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, 'Obračun');
    await tapText(tester, 'Stanje');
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
    expect(find.descendant(of: kola, matching: find.text('2')), findsOneWidget);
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
    await tapText(tester, 'Obračun');
    expect(find.text('Rashod'), findsOneWidget);
    await tester.tap(find.byTooltip('Nazad na narudžbu'));
    await tester.pumpAndSettle();
    expect(find.text('Nova narudžba'), findsOneWidget);
    expect(find.text('Rashod'), findsNothing);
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
    expect(find.text('Nova narudžba'), findsNothing, reason: 'šank ne kuca');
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

  // Bugovi 11 i 13 iz izvještaja 07.12.2026.
  testWidgets(
    'Bug 11 i 13: šank vidi samo trenutnu smjenu i javlja storno sa razlogom',
    (tester) async {
      await setUpPhone(tester);
      await placeFromOtherPhone(tester, 'n1', items: {'KAFA': 1});
      // Smjena 1 se zaključi, a n1 niko nije označio kao gotovu.
      await tester.runAsync(
        () => serverDb.update('shifts', {
          'closed_at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await placeFromOtherPhone(tester, 'n2', items: {'ČAJ': 1});

      await login(tester, '2222');
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text('Šank · 1 narudžba čeka'), findsOneWidget);

      // Amra stornira n2; šanker dobije poruku.
      await tester.runAsync(() async {
        final amra = FakeBackend(server, serverDb, orders: orders);
        await amra.login(testVenueCode, '1111');
        await amra.cancelOrder('n2', 'Gost otišao');
      });
      await tester.pump(const Duration(seconds: 5));
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      expect(find.textContaining('stornirana: Gost otišao'), findsOneWidget);
      expect(find.text('Šank · nema narudžbi na čekanju'), findsOneWidget);
    },
  );

  testWidgets('šanker preuzima narudžbu, a tuđu preuzetu vidi kao zauzetu', (
    tester,
  ) async {
    await setUpPhone(tester);
    await placeFromOtherPhone(tester, 'n1', items: {'KAFA': 1});
    await placeFromOtherPhone(tester, 'n2', items: {'ČAJ': 1});
    // Drugu narudžbu je već preuzeo drugi šanker.
    orders[1] = orders[1].copyWith(
      claimedById: () => 'drugi',
      claimedByName: () => 'Dino',
    );

    await login(tester, '2222');
    expect(find.text('Preuzimam'), findsOneWidget);
    expect(find.text('Sprema Dino'), findsOneWidget);

    await tapText(tester, 'Preuzimam');
    expect(find.text('Spremam ja'), findsOneWidget);
    expect(find.text('Preuzimam'), findsNothing);
    expect(orders[0].claimedByName, 'Bakir');
    // Preuzeta narudžba se otvori, da se odmah vide stavke.
    expect(find.text('KAFA'), findsOneWidget);
    await shot('37_sank_preuzimam');

    // Pusti: narudžba je opet slobodna.
    await tapText(tester, 'Pusti');
    expect(find.text('Preuzimam'), findsOneWidget);
    expect(orders[0].isClaimed, isFalse);
    expect(orders[1].claimedByName, 'Dino');
  });

  testWidgets('bez narudžbi i konobar i šank idu pravo na obračun', (
    tester,
  ) async {
    await setUpPhone(tester);
    await login(tester, '2222', orders: false);
    expect(find.textContaining('narudžb'), findsNothing);
    await tapText(tester, 'Započni smjenu');
    expect(find.text('Nova narudžba'), findsNothing);
    expect(find.text('Ulaz robe'), findsOneWidget);
    expect(find.text('Rashod'), findsOneWidget);
    expect(find.text('Stanje'), findsOneWidget);
  });
}
