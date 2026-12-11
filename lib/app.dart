import 'package:flutter/material.dart';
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
      builder: isDevDb ? _devBanner : builder,
      home: UpdateFrame(child: home),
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
