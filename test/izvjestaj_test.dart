// Bugovi iz izvještaja testiranja grane nacin-rada (07.12.2026.) koji nisu pokriveni
// testovima u drugim fajlovima. Svaki test počinje sa „Bug N:”, pa
// `python tool/provjeri_bugove.py` pokrene sve testove bugova i složi ih po broju.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/sync/waiter_sync.dart';
import 'package:sanko/ui/format.dart';
import 'package:sanko/waiter_app.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'support/fake_backend.dart';
import 'support/shots.dart';

void main() {
  late Database serverDb;
  late Database phoneDb;
  late Repository server;
  late Repository phone;
  late FakeBackend backend;
  late WaiterSync sync;
  late List<Order> orders;
  late Map<String, MenuPrice> items;

  /// Server sa Amrom (konobar, 1111) i Bakirom (šank, 2222); telefon je podešen na lokal.
  Future<void> setUp(WidgetTester tester, {bool kasa = false}) async {
    await tester.runAsync(() async {
      serverDb = await openTestDb(isolate: false);
      server = Repository(serverDb);
      await server.addWorker(name: 'Amra', pin: '1111');
      await server.addWorker(name: 'Bakir', pin: '2222', role: WorkerRole.sank);
      await server.seedDemoItems();
      items = {
        for (final i in await server.items())
          i.name: (id: i.id, price: i.price),
      };
      orders = [];
      phoneDb = await openTestDb(isolate: false);
      phone = Repository(phoneDb);
      backend = FakeBackend(server, serverDb, orders: orders);
      backend.kasa.salesFromOrders = kasa;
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
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// Pozivi „servera” idu kroz pravu bazu, pa traže stvarno vrijeme.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> start(WidgetTester tester, String pin) async {
    await tester.pumpWidget(WaiterApp(repo: phone, sync: sync));
    await tester.pumpAndSettle();
    for (final d in pin.split('')) {
      await tap(tester, d);
    }
    await settle(tester);
  }

  /// Amra sa drugog uređaja: otvori smjenu ako treba i naruči.
  Future<void> orderFromOtherDevice(
    WidgetTester tester,
    Map<String, int> lines,
  ) => tester.runAsync(() async {
    final amra = FakeBackend(server, serverDb, orders: orders);
    await amra.login(testVenueCode, '1111');
    if (await server.openShift() == null) {
      await amra.startShift(const Uuid().v4());
    }
    await amra.placeOrder(
      NewOrder(
        id: const Uuid().v4(),
        quantities: {for (final e in lines.entries) items[e.key]!.id: e.value},
      ),
    );
    // Sljedeća smjena počinje poslije ove narudžbe.
    await Future<void>.delayed(const Duration(milliseconds: 5));
  });

  testWidgets(
    'Bug 9 i 12: Moje narudžbe i Moja prodaja samo za trenutnu smjenu',
    (tester) async {
      await setUp(tester);
      // Smjena 1 istog dana: KOLA, pa se smjena zaključi.
      await orderFromOtherDevice(tester, {'KOLA': 1});
      await tester.runAsync(
        () => serverDb.update('shifts', {
          'closed_at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );

      await start(tester, '1111');
      await tap(tester, 'Započni smjenu');
      await settle(tester);
      await orderFromOtherDevice(tester, {'ČAJ': 1});

      await tap(tester, 'Moje narudžbe');
      await settle(tester);
      expect(find.text('U toku (1)'), findsOneWidget, reason: 'samo smjena 2');
      // Narudžba iz smjene 1 se ne nudi za storno, jer se uopšte ne prikazuje.
      expect(find.text('Storniraj'), findsOneWidget);
      await tap(tester, 'Moja prodaja');
      expect(find.text(fmtKm(items['ČAJ']!.price)), findsWidgets);
      expect(
        find.text(fmtKm(items['ČAJ']!.price + items['KOLA']!.price)),
        findsNothing,
      );
    },
  );

  testWidgets('Bug 16: PIN se kuca tastaturom računara', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(WaiterApp(repo: phone, sync: sync));
    await tester.pumpAndSettle();
    expect(find.text('Unesite svoj PIN'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    }
    await settle(tester);
    expect(find.text('Započni smjenu'), findsOneWidget);
  });

  testWidgets('Bug 16: Enter potvrđuje kod lokala', (tester) async {
    await setUp(tester);
    await tester.runAsync(() => sync.setVenueCode(null));
    await tester.pumpWidget(WaiterApp(repo: phone, sync: sync));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test01');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('Unesite svoj PIN'), findsOneWidget);
  });

  testWidgets('Bug 16: šank završava narudžbu dugmetom Gotovo', (tester) async {
    await setUp(tester);
    await orderFromOtherDevice(tester, {'KOLA': 1});
    await start(tester, '2222');
    await tap(tester, 'Narudžba 1');
    await tester.tap(
      find.ancestor(
        of: find.text('Gotovo'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await settle(tester);
    expect(orders.single.isDone, isTrue);
  });

  /// Smjena u obračunu sa rashodom 5 KM i stanjem bez prodaje (sve ostalo).
  Future<void> overspentShift(WidgetTester tester) async {
    await start(tester, '1111');
    await tap(tester, 'Započni smjenu');
    await settle(tester);
    await tester.runAsync(() async {
      final shift = (await phone.openShift())!;
      await phone.addExpense(shift.id, description: 'Limun', amount: 500);
      for (final l in (await phone.obracunForShift(shift.id)).lines) {
        await phone.setClosingQty(shift.id, l.itemId, l.total);
      }
    });
    await tap(tester, 'Obračun');
    await tap(tester, 'Stanje');
    await settle(tester);
    await tap(tester, 'Dalje: predaja');
    await settle(tester);
  }

  testWidgets('Bug 20: rashod veći od prodaje nije „višak”', (tester) async {
    await setUp(tester);
    await overspentShift(tester);
    expect(find.text('Rashod je veći od prodaje za'), findsOneWidget);
    expect(find.text(fmtKm(500)), findsWidgets);
    await tester.enterText(find.widgetWithText(TextField, 'Gotovina'), '0');
    await tester.pumpAndSettle();
    expect(find.text('Tačno'), findsOneWidget);
    expect(find.text('Višak'), findsNothing);
    await tap(tester, 'Zaključi smjenu');
    expect(find.textContaining('Rashod je veći od prodaje za'), findsWidgets);
    expect(find.textContaining('Višak'), findsNothing);
  });

  testWidgets('Bug 23: upozorenje odmah kad je upisano više nego što je bilo', (
    tester,
  ) async {
    await setUp(tester);
    await start(tester, '1111');
    await tap(tester, 'Započni smjenu');
    await settle(tester);
    await tap(tester, 'Obračun');
    await tap(tester, 'Stanje');
    await settle(tester);
    await tap(tester, 'KOLA');
    for (final d in '999'.split('')) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tap(tester, 'Potvrdi');
    expect(find.text('Više nego što je bilo?'), findsOneWidget);
    await tap(tester, 'Odustani');
    final shift = await tester.runAsync(phone.openShift);
    final kola = (await tester.runAsync(
      () => phone.obracunForShift(shift!.id),
    ))!.lines.firstWhere((l) => l.name == 'KOLA');
    expect(kola.closing, isNull, reason: 'ništa nije upisano');
  });
}

typedef MenuPrice = ({String id, int price});
