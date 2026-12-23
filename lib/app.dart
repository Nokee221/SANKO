import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config.dart';
import 'ui/theme.dart';
import 'update/update_frame.dart';
import 'verzija.dart';

/// Zajednički okvir obje aplikacije: tema i bosanski jezik.
class SankoMaterialApp extends StatelessWidget {
  const SankoMaterialApp({super.key, required this.home, this.builder});

  final Widget home;
  final TransitionBuilder? builder;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Šanko',
      debugShowCheckedModeBanner: false,
      locale: const Locale('bs'),
      supportedLocales: const [Locale('bs')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: sankoTheme(),
      builder: _frame,
      home: UpdateFrame(child: home),
    );
  }

  /// Tamne ikone sistemskih traka na svijetloj pozadini. Ekrani sa tamnim vrhom traže
  /// svijetle; bez ovoga bi one ostale i poslije njih, nevidljive na svijetlom.
  static final _systemBars = SystemUiOverlayStyle.dark.copyWith(
    systemNavigationBarColor: SankoColors.paper,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  Widget _frame(BuildContext context, Widget? child) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _systemBars,
      child: isDevDb
          ? _devBanner(context, child)
          : builder?.call(context, child) ?? child!,
    );
  }

  /// Traka „DEV” sa verzijom u uglu, da se testna verzija nikad ne pobrka sa produkcijom.
  Widget _devBanner(BuildContext context, Widget? child) {
    final inner = builder?.call(context, child) ?? child!;
    return Banner(
      message: 'DEV $appVersion',
      location: BannerLocation.topEnd,
      color: Colors.deepOrange,
      child: inner,
    );
  }
}
