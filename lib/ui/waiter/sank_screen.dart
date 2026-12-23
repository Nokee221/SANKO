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
import 'waiter_gate.dart';

/// Narudžba koja čeka duže od ovoga se ističe crveno.
const lateAfter = Duration(minutes: 5);

/// Koliko dugo stoji obavještenje o novoj narudžbi.
const arrivedFor = Duration(seconds: 5);

/// Telefon na šanku: narudžbe stižu same, najstarije gore. Tap otvara narudžbu,
/// povlačenje udesno je označava kao gotovu. Sa [kitchen] je to ekran kuhinje:
/// samo jela, i „Nema danas” za jela koja kuhinja danas nema.
class SankScreen extends StatefulWidget {
  const SankScreen({
    super.key,
    required this.worker,
    this.kitchen = false,
    this.pollEvery = const Duration(seconds: 4),
  });

  final Worker worker;
  final bool kitchen;
  final Duration pollEvery;

  @override
  State<SankScreen> createState() => _SankScreenState();
}

class _SankScreenState extends State<SankScreen> {
  List<Order>? _orders;
  String? _error;
  Timer? _timer;
  bool _loading = false;

  /// Otvorene kartice.
  final Set<String> _expanded = {};

  /// Narudžbe već viđene na ekranu, da se zvuk pusti samo za nove.
  final Set<String> _seen = {};

  /// Povučene narudžbe dok server ne potvrdi; ne vraćaju se na listu pri osvježavanju.
  final Set<String> _completing = {};

  /// Narudžbe koje je ovaj šank označio kao gotove; njihov nestanak nije storno.
  final Set<String> _doneHere = {};

  /// Početak otvorene smjene lokala: šank pokazuje samo njene narudžbe, ne
  /// nezavršene iz ranijih smjena (bug 13 iz izvještaja 07.12.). Null bez smjene.
  DateTime? _shiftStart;
  DateTime? _shiftCheckedAt;

