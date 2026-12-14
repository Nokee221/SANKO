// Google Play traži da politika privatnosti bude dostupna iz aplikacije.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/app.dart';
import 'package:sanko/ui/privacy_link.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  _Launcher(this.result);

  /// null: sistem baca grešku jer nema pregledača.
  final bool? result;
  final urls = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    return result ?? (throw PlatformException(code: 'ACTIVITY_NOT_FOUND'));
  }
}

void main() {
  Future<_Launcher> tap(WidgetTester tester, bool? result) async {
    final before = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = before);
    final launcher = _Launcher(result);
    UrlLauncherPlatform.instance = launcher;
    await tester.pumpWidget(
      const SankoMaterialApp(home: Scaffold(body: PrivacyLink())),
    );
    await tester.tap(find.text('Politika privatnosti'));
    await tester.pumpAndSettle();
    return launcher;
  }

  testWidgets('link otvara politiku privatnosti', (tester) async {
    final launcher = await tap(tester, true);
    expect(launcher.urls, ['https://fourthwave.info/sanko/privatnost.html']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final result in [false, null]) {
    testWidgets('bez pregledača se pokaže adresa ($result)', (tester) async {
      await tap(tester, result);
      expect(find.text('$privacyPolicyUrl'), findsOneWidget);
      await tester.tap(find.text('U redu'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}
