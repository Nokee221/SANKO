import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/errors.dart';
import '../../data/kasa.dart';
import '../../data/models.dart';
import '../../data/orders.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'home_tiles.dart';
import 'narudzba_screen.dart';
import 'scope.dart';
import 'waiter_gate.dart';

/// Konobar čiji telefon ne vodi smjenu. U kasa načinu: ulazi u smjenu koju vodi šef,
/// čeka sljedeću smjenu, ili čeka da šef otvori smjenu. Inače (ili bez interneta)
/// ostaje kao prije: započni smjenu ili čekaj da je drugi zaključi.
class KasaGate extends StatefulWidget {
  const KasaGate({super.key, required this.worker, required this.local});

  final Worker worker;

  /// Otvorena smjena na ovom telefonu, koju vodi drugi radnik; null kad je nema.
  final Shift? local;

  @override
  State<KasaGate> createState() => _KasaGateState();
}

class _KasaGateState extends State<KasaGate> {
  VenueShift? _shift;
  bool _loaded = false;
  bool _busy = false;
  Timer? _timer;

  /// Smjena za koju je konobar rekao da nije njegova; čeka sljedeću.
  String? _skipped;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // Dok čeka šefa ili sljedeću smjenu, ekran se sam osvježava.
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_waiting) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Dok nema otvorene smjene, ekran se sam osvježava i za šefa: smjenu je možda
  /// otvorio drugi radnik (zamjena) na svom telefonu (bug 6 iz izvještaja 07.12.).
  bool get _waiting {
    final s = _shift;
    if (s == null || !s.kasaMode) return false;
    if (!s.isOpen) return true;
    return s.member == null && _skipped == s.shiftId;
  }

  Future<void> _load() async {
    final shift = await SyncScope.of(context).venueShift(widget.worker);
    if (!mounted) return;
    setState(() {
      _shift = shift;
      _loaded = true;
    });
  }

  Future<void> _join() async {
    final sync = SyncScope.of(context);
    setState(() => _busy = true);
    try {
      final shift = await sync.joinShift(widget.worker);
      if (mounted) setState(() => _shift = shift);
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Šefa nema (ni gazde da ga označi): konobar otvara smjenu kao zamjena.
  Future<void> _standIn() async {
    final sync = SyncScope.of(context);
    final ok = await confirm(
      context,
      title: 'Otvoriti smjenu kao zamjena šefa?',
      action: 'Otvori smjenu',
      color: ModeColors.stanje,
      content: const Text(
        'Vi vodite ovu smjenu: brojite stanje i pare. Gazda u obračunu vidi da je '
        'smjenu vodila zamjena šefa.\n\nOvo važi samo za ovu smjenu. Ako šef ipak '
        'dođe, on je preuzme, a vi ostajete u smjeni kao konobar.',
      ),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await sync.startShift(widget.worker, standIn: true);
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final shift = _shift;
    if (shift == null || !shift.kasaMode) return _classic();
    if (!shift.isOpen) {
      return shift.canLead
          ? StartShiftView(worker: widget.worker, onRefresh: _load)
          : _message(
              'Nema otvorene smjene',
              'Smjenu otvara šef smjene. Kad je otvori, ovdje se pojavi '
                  'dugme za ulazak.',
              action: Padding(
                padding: const EdgeInsets.only(top: 18),
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : _standIn,
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Šefa danas nema: otvaram kao zamjena'),
                ),
              ),
            );
    }
    if (shift.chief) return _classic();
    if (shift.member == null) {
      if (_skipped == shift.shiftId) {
        return _message(
          'Čeka se sljedeća smjena',
          'Smjenu ${shift.seq} vodi ${shift.chiefName}. Kad je zaključi, '
              'ovdje se pojavi sljedeća smjena.',
          action: TextButton(
            onPressed: () => setState(() => _skipped = null),
            child: const Text('Ipak sam u ovoj smjeni'),
          ),
        );
      }
      return _joinView(shift);
    }
    return MemberHome(worker: widget.worker, shift: shift, onChanged: _load);
  }

  /// Šef smjene preuzima smjenu koju vodi drugi radnik, bez ulaska kao konobar.
  Future<void> _takeOver(VenueShift shift) =>
      takeOverShift(context, widget.worker, shift, _load);

  /// Lokal bez kasa načina, bez interneta, ili šef čiji telefon ne vodi smjenu.
  Widget _classic() {
    final local = widget.local;
    return local == null
        ? StartShiftView(worker: widget.worker)
        : BlockedView(shift: local);
  }

  Widget _message(String title, String text, {Widget? action}) {
    return Scaffold(
      body: Column(
        children: [
          WaiterHeader(
            name: widget.worker.name,
            onRefresh: _load,
            children: [
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.hourglass_top,
                      size: 48,
                      color: WaiterColors.muted,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        color: WaiterColors.text,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Osvježi'),
                    ),
                    ?action,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _joinView(VenueShift shift) {
    return Scaffold(
      body: Column(
        children: [
          WaiterHeader(
            name: widget.worker.name,
            onRefresh: _load,
            children: [
              const SizedBox(height: 10),
              Text(
                'Smjena ${shift.seq} · vodi je ${shift.chiefLabel} '
                'od ${fmtTime(shift.openedAt!)}',
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Radite li u ovoj smjeni? Stanje i pare broji šef smjene, '
                        'a vi kucate narudžbe i na kraju završite svoju smjenu.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          color: WaiterColors.text,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 62,
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ModeColors.narudzba,
                            textStyle: const TextStyle(
                              fontFamily: 'Manrope',
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: _busy ? null : _join,
                          icon: const Icon(Icons.group_add_outlined),
                          label: Text('Uđi u smjenu ${shift.seq}'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 54,
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _skipped = shift.shiftId),
                          child: const Text(
                            'Ja sam u sljedećoj smjeni',
                            style: TextStyle(fontSize: 17),
                          ),
                        ),
                      ),
                      if (shift.canLead) ...[
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _busy ? null : () => _takeOver(shift),
                          icon: const Icon(Icons.swap_horiz),
                          label: Text(
                            'Preuzmi vođenje smjene '
                            '(sada: ${shift.chiefName})',
                            style: const TextStyle(fontSize: 16),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Šef smjene preuzima smjenu: od sada je vodi njegov telefon, a dosadašnji šef
/// ostaje u smjeni kao konobar. Poslije preuzimanja se zove [onChanged].
Future<void> takeOverShift(
  BuildContext context,
  Worker worker,
  VenueShift shift,
  VoidCallback onChanged,
) async {
  final sync = SyncScope.of(context);
  final ok = await confirm(
    context,
    title: 'Preuzeti šefa smjene?',
    action: 'Preuzmi',
    color: ModeColors.stanje,
    content: Text(
      'Od sada vi vodite stanje i brojite pare smjene ${shift.seq}, a '
      '${shift.chiefName} ostaje u smjeni kao konobar.\n\n'
      'Ako je ${shift.chiefName} upisivao ulaz ili rashod, neka prvo provjeri '
      'da je sve poslano.',
    ),
  );
  if (!ok || !context.mounted) return;
  final taken = await guard(
    context,
    () => sync.takeOverShift(worker, shift.shiftId!),
  );
  if (taken) onChanged();
}

/// Početni ekran konobara u šefovoj smjeni: narudžba i moja smjena; konobar kojeg
/// je gazda označio kao šefa može i preuzeti smjenu.
class MemberHome extends StatelessWidget {
  const MemberHome({
    super.key,
    required this.worker,
    required this.shift,
    required this.onChanged,
  });

  final Worker worker;
  final VenueShift shift;

  /// Poslije završetka ili preuzimanja se stanje smjene ponovo učitava.
  final VoidCallback onChanged;

  /// Konobar koji je svoju smjenu završio greškom vraća se u nju (bug 7).
  Future<void> _rejoin(BuildContext context) async {
    final sync = SyncScope.of(context);
    final ok = await confirm(
      context,
      title: 'Vratiti se u smjenu ${shift.seq}?',
      action: 'Vrati me',
      color: ModeColors.narudzba,
      content: const Text(
        'Ponovo kucate narudžbe u ovoj smjeni, a na kraju opet kliknete '
        '„Završi moju smjenu”.',
      ),
    );
    if (!ok || !context.mounted) return;
    String? error;
    try {
      final now = await sync.joinShift(worker);
      // Server bez migracije 20261208010000 ne vraća završenog konobara.
      if (now.member?.finished ?? false) {
        error =
            'Server još ne dozvoljava povratak u smjenu. Javite gazdi da vas '
            'šef smjene ili gazda vrati.';
      }
    } on SankoException catch (e) {
      error = e.message;
    }
    if (!context.mounted) return;
    if (error != null) await showError(context, error);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final member = shift.member!;
    final finished = member.finished;
    return Scaffold(
      body: Column(
        children: [
          WaiterHeader(
            name: worker.name,
            children: [
              const SizedBox(height: 6),
              Text(
                finished
                    ? 'Smjena ${shift.seq} · završili ste u '
                          '${fmtTime(member.finishedAt!)}'
                    : 'Smjena ${shift.seq} · vodi je ${shift.chiefLabel}',
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
              HomeStats(worker: worker, shiftId: shift.shiftId!),
            ],
          ),
          ReadableExpanded(
            child: SafeArea(
              top: false,
              child: HomeGrid(
                hero: finished
                    ? null
                    : HeroTile(
                        title: 'Nova narudžba',
                        subtitle: SyncScope.of(context).hasBar
                            ? 'Kucanje za stolom, šalje se na šank'
                            : 'Kucanje za stolom; gotove označavate sami',
                        icon: Icons.receipt_long_outlined,
                        color: ModeColors.narudzba,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => NarudzbaScreen(
                              worker: worker,
                              shiftId: shift.shiftId,
                            ),
                          ),
                        ),
                      ),
                tiles: [
                  SmallTile(
                    title: 'Moje narudžbe',
                    subtitle: 'U toku, gotove, storno',
                    icon: Icons.list_alt_outlined,
                    color: ModeColors.narudzba,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MojeNarudzbeScreen(
                          worker: worker,
                          shiftId: shift.shiftId,
                        ),
                      ),
                    ),
                  ),
                  SmallTile(
                    title: 'Moja smjena',
                    subtitle: finished
                        ? 'Šta ste prodali'
                        : 'Prodaja i završetak',
                    icon: Icons.fact_check_outlined,
                    color: ModeColors.stanje,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              MojaSmjenaScreen(worker: worker, shift: shift),
                        ),
                      );
                      onChanged();
                    },
                  ),
                ],
                footer: finished
                    ? TextButton.icon(
                        onPressed: () => _rejoin(context),
                        icon: const Icon(Icons.undo),
                        label: const Text(
                          'Završio sam greškom: vrati me u smjenu',
                          style: TextStyle(fontSize: 16),
                        ),
                      )
                    : shift.canLead
                    ? TextButton.icon(
                        onPressed: () =>
                            takeOverShift(context, worker, shift, onChanged),
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text(
                          'Ja sam šef ove smjene: preuzmi',
                          style: TextStyle(fontSize: 16),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Konobar u šefovoj smjeni: šta je prodao, i završetak smjene. Pare ne broji;
/// njih broji šef za cijelu smjenu.
class MojaSmjenaScreen extends StatefulWidget {
  const MojaSmjenaScreen({
    super.key,
    required this.worker,
    required this.shift,
  });

  final Worker worker;
  final VenueShift shift;

  @override
  State<MojaSmjenaScreen> createState() => _MojaSmjenaScreenState();
}

class _MojaSmjenaScreenState extends State<MojaSmjenaScreen> {
  List<Order>? _orders;
  String? _error;
  late final bool _finished = widget.shift.member?.finished ?? false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final orders = await SyncScope.of(
        context,
      ).myShiftOrders(widget.worker, widget.shift.shiftId!);
      if (mounted) {
        setState(() {
          _orders = orders;
          _error = null;
        });
      }
    } on SankoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  int get _sold => [
    for (final o in _orders ?? const <Order>[])
      if (!o.isCancelled) o.total,
  ].fold(0, (a, b) => a + b);

  Future<void> _finish() async {
    final open = [
      for (final o in _orders ?? const <Order>[])
        if (!o.isCancelled && !o.isDone) o,
    ];
    final ok = await confirm(
      context,
      title: 'Završiti svoju smjenu?',
      action: 'Završi',
      color: ModeColors.stanje,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Prodali ste: ${fmtKm(_sold)}'),
          const SizedBox(height: 8),
          Text(
            'Pare predajete šefu (${widget.shift.chiefName}); on ih broji za '
            'cijelu smjenu. Poslije ovoga više ne kucate narudžbe u ovoj smjeni '
            'i odjavljujete se sa uređaja.',
          ),
          if (open.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${SyncScope.of(context).hasBar ? 'Šank još sprema' : 'Niste označili kao gotove'} ${open.length} '
              '${plural(open.length, 'vašu narudžbu', 'vaše narudžbe', 'vaših narudžbi')}.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ],
      ),
    );
    if (!ok || !mounted) return;
    final sync = SyncScope.of(context);
    setState(() => _busy = true);
    final done = await guard(
      context,
      () => sync.memberFinish(widget.worker, widget.shift.shiftId!),
    );
    if (!mounted) return;
    if (done) {
      logOut(context, message: 'Smjena je završena. Odjavljeni ste.');
      return;
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SankoColors.navy,
        foregroundColor: Colors.white,
        title: Text(
          'Moja smjena ${widget.shift.seq ?? ''}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: orders == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
            )
          : ReadableWidth(
              child: ListView(
                padding: EdgeInsets.only(bottom: 24 + bottomInset(context)),
                children: [
                  MySalesView(orders: orders, shrinkWrap: true),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _finished
                        ? const Text(
                            'Smjenu ste završili. Pare predajete šefu smjene. '
                            'Ako ste završili greškom, na početnom ekranu '
                            'kliknite „vrati me u smjenu”.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: SankoColors.ok,
                            ),
                          )
                        : SizedBox(
                            height: 58,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: ModeColors.stanje,
                                textStyle: const TextStyle(
                                  fontFamily: 'Manrope',
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              onPressed: _busy ? null : _finish,
                              child: const Text('Završi moju smjenu'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Šef smjene: konobari u smjeni, šta je ko prodao i ko je završio.
class ShiftWorkersScreen extends StatefulWidget {
  const ShiftWorkersScreen({
    super.key,
    required this.worker,
    required this.shiftId,
  });

  final Worker worker;
  final String shiftId;

  @override
  State<ShiftWorkersScreen> createState() => _ShiftWorkersScreenState();
}

class _ShiftWorkersScreenState extends State<ShiftWorkersScreen> {
  List<ShiftWorker>? _workers;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final workers = await SyncScope.of(
        context,
      ).shiftWorkers(widget.worker, widget.shiftId);
      if (mounted) {
        setState(() {
          _workers = workers;
          _error = null;
        });
      }
    } on SankoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workers = _workers;
    final open = [
      for (final w in workers ?? const <ShiftWorker>[])
        if (!w.chief && !w.finished) w.name,
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SankoColors.navy,
        foregroundColor: Colors.white,
        title: const Text(
          'Konobari u smjeni',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: workers == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ReadableWidth(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    16 + bottomInset(context),
                  ),
                  children: [
                    if (open.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Još nisu završili: ${open.join(', ')}.',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: ModeColors.rashod,
                          ),
                        ),
                      ),
                    for (final w in workers) ShiftWorkerCard(worker: w),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Ukupno prodano: '
                        '${fmtKm(workers.fold(0, (s, w) => s + w.sold))}. '
                        'Pare cijele smjene broji šef pri zaključenju.',
                        style: const TextStyle(color: WaiterColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Red jednog konobara: koliko je prodao i je li završio.
class ShiftWorkerCard extends StatelessWidget {
  const ShiftWorkerCard({super.key, required this.worker});

  final ShiftWorker worker;

  @override
  Widget build(BuildContext context) {
    final w = worker;
    final (status, color) = w.chief
        ? ('šef smjene', WaiterColors.muted)
        : w.finished
        ? ('završio u ${fmtTime(w.finishedAt!)}', SankoColors.ok)
        : ('još radi', ModeColors.rashod);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    w.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    status,
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Text(
              fmtKm(w.sold),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