  /// Zadnja pristigla narudžba, za obavještenje na vrhu ekrana; null kad je skriveno.
  Order? _arrived;
  bool _showArrived = false;
  Timer? _arrivedTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _timer = Timer.periodic(widget.pollEvery, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _arrivedTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    _loading = true;
    try {
      final sync = SyncScope.of(context);
      // Smjena lokala se provjerava povremeno, ne pri svakom osvježavanju.
      final now = DateTime.now();
      if (_shiftCheckedAt == null ||
          now.difference(_shiftCheckedAt!) > const Duration(seconds: 30)) {
        final shift = await sync.venueShift(widget.worker);
        if (shift != null) {
          _shiftStart = shift.isOpen ? shift.openedAt : null;
          _shiftCheckedAt = now;
        }
      }
      final all = widget.kitchen
          ? await sync.kitchenOrders(widget.worker)
          : await sync.orders(widget.worker, mine: false);
      if (!mounted) return;
      _checkCancelled(all);
      final start = _shiftStart;
      final orders = start == null
          ? all
          : [
              for (final o in all)
                if (!o.createdAt.isBefore(start)) o,
            ];
      final fresh = orders.where((o) => !_seen.contains(o.id)).toList();
      if (_orders != null && fresh.isNotEmpty) {
        unawaited(HapticFeedback.heavyImpact());
        unawaited(SystemSound.play(SystemSoundType.alert));
        _announce(fresh.last, more: fresh.length - 1);
      }
      _seen.addAll(fresh.map((o) => o.id));
      setState(() {
        _orders = orders;
        _error = null;
      });
    } on SankoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      _loading = false;
    }
  }

  int _arrivedMore = 0;

  /// Narudžba je nestala sa šanka, a ovaj šank je nije završio: pita server je li
  /// stornirana i javlja šankeru sa razlogom (bug 11 iz izvještaja 07.12.).
  void _checkCancelled(List<Order> now) {
    final ids = {for (final o in now) o.id};
    final gone = [
      for (final o in _orders ?? const <Order>[])
        if (!ids.contains(o.id) && !_doneHere.contains(o.id)) o,
    ];
    if (gone.isNotEmpty) unawaited(_announceCancelled(gone));
  }

  Future<void> _announceCancelled(List<Order> gone) async {
    final sync = SyncScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final since = gone
        .map((o) => o.createdAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final List<Order> cancelled;
    try {
      cancelled = await sync.cancelledSince(widget.worker, since);
    } on SankoException {
      return;
    }
    final goneIds = {for (final o in gone) o.id};
    final hit = [
      for (final o in cancelled)
        if (goneIds.contains(o.id)) o,
    ];
    if (hit.isEmpty || !mounted) return;
    unawaited(HapticFeedback.heavyImpact());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          duration: const Duration(seconds: 10),
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(
            [
              for (final o in hit)
                'Narudžba ${o.number}'
                    '${o.tableName == null ? '' : ' (${o.tableName})'} '
                    'stornirana'
                    '${o.cancelReason == null ? '' : ': ${o.cancelReason}'}',
            ].join('\n'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
      );
  }

  /// Obavještenje sklizne odozgo i samo se skloni nakon nekoliko sekundi.
  void _announce(Order order, {int more = 0}) {
    _arrivedTimer?.cancel();
    setState(() {
      _arrived = order;
      _arrivedMore = more;
      _showArrived = true;
    });
    _arrivedTimer = Timer(arrivedFor, _hideArrived);
  }

  void _hideArrived() {
    _arrivedTimer?.cancel();
    if (mounted) setState(() => _showArrived = false);
  }

  /// Tap na obavještenje otvara narudžbu.
  void _openArrived() {
    final order = _arrived;
    _hideArrived();
    if (order != null) setState(() => _expanded.add(order.id));
  }

  Future<void> _complete(Order order) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _completing.add(order.id);
      _doneHere.add(order.id);
    });
    try {
      await _setDone(order, true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            // Sa dugmetom bi poruka ostala dok je neko ne skloni; ovako ode sama.
            persist: false,
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: SankoColors.ok),
                const SizedBox(width: 10),
                Expanded(child: Text('Gotovo: ${order.title}')),
              ],
            ),
            action: SnackBarAction(
              label: 'Poništi',
              onPressed: () => _undo(order),
            ),
          ),
        );
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
    } finally {
      if (mounted) setState(() => _completing.remove(order.id));
      await _load();
    }
  }

  /// Preuzimanje odmah promijeni karticu; server potvrdi ili javi da je neko bio brži.
  Future<void> _claim(Order order, {required bool claim}) async {
    final sync = SyncScope.of(context);
    try {
      final updated = await sync.claimOrder(
        widget.worker,
        order.id,
        claim: claim,
      );
      if (!mounted) return;
      setState(() {
        _orders = [
          for (final o in _orders ?? const <Order>[])
            o.id == updated.id ? updated : o,
        ];
        if (claim) _expanded.add(order.id);
      });
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
      await _load();
    }
  }

  Future<void> _setDone(Order order, bool done) {
    final sync = SyncScope.of(context);
    return widget.kitchen
        ? sync.setKitchenDone(widget.worker, order.id, done: done)
        : sync.setOrderDone(widget.worker, order.id, done: done);
  }

  /// Kuhar označava jela koja danas nema; konobari ih tada ne mogu kucati.
  Future<void> _soldOut() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _SoldOutSheet(worker: widget.worker),
    );
  }

  Future<void> _undo(Order order) async {
    try {
      await _setDone(order, false);
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
    }
    await _load();
  }

  String get _place => widget.kitchen ? 'Kuhinja' : 'Šank';

  @override
  Widget build(BuildContext context) {
    final orders = [
      for (final o in _orders ?? const <Order>[])
        if (!_completing.contains(o.id)) o,
    ];
    return Scaffold(
      body: Stack(
        children: [
          _list(orders),
          _ArrivedBanner(
            order: _arrived,
            more: _arrivedMore,
            visible: _showArrived,
            onTap: _openArrived,
            onDismiss: _hideArrived,
          ),
        ],
      ),
    );
  }

  Widget _list(List<Order> orders) {
    return Column(
      children: [
        WaiterHeader(
          name: widget.worker.name,
          children: [
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _orders == null
                        ? '$_place · učitavam narudžbe'
                        : orders.isEmpty
                        ? '$_place · nema narudžbi na čekanju'
                        : '$_place · ${orders.length} '
                              '${plural(orders.length, 'narudžba čeka', 'narudžbe čekaju', 'narudžbi čeka')}',
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                ),
                if (widget.kitchen)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                    ),
                    onPressed: _soldOut,
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Nema danas'),
                  ),
              ],
            ),
          ],
        ),
        if (_error != null)
          Container(
            width: double.infinity,
            color: SankoColors.failed.withValues(alpha: 0.2),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(_error!, style: const TextStyle(fontSize: 15)),
          ),
        ReadableExpanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _orders == null
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: CircularProgressIndicator()),
                    ],
                  )
                : orders.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      Icon(
                        widget.kitchen
                            ? Icons.restaurant_outlined
                            : Icons.local_bar_outlined,
                        size: 56,
                        color: WaiterColors.muted,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Nove narudžbe se pojave same.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 17,
                          color: WaiterColors.muted,
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      12,
                      12,
                      24 + bottomInset(context),
                    ),
                    children: [
                      for (final o in orders)
                        _OrderCard(
                          key: ValueKey(o.id),
                          order: o,
                          expanded: _expanded.contains(o.id),
                          onToggle: () => setState(() {
                            if (!_expanded.remove(o.id)) _expanded.add(o.id);
                          }),
                          onDone: () => _complete(o),
                          me: widget.worker.id,
                          // Kuhinja ne preuzima narudžbe; to je za više šankera.
                          onClaim: widget.kitchen
                              ? null
                              : (claim) => _claim(o, claim: claim),
                        ),
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Tap otvara narudžbu; „Gotovo” ili povlačenje udesno je završava.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: WaiterColors.muted),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// Obavještenje o novoj narudžbi: sklizne odozgo preko zaglavlja. Tap je otvara,
/// povlačenje nagore ga sklanja.
class _ArrivedBanner extends StatelessWidget {
  const _ArrivedBanner({
    required this.order,
    required this.more,
    required this.visible,
    required this.onTap,
    required this.onDismiss,
  });

