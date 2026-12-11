import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/errors.dart';
import '../../data/models.dart';
import '../../data/orders.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'scope.dart';

/// Početni ekran konobara: jedna velika pločica za glavni posao (nova narudžba) i
/// manje pločice za ostalo, dvije u redu.
class HomeGrid extends StatelessWidget {
  const HomeGrid({super.key, this.hero, required this.tiles, this.footer});

  final Widget? hero;
  final List<Widget> tiles;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        if (hero != null) ...[hero!, const SizedBox(height: 12)],
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < tiles.length
                      ? tiles[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
        if (footer != null) ...[const SizedBox(height: 16), footer!],
      ],
    );
  }
}

/// Glavna pločica: puna boja, velik natpis.
class HeroTile extends StatelessWidget {
  const HeroTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.value,
  });

  /// Trenutno stanje gore desno (npr. „3/33”), umjesto strelice.
  final String? value;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.white24,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 18, 20),
          child: SizedBox(
            height: 132,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(icon, color: Colors.white, size: 26),
                    ),
                    const Spacer(),
                    if (value != null)
                      Text(
                        value!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          fontFeatures: tabularFigures,
                        ),
                      )
                    else
                      const Icon(Icons.arrow_forward, color: Colors.white70),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Manja pločica: bijela, ikonica u boji dijela posla.
class SmallTile extends StatelessWidget {
  const SmallTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.value,
  });

  /// Trenutno stanje gore desno, u boji dijela posla.
  final String? value;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WaiterColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: color.withValues(alpha: 0.12),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: SankoColors.line),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 18),
              if (value != null)
                Text(
                  value!,
                  style: TextStyle(
                    color: color,
                    fontSize: 22,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabularFigures,
                  ),
                ),
              Text(
                title,
                style: const TextStyle(
                  color: WaiterColors.text,
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(color: WaiterColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Brojke u tamnom zaglavlju: koliko je konobar prodao u smjeni i koliko njegovih
/// narudžbi još čeka. Osvježava se samo; bez mreže pokazuje crtice.
class HomeStats extends StatefulWidget {
  const HomeStats({super.key, required this.worker, required this.shiftId});

  final Worker worker;
  final String shiftId;

  @override
  State<HomeStats> createState() => _HomeStatsState();
}

class _HomeStatsState extends State<HomeStats> with WidgetsBindingObserver {
  List<Order>? _orders;
  Timer? _timer;
  ValueNotifier<int>? _changed;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Narudžba ili storno sa ovog telefona: odmah nove brojke.
      _changed = SyncScope.of(context).ordersChanged..addListener(_load);
      _load();
    });
    // Šank završava narudžbe na svom uređaju; to se vidi u roku od nekoliko sekundi.
    // Dok je drugi ekran preko početnog, provjera čeka; osim kad konobar čeka
    // jelo iz kuhinje, da mu se javi i dok kuca drugu narudžbu.
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final waitingKitchen =
          _orders?.any(
            (o) => o.hasKitchen && !o.isKitchenDone && !o.isCancelled,
          ) ??
          false;
      if (waitingKitchen || (ModalRoute.of(context)?.isCurrent ?? true)) {
        _load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changed?.removeListener(_load);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || _loading) return;
    _loading = true;
    try {
      await _fetch();
    } finally {
      _loading = false;
    }
  }

  Future<void> _fetch() async {
    try {
      final orders = await SyncScope.of(
        context,
      ).myShiftOrders(widget.worker, widget.shiftId);
      if (!mounted) return;
      final before = {for (final o in _orders ?? const <Order>[]) o.id: o};
      final ready = [
        for (final o in orders)
          if (before[o.id] case final b?
              when o.hasKitchen &&
                  o.isKitchenDone &&
                  !b.isKitchenDone &&
                  !o.isCancelled)
            o,
      ];
      setState(() => _orders = orders);
      if (ready.isNotEmpty) _kitchenReady(ready);
    } on SankoException {
      // Bez mreže ostaju zadnje brojke.
    }
  }

  /// Kuhinja je spremila jelo: konobar to čuje i vidi na bilo kom ekranu.
  void _kitchenReady(List<Order> ready) {
    unawaited(HapticFeedback.heavyImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 8),
          backgroundColor: ModeColors.ulaz,
          content: Row(
            children: [
              const Icon(Icons.restaurant, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  [
                    for (final o in ready)
                      'Jelo gotovo: ${o.title} · '
                          '${o.lines.where((l) => l.kitchen).map((l) => '${l.qty}× ${l.label}').join(', ')}',
                  ].join('\n'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    final sold = orders
        ?.where((o) => !o.isCancelled)
        .fold(0, (sum, o) => sum + o.total);
    final waiting = orders?.where((o) => !o.isCancelled && !o.isDone).length;
    final hasBar = SyncScope.of(context).hasBar;
    return Padding(
      padding: const EdgeInsets.only(top: 14, right: 12),
      child: Row(
        children: [
          Expanded(
            child: _Box(
              label: 'Prodano u smjeni',
              value: sold == null ? '–' : fmtKm(sold),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Box(
              label: hasBar ? 'Čeka na šanku' : 'Za posluživanje',
              value: waiting == null
                  ? '–'
                  : '$waiting ${plural(waiting, 'narudžba', 'narudžbe', 'narudžbi')}',
              color: (waiting ?? 0) > 0 ? SankoColors.waiting : Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.label,
    required this.value,
    this.color = Colors.white,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: SankoColors.navyRaised,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
