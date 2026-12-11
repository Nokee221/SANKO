import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Boje aplikacije: tamnoplava podloga i mesing za ulazne ekrane i zaglavlja,
/// svijetla neutralna podloga za rad.
abstract final class SankoColors {
  static const navy = Color(0xFF0F1B33);

  /// Izdignuta površina na tamnoj podlozi.
  static const navyRaised = Color(0xFF1B2A4A);
  static const brass = Color(0xFFC9A45C);
  static const paper = Color(0xFFF3F5F8);
  static const line = Color(0xFFE1E5EC);
  static const ink = Color(0xFF131A26);
  static const muted = Color(0xFF5F6878);

  /// Stanja slanja na tamnoj podlozi.
  static const ok = Color(0xFF6FCF97);
  static const waiting = Color(0xFFF2B84B);

  /// Zarada (prodajna minus nabavna) i upozorenje u tekstu na bijeloj podlozi.
  static const profit = Color(0xFF1E7A4C);
  static const warnText = Color(0xFF9A6200);
  static const failed = Color(0xFFFF8A80);
}

/// Boje aplikacije konobara: bijele kartice na svijetloj podlozi, tamnoplava
/// zaglavlja i mesing kao naglasak.
abstract final class WaiterColors {
  static const bg = SankoColors.paper;

  /// Kartice i pločice.
  static const surface = Colors.white;

  /// Polja za unos i tipke.
  static const raised = Color(0xFFEDF0F5);
  static const line = SankoColors.line;
  static const text = SankoColors.ink;
  static const muted = SankoColors.muted;
  static const brass = SankoColors.brass;

  /// Mesing dovoljno taman za tekst na bijelom.
  static const brassText = Color(0xFF9A7632);
}

/// Brojevi iste širine, da se količine i iznosi ne pomjeraju dok se mijenjaju.
const tabularFigures = [FontFeature.tabularFigures()];

ThemeData sankoTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: SankoColors.navy).copyWith(
    primary: SankoColors.navy,
    onPrimary: Colors.white,
    secondary: SankoColors.brass,
    surface: Colors.white,
    onSurface: SankoColors.ink,
    onSurfaceVariant: SankoColors.muted,
    outlineVariant: SankoColors.line,
  );
  final button = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );
  // Stil dugmeta zamjenjuje podrazumijevani, pa mora ponijeti i font platforme.
  final buttonText = Typography.material2021(platform: defaultTargetPlatform)
      .black
      .labelLarge!
      .copyWith(
        fontFamily: 'Manrope',
        fontSize: 17,
        fontWeight: FontWeight.w700,
      );
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: SankoColors.line),
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Manrope',
    colorScheme: scheme,
    scaffoldBackgroundColor: SankoColors.paper,
    // Meniji: bijela podloga, zaobljeni uglovi i tanka ivica umjesto sive nijanse.
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: SankoColors.line),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: SankoColors.paper,
      foregroundColor: SankoColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: button, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: button,
        side: const BorderSide(color: SankoColors.line),
        foregroundColor: SankoColors.ink,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: SankoColors.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      // Na telefonu dijalog zauzima skoro cijelu širinu ekrana.
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: const BorderSide(color: SankoColors.navy, width: 1.5),
      ),
    ),
    dividerTheme: const DividerThemeData(color: SankoColors.line, space: 1),
    // Kratke poruke: tamnoplava pločica iznad dna ekrana, zaobljena, sa mesinganim
    // dugmetom; ne stoje preko cijele širine kao siva traka.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SankoColors.navy,
      contentTextStyle: const TextStyle(
        fontFamily: 'Manrope',
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      actionTextColor: SankoColors.brass,
      elevation: 4,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
