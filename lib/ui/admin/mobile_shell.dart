import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common.dart';
import '../privacy_link.dart';
import '../theme.dart';
import 'account.dart';
import 'admin_session.dart';
import 'admin_shell.dart';
import 'izvjestaj_page.dart';
import 'items_page.dart';
import 'obracun_page.dart';
import 'prosjek_page.dart';
import 'stanje_page.dart';
import 'tables_page.dart';
import 'widgets.dart';
import 'workers_page.dart';

/// Admin panel na telefonu gazde: iste stranice kao na računaru, sa bočnim menijem
/// koji se otvara dugmetom pored naslova stranice.
class MobileAdminShell extends StatefulWidget {
  const MobileAdminShell({
    super.key,
    required this.venueName,
    this.session,
    this.onSwitchToWaiter,
  });

  final String venueName;

  /// Prijava gazde: lokal, lozinka i odjava u meniju; null u testovima.
  final AdminSession? session;

  /// Prebacuje telefon na aplikaciju za konobara; null kad to nije moguće.
  final VoidCallback? onSwitchToWaiter;

  @override
  State<MobileAdminShell> createState() => _MobileAdminShellState();
}

class _MobileAdminShellState extends State<MobileAdminShell> {
  int _index = 0;

  // Stranica se učitava tek kad se prvi put otvori, pa ostaje kakva je bila
  // (izabran dan, mjesec) dok gazda prelazi sa jedne na drugu.
  final _opened = <int>{0};

  static const _pages = [
    (Icons.table_chart_outlined, 'Obračun'),
    (Icons.bar_chart_outlined, 'Izvještaj'),
    (Icons.insights_outlined, 'Prosjek'),
    (Icons.inventory_2_outlined, 'Stanje'),
    (Icons.local_bar_outlined, 'Artikli'),
    (Icons.people_outline, 'Radnici'),
    (Icons.table_restaurant_outlined, 'Stolovi'),
  ];

  Widget _page(int i) {
    final venueName = widget.venueName;
    return switch (i) {
      0 => ObracunPage(venueName: venueName),
      1 => IzvjestajPage(venueName: venueName),
      2 => const ProsjekPage(),
      3 => const StanjePage(),
      4 => const ItemsPage(),
      5 => const WorkersPage(),
      _ => const TablesPage(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: Drawer(
        width: 288,
        backgroundColor: SankoColors.navy,
        shape: const RoundedRectangleBorder(),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Builder(
            builder: (context) => _Menu(
              pages: _pages,
              index: _index,
              session: widget.session,
              onSwitchToWaiter: widget.onSwitchToWaiter,
              onSelect: (i) {
                Scaffold.of(context).closeDrawer();
                setState(() {
                  _index = i;
                  _opened.add(i);
                });
              },
            ),
          ),
        ),
      ),
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _opened.contains(i) ? _page(i) : const SizedBox.shrink(),
        ],
      ),
    );
  }
}

/// Bočni meni kao na računaru: lokal, stranice, pa nalog i odjava na dnu.
class _Menu extends StatelessWidget {
  const _Menu({
    required this.pages,
    required this.index,
    required this.onSelect,
    this.session,
    this.onSwitchToWaiter,
  });

  final List<(IconData, String)> pages;
  final int index;
  final ValueChanged<int> onSelect;
  final AdminSession? session;
  final VoidCallback? onSwitchToWaiter;

  @override
  Widget build(BuildContext context) {
    final session = this.session;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Logo(size: 40),
                SizedBox(width: 12),
                Text(
                  'Šanko',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
              ],
            ),
          ),
          if (session?.venue != null) ...[
            const SizedBox(height: 18),
            VenueCard(session: session!),
          ],
          const SizedBox(height: 20),
          for (final (i, (icon, label)) in pages.indexed)
            AdminNavItem(
              icon: icon,
              label: label,
              selected: i == index,
              onTap: () => onSelect(i),
            ),
          if (session != null) ...[
            const SizedBox(height: 16),
            const Divider(color: Colors.white24),
            const SizedBox(height: 8),
            if (onSwitchToWaiter != null)
              AdminNavItem(
                icon: Icons.phone_android_outlined,
                label: 'Aplikacija za konobara',
                selected: false,
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: 'Prebaciti na aplikaciju za konobara?',
                    action: 'Prebaci',
                    content: const Text(
                      'Bićete odjavljeni kao gazda. Konobar se prijavljuje kodom lokala i PIN-om.',
                    ),
                  );
                  if (!ok) return;
                  await session.signOut();
                  onSwitchToWaiter!();
                },
              ),
            AdminNavItem(
              icon: Icons.key_outlined,
              label: 'Promijeni lozinku',
              selected: false,
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => PasswordDialog(session: session),
              ),
            ),
            AdminNavItem(
              icon: Icons.privacy_tip_outlined,
              label: 'Politika privatnosti',
              selected: false,
              onTap: () => openPrivacyPolicy(context),
            ),
            AdminNavItem(
              icon: Icons.logout,
              label: 'Odjava',
              selected: false,
              onTap: () async {
                final ok = await confirm(
                  context,
                  title: 'Odjaviti se?',
                  action: 'Odjavi se',
                  content: const Text(
                    'Za ponovnu prijavu trebaju e-mail i lozinka.',
                  ),
                );
                if (ok) await session.signOut();
              },
            ),
            if (session.email != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Text(
                  session.email!,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
