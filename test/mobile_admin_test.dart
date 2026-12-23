// Admin panel na telefonu gazde: svaka stranica i dijalog na ekranu telefona, bez
// preloma rasporeda. Sa SANKO_SHOTS=1 i --update-goldens snima ekrane u test/shots/.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sanko/app.dart';
import 'package:sanko/data/kasa.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/ui/admin/mobile_shell.dart';
import 'package:sanko/ui/admin/scope.dart';
import 'package:sanko/ui/admin/workers_page.dart';
import 'package:sanko/ui/role_screen.dart';
import 'package:sanko/ui/waiter/item_tile.dart';
import 'package:sanko/ui/waiter/ulaz_screen.dart';
import 'package:sanko/ui/waiter/venue_code_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';
import 'support/shots.dart' show shotScale;

final _shots = Platform.environment['SANKO_SHOTS'] == '1';

Future<void> _loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final manrope = FontLoader('Manrope');
  for (final w in [400, 500, 600, 700, 800]) {
    manrope.addFont(
      File(
        'assets/fonts/Manrope-$w.ttf',
      ).readAsBytes().then(ByteData.sublistView),
    );
  }
  await manrope.load();
  await (FontLoader('MaterialIcons')..addFont(
        File(
          '$dir/MaterialIcons-Regular.otf',
        ).readAsBytes().then(ByteData.sublistView),
      ))
      .load();
}

Future<void> _shot(String name) async {
  if (!_shots) return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/mobile_$name.png'),
  );
}

/// Narudžbe postoje samo na serveru; ovdje je statistika konobara izmišljena.
class _StatsRepo extends Repository {
  _StatsRepo(super.db, {super.now});

  @override
  Future<WorkerStats> workerStats(
    String workerId,
    DateTime from,
    DateTime to,
  ) async => WorkerStats(
    sold: 184350,
    orders: 412,
    cancelled: 3,
    cancelledAmount: 1250,
    venueSold: 402000,
    shifts: 14,
    days: {
      for (var d = 1; d <= 20; d++)
        DateTime(from.year, from.month, d): d % 7 == 0
            ? 0
            : 6000 + d * 731 % 9000,
    },
    hours: {
      for (final (h, v) in [
        (7, 2100),
        (8, 6400),
        (9, 9800),
        (10, 8200),
        (11, 5400),
        (12, 4100),
        (13, 3600),
        (14, 3900),
        (15, 4800),
        (16, 6100),
        (17, 7900),
        (18, 9100),
        (19, 10400),
        (20, 9900),
        (21, 7300),
        (22, 4200),
        (23, 1500),
      ])
        h: v * 10,
    },
    items: const [
      WorkerItem(itemId: 'a', name: 'KAFA', qty: 642, amount: 128400),
      WorkerItem(itemId: 'b', name: 'TOČENO', qty: 188, amount: 56400),
      WorkerItem(itemId: 'c', name: 'KOLA', qty: 121, amount: 36300),
      WorkerItem(itemId: 'd', name: 'KAPUCINO', qty: 96, amount: 24000),
      WorkerItem(itemId: 'e', name: 'ĐUS', qty: 74, amount: 22200),
      WorkerItem(itemId: 'f', name: 'RED BULL', qty: 41, amount: 20500),
      WorkerItem(itemId: 'g', name: 'SARAJEVSKO', qty: 37, amount: 11100),
      WorkerItem(itemId: 'h', name: 'SPRITE', qty: 22, amount: 6600),
      WorkerItem(itemId: 'i', name: 'VODA', qty: 18, amount: 3600),
    ],
  );
}

class _MultiWaiterRepo extends Repository {
  _MultiWaiterRepo(super.db);

  @override
  Future<bool> multiWaiter() async => true;
}

