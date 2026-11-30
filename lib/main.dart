import 'dart:io';

import 'package:flutter/material.dart';

import 'phone_app.dart';

/// Ista aplikacija na telefonu i na računaru: konobar i šank (kod lokala i PIN) ili gazda
/// (e-mail i lozinka). Na računaru gazda dobija admin panel sa bočnom trakom.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runPhoneApp(
    desktop: Platform.isWindows || Platform.isLinux || Platform.isMacOS,
  );
}
