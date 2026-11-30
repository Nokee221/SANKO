import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../data/errors.dart';
import '../../data/models.dart';
import '../../data/orders.dart';
import '../../domain/order_options.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'item_tile.dart';
import 'scope.dart';
import 'ulaz_screen.dart';

/// Konobar bira sto (ako ih lokal ima), kuca artikle i šalje narudžbu na šank.
class NarudzbaScreen extends StatefulWidget {
  const NarudzbaScreen({super.key, required this.worker});

  final Worker worker;

  @override
  State<NarudzbaScreen> createState() => _NarudzbaScreenState();
}

/// Izbor "bez stola" kad lokal ima stolove.
const _noTable = VenueTable(id: '', name: 'Bez stola');

class _NarudzbaScreenState extends State<NarudzbaScreen> {
  Menu? _menu;
  Map<String, Uint8List> _images = const {};
  String? _loadError;

  VenueTable? _table;

  /// Koliko se čega još može naručiti iz stanja smjene; artikal kojeg nema ovdje
  /// se ne provjerava (npr. uređaj ne vodi smjenu).
  Map<String, int> _left = const {};

  /// Količina po stavci (artikal sa izborom), redom kako su kucane.
  final Map<CartKey, int> _cart = {};
  String? _note;

  /// Oznaka narudžbe se pravi jednom po korpi, pa ponovljeno slanje ne pravi duplikat.
  String _orderId = const Uuid().v4();
  bool _sending = false;

  /// Slanje se prekinulo bez odgovora, pa je narudžba možda već na šanku. Dok se
  /// ne pošalje ponovo ili očisti, korpa se ne mijenja: ponovljeno slanje sa istom
  /// oznakom server ne upisuje dvaput, ali ne bi upisao ni naknadno dodane artikle.
  bool _unsure = false;

