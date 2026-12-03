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

/// Kasa način: više konobara u smjeni šefa i provjera stanja na serveru.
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
  late FakeBackend chief;
  late Map<String, String> ids;

  /// Server sa Amrom (šef), Dinom (konobar) i Bakirom (šank); Amra je na svom
  /// telefonu već otvorila smjenu. Ovaj telefon je Dinov.
  Future<void> setUpVenue({required bool kasa}) async {
    serverDb = await openTestDb(isolate: false);
    server = Repository(serverDb);
    await server.addWorker(name: 'Amra', pin: '1111');
    await server.addWorker(name: 'Bakir', pin: '2222', role: WorkerRole.sank);
    await server.addWorker(name: 'Dino', pin: '3333');
    await server.seedDemoItems();
    ids = {
      for (final i in await server.items()) i.name: i.id,
      for (final w in await server.workers()) '@${w.name}': w.id,
    };
    orders = [];
    chief = FakeBackend(server, serverDb, orders: orders);
    chief.kasa.mode = kasa;
    chief.kasa.salesFromOrders = kasa;
    await chief.login(testVenueCode, '1111');
    await chief.startShift(const Uuid().v4());
    phoneDb = await openTestDb(isolate: false);
    phone = Repository(phoneDb);
    backend = FakeBackend(server, serverDb, orders: orders);
    sync = WaiterSync(phone, backend, autoSync: false);
    await sync.init();
    await sync.setVenueCode(testVenueCode);
  }

  Future<void> tearDownVenue() async {
    await phoneDb.close();
    await serverDb.close();
  }

  group('na ekranu', () {
    Future<void> pump(WidgetTester tester, {required bool kasa}) async {
      await tester.runAsync(() => setUpVenue(kasa: kasa));
      addTearDown(() => tester.runAsync(tearDownVenue));
      addTearDown(tester.view.reset);
      phoneScreen(tester);
      await tester.pumpWidget(WaiterApp(repo: phone, sync: sync));
      await tester.pumpAndSettle();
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

    Future<void> login(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tap(tester, d);
      }
      await settle(tester);
    }

    testWidgets('konobar ulazi u šefovu smjenu, kuca i završava bez para', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      await login(tester, '3333');
      expect(find.textContaining('vodi je Amra'), findsOneWidget);
      await shot('40_kasa_udji_u_smjenu');
      await tap(tester, 'Uđi u smjenu 1');
      await settle(tester);
      expect(find.text('Nova narudžba'), findsOneWidget);
      expect(find.text('Moja smjena'), findsOneWidget);
      expect(find.text('Obračun'), findsNothing, reason: 'stanje broji šef');

      await tap(tester, 'Nova narudžba');
      await settle(tester);
      await tap(tester, 'KOLA');
      await tap(tester, 'KOLA');
      await tap(tester, 'Naruči · 2 kom · ${fmtKm(700)}');
      await settle(tester);
      expect(orders.single.workerName, 'Dino');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tap(tester, 'Moja smjena');
      await settle(tester);
      expect(find.text(fmtKm(700)), findsOneWidget);
      expect(find.text('Gotovina'), findsNothing, reason: 'pare broji šef');
      await shot('41_kasa_moja_smjena');
      await tap(tester, 'Završi moju smjenu');
      await tap(tester, 'Završi');
      await settle(tester);
      // Ko završi smjenu, odjavljen je: i na telefonu i na serveru.
      expect(find.text('Unesite svoj PIN'), findsOneWidget);
      expect(find.text('Smjena je završena. Odjavljeni ste.'), findsOneWidget);
      expect(backend.kasa.sessions.containsKey(backend.deviceId), isFalse);
      await login(tester, '3333');
      expect(find.text('Nova narudžba'), findsNothing, reason: 'završio je');

      final workers = await tester.runAsync(
        () async => chief.fetchShiftWorkers((await server.openShift())!.id),
      );
      expect(workers!.map((w) => w.name), ['Amra', 'Dino']);
      expect(workers.last.sold, 700);
      expect(workers.last.finished, isTrue);
    });

    testWidgets('bez šankera konobar sam označava narudžbu kao gotovu', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      backend.kasa.hasBar = false;
      await login(tester, '3333');
      await tap(tester, 'Uđi u smjenu 1');
      await settle(tester);
      expect(find.textContaining('gotove označavate sami'), findsOneWidget);
      await tap(tester, 'Nova narudžba');
      await settle(tester);
      await tap(tester, 'KOLA');
      await tap(tester, 'Naruči · 1 kom · ${fmtKm(350)}');
      await settle(tester);
      expect(find.text('Zapisano: Šank'), findsNothing);
      expect(find.textContaining('Zapisano'), findsOneWidget);
      await tap(tester, 'Moje');
      await settle(tester);
      expect(find.text('Za posluživanje'), findsOneWidget);
      await shot('44_kasa_bez_sanka');
      await tap(tester, 'Poslužio sam · Gotovo');
      await settle(tester);
      expect(orders.single.isDone, isTrue);
      expect(
        find.text('Nema narudžbi koje čekaju posluživanje.'),
        findsOneWidget,
      );
    });

    testWidgets('konobar iz sljedeće smjene čeka da šef zaključi', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      await login(tester, '3333');
      await tap(tester, 'Ja sam u sljedećoj smjeni');
      expect(find.text('Čeka se sljedeća smjena'), findsOneWidget);

      // Amra zaključuje smjenu 1; ekran se sam osvježi.
      await tester.runAsync(
        () => serverDb.update('shifts', {
          'closed_at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      await tester.pump(const Duration(seconds: 11));
      await settle(tester);
      expect(find.text('Započni smjenu'), findsOneWidget);
    });

    testWidgets('kad gazda označi šefove, ostali ne otvaraju smjenu', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      chief.kasa.leads.add(ids['@Amra']!);
      await tester.runAsync(
        () => serverDb.update('shifts', {
          'closed_at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      await login(tester, '3333');
      expect(find.textContaining('Smjenu otvara šef smjene'), findsOneWidget);
      expect(find.text('Započni smjenu'), findsNothing);
    });

    testWidgets('šefa nema: konobar otvara kao zamjena, šef kasnije preuzme', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      chief.kasa.leads.add(ids['@Amra']!);
      await tester.runAsync(
        () => serverDb.update('shifts', {
          'closed_at': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      await login(tester, '3333');
      await tap(tester, 'Šefa danas nema: otvaram kao zamjena');
      await tap(tester, 'Otvori smjenu');
      await settle(tester);
      expect(find.text('Obračun'), findsOneWidget, reason: 'Dino vodi smjenu');
      final shift = await tester.runAsync(server.openShift);
      expect(shift!.workerId, ids['@Dino']);
      // Oznaka šefa se ne daje: sljedeća smjena opet traži šefa.
      expect(chief.kasa.canLead(ids['@Dino']!), isFalse);
    });

    testWidgets('pravi šef preuzima smjenu, a prvi ostaje konobar', (
      tester,
    ) async {
      await pump(tester, kasa: true);
      chief.kasa.leads.addAll([ids['@Amra']!, ids['@Dino']!]);
      await login(tester, '3333');
      await tap(tester, 'Uđi u smjenu 1');
      await settle(tester);
      await tap(tester, 'Ja sam šef ove smjene: preuzmi');
      await tap(tester, 'Preuzmi');
      await settle(tester);
      expect(find.text('Obračun'), findsOneWidget, reason: 'Dino vodi stanje');

      final shift = await tester.runAsync(server.openShift);
      expect(shift!.workerId, ids['@Dino']);
      expect(chief.kasa.members[shift.id]!.values.map((m) => m.name), ['Amra']);
    });

    testWidgets('lokal bez kasa načina radi kao prije: drugi konobar čeka', (
      tester,
    ) async {
      await pump(tester, kasa: false);
      await login(tester, '3333');
      expect(find.text('Uđi u smjenu'), findsNothing);
      expect(find.text('Započni smjenu'), findsOneWidget);
    });
  });

  group('stanje na serveru', () {
    setUp(() => setUpVenue(kasa: true));
    tearDown(tearDownVenue);

    Future<Order> order(FakeBackend from, Map<String, int> items) =>
        from.placeOrder(
          NewOrder(
            id: const Uuid().v4(),
            quantities: {for (final e in items.entries) ids[e.key]!: e.value},
          ),
        );

    test('narudžba veća od stanja se odbija i ne ostaje na šanku', () async {
      final kola = (await chief.fetchStock())[ids['KOLA']]!;
      await order(chief, {'KOLA': kola - 1});
      expect(
        () => order(chief, {'KOLA': 2, 'ČAJ': 1}),
        throwsA(
          isA<SankoException>().having(
            (e) => e.message,
            'poruka',
            contains('KOLA (još 1)'),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(orders, hasLength(1), reason: 'cijela narudžba je poništena');
      expect((await chief.fetchStock())[ids['KOLA']], 1);
    });

    test('dva konobara: drugi ne može prodati zadnju kolu', () async {
      final dino = FakeBackend(server, serverDb, orders: orders);
      await dino.login(testVenueCode, '3333');
      await dino.joinShift();
      final kola = (await dino.fetchStock())[ids['KOLA']]!;
      await order(chief, {'KOLA': kola});
      await expectLater(
        order(dino, {'KOLA': 1}),
        throwsA(isA<SankoException>()),
      );
      expect((await dino.fetchStock())[ids['KOLA']], 0);
    });

    test('storno vraća robu, pa se opet može naručiti', () async {
      final kola = (await chief.fetchStock())[ids['KOLA']]!;
      final first = await order(chief, {'KOLA': kola});
      await chief.cancelOrder(first.id, 'Pogrešno ukucano');
      await order(chief, {'KOLA': kola});
      expect((await chief.fetchStock())[ids['KOLA']], 0);
    });

    test('kuca samo šef ili konobar koji je ušao i nije završio', () async {
      final dino = FakeBackend(server, serverDb, orders: orders);
      await dino.login(testVenueCode, '3333');
      await expectLater(
        order(dino, {'KOLA': 1}),
        throwsA(isA<SankoException>()),
        reason: 'nije ušao u smjenu',
      );
      final shift = await dino.joinShift();
      await order(dino, {'KOLA': 1});
      await dino.memberFinish(shift.shiftId!);
      await expectLater(
        order(dino, {'KOLA': 1}),
        throwsA(isA<SankoException>()),
        reason: 'završio je smjenu',
      );
    });

    test('radnik u smjeni ne može se prijaviti na drugom uređaju', () async {
      final dinoPhone = FakeBackend(server, serverDb, orders: orders);
      await dinoPhone.login(testVenueCode, '3333');
      await dinoPhone.joinShift();
      final tablet = FakeBackend(server, serverDb, orders: orders);
      await expectLater(
        tablet.login(testVenueCode, '3333'),
        throwsA(
          isA<SankoException>().having(
            (e) => e.message,
            'poruka',
            contains('drugom uređaju'),
          ),
        ),
      );
      await expectLater(
        tablet.login(testVenueCode, '1111'),
        throwsA(isA<SankoException>()),
        reason: 'ni šef smjene',
      );
      // Isti uređaj se smije ponovo prijaviti.
      await dinoPhone.login(testVenueCode, '3333');
      // Poslije odjave na prvom uređaju prijava na drugom prolazi.
      await dinoPhone.logout();
      await tablet.login(testVenueCode, '3333');
      // I gazdina odjava sa svih uređaja (ovdje: brisanje prijava) ga pušta.
      tablet.kasa.sessions.clear();
      await dinoPhone.login(testVenueCode, '3333');
    });

    test('van smjene i bez kasa načina prijava na više uređaja radi', () async {
      final bakir = FakeBackend(server, serverDb, orders: orders);
      await bakir.login(testVenueCode, '2222');
      await FakeBackend(
        server,
        serverDb,
        orders: orders,
      ).login(testVenueCode, '2222');
      chief.kasa.mode = false;
      await FakeBackend(
        server,
        serverDb,
        orders: orders,
      ).login(testVenueCode, '1111');
    });

    test('odjava sa telefona briše prijavu na serveru', () async {
      final dino = await sync.login('3333');
      await sync.joinShift(dino);
      expect(backend.kasa.sessions[backend.deviceId], dino.id);
      await sync.logout();
      expect(backend.kasa.sessions.containsKey(backend.deviceId), isFalse);
      await FakeBackend(
        server,
        serverDb,
        orders: orders,
      ).login(testVenueCode, '3333');
    });

    test('u načinu rada obračun server ne provjerava stanje', () async {
      chief.kasa.salesFromOrders = false;
      expect(await chief.fetchStock(), isEmpty);
      await order(chief, {'KOLA': 999});
      expect(orders, hasLength(1));
    });
  });
}
