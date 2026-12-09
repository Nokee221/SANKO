import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/app.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/data/orders.dart';
import 'package:sanko/data/repository.dart';
import 'package:sanko/ui/admin/obracun_page.dart';
import 'package:sanko/ui/admin/scope.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_backend.dart';
import 'support/shots.dart';

/// Lokalna baza nema narudžbi, pa ih ovdje daje test, kao što bi ih dao server.
class _WithOrders extends Repository {
  _WithOrders(super.db, {super.now});

  List<Order> orders = [];

  @override
  Future<List<Order>> itemOrders(List<Shift> shifts, String itemId) async => [
    for (final o in orders)
      if (o.lines.any((l) => l.itemId == itemId)) o,
  ];
}

void main() {
  late Database db;
  late _WithOrders repo;
  late String kola;

  /// Smjena 08–14 h; po brojanju je prodano 10 kola, a kucano 7 (+1 storno).
  Future<void> setUp(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
  }) async {
    final day = DateTime.now();
    DateTime at(int h, int m) => DateTime(day.year, day.month, day.day, h, m);
    await tester.runAsync(() async {
      if (shotsEnabled) await loadShotFonts();
      db = await openTestDb(isolate: false);
      var now = at(8, 0);
      repo = _WithOrders(db, now: () => now);
      await repo.addWorker(name: 'Amra', pin: '1111');
      await repo.addItem(
        name: 'KOLA',
        kind: ItemKind.stock,
        price: 350,
        initialQty: 77,
      );
      kola = (await repo.items()).single.id;
      final amra = (await repo.workerByPin('1111'))!;
      final s = await repo.startShift(amra.id);
      await repo.setClosingQty(s.id, kola, 67);
      now = at(14, 0);
      await repo.closeShift(s.id);
      Order order(int n, int h, int m, int qty, String who, {String? storno}) =>
          Order(
            id: 'o$n',
            number: n,
            workerName: who,
            createdAt: at(h, m),
            lines: [
              OrderLine(itemId: kola, name: 'KOLA', price: 350, qty: qty),
            ],
            cancelledAt: storno == null ? null : at(h, m + 5),
            cancelReason: storno,
          );
      repo.orders = [
        order(2, 9, 5, 2, 'Dino'),
        order(19, 10, 12, 3, 'Amra'),
        order(21, 10, 31, 1, 'Amra', storno: 'Gost odustao'),
        order(33, 13, 20, 2, 'Dino'),
      ];
    });
    addTearDown(() => db.close());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AdminScope(
        data: repo,
        child: const SankoMaterialApp(home: Scaffold(body: ObracunPage())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openKola(WidgetTester tester) async {
    await tester.tap(find.text('KOLA').first);
    await tester.pumpAndSettle();
  }

  testWidgets('klik na artikal u obračunu pokaže kada je i ko ga je kucao', (
    tester,
  ) async {
    await setUp(tester);
    await openKola(tester);

    await shot('historija_artikla_racunar');
    expect(find.text('Kucano'), findsOneWidget);
    expect(find.text('7 kom'), findsOneWidget, reason: 'storno se ne broji');
    expect(find.text('09:05'), findsWidgets);
    expect(find.text('13:20'), findsWidgets);
    expect(find.text('10–11h'), findsOneWidget);
    expect(find.text('Po satima'), findsOneWidget);
    expect(find.text('4 narudžbe'), findsOneWidget);
    expect(find.textContaining('Storno 10:36: Gost odustao'), findsOneWidget);
    expect(find.text('#19'), findsOneWidget);
    expect(
      find.textContaining('utrošeno 10 kom, a kucano 7 (razlika +3)'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Zatvori').last);
    await tester.pumpAndSettle();
    expect(find.text('Kucano'), findsNothing);
  });

  testWidgets('na telefonu se historija otvara odozdo', (tester) async {
    await setUp(tester, size: const Size(400, 860));
    await openKola(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    await shot('historija_artikla_telefon');
    expect(find.text('7 kom'), findsOneWidget);
  });

  testWidgets('bez kucanih narudžbi piše da je prodaja iz stanja', (
    tester,
  ) async {
    await setUp(tester);
    repo.orders = [];
    await openKola(tester);
    expect(
      find.textContaining('nema kucanih narudžbi. Prodaja (10 kom)'),
      findsOneWidget,
    );
  });
}
