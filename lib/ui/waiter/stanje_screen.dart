import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../domain/obracun.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'item_tile.dart';
import 'number_pad.dart';
import 'predaja_screen.dart';
import 'scope.dart';
import 'ulaz_screen.dart';

/// Stanje na kraju smjene, po načinu rada lokala:
///  * obračun: konobar prebroji koliko je ostalo na šanku (kafa i točeno: prodane
///    porcije), kao u staroj verziji;
///  * kasa: prodano je već popunjeno iz narudžbi od početka smjene; konobar
///    pregleda i po potrebi ispravi.
/// Zatim slijede predaja i zaključenje.
/// Zatvara se sa `true` ako je smjena zaključena.
class StanjeScreen extends StatefulWidget {
  const StanjeScreen({super.key, required this.shiftId});

  final String shiftId;

  @override
  State<StanjeScreen> createState() => _StanjeScreenState();
}

class _StanjeScreenState extends State<StanjeScreen> {
  bool _onlyMissing = false;

  /// Kasa: prodano se puni iz narudžbi. Obračun, i računar bez narudžbi: roba se
  /// broji. Null dok se način rada ne pročita.
  bool? _kasa;
  bool get _fromOrders => _kasa ?? false;

  /// Učitavanje narudžbi je u toku.
  bool _loadingOrders = false;