/// Lokal sa tri smjene danas: Amra sa manjkom, Bakir tačno, i Amrina otvorena smjena.
Future<Repository> _seed(Database db) async {
  var now = DateTime.now().copyWith(hour: 7, minute: 0);
  final repo = _StatsRepo(db, now: () => now);
  await repo.addWorker(name: 'Amra', pin: '1111');
  await repo.addWorker(name: 'Bakir', pin: '2222');
  await repo.seedDemoItems();

  final images = [
    for (final f in Directory('supabase/slike').listSync().whereType<File>())
      if (const ['.png', '.jpg'].contains(path.extension(f.path)))
        CatalogImage(
          id: 'slika-${path.basenameWithoutExtension(f.path)}',
          name: path.basenameWithoutExtension(f.path),
          bytes: await f.readAsBytes(),
        ),
  ];
  await repo.saveImages(images);
  for (final item in await repo.items()) {
    final image = images.where((i) => i.name == item.name).firstOrNull;
    final (min, par) = switch (item.name) {
      'KOLA' => (100, 144),
      'ĐUS' => (48, null),
      'RED BULL' => (24, 48),
      _ => (null, null),
    };
    await repo.updateItem(
      Item(
        id: item.id,
        name: item.name,
        kind: item.kind,
        price: item.price,
        initialQty: item.initialQty,
        imageId: image?.id,
        minQty: min,
        parQty: par,
      ),
    );
  }

  final ids = {for (final i in await repo.items()) i.name: i.id};
  final amra = (await repo.workerByPin('1111'))!;
  final bakir = (await repo.workerByPin('2222'))!;

  Future<void> count(String shiftId, Map<String, int> sold) async {
    final o = await repo.obracunForShift(shiftId);
    for (final l in o.lines) {
      // Kafa se vodi u gramima: svaka porcija skida svoju gramažu.
      final closing = l.total - (sold[l.name] ?? 0) * l.portion;
      await repo.setClosingQty(shiftId, l.itemId, closing);
    }
  }

  final first = await repo.startShift(amra.id);
  await repo.setDraftReceiptQty(first.id, ids['KOLA']!, 24);
  await repo.closeDraftReceipt(first.id);
  await repo.addExpense(first.id, description: 'Konzum, mlijeko', amount: 300);
  await count(first.id, {
    'KAFA': 212,
    'KAPUCINO': 18,
    'KOLA': 13,
    'ĐUS': 9,
    'RED BULL': 4,
  });
  // KOLA: konobar je prebrojao više nego što je moglo biti.
  await repo.setClosingQty(first.id, ids['SPRITE']!, 34);
  final o1 = await repo.obracunForShift(first.id);
  now = now.copyWith(hour: 15, minute: 4);
  await repo.closeShift(
    first.id,
    handover: Handover(
      kitchen: 4500,
      cash: o1.sank + 4500 - o1.expenses - 7000 - 1000,
      card: 7000,
    ),
  );

  now = now.copyWith(hour: 15, minute: 10);
  final second = await repo.startShift(bakir.id);
  await repo.addExpense(second.id, description: 'Led', amount: 500);
  await count(second.id, {'KAFA': 180, 'TOČENO': 22, 'SARAJEVSKO': 9});
  final o2 = await repo.obracunForShift(second.id);
  now = now.copyWith(hour: 22, minute: 58);
  await repo.closeShift(
    second.id,
    handover: Handover(kitchen: 0, cash: o2.total, card: 0),
  );

  now = now.copyWith(hour: 23, minute: 2);
  await repo.startShift(amra.id);
  return repo;
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('gazda na telefonu vidi sve stranice bez preloma', (
    tester,
  ) async {
    late Database db;
    late Repository repo;
    await tester.runAsync(() async {
      db = await openTestDb(isolate: false);
      repo = await _seed(db);
    });
    addTearDown(() => tester.runAsync(db.close));
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = shotScale;
    // Visok ekran, da snimak pokaže i ono ispod prvog ekrana; širina je telefona.
    tester.view.physicalSize = const Size(390, 1500) * shotScale;

    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
    }

    // Lista stranice je lijena: daleki dio se iscrta tek kad se do njega pomjeri.
    Future<void> scrollTo(Finder f) async {
      final list = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .hitTestable();
      await tester.scrollUntilVisible(f, 400, scrollable: list.first);
      await settle();
    }

    // Tastatura telefona zauzme donji dio ekrana; dijalog se ne smije prelomiti.
    Future<void> withKeyboard() async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 330 * 2);
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await settle();
    }

    // Stranice se biraju u bočnom meniju, kao na računaru.
    Future<void> go(String page) async {
      await tester.tap(find.byTooltip('Meni'));
      await settle();
      await tap(
        find.descendant(of: find.byType(Drawer), matching: find.text(page)),
      );
    }

    await tester.pumpWidget(
      SankoMaterialApp(
        builder: (context, child) => AdminScope(data: repo, child: child!),
        home: const MobileAdminShell(venueName: 'Centar'),
      ),
    );
    await settle();

    // Obračun: cijeli dan, pa jedna smjena.
    expect(find.text('Obračun'), findsWidgets);
    expect(find.textContaining('još nije zaključena'), findsOneWidget);
    await _shot('01_obracun_dan');
    await tap(find.text('Smjena 1'));
    expect(find.text('Manjak 10,00 KM'), findsOneWidget);
    expect(find.text('SPRITE'), findsOneWidget);
    await _shot('02_obracun_smjena');

    await tap(find.text('Kuhinja i predaja'));
    await withKeyboard();
    expect(find.textContaining('manjak 10,00 KM'), findsOneWidget);
    await _shot('03_predaja_dijalog');
    await tap(find.text('Odustani'));

    await tap(find.text('Ispravi smjenu'));
    await withKeyboard();
    await _shot('04_ispravka_dijalog');
    await tap(find.text('Odustani'));

    await tap(find.text('Smjena 3'));
    await tap(find.text('Zaključi smjenu').first);
    await withKeyboard();
    await _shot('05_zakljucenje_dijalog');
    await tap(find.text('Odustani'));

    // Izvještaj.
    await go('Izvještaj');
    await _shot('06_izvjestaj');
    await scrollTo(find.text('Po konobaru'));
    await scrollTo(find.text('Bakir'));
    await tap(find.text('Amra'));
    await _shot('07_izvjestaj_konobar');

    // Stanje nakon zadnje zaključene smjene.
    await go('Stanje');
    expect(find.textContaining('Ostalo nakon smjene'), findsOneWidget);
    expect(find.text('KOLA'), findsOneWidget);
    await _shot('08_stanje');

    // Artikli i dijalog artikla.
    await go('Artikli');
    expect(find.text('KAFA'), findsWidgets);
    await _shot('09_artikli');
    await tap(find.text('KOLA').first);
    expect(find.text('Izmjena artikla'), findsOneWidget);
    await withKeyboard();
    await _shot('10_artikal_dijalog');
    await tap(find.text('Odustani'));

    // Gazda dodaje robu koja je stigla; sabira se sa stanjem.
    await tap(
      find.descendant(
        of: find
            .ancestor(of: find.text('KOLA').first, matching: find.byType(Row))
            .first,
        matching: find.byTooltip('Dodaj na stanje'),
      ),
    );
    expect(find.text('Koliko je stiglo (komada)'), findsOneWidget);
    await _shot('10b_dodaj_na_stanje');
    await tap(find.text('Odustani'));

    // Bočni meni: Prosjek, Radnici, Stolovi.
    await tester.tap(find.byTooltip('Meni'));
    await settle();
    await _shot('11_meni');
    await tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('Prosjek')),
    );
    expect(find.textContaining('Zadnjih 30 dana:'), findsOneWidget);
    await _shot('12_prosjek');
    await go('Radnici');
    expect(find.text('Bakir'), findsOneWidget);
    await _shot('13_radnici');

    // Statistika konobara: klik na ime.
    await tap(find.text('Statistika').first);
    expect(find.text('Prodao iz narudžbi'), findsOneWidget);
    expect(find.text('1.843,50 KM'), findsOneWidget);
    expect(find.text('Manjak u predaji'), findsOneWidget);
    await _shot('13b_statistika_konobara');
    await scrollTo(find.text('Smjene koje je vodio'));
    expect(find.textContaining('manjak 10,00'), findsOneWidget);
    await _shot('13c_statistika_konobara_dalje');
    await tap(find.byType(BackButton));
    await tap(find.text('Novi radnik'));
    await withKeyboard();
    await _shot('14_radnik_dijalog');
    await tap(find.text('Odustani'));
    await go('Stolovi');
    expect(find.text('Obavještenja'), findsNothing, reason: 'za sada skriveno');
  });

  // Uzak telefon, dugo ime, lokal sa više konobara i kuhinjom: ime radnika je ranije
  // bilo istisnuto na jedno slovo po redu, a meni je ispadao sa ekrana.
  // Android 15+ crta aplikaciju i ispod sistemske trake (48 px sa tri dugmeta).
  testWidgets('zadnji radnik nije ispod sistemske trake', (tester) async {
    late Database db;
    late Repository repo;
    await tester.runAsync(() async {
      db = await openTestDb(isolate: false);
      repo = _MultiWaiterRepo(db);
      for (var i = 0; i < 9; i++) {
        await repo.addWorker(name: 'Radnik $i', pin: '111$i');
      }
    });
    addTearDown(() => tester.runAsync(db.close));
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    const bars = FakeViewPadding(top: 40, bottom: 48);
    tester.view.padding = bars;
    tester.view.viewPadding = bars;

    // Kao poslije tamnog početnog ekrana, koji traži svijetle ikone.
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
    await tester.pumpWidget(
      SankoMaterialApp(
        home: AdminScope(
          data: repo,
          child: const Scaffold(body: WorkersPage()),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    await tester.drag(find.text('Radnik 1'), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('Šef smjene').last).dy,
      lessThan(740 - 48),
    );
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('Radnici na uskom telefonu, tekst $scale×', (tester) async {
      late Database db;
      late Repository repo;
      await tester.runAsync(() async {
        db = await openTestDb(isolate: false);
        repo = _MultiWaiterRepo(db);
        await repo.addWorker(name: 'Amra Hadžimuratović', pin: '1111');
        await repo.addWorker(name: 'Bakir', pin: '2222');
        await repo.addWorker(
          name: 'Kemal',
          pin: '3333',
          role: WorkerRole.kuhar,
        );
      });
      addTearDown(() => tester.runAsync(db.close));
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(360, 740) * 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        SankoMaterialApp(
          home: AdminScope(
            data: repo,
            child: const Scaffold(body: WorkersPage()),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await _shot('16_radnici_uzak_$scale');

      expect(find.text('Šef smjene'), findsNWidgets(2));
      expect(tester.getSize(find.text('Bakir')).height, lessThan(40));
      expect(
        tester.getSize(find.text('Amra Hadžimuratović')).height,
        lessThan(70),
      );
      for (final menu in find.byTooltip('Još').evaluate()) {
        final box = menu.renderObject! as RenderBox;
        final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
        expect(right, lessThanOrEqualTo(360));
      }
    });

    testWidgets('kvadratić artikla ne prelama broj, tekst $scale×', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(360, 740) * 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final image = File('assets/brand/logo.png').readAsBytesSync();
      for (final withImages in [true, false]) {
        await tester.pumpWidget(
          SankoMaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => GridView(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: itemGridDelegate(
                    context,
                    withImages: withImages,
                  ),
                  children: [
                    ItemTile(
                      name: 'TOPLA ČOKOLADA',
                      color: Colors.teal,
                      image: withImages ? image : null,
                      value: '12',
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('telefon pita ko ga koristi, a konobar može preći na gazdu', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 844) * 2;
    final picked = <PhoneRole>[];

    await tester.pumpWidget(
      SankoMaterialApp(home: RoleScreen(onPick: picked.add)),
    );
    await tester.pumpAndSettle();
    await _shot('00_uloga');
    expect(find.text('Politika privatnosti'), findsOneWidget);
    await tester.tap(find.text('Gazda'));
    expect(picked, [PhoneRole.owner]);

    await tester.pumpWidget(
      PhoneRoleScope(
        switchTo: picked.add,
        child: const SankoMaterialApp(home: VenueCodeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await _shot('00b_kod_lokala');
    expect(find.text('Politika privatnosti'), findsOneWidget);
    await tester.tap(find.text('Gazda? Prijava e-mailom'));
    expect(picked, [PhoneRole.owner, PhoneRole.owner]);
  });

  testWidgets('računar nudi konobara i šank, pa gazdu', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    final picked = <PhoneRole>[];

    await tester.pumpWidget(
      SankoMaterialApp(home: RoleScreen(onPick: picked.add, desktop: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ko koristi ovaj računar?'), findsOneWidget);
    await tester.tap(find.text('Konobar i šank'));
    await tester.tap(find.text('Gazda'));
    expect(picked, [PhoneRole.waiter, PhoneRole.owner]);
  });
}