  void _locked() => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text(
          'Prvo pošaljite ponovo ovu narudžbu ili je očistite; '
          'dodatak kucajte kao novu narudžbu.',
        ),
      ),
    );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final sync = SyncScope.of(context);
      final (menu, images) = await sync.menu(widget.worker);
      final left = await sync.portionsLeft();
      if (!mounted) return;
      setState(() {
        _menu = menu;
        _images = images;
        _left = left;
        if (_table != null &&
            _table != _noTable &&
            !menu.tables.any((t) => t.id == _table!.id)) {
          _table = null;
        }
      });
    } on SankoException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  /// Tap dodaje komad; kod kafe i čaja prvo se biraju izbori.
  Future<void> _add(MenuItem item) async {
    if (_unsure) return _locked();
    final left = _left[item.id];
    if (left != null && _countOf(item.id) >= left) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              left == 0
                  ? '${item.name}: nema na stanju.'
                  : '${item.name}: na stanju je još samo $left.',
            ),
          ),
        );
      return;
    }
    final choices = <String>[];
    final steps = optionsFor(item.name);
    for (final (i, step) in steps.indexed) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _OptionSheet(
          itemName: item.name,
          step: step,
          position: steps.length > 1 ? '${i + 1}/${steps.length}' : null,
        ),
      );
      if (choice == null || !mounted) return;
      choices.add(choice);
    }
    _change(CartKey(item.id, choices.join(', ')), 1);
  }

  /// Dugi pritisak oduzima komad zadnje kucane stavke tog artikla.
  void _removeLast(MenuItem item) {
    if (_unsure) return _locked();
    final key = _cart.keys.where((k) => k.itemId == item.id).lastOrNull;
    if (key != null) _change(key, -1);
  }

  void _change(CartKey key, int delta) {
    if (_unsure) return _locked();
    setState(() {
      final qty = (_cart[key] ?? 0) + delta;
      if (qty <= 0) {
        _cart.remove(key);
      } else {
        _cart[key] = qty;
      }
    });
  }

  int _countOf(String itemId) => _cart.entries
      .where((e) => e.key.itemId == itemId)
      .fold(0, (sum, e) => sum + e.value);

  void _clear() => setState(() {
    _cart.clear();
    _note = null;
    _orderId = const Uuid().v4();
    _unsure = false;
  });

  Future<void> _editNote() async {
    if (_unsure) return _locked();
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(initial: _note ?? ''),
    );
    if (note != null) setState(() => _note = note.trim().isEmpty ? null : note);
  }

  /// Artikli iz korpe kojih nema dovoljno na stanju; null kad je sve u redu.
  String? _shortage(Map<String, int> left) {
    final names = {for (final i in _menu!.items) i.id: i.name};
    final short = [
      for (final id in {for (final k in _cart.keys) k.itemId})
        if (left[id] case final l? when _countOf(id) > l)
          l == 0
              ? '${names[id]}: nema na stanju'
              : '${names[id]}: na stanju je još samo $l',
    ];
    return short.isEmpty ? null : short.join('\n');
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final sync = SyncScope.of(context);
    setState(() => _sending = true);
    try {
      // Ponovljeno slanje je možda već na šanku, pa bi se samo sebi oduzelo.
      if (!_unsure) {
        // Drugi uređaj je možda u međuvremenu naručio isti artikal.
        final left = await sync.portionsLeft();
        if (!mounted) return;
        setState(() => _left = left);
        final shortage = _shortage(left);
        if (shortage != null) {
          await showError(context, 'Narudžba nije poslana.\n$shortage');
          return;
        }
      }
      final order = await sync.placeOrder(
        widget.worker,
        NewOrder(
          id: _orderId,
          tableId: _table == null || _table == _noTable ? null : _table!.id,
          note: _note,
          lines: Map.of(_cart),
        ),
      );
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text('Poslano na šank: ${order.title}'),
          ),
        );
      _clear();
      // Sljedeća narudžba je obično za drugi sto.
      if (_menu!.tables.isNotEmpty) setState(() => _table = null);
    } on NoConnectionException catch (e) {
      if (!mounted) return;
      setState(() => _unsure = true);
      await showError(context, e.message);
    } on SankoException catch (e) {
      if (mounted) await showError(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _openMine() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => MojeNarudzbeScreen(worker: widget.worker),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    final pickTable = menu != null && menu.tables.isNotEmpty && _table == null;
    return PopScope(
      // Nazad iz artikala vraća na izbor stola, osim kad je korpa prazna.
      canPop: !(menu != null && menu.tables.isNotEmpty && _table != null),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Sto se ne mijenja dok nije jasno je li narudžba stigla.
        if (_unsure) return _locked();
        setState(() => _table = null);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: SankoColors.navy,
          foregroundColor: Colors.white,
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(2),
            child: ColoredBox(
              color: SankoColors.brass,
              child: SizedBox(height: 2, width: double.infinity),
            ),
          ),
          title: Text(
            pickTable ? 'Izaberite sto' : (_table?.name ?? 'Narudžba'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              tooltip: 'Osvježi artikle',
              icon: const Icon(Icons.refresh),
              onPressed: _load,
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: SankoColors.brass),
              onPressed: _openMine,
              icon: const Icon(Icons.history),
              label: const Text('Moje'),
            ),
          ],
        ),
        body: _body(menu, pickTable),
        bottomNavigationBar: menu == null || pickTable
            ? null
            : _bottomBar(menu),
      ),
    );
  }

  Widget _body(Menu? menu, bool pickTable) {
    if (menu == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return _Message(
        text: _loadError!,
        action: FilledButton(
          onPressed: _load,
          child: const Text('Pokušaj ponovo'),
        ),
      );
    }
    if (menu.items.isEmpty) {
      return const _Message(text: 'Gazda još nije unio artikle.');
    }
    if (pickTable) return _tables(menu);
    return GridView(
      padding: const EdgeInsets.all(16),
      gridDelegate: itemGridDelegate(withImages: _images.isNotEmpty),
      children: [
        for (final item in menu.items)
          Opacity(
            opacity: _left[item.id] == 0 ? 0.4 : 1,
            child: ItemTile(
              name: item.name,
              image: item.imageId == null ? null : _images[item.imageId],
              color: ModeColors.narudzba,
              value: _countOf(item.id) == 0 ? null : '${_countOf(item.id)}',
              note: _left[item.id] == 0 ? 'Nema na stanju' : fmtKm(item.price),
              onTap: () => _add(item),
              onLongPress: () => _removeLast(item),
            ),
          ),
      ],
    );
  }

  Widget _tables(Menu menu) {
    return GridView(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 120,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.2,
      ),
      children: [
        for (final t in [...menu.tables, _noTable])
          Material(
            color: t == _noTable ? WaiterColors.bg : WaiterColors.surface,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => setState(() => _table = t),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: WaiterColors.line),
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.all(8),
                child: Text(
                  t.name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: t == _noTable ? 14 : 18,
                    fontWeight: FontWeight.w800,
                    color: t == _noTable
                        ? WaiterColors.muted
                        : WaiterColors.text,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _bottomBar(Menu menu) {
    final byId = {for (final i in menu.items) i.id: i};
    final count = _cart.values.fold(0, (a, b) => a + b);
    final total = _cart.entries.fold(
      0,
      (sum, e) => sum + (byId[e.key.itemId]?.price ?? 0) * e.value,
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_unsure)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'Narudžba je možda već stigla na šank. Pošaljite je ponovo '
                  '(neće se upisati dvaput) ili je očistite.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SankoColors.waiting, fontSize: 13),
                ),
              ),
            if (_cart.isNotEmpty)
              _CartStrip(
                lines: [
                  for (final e in _cart.entries)
                    (
                      key: e.key,
                      qty: e.value,
                      name: byId[e.key.itemId]?.name ?? '',
                    ),
                ],
                onRemove: (key) => _change(key, -1),
              ),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: _editNote,
                    icon: const Icon(Icons.edit_note),
                    label: Text(
                      _note ?? 'Napomena',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_cart.isNotEmpty)
                  TextButton(onPressed: _clear, child: const Text('Očisti')),
              ],
            ),
            const SizedBox(height: 4),
            ModeButton(
              color: ModeColors.narudzba,
              onPressed: _cart.isEmpty || _sending ? null : _send,
              label: _cart.isEmpty
                  ? 'Tapnite artikle'
                  : _sending
                  ? 'Šaljem...'
                  : 'Naruči · $count kom · ${fmtKm(total)}',
            ),
            if (_cart.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Tap dodaje komad, dugi pritisak oduzima.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: WaiterColors.muted, fontSize: 13),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Korpa iznad dugmeta: svaka stavka sa izborom; minus oduzima komad.