  final Order? order;
  final int more;
  final bool visible;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final order = this.order;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: SafeArea(
        bottom: false,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, -1.6),
          duration: const Duration(milliseconds: 350),
          curve: visible ? Curves.easeOutBack : Curves.easeIn,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 250),
            child: order == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: GestureDetector(
                      onVerticalDragEnd: (d) {
                        if ((d.primaryVelocity ?? 0) < 0) onDismiss();
                      },
                      child: Material(
                        color: Colors.white,
                        elevation: 12,
                        shadowColor: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: onTap,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: SankoColors.brass.withValues(alpha: 0.8),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: SankoColors.brass,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    Icons.notifications_active,
                                    color: SankoColors.navy,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        more > 0
                                            ? 'Nove narudžbe · ${order.title} i još $more'
                                            : 'Nova narudžba · ${order.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: SankoColors.ink,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        order.lines
                                            .map((l) => '${l.qty}× ${l.label}')
                                            .join(', '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: SankoColors.muted,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  order.workerName,
                                  style: const TextStyle(
                                    color: WaiterColors.brassText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    super.key,
    required this.order,
    required this.expanded,
    required this.onToggle,
    required this.onDone,
    required this.me,
    required this.onClaim,
  });

  final Order order;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onDone;

  /// Prijavljeni šanker.
  final String me;

  /// Preuzima (true) ili pušta (false) narudžbu; null kad se ne preuzima (kuhinja).
  final ValueChanged<bool>? onClaim;

  /// Ko sprema narudžbu: dugme za preuzimanje, „Spremam ja” ili ime drugog šankera.
  Widget _claimRow() {
    if (!order.isClaimed) {
      return Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: ModeColors.narudzba,
            minimumSize: const Size(0, 44),
            textStyle: const TextStyle(
              fontFamily: 'Manrope',
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          onPressed: () => onClaim!(true),
          icon: const Icon(Icons.pan_tool_alt_outlined, size: 20),
          label: const Text('Preuzimam'),
        ),
      );
    }
    final mine = order.claimedById == me;
    return Row(
      children: [
        Icon(
          mine ? Icons.check_circle : Icons.person,
          size: 20,
          color: mine ? ModeColors.ulaz : WaiterColors.muted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            mine ? 'Spremam ja' : 'Sprema ${order.claimedByName ?? ''}',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: mine ? ModeColors.ulaz : WaiterColors.muted,
            ),
          ),
        ),
        if (mine)
          TextButton(
            onPressed: () => onClaim!(false),
            child: const Text('Pusti'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final waited = DateTime.now().difference(order.createdAt);
    final late = waited >= lateAfter;
    final minutes = waited.inMinutes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('done-${order.id}'),
        direction: DismissDirection.startToEnd,
        onDismissed: (_) => onDone(),
        background: Container(
          decoration: BoxDecoration(
            color: ModeColors.ulaz,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white, size: 28),
              SizedBox(width: 10),
              Text(
                'Gotovo',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        child: Material(
          color: WaiterColors.surface,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onToggle,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: late ? ModeColors.rashod : WaiterColors.line,
                  width: late ? 2 : 1,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          order.title,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: WaiterColors.text,
                          ),
                        ),
                      ),
                      Text(
                        minutes < 1 ? 'upravo' : 'prije $minutes min',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: late ? FontWeight.w800 : FontWeight.w500,
                          color: late ? ModeColors.rashod : WaiterColors.muted,
                        ),
                      ),
                      Icon(
                        expanded ? Icons.expand_less : Icons.expand_more,
                        color: WaiterColors.muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${order.workerName} · ${order.itemCount} '
                    '${plural(order.itemCount, 'artikal', 'artikla', 'artikala')}'
                    '${order.note != null ? ' · napomena' : ''}',
                    style: const TextStyle(
                      fontSize: 15,
                      color: WaiterColors.muted,
                    ),
                  ),
                  if (onClaim != null) ...[
                    const SizedBox(height: 8),
                    _claimRow(),
                  ],
                  if (expanded) ...[
                    const Divider(height: 20),
                    for (final l in order.lines)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 44,
                              child: Text(
                                '${l.qty}×',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: WaiterColors.brassText,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l.name,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  // Izbor (npr. "Duža, Sa mlijekom") ispod naziva.
                                  if (l.variant.isNotEmpty)
                                    Text(
                                      l.variant,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: ModeColors.narudzba,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (order.note != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: WaiterColors.brass.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          order.note!,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    // Mišem se kartica teško povlači: i dugme (bug 16).
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ModeColors.ulaz,
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: onDone,
                        icon: const Icon(Icons.check_circle, size: 20),
                        label: const Text('Gotovo'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// „Nema danas”: kuhar isključuje jela koja kuhinja danas ne može napraviti.
class _SoldOutSheet extends StatefulWidget {
  const _SoldOutSheet({required this.worker});

  final Worker worker;

  @override
  State<_SoldOutSheet> createState() => _SoldOutSheetState();
}

class _SoldOutSheetState extends State<_SoldOutSheet> {
  List<MenuItem>? _dishes;
  Set<String> _soldOut = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final (dishes, soldOut) = await SyncScope.of(
        context,
      ).kitchenDishes(widget.worker);
      if (mounted) {
        setState(() {
          _dishes = dishes;
          _soldOut = {...soldOut};
          _error = null;
        });
      }
    } on SankoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _toggle(MenuItem dish, bool soldOut) async {
    setState(() => soldOut ? _soldOut.add(dish.id) : _soldOut.remove(dish.id));
    try {
      await SyncScope.of(
        context,
      ).setSoldOut(widget.worker, dish.id, soldOut: soldOut);
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dishes = _dishes;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                'Nema danas',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Isključeno jelo konobari danas ne mogu kucati. Sutra je opet u meniju.',
                style: TextStyle(color: WaiterColors.muted, fontSize: 15),
              ),
            ),
            if (_error != null)
              Padding(padding: const EdgeInsets.all(20), child: Text(_error!))
            else if (dishes == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (dishes.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('U meniju nema jela.'),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in dishes)
                      SwitchListTile(
                        title: Text(
                          d.name,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: _soldOut.contains(d.id)
                                ? WaiterColors.muted
                                : WaiterColors.text,
                            decoration: _soldOut.contains(d.id)
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        subtitle: Text(
                          _soldOut.contains(d.id) ? 'Nema danas' : 'Ima',
                        ),
                        value: !_soldOut.contains(d.id),
                        onChanged: (has) => _toggle(d, !has),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