  /// Zašto narudžbe nisu učitane; null kad jesu.
  String? _ordersError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _start();
    }
  }

  Future<void> _start() async {
    final orders = WaiterOptions.ordersOf(context);
    final kasa = orders && await SyncScope.of(context).salesFromOrders();
    if (!mounted) return;
    setState(() => _kasa = kasa);
    if (kasa) {
      _loadOrders();
      // Narudžbe sa drugih uređaja stižu i dok je STANJE otvoreno.
      _timer = Timer.periodic(
        const Duration(seconds: 20),
        (_) => _loadOrders(quiet: true),
      );
      _lifecycle = AppLifecycleListener(
        onResume: () => _loadOrders(quiet: true),
      );
    }
  }

  bool _started = false;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  /// Povlači narudžbe od početka smjene sa servera i upisuje ih kao prodano.
  /// Sa [quiet] se ne prikazuje učitavanje, da tabela ne treperi.
  Future<void> _loadOrders({bool quiet = false}) async {
    if (_loadingOrders) return;
    if (quiet) {
      final error = await SyncScope.of(context).loadOrdered(widget.shiftId);
      if (mounted && error != _ordersError) {
        setState(() => _ordersError = error);
      }
      return;
    }
    setState(() => _loadingOrders = true);
    final error = await SyncScope.of(context).loadOrdered(widget.shiftId);
    if (!mounted) return;
    setState(() {
      _loadingOrders = false;
      _ordersError = error;
    });
  }

  /// Konobar upisuje koliko je prodao, a ostatak je stanje + ulaz − prodano. Kod kafe
  /// i točenog pića upisuje porcije, a grami ili mililitri se oduzmu sami. Uz narudžbe
  /// ovo je ispravka; "Obriši unos" vraća prodano iz narudžbi.
  Future<void> _edit(
    ObracunLine line,
    ({int ordered, bool manual})? ordered,
  ) async {
    final counter = line.kind == ItemKind.counter;
    // Obračun: komadi se broje (koliko je ostalo), kafa i točeno u porcijama.
    if (!_fromOrders && !counter) {
      final result = await showQtyPad(
        context,
        mode: 'Ostalo na šanku',
        itemName: line.name,
        color: ModeColors.stanje,
        hint: line.received == 0
            ? 'Bilo na šanku ${line.total}'
            : 'Bilo na šanku ${line.total} (${line.opening} + ulaz ${line.received})',
        initial: line.closing,
      );
      if (result == null || !mounted) return;
      // Više nego što je bilo daje minus u iznosu; upozori odmah, ne tek na predaji
      // (bug 23 iz izvještaja 07.12.).
      if (result.value case final value? when value > line.total) {
        final ok = await confirm(
          context,
          title: 'Više nego što je bilo?',
          action: 'Upiši ipak',
          color: ModeColors.stanje,
          content: Text(
            '${line.name}: bilo je ${line.total}'
            '${line.received == 0 ? '' : ' (${line.opening} + ulaz ${line.received})'}, '
            'a upisano je $value.\n\nDa li je stigla roba koja nije upisana u ULAZ? '
            'Tada je prvo upišite u ULAZ. Inače provjerite brojanje: ovako je '
            'prodano manje od nule, pa iznos ide u minus.',
          ),
        );
        if (!ok || !mounted) return;
      }
      await guard(
        context,
        () => RepoScope.of(
          context,
        ).setClosingQty(widget.shiftId, line.itemId, result.value),
      );
      return;
    }
    final stock = counter
        ? '${fmtKm(line.price)} po porciji · na zalihi ${fmtQty(line.total, line.unit)} '
              '(${fmtPortion(line.portion, line.unit)} po porciji)'
        : line.received == 0
        ? '${fmtKm(line.price)} po komadu · na šanku ${line.total}'
        : '${fmtKm(line.price)} po komadu · na šanku ${line.total} '
              '(${line.opening} + ulaz ${line.received})';
    final result = await showQtyPad(
      context,
      mode: counter ? 'Prodano porcija' : 'Prodano',
      itemName: line.name,
      color: ModeColors.stanje,
      hint: ordered == null ? stock : '$stock · iz narudžbi ${ordered.ordered}',
      initial: line.consumed,
    );
    if (result == null || !mounted) return;
    await guard(
      context,
      () => RepoScope.of(
        context,
      ).setSoldQty(widget.shiftId, line.itemId, result.value),
    );
  }

  /// Kad je sve uneseno, ide se na predaju; tamo se smjena zaključuje. Uz narudžbe se
  /// prije toga povuku i one poslane dok je ekran bio otvoren.
  Future<void> _toHandover() async {
    if (_fromOrders) {
      final repo = RepoScope.of(context);
      final before = await repo.orderedForShift(widget.shiftId);
      if (!mounted) return;
      await _loadOrders();
      final after = await repo.orderedForShift(widget.shiftId);
      if (!mounted) return;
      // Nova narudžba je promijenila prodano: konobar prvo vidi novo stanje.
      final same =
          before.length == after.length &&
          after.entries.every((e) => before[e.key]?.ordered == e.value.ordered);
      if (!same) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Stigle su nove narudžbe; prodano je osvježeno.'),
          ),
        );
        return;
      }
    }
    if (!mounted) return;
    final closed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PredajaScreen(shiftId: widget.shiftId)),
    );
    if (closed == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    if (_kasa == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Loader<
      (
        Obracun,
        Map<String, Uint8List>,
        Map<String, ({int ordered, bool manual})>,
      )
    >(
      load: (repo) async => (
        await repo.obracunForShift(widget.shiftId),
        await repo.lineImages(widget.shiftId),
        await repo.orderedForShift(widget.shiftId),
      ),
      builder: (context, loaded) {
        final (obracun, images, ordered) = loaded;
        final lines = obracun.lines;
        final missing = lines.where((l) => l.closing == null).length;
        final shown = _onlyMissing
            ? lines.where((l) => l.closing == null).toList()
            : lines;
        final notice = !_fromOrders
            ? null
            : _loadingOrders
            ? 'Učitavaju se narudžbe…'
            : _ordersError ??
                  (missing > 0
                      ? 'Za artikle bez broja naručeno je više nego što je bilo na '
                            'stanju. Neka gazda doda robu u Artiklima (Dodaj na '
                            'stanje), pa osvježite; ili upišite prodano.'
                      : null);
        return ModeScaffold(
          title: 'Stanje',
          subtitle: _fromOrders
              ? 'Prodano iz narudžbi; provjerite i potvrdite'
              : 'Koliko je ostalo na kraju smjene',
          icon: Icons.fact_check_outlined,
          color: ModeColors.stanje,
          bottom: ModeButton(
            color: ModeColors.stanje,
            onPressed: missing > 0 ? null : _toHandover,
            label: missing > 0 ? 'Još $missing za unijeti' : 'Dalje: predaja',
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Uneseno ${lines.length - missing} od ${lines.length}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ),
                        FilterChip(
                          label: const Text('Samo neuneseno'),
                          selected: _onlyMissing,
                          showCheckmark: false,
                          backgroundColor: WaiterColors.surface,
                          selectedColor: ModeColors.stanje.withValues(
                            alpha: 0.3,
                          ),
                          side: BorderSide(
                            color: _onlyMissing
                                ? ModeColors.stanje
                                : WaiterColors.line,
                          ),
                          shape: const StadiumBorder(),
                          onSelected: (v) => setState(() => _onlyMissing = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: lines.isEmpty
                          ? 0
                          : (lines.length - missing) / lines.length,
                      color: ModeColors.stanje,
                      backgroundColor: WaiterColors.raised,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Šank po unesenom stanju',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: WaiterColors.muted,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Text(
                          fmtKm(obracun.sank),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (notice != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Icon(
                        _loadingOrders ? Icons.sync : Icons.info_outline,
                        size: 18,
                        color: ModeColors.stanje,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          notice,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  color: ModeColors.stanje,
                  onRefresh: () async {
                    await refreshWithMessage(context, quiet: true);
                    if (_fromOrders && context.mounted) await _loadOrders();
                  },
                  child: GridView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    gridDelegate: itemGridDelegate(
                      context,
                      withImages: images.isNotEmpty,
                    ),
                    children: [
                      for (final l in shown)
                        ItemTile(
                          name: l.name,
                          image: images[l.itemId],
                          color: ModeColors.stanje,
                          value: _fromOrders || l.kind == ItemKind.counter
                              ? l.consumed?.toString()
                              : l.closing?.toString(),
                          note:
                              _fromOrders &&
                                  (ordered[l.itemId]?.manual ?? false)
                              ? 'ispravljeno'
                              : l.kind == ItemKind.counter
                              ? 'prodane porcije'
                              : null,
                          onTap: () => _edit(l, ordered[l.itemId]),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