class _CartStrip extends StatelessWidget {
  const _CartStrip({required this.lines, required this.onRemove});

  final List<({CartKey key, int qty, String name})> lines;
  final ValueChanged<CartKey> onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InputChip(
                label: Text(
                  l.key.variant.isEmpty
                      ? '${l.qty}× ${l.name}'
                      : '${l.qty}× ${l.name} · ${l.key.variant}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                deleteIcon: const Icon(Icons.remove_circle_outline, size: 18),
                onDeleted: () => onRemove(l.key),
                backgroundColor: WaiterColors.surface,
                side: const BorderSide(color: WaiterColors.line),
                shape: const StadiumBorder(),
              ),
            ),
        ],
      ),
    );
  }
}

/// Izbor za artikal, npr. dužina kafe; zatvara se sa izabranim tekstom.
class _OptionSheet extends StatelessWidget {
  const _OptionSheet({
    required this.itemName,
    required this.step,
    this.position,
  });

  final String itemName;
  final OptionStep step;

  /// Korak, npr. "1/2", kad izbora ima više.
  final String? position;

  @override
  Widget build(BuildContext context) {
    final many = step.choices.length > 3;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: const BoxDecoration(
              color: SankoColors.navy,
              border: Border(
                bottom: BorderSide(color: SankoColors.brass, width: 2),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(24, 22, 20, 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.title.toUpperCase(),
                        style: const TextStyle(
                          color: SankoColors.brass,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        itemName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                if (position != null)
                  Text(
                    position!,
                    style: const TextStyle(color: Colors.white70, fontSize: 15),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: many ? 2 : 1,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: many ? 3.2 : 5.6,
              children: [
                for (final c in step.choices)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: WaiterColors.raised,
                      foregroundColor: SankoColors.ink,
                    ),
                    onPressed: () => Navigator.pop(context, c),
                    child: Text(c, style: const TextStyle(fontSize: 18)),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Odustani'),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.initial});

  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Napomena za šank'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 200,
        decoration: const InputDecoration(hintText: 'npr. kafa bez šećera'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Spremi'),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, color: WaiterColors.muted),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Narudžbe konobara od danas: šta šank još sprema, a šta je gotovo.
class MojeNarudzbeScreen extends StatefulWidget {
  const MojeNarudzbeScreen({super.key, required this.worker});

  final Worker worker;

  @override
  State<MojeNarudzbeScreen> createState() => _MojeNarudzbeScreenState();
}

class _MojeNarudzbeScreenState extends State<MojeNarudzbeScreen> {
  List<Order>? _orders;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final orders = await SyncScope.of(
        context,
      ).orders(widget.worker, mine: true);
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

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    final total = orders?.fold(0, (sum, o) => sum + o.total) ?? 0;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: SankoColors.navy,
        foregroundColor: Colors.white,
        title: const Text(
          'Moje narudžbe',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: orders == null
          ? (_error == null
                ? const Center(child: CircularProgressIndicator())
                : _Message(text: _error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Text(
                    orders.isEmpty
                        ? 'Danas još nema narudžbi.'
                        : 'Danas ${orders.length} '
                              '${plural(orders.length, 'narudžba', 'narudžbe', 'narudžbi')}'
                              ' · ${fmtKm(total)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final o in orders) _MyOrderCard(order: o),
                ],
              ),
            ),
    );
  }
}

class _MyOrderCard extends StatelessWidget {
  const _MyOrderCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final (color, label) = order.isDone
        ? (ModeColors.ulaz, 'Gotovo')
        : (ModeColors.rashod, 'Šank sprema');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${order.title} · ${fmtTime(order.createdAt)}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              order.lines.map((l) => '${l.qty}× ${l.label}').join(', '),
              style: const TextStyle(color: WaiterColors.muted),
            ),
            const SizedBox(height: 4),
            Text(
              fmtKm(order.total),
              style: const TextStyle(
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
