import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Snimci ekrana se prave samo sa SANKO_SHOTS=1 i --update-goldens.
final shotsEnabled = Platform.environment['SANKO_SHOTS'] == '1';

/// Sa SANKO_DESKTOP=1 ekrani se snimaju u prozoru računara, u test/shots/racunar/.
final desktopShots = Platform.environment['SANKO_DESKTOP'] == '1';

/// Gustina snimaka telefona: 2 za Google Play, 3 za App Store (SANKO_SCALE=3).
final shotScale =
    double.tryParse(Platform.environment['SANKO_SCALE'] ?? '') ?? 2;

/// Ekran telefona, ili prozor na računaru.
void phoneScreen(WidgetTester tester) {
  if (desktopShots) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
  } else {
    tester.view.devicePixelRatio = shotScale;
    tester.view.physicalSize = const Size(390, 844) * shotScale;
  }
}

/// Učitava Manrope i ikone, da snimci izgledaju kao na telefonu.
Future<void> loadShotFonts() async {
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

Future<void> shot(String name) async {
  if (!shotsEnabled) return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile(
      desktopShots ? 'shots/racunar/$name.png' : 'shots/$name.png',
    ),
  );
}
