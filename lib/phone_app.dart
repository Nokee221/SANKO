import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_app.dart';
import 'app.dart';
import 'config.dart';
import 'data/db.dart';
import 'data/repository.dart';
import 'sync/supabase_waiter_backend.dart';
import 'sync/waiter_sync.dart';
import 'ui/admin/admin_session.dart';
import 'ui/role_screen.dart';
import 'update/app_updater.dart';
import 'update/update_frame.dart';
import 'waiter_app.dart';

const _roleKey = 'phone_role';

/// Aplikacija na telefonu: konobar unosi smjenu, a gazda na istoj aplikaciji
/// vidi sve što i na računaru. Izbor se pamti na telefonu.
///
/// Na računaru ([desktop]) je ista aplikacija: konobar i šank kucaju narudžbe i vode
/// smjenu kao na telefonu, a gazda ima puni admin panel sa bočnom trakom.
Future<void> runPhoneApp({bool desktop = false}) async {
  // Ekrani telefona su pravljeni za uspravan položaj.
  if (!desktop) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  final client = Supabase.instance.client;
  final repo = Repository(await openAppDatabase());
  final sync = WaiterSync(repo, SupabaseWaiterBackend(client, repo));
  await sync.init();
  final stored = await repo.meta(_roleKey);
  final app = PhoneApp(
    repo: repo,
    sync: sync,
    session: AdminSession(client),
    role: stored == null ? null : PhoneRole.values.byName(stored),
    desktop: desktop,
  );
  if (!isInstalledCopy) {
    runApp(app);
    return;
  }
  final support = await getApplicationSupportDirectory();
  final updater = AppUpdater(
    fetch: () async {
      final json = await client.rpc(
        'app_release',
        params: {'p_platform': 'windows'},
      );
      return json == null
          ? null
          : AppRelease.fromJson(json as Map<String, dynamic>);
    },
    shiftOpen: () async => await repo.openShift() != null,
    directory: Directory(p.join(support.path, 'azuriranje')),
    changes: repo,
  )..start();
  runApp(UpdateScope(updater: updater, child: app));
}

class PhoneApp extends StatefulWidget {
  const PhoneApp({
    super.key,
    required this.repo,
    required this.sync,
    required this.session,
    this.role,
    this.desktop = false,
  });

  final Repository repo;
  final WaiterSync sync;
  final AdminSession session;

  /// Zapamćen izbor; null pri prvom pokretanju.
  final PhoneRole? role;

  /// Računar umjesto telefona.
  final bool desktop;

  @override
  State<PhoneApp> createState() => _PhoneAppState();
}

class _PhoneAppState extends State<PhoneApp> {
  // Telefon na kojem je konobar već radio, prije ovog izbora, ostaje telefon konobara.
  late PhoneRole? _role =
      widget.role ??
      (widget.sync.venueCode != null
          ? PhoneRole.waiter
          : widget.session.signedIn
          ? PhoneRole.owner
          : null);

  Future<void> _set(PhoneRole role) async {
    setState(() => _role = role);
    await widget.repo.setMeta(_roleKey, role.name);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_role) {
      null => SankoMaterialApp(
        home: RoleScreen(onPick: _set, desktop: widget.desktop),
      ),
      PhoneRole.waiter => PhoneRoleScope(
        switchTo: _set,
        // I na računaru konobar kuca narudžbe; iz njih se računa prodano.
        child: WaiterApp(repo: widget.repo, sync: widget.sync),
      ),
      PhoneRole.owner => AdminApp(
        session: widget.session,
        mobile: !widget.desktop,
        onSwitchToWaiter: () => _set(PhoneRole.waiter),
      ),
    };
  }
}
