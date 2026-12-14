import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sanko/app.dart';
import 'package:sanko/update/app_updater.dart';
import 'package:sanko/update/update_frame.dart';
import 'package:sanko/verzija.dart';

void main() {
  final bytes = utf8.encode('instaler 1.2.0');
  final goodHash = sha256.convert(bytes).toString();

  late Directory dir;
  late ValueNotifier<bool> shift;
  late List<int> served;
  late int downloads;
  late List<File> launched;
  AppRelease? release;

  AppRelease make({String version = '1.2.0', String? min, String? url}) =>
      AppRelease(
        version: version,
        minVersion: min,
        url: Uri.parse(url ?? 'https://primjer.test/SankoSetup.exe'),
        sha256: goodHash,
      );

  AppUpdater newUpdater({String current = '1.1.0'}) => AppUpdater(
    current: current,
    fetch: () async => release,
    shiftOpen: () async => shift.value,
    changes: shift,
    directory: dir,
    download: (_, target) async {
      downloads++;
      await target.writeAsBytes(served);
    },
    launch: (file) async => launched.add(file),
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sanko_azuriranje');
    shift = ValueNotifier(false);
    served = bytes;
    downloads = 0;
    launched = [];
    release = make();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('verzija u kodu je ista kao u pubspec.yaml', () {
    final line = File(
      'pubspec.yaml',
    ).readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':').last.trim().split('+').first, appVersion);
  });

  test('verzije se porede po brojevima', () {
    expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('1.1.0', '1.1.0'), 0);
    expect(compareVersions('1.1.9', '2.0.0'), lessThan(0));
  });

  test('novija verzija se skine jednom, ponudi i instalira', () async {
    final updater = newUpdater();
    await updater.check();
    await updater.check();
    expect(updater.offer?.version, '1.2.0');
    expect(downloads, 1);

    await updater.install();
    expect(p.basename(launched.single.path), 'SankoSetup-1.2.0.exe');
  });

  test('ista, starija ili neobjavljena verzija se ne nudi', () async {
    for (final r in [make(version: '1.1.0'), make(version: '1.0.9'), null]) {
      release = r;
      final updater = newUpdater();
      await updater.check();
      expect(updater.offer, isNull);
    }
    expect(downloads, 0);
  });

  test('povučeno izdanje se prestaje nuditi', () async {
    final updater = newUpdater();
    await updater.check();
    release = null;
    await updater.check();
    expect(updater.offer, isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('fajl sa pogrešnim zbirom se briše i ne nudi', () async {
    served = utf8.encode('nešto drugo');
    final updater = newUpdater();
    await updater.check();
    expect(updater.offer, isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('adresa bez https se odbija', () async {
    release = make(url: 'http://primjer.test/SankoSetup.exe');
    final updater = newUpdater();
    await updater.check();
    expect(updater.offer, isNull);
    expect(downloads, 0);
  });

  test(
    'instaler promijenjen na disku se ne pokreće, nego skida opet',
    () async {
      final updater = newUpdater();
      await updater.check();
      File(
        p.join(dir.path, 'SankoSetup-1.2.0.exe'),
      ).writeAsStringSync('zamjena');
      await updater.install();
      expect(launched, isEmpty);
      expect(updater.error, isNotNull);
      expect(downloads, 2);

      await updater.install();
      expect(launched, hasLength(1));
    },
  );

  test('dok je smjena otvorena ne nudi se i ne instalira', () async {
    shift.value = true;
    final updater = newUpdater();
    addTearDown(updater.dispose);
    // Provjera radi sa pravim fajlovima, pa se čeka njen kraj, a ne određeno vrijeme.
    final checked = Completer<void>();
    updater.addListener(() {
      if (!checked.isCompleted) checked.complete();
    });
    updater.start();
    await checked.future;
    await pumpEventQueue();
    expect(downloads, 1);
    expect(updater.offer, isNull);
    await updater.install();
    expect(launched, isEmpty);

    shift.value = false;
    await pumpEventQueue();
    expect(updater.offer?.version, '1.2.0');
  });

  test(
    '„Kasnije” sklanja ponudu do sljedeće provjere, obavezna ostaje',
    () async {
      final updater = newUpdater();
      await updater.check();
      updater.postpone();
      expect(updater.offer, isNull);
      await updater.check();
      expect(updater.offer, isNotNull);

      release = make(min: '1.2.0');
      await updater.check();
      updater.postpone();
      expect(updater.required, isTrue);
      expect(updater.offer, isNotNull);
    },
  );

  testWidgets('traka se pokaže, a ukucani tekst ostaje', (tester) async {
    final updater = newUpdater();
    await tester.pumpWidget(
      UpdateScope(
        updater: updater,
        child: const SankoMaterialApp(home: Scaffold(body: TextField())),
      ),
    );
    await tester.enterText(find.byType(TextField), 'gazda@primjer.ba');
    expect(find.text('Ažuriraj'), findsNothing);

    await tester.runAsync(updater.check);
    await tester.pump();
    expect(find.text('Nova verzija 1.2.0 je spremna'), findsOneWidget);
    expect(find.text('gazda@primjer.ba'), findsOneWidget);

    await tester.tap(find.text('Kasnije'));
    await tester.pump();
    expect(find.text('Ažuriraj'), findsNothing);
  });

  testWidgets('obavezno ažuriranje nema „Kasnije”', (tester) async {
    release = make(min: '1.2.0');
    final updater = newUpdater();
    await tester.runAsync(updater.check);
    await tester.pumpWidget(
      UpdateScope(
        updater: updater,
        child: const SankoMaterialApp(home: Scaffold(body: TextField())),
      ),
    );
    expect(find.text('Ažuriraj'), findsOneWidget);
    expect(find.text('Kasnije'), findsNothing);
  });
}
