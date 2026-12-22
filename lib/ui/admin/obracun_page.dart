import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/kasa.dart';
import '../../data/models.dart';
import '../../data/orders.dart';
import '../../domain/obracun.dart';
import '../../domain/stats.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'item_history.dart';
import 'obracun_pdf.dart';
import 'prosjek_page.dart';
import 'save_file.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';

class _DayData {
  const _DayData(
    this.shifts,
    this.byShift,
    this.day,
    this.expenses,
    this.history,
    this.corrections,
    this.stock,
    this.cancelled,
    this.workers,
    this.kitchen,
  );

  final List<Shift> shifts;
  final Map<String, Obracun> byShift;
  final Obracun day;
  final Map<String, List<Expense>> expenses;

  /// Prosjeci zadnjih 30 dana prije ovog dana, za poređenje.
  final ItemStats history;

  /// Ispravke smjena ovog dana, najstarije prve.
  final List<ShiftCorrection> corrections;

  /// Procjena zalihe; prazno kad se ne gleda današnji dan.
  final List<StockForecast> stock;

  /// Stornirane narudžbe iz vremena smjena ovog dana.
  final List<Order> cancelled;

  /// Kasa način: konobari po smjeni, samo za smjene sa više konobara.
  final Map<String, List<ShiftWorker>> workers;

  /// Lokal sa kuhinjom: prodana jela po smjeni.
  final Map<String, List<KitchenSale>> kitchen;

  /// Iznos kucanih jela u smjeni.
  int kitchenOf(String shiftId) =>
      (kitchen[shiftId] ?? const []).fold(0, (sum, s) => sum + s.amount);
}

/// Obračun po danu, sa izborom cijelog dana ili jedne smjene.
class ObracunPage extends StatefulWidget {
  const ObracunPage({super.key, this.initialDay, this.venueName = ''});

  /// Naziv lokala u zaglavlju PDF-a.
  final String venueName;

  final DateTime? initialDay;

  @override
  State<ObracunPage> createState() => _ObracunPageState();
}

class _ObracunPageState extends State<ObracunPage> {
  late DateTime _day = dateOnly(widget.initialDay ?? DateTime.now());

  /// null znači cijeli dan.
  String? _shiftId;

  void _setDay(DateTime day) => setState(() {
    _day = dateOnly(day);
    _shiftId = null;
  });

  Future<void> _exportPdf(_DayData data, Shift? selected) async {
    final shown = selected == null ? data.shifts : [selected];
    final ids = {for (final s in shown) s.id};
    final title = selected == null
        ? 'Obračun za ${weekdayName(_day)}, ${fmtDate(_day)}'
        : 'Obračun smjene ${selected.seq}, ${fmtDate(_day)}';
    final subtitle = selected == null
        ? '${data.shifts.length} '
              '${plural(data.shifts.length, 'smjena', 'smjene', 'smjena')}: '
              '${data.shifts.map((s) => s.workerName).join(', ')}'
        : '${selected.workerName}, ${fmtTime(selected.openedAt)}–'
              '${selected.isClosed ? fmtTime(selected.closedAt!) : 'u toku'}';
    final bytes = await buildObracunPdf(
      venueName: widget.venueName,
      title: title,
      subtitle: subtitle,
      obracun: selected == null ? data.day : data.byShift[selected.id]!,
      expenses: [
        for (final s in shown)
          for (final e in data.expenses[s.id]!) (s.workerName, e),
      ],
      corrections: data.corrections
          .where((c) => ids.contains(c.shiftId))
          .toList(),
    );
    final name =
        'obracun_${_day.year}-${_day.month.toString().padLeft(2, '0')}-'
        '${_day.day.toString().padLeft(2, '0')}'
        '${selected == null ? '' : '_smjena_${selected.seq}'}.pdf';
    if (!mounted) return;
    await saveFile(
      context,
      bytes: bytes,
      name: name,
      mimeType: 'application/pdf',
      label: 'PDF',
      extension: 'pdf',
    );
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) _setDay(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Obračun',
          children: [
            // Izbor dana: prethodni, kalendar, sljedeći.
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: SankoColors.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Prethodni dan',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () =>
                        _setDay(_day.subtract(const Duration(days: 1))),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.calendar_today_outlined, size: 17),
                    label: Text(
                      isCompact(context)
                          ? '${weekdayName(_day).substring(0, 3)}, ${fmtDate(_day)}'
                          : '${weekdayName(_day)}, ${fmtDate(_day)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: SankoColors.ink,
                    ),
                    onPressed: _pickDay,
                  ),
                  IconButton(
                    tooltip: 'Sljedeći dan',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => _setDay(_day.add(const Duration(days: 1))),
                  ),
                ],
              ),
            ),
            // „Danas” samo kad je izabran drugi dan; na telefonu inače gura
            // dugme za osvježavanje van ekrana.
            if (!DateUtils.isSameDay(_day, DateTime.now())) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => _setDay(DateTime.now()),
                child: const Text('Danas'),
              ),
            ],
            const Spacer(),
            IconButton(
              tooltip: 'Osvježi',
              icon: const Icon(Icons.refresh),
              onPressed: () => AdminScope.of(context).refresh(),
            ),
          ],
        ),
        Expanded(
          child: AdminLoader<_DayData>(
            load: (repo) async {
              final shifts = await repo.shiftsOn(_day);
              // Sve smjene dana se učitavaju istovremeno.
              final kitchen = await repo.kitchenSales(shifts);
              final obracuni = [
                for (final (i, o) in (await Future.wait([
                  for (final s in shifts) repo.obracunForShift(s.id),
                ])).indexed)
                  // Otvorena smjena: kuhinja se upisuje tek na kraju, a do tada
                  // se vidi iz kucanih jela.
                  if (!shifts[i].isClosed && o.kitchen == 0)
                    o.withHandover(
                      kitchen: (kitchen[shifts[i].id] ?? const []).fold(
                        0,
                        (sum, k) => sum + k.amount,
                      ),
                    )
                  else
                    o,
              ];
              final rashodi = await Future.wait([
                for (final s in shifts) repo.expenses(s.id),
              ]);
              final history = ItemStats.compute(
                await repo.statLines(
                  _day.subtract(const Duration(days: 30)),
                  _day.subtract(const Duration(days: 1)),
                ),
              );
              return _DayData(
                shifts,
                {for (final (i, s) in shifts.indexed) s.id: obracuni[i]},
                Obracun.forDay(obracuni),
                {for (final (i, s) in shifts.indexed) s.id: rashodi[i]},
                history,
                await repo.corrections([for (final s in shifts) s.id]),
                // Zaliha je stanje sada, pa ima smisla samo uz današnji dan.
                _day == dateOnly(DateTime.now())
                    ? forecastStock(
                        await repo.currentStock(),
                        history,
                        minimums: {
                          for (final i in await repo.items())
                            if (i.minQty != null) i.id: i.minQty!,
                        },
                      )
                    : const [],
                await repo.cancelledOrders(shifts),
                await repo.shiftWorkers([for (final s in shifts) s.id]),
                kitchen,
              );
            },
            builder: (context, data) {
              if (data.shifts.isEmpty) {
                return const EmptyState(text: 'Za ovaj dan nema smjena');
              }
              final selected = data.shifts
                  .where((s) => s.id == _shiftId)
                  .firstOrNull;
              final obracun = selected == null
                  ? data.day
                  : data.byShift[selected.id]!;
              final shown = selected == null ? data.shifts : [selected];
              final open = shown.where((s) => !s.isClosed).firstOrNull;
              return ListView(
                padding: pagePadding(context),
                children: [
                  _ShiftSwitcher(
                    segments: [
                      (
                        id: null,
                        title: 'Cijeli dan',
                        sub:
                            '${data.shifts.length} '
                            '${plural(data.shifts.length, 'smjena', 'smjene', 'smjena')}',
                        open: false,
                      ),
                      for (final s in data.shifts)
                        (
                          id: s.id,
                          title: 'Smjena ${s.seq}',
                          sub:
                              '${s.workerName} · ${s.isClosed ? '${fmtTime(s.openedAt)}–${fmtTime(s.closedAt!)}' : 'od ${fmtTime(s.openedAt)}'}'
                              '${s.closedByAdmin ? ' (zaključio gazda)' : ''}'
                              '${s.standIn ? ' (zamjena šefa)' : ''}'
                              '${data.corrections.any((c) => c.shiftId == s.id) ? ' (ispravljeno)' : ''}',
                          open: !s.isClosed,
                        ),
                    ],
                    selected: selected?.id,
                    onSelect: (id) => setState(() => _shiftId = id),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (selected != null && selected.isClosed) ...[
                        OutlinedButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Ispravi smjenu'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _CorrectShiftDialog(
                              shift: selected,
                              lines: data.byShift[selected.id]!.lines,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: const Text('Kuhinja i predaja'),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _HandoverDialog(
                              shift: selected,
                              obracun: data.byShift[selected.id]!,
                            ),
                          ),
                        ),
                      ],
                      OutlinedButton.icon(
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 18,
                        ),
                        label: const Text('Izvoz u PDF'),
                        onPressed: () => _exportPdf(data, selected),
                      ),
                    ],
                  ),
                  if (data.stock.any((f) => f.isLow)) ...[
                    const SizedBox(height: 14),
                    _LowStockNote(
                      forecasts: data.stock.where((f) => f.isLow).toList(),
                    ),
                  ],
                  if (open != null) ...[
                    const SizedBox(height: 14),
                    _OpenShiftNote(
                      shift: open,
                      onClose: () => showDialog<void>(
                        context: context,
                        builder: (_) => _CloseShiftDialog(
                          shift: open,
                          lines: data.byShift[open.id]!.lines,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final stats = Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          _Stat(label: 'Šank', amount: obracun.sank),
                          _Stat(label: 'Kuhinja', amount: obracun.kitchen),
                          _Stat(label: 'Rashod', amount: obracun.expenses),
                          _Stat(
                            label: 'Za predati',
                            amount: obracun.total,
                            highlight: true,
                          ),
                          if (obracun.handedOver != null)
                            _HandoverStat(obracun: obracun),
                          _ProfitStat(obracun: obracun),
                        ],
                      );
                      final expenses = _Expenses(
                        shifts: shown,
                        expenses: data.expenses,
                        showShift: selected == null && data.shifts.length > 1,
                      );
                      if (isCompact(context)) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _CompactSummary(obracun: obracun),
                            const SizedBox(height: 12),
                            expenses,
                          ],
                        );
                      }
                      // U uskom prozoru rashod ide ispod iznosa.
                      if (constraints.maxWidth < 1000) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            stats,
                            const SizedBox(height: 14),
                            expenses,
                          ],
                        );
                      }
                      // Iznosi se prelamaju u dva reda, a rashod ide desno.
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: 3 * 208 + 2 * 14,
                            ),
                            child: stats,
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: expenses),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  ...() {
                    // Poređenje sa prosjekom: po smjeni za jednu smjenu, po danu za cijeli dan.
                    final expected = <String, double>{};
                    for (final l in obracun.lines) {
                      final avg = data.history.item(l.itemId);
                      if (avg == null || l.consumed == null) continue;
                      final enough = selected == null
                          ? data.history.days >= minHistory
                          : avg.shifts >= minHistory;
                      final usual = selected == null
                          ? avg.perDay
                          : avg.perShift;
                      if (enough && isUnusual(l.consumed!, usual)) {
                        expected[l.itemId] = usual;
                      }
                    }
                    return [
                      if (expected.isNotEmpty) ...[
                        _UnusualNote(perShift: selected != null),
                        const SizedBox(height: 12),
                      ],
                      _ObracunTables(
                        lines: obracun.lines,
                        expected: expected,
                        perShift: selected != null,
                        onOpen: (l) => showItemHistory(
                          context,
                          data: AdminScope.of(context),
                          line: l,
                          shifts: shown,
                        ),
                      ),
                    ];
                  }(),
                  ...() {
                    final shownIds = {for (final s in shown) s.id};
                    final list = data.corrections
                        .where((c) => shownIds.contains(c.shiftId))
                        .toList();
                    if (list.isEmpty) return const <Widget>[];
                    return [
                      const SizedBox(height: 20),
                      _Corrections(
                        corrections: list,
                        shifts: data.shifts,
                        showShift: selected == null,
                      ),
                    ];
                  }(),
                  ...() {
                    final sales = KitchenSale.merge([
                      for (final s in shown) ?data.kitchen[s.id],
                    ]);
                    if (sales.isEmpty) return const <Widget>[];
                    return [
                      const SizedBox(height: 20),
                      _KitchenSales(sales: sales),
                    ];
                  }(),
                  for (final s in shown)
                    if (data.workers[s.id] case final workers?) ...[
                      const SizedBox(height: 20),
                      _WorkerSales(
                        key: ValueKey('workers-${s.id}'),
                        seq: s.seq,
                        workers: workers,
                        counted: s.isClosed ? data.byShift[s.id]!.sank : null,
                        kitchen: data.kitchenOf(s.id),
                      ),
                    ],
                  ...() {
                    final list = [
                      for (final o in data.cancelled)
                        if (shown.any(
                          (s) =>
                              !o.createdAt.isBefore(s.openedAt) &&
                              (s.closedAt == null ||
                                  !o.createdAt.isAfter(s.closedAt!)),
                        ))
                          o,
                    ];
                    if (list.isEmpty) return const <Widget>[];
                    return [
                      const SizedBox(height: 20),
                      _Cancelled(orders: list),
                    ];
                  }(),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Gazda zaključuje smjenu umjesto konobara: unosi stanje koje nedostaje i potvrđuje.
class _CloseShiftDialog extends StatefulWidget {
  const _CloseShiftDialog({required this.shift, required this.lines});

  final Shift shift;
  final List<ObracunLine> lines;

  @override
  State<_CloseShiftDialog> createState() => _CloseShiftDialogState();
}

class _CloseShiftDialogState extends State<_CloseShiftDialog> {
  late final _fields = {
    for (final l in widget.lines)
      l.itemId: TextEditingController(text: l.closing?.toString() ?? ''),
  };
  final _kitchen = TextEditingController();
  final _cash = TextEditingController();
  final _card = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [..._fields.values, _kitchen, _cash, _card]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Prazna polja dobijaju stanje kao da ništa nije prodano.
  void _fillEmpty() {
    for (final l in widget.lines) {
      final field = _fields[l.itemId]!;
      if (field.text.trim().isEmpty) field.text = '${l.total}';
    }
    setState(() {});
  }

  Future<void> _close() async {
    final counts = <String, int>{};
    for (final l in widget.lines) {
      final value = int.tryParse(_fields[l.itemId]!.text.trim());
      if (value == null || value < 0) {
        showError(context, 'Unesite stanje za ${l.name} (0 ili više).');
        return;
      }
      counts[l.itemId] = value;
    }
    // Predaja nije obavezna: konobar je možda otišao bez predaje novca.
    final kitchen = _money(_kitchen);
    final cash = _cash.text.trim().isEmpty ? null : _money(_cash);
    final card = _money(_card);
    if (kitchen == null ||
        card == null ||
        (_cash.text.trim().isNotEmpty && cash == null)) {
      showError(context, 'Iznos nije ispravan. Primjer: 120,50');
      return;
    }
    // Bez gotovine nema predaje, pa bi kuhinja i kartice nestale.
    if (cash == null && (kitchen > 0 || card > 0)) {
      showError(
        context,
        'Unesite i gotovinu (0 ako nije predana), ili ostavite predaju praznu.',
      );
      return;
    }
    setState(() => _busy = true);
    final data = AdminScope.of(context);
    final closed = await guard(
      context,
      () => data.adminCloseShift(
        widget.shift.id,
        counts,
        handover: cash == null
            ? null
            : Handover(kitchen: kitchen, cash: cash, card: card),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (closed) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    return AlertDialog(
      title: Text(
        'Zaključiti smjenu ${widget.shift.seq} (${widget.shift.workerName})?',
      ),
      content: _DialogBody(
        width: 520,
        height: 480,
        header: [
          const Text(
            'Unesite stanje na kraju smjene za svaki artikal. Nakon zaključenja '
            'konobar je više ne može mijenjati, a sljedeća smjena može početi.',
          ),
          const SizedBox(height: 12),
          _MoneyRow(
            fields: [
              _MoneyField(controller: _kitchen, label: 'Kuhinja'),
              _MoneyField(controller: _cash, label: 'Gotovina'),
              _MoneyField(controller: _card, label: 'Kartice'),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Predaja nije obavezna; može se upisati i kasnije.',
            style: TextStyle(color: SankoColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _fillEmpty,
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const Text('Popuni prazna polja kao da nije bilo prodaje'),
          ),
          const SizedBox(height: 4),
        ],
        itemCount: widget.lines.length,
        itemBuilder: (context, i) {
          final l = widget.lines[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        l.kind == ItemKind.counter
                            ? 'Bilo ukupno ${fmtQty(l.total, l.unit)}'
                            : 'Bilo ukupno ${l.total}',
                        style: muted,
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _fields[l.itemId],
                    textAlign: TextAlign.right,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    // Kafa i točeno piće se upisuju u gramima ili mililitrima.
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'stanje',
                      suffixText: l.kind == ItemKind.counter
                          ? l.unit.symbol
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(
          onPressed: _busy ? null : _close,
          child: const Text('Zaključi smjenu'),
        ),
      ],
    );
  }
}

/// Kasa način: prodaja po konobaru u smjeni. „Svi” pokazuje udio svakog konobara i
/// koliko je ko prodao kojeg artikla; izbor jednog konobara pokazuje samo njegovo.
/// Pare broji šef za cijelu smjenu, pa manjak ostaje na nivou smjene.
class _WorkerSales extends StatefulWidget {
  const _WorkerSales({
    super.key,
    required this.seq,
    required this.workers,
    this.counted,
    this.kitchen = 0,
  });

  final int seq;
  final List<ShiftWorker> workers;

  /// Dio prodaje koji su jela iz kuhinje; ona nisu u brojanju stanja šanka.
  final int kitchen;

  /// Šank po prebrojanom stanju zaključene smjene, za poređenje sa narudžbama
  /// (bug 22 iz izvještaja 07.12.); null dok je smjena otvorena.
  final int? counted;

  @override
  State<_WorkerSales> createState() => _WorkerSalesState();
}

class _WorkerSalesState extends State<_WorkerSales> {
  /// Izabrani konobar; null je „Svi”.
  String? _workerId;

  static const _muted = TextStyle(color: SankoColors.muted, fontSize: 13);
  static const _head = TextStyle(
    color: SankoColors.muted,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.6,
  );
  static const _num = TextStyle(fontFeatures: tabularFigures);

  @override
  Widget build(BuildContext context) {
    final workers = widget.workers;
    final chief = workers.where((w) => w.chief).firstOrNull;
    final total = workers.fold(0, (sum, w) => sum + w.sold);
    // Smjena sa jednim konobarom: bez filtera, odmah njegova prodaja.
    final single = workers.length == 1;
    final selected = single
        ? workers.single
        : workers.where((w) => w.workerId == _workerId).firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        single
                            ? '${widget.seq}. smjena · prodaja konobara'
                            : '${widget.seq}. smjena · prodaja po konobaru',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (chief != null)
                        Text(
                          single
                              ? 'Konobar: ${chief.name}'
                              : 'Šef smjene: ${chief.name}',
                          style: _muted,
                        ),
                    ],
                  ),
                ),
                Text(
                  fmtKm(total),
                  style: _num.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (widget.kitchen > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Šank ${fmtKm(total - widget.kitchen)} · '
                'kuhinja ${fmtKm(widget.kitchen)}',
                style: _muted,
              ),
            ],
            // Šank po narudžbama i po brojanju stanja; jela nisu na stanju.
            if (widget.counted case final counted?
                when total - widget.kitchen > 0 &&
                    counted != total - widget.kitchen) ...[
              const SizedBox(height: 10),
              Text(
                _mismatch(total - widget.kitchen, counted),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (!single) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _filter(null, 'Svi'),
                  for (final w in workers) _filter(w.workerId, w.name, w.chief),
                ],
              ),
            ],
            const SizedBox(height: 16),
            if (selected == null)
              ..._all(workers, total)
            else
              ..._one(selected, total),
          ],
        ),
      ),
    );
  }

  /// Šank: kucano piće i ono što fali po brojanju stanja se ne slažu.
  static String _mismatch(int ordered, int counted) {
    final diff = fmtKm((ordered - counted).abs());
    return ordered > counted
        ? 'Razlika na šanku $diff: konobari su kucali pića za ${fmtKm(ordered)}, '
              'a po brojanju stanja prodano je za ${fmtKm(counted)}. '
              'Provjerite brojanje i ulaz robe.'
        : 'Razlika na šanku $diff: po brojanju stanja prodano je pića za '
              '${fmtKm(counted)}, a kucano samo za ${fmtKm(ordered)}. '
              'Dio pića je izašao bez narudžbe.';
  }

  Widget _filter(String? id, String label, [bool chief = false]) {
    final on = _workerId == id;
    return ChoiceChip(
      selected: on,
      showCheckmark: false,
      avatar: chief
          ? Icon(
              Icons.star_rounded,
              size: 18,
              color: on ? SankoColors.brass : SankoColors.muted,
            )
          : null,
      label: Text(label),
      labelStyle: TextStyle(
        color: on ? Colors.white : SankoColors.ink,
        fontWeight: FontWeight.w700,
      ),
      selectedColor: SankoColors.navy,
      backgroundColor: Colors.white,
      side: BorderSide(color: on ? SankoColors.navy : SankoColors.line),
      shape: const StadiumBorder(),
      onSelected: (_) => setState(() => _workerId = id),
    );
  }

  String _status(ShiftWorker w) => w.chief
      ? (widget.workers.length == 1
            ? 'Vodio smjenu i brojao pare'
            : 'Šef smjene · brojao pare')
      : w.finished
      ? 'Završio u ${fmtTime(w.finishedAt!)}'
      : 'Nije kliknuo „Završi smjenu”';

  /// Svi konobari: udio u prodaji, pa artikli po konobaru.
  List<Widget> _all(List<ShiftWorker> workers, int total) {
    final names = <String, String>{};
    final qty = <String, Map<String, int>>{};
    for (final w in workers) {
      for (final i in w.items) {
        names[i.itemId] = i.name;
        (qty[i.itemId] ??= {})[w.workerId] = i.qty;
      }
    }
    int sumOf(String itemId) => qty[itemId]!.values.fold(0, (a, b) => a + b);
    final items = names.keys.toList()
      ..sort((a, b) => sumOf(b).compareTo(sumOf(a)));
    return [
      for (final w in workers) _shareRow(w, total),
      if (items.isNotEmpty) ...[
        const SizedBox(height: 18),
        const Text('ARTIKLI PO KONOBARU', style: _head),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, c) {
            const nameMin = 150.0;
            const col = 76.0;
            final width = nameMin + col * (workers.length + 1);
            final table = SizedBox(
              width: width > c.maxWidth ? width : c.maxWidth,
              child: Column(
                children: [
                  _matrixRow([
                    const Text('Artikal', style: _head),
                    for (final w in workers)
                      Text(
                        w.name,
                        style: _head,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                      ),
                    const Text(
                      'Ukupno',
                      style: _head,
                      textAlign: TextAlign.right,
                    ),
                  ], col),
                  const Divider(height: 14),
                  for (final (n, id) in items.indexed)
                    Container(
                      color: n.isOdd ? SankoColors.paper : null,
                      child: _matrixRow([
                        Text(
                          names[id]!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        for (final w in workers)
                          Text(
                            qty[id]![w.workerId]?.toString() ?? '–',
                            textAlign: TextAlign.right,
                            style: _num.copyWith(
                              color: qty[id]![w.workerId] == null
                                  ? SankoColors.line
                                  : SankoColors.ink,
                            ),
                          ),
                        Text(
                          '${sumOf(id)}',
                          textAlign: TextAlign.right,
                          style: _num.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ], col),
                    ),
                ],
              ),
            );
            return width > c.maxWidth
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: table,
                  )
                : table;
          },
        ),
      ],
    ];
  }

  Widget _matrixRow(List<Widget> cells, double col) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      child: Row(
        children: [
          Expanded(child: cells.first),
          for (final c in cells.skip(1)) SizedBox(width: col, child: c),
        ],
      ),
    );
  }

  Widget _shareRow(ShiftWorker w, int total) {
    final share = total == 0 ? 0.0 : w.sold / total;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _workerId = w.workerId),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: w.chief ? SankoColors.navy : SankoColors.paper,
              child: Text(
                w.name.isEmpty ? '?' : w.name.substring(0, 1).toUpperCase(),
                style: TextStyle(
                  color: w.chief ? SankoColors.brass : SankoColors.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          w.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        fmtKm(w.sold),
                        style: _num.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(100),
                    child: LinearProgressIndicator(
                      value: share,
                      minHeight: 6,
                      backgroundColor: SankoColors.paper,
                      color: w.chief ? SankoColors.navy : SankoColors.brass,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${(share * 100).round()} % prodaje'
                    '${w.orders == 0 ? '' : ' · ${w.orders} ${plural(w.orders, 'narudžba', 'narudžbe', 'narudžbi')} · prosjek ${fmtKm(w.averageOrder)}'}'
                    ' · ${_status(w)}',
                    style: _muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Jedan konobar: brojke i šta je prodao.
  List<Widget> _one(ShiftWorker w, int total) {
    final share = total == 0 ? 0 : (w.sold * 100 / total).round();
    Widget stat(String label, String value) => Container(
      constraints: const BoxConstraints(minWidth: 130),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: SankoColors.paper,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _muted),
          const SizedBox(height: 2),
          Text(
            value,
            style: _num.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
    return [
      Text(_status(w), style: _muted),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          stat('Prodao', fmtKm(w.sold)),
          if (w.orders > 0 || w.sold == 0) ...[
            stat('Narudžbi', '${w.orders}'),
            stat('Prosječna narudžba', fmtKm(w.averageOrder)),
          ],
          if (widget.workers.length > 1) stat('Udio u smjeni', '$share %'),
        ],
      ),
      const SizedBox(height: 16),
      if (w.items.isEmpty && w.sold > 0)
        // Starija baza šalje samo iznos, bez artikala i broja narudžbi.
        const Text(
          'Artikli po konobaru još nisu dostupni: na bazi treba pokrenuti '
          'skriptu za prodaju po konobaru.',
          style: _muted,
        )
      else if (w.items.isEmpty)
        const Text('Nije kucao narudžbe u ovoj smjeni.', style: _muted)
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: const [
              Expanded(child: Text('ARTIKAL', style: _head)),
              SizedBox(
                width: 60,
                child: Text('KOL.', style: _head, textAlign: TextAlign.right),
              ),
              SizedBox(
                width: 100,
                child: Text('IZNOS', style: _head, textAlign: TextAlign.right),
              ),
            ],
          ),
        ),
        const Divider(height: 14),
        for (final (n, i) in w.items.indexed)
          Container(
            color: n.isOdd ? SankoColors.paper : null,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    i.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: Text(
                    '${i.qty}',
                    textAlign: TextAlign.right,
                    style: _num.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: Text(
                    fmtKm(i.amount),
                    textAlign: TextAlign.right,
                    style: _num,
                  ),
                ),
              ],
            ),
          ),
      ],
    ];
  }
}

/// Storno: narudžbe koje su konobari poništili, ko, kada i zašto. Nisu u prodanom.
/// Lokal sa kuhinjom: koja su jela prodana i za koliko, iz narudžbi.
class _KitchenSales extends StatelessWidget {
  const _KitchenSales({required this.sales});

  final List<KitchenSale> sales;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    const head = TextStyle(
      color: SankoColors.muted,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );
    const num = TextStyle(fontFeatures: tabularFigures);
    final total = sales.fold(0, (sum, s) => sum + s.amount);
    final qty = sales.fold(0, (sum, s) => sum + s.qty);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.restaurant_outlined,
                  size: 20,
                  color: SankoColors.muted,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Kuhinja · prodana jela',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  fmtKm(total),
                  style: num.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '$qty ${plural(qty, 'porcija', 'porcije', 'porcija')} iz narudžbi '
              '(bez storna). Namirnice su skinute sa stanja po normativu.',
              style: muted,
            ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  Expanded(child: Text('JELO', style: head)),
                  SizedBox(
                    width: 70,
                    child: Text(
                      'KOL.',
                      style: head,
                      textAlign: TextAlign.right,
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: Text(
                      'IZNOS',
                      style: head,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 14),
            for (final (i, s) in sales.indexed)
              Container(
                color: i.isOdd ? SankoColors.paper : null,
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    SizedBox(
                      width: 70,
                      child: Text(
                        '${s.qty}',
                        textAlign: TextAlign.right,
                        style: num.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    SizedBox(
                      width: 110,
                      child: Text(
                        fmtKm(s.amount),
                        textAlign: TextAlign.right,
                        style: num,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Cancelled extends StatelessWidget {
  const _Cancelled({required this.orders});

  final List<Order> orders;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    final total = orders.fold(0, (sum, o) => sum + o.total);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Storno · ${orders.length} '
              '${plural(orders.length, 'narudžba', 'narudžbe', 'narudžbi')} · '
              '${fmtKm(total)}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            const Text(
              'Nije u prodanom; roba je vraćena na stanje.',
              style: muted,
            ),
            const SizedBox(height: 8),
            for (final o in orders)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${o.workerName} · ${o.title} · '
                            '${o.lines.map((l) => '${l.qty}× ${l.label}').join(', ')}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          fmtKm(o.total),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Kucano ${fmtTime(o.createdAt)}, stornirano '
                      '${fmtTime(o.cancelledAt!)} · ${o.cancelReason ?? ''}',
                      style: muted,
                    ),
                    // Šank je narudžbu već završio: piće je posluženo (bug 2).
                    if (o.isDone)
                      Text(
                        'Stornirano poslije posluživanja (gotovo '
                        '${fmtTime(o.doneAt!)})',
                        style: const TextStyle(
                          color: SankoColors.failed,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Zapisi o ispravkama: šta je, kada i zašto promijenjeno.
class _Corrections extends StatelessWidget {
  const _Corrections({
    required this.corrections,
    required this.shifts,
    required this.showShift,
  });

  final List<ShiftCorrection> corrections;
  final List<Shift> shifts;
  final bool showShift;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ispravke',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final c in corrections)
              if (isCompact(context))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.itemName}: ${correctionText(c)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                      Text(
                        [
                          '${fmtDate(c.correctedAt)} ${fmtTime(c.correctedAt)}',
                          if (showShift)
                            'smjena ${shifts.firstWhere((s) => s.id == c.shiftId).seq}',
                          ?c.note,
                        ].join(' · '),
                        style: muted,
                      ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 150,
                        child: Text(
                          '${fmtDate(c.correctedAt)} ${fmtTime(c.correctedAt)}',
                          style: muted,
                        ),
                      ),
                      if (showShift)
                        SizedBox(
                          width: 90,
                          child: Text(
                            'Smjena ${shifts.firstWhere((s) => s.id == c.shiftId).seq}',
                            style: muted,
                          ),
                        ),
                      SizedBox(
                        width: 180,
                        child: Text(
                          c.itemName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: Text(
                          correctionText(c),
                          style: const TextStyle(fontFeatures: tabularFigures),
                        ),
                      ),
                      Expanded(child: Text(c.note ?? '', style: muted)),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Gazda ispravlja ostatak i primljeno u zaključenoj smjeni.
class _CorrectShiftDialog extends StatefulWidget {
  const _CorrectShiftDialog({required this.shift, required this.lines});

  final Shift shift;
  final List<ObracunLine> lines;

  @override
  State<_CorrectShiftDialog> createState() => _CorrectShiftDialogState();
}

class _CorrectShiftDialogState extends State<_CorrectShiftDialog> {
  late final _closing = {
    for (final l in widget.lines)
      l.itemId: TextEditingController(text: '${l.closing ?? ''}'),
  };
  late final _received = {
    for (final l in widget.lines)
      l.itemId: TextEditingController(text: '${l.received}'),
  };
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [..._closing.values, ..._received.values, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Utrošeno sa trenutno unesenim brojevima; null dok polje nije ispravno.
  int? _consumed(ObracunLine l) {
    final closing = int.tryParse(_closing[l.itemId]!.text.trim());
    final received = int.tryParse(_received[l.itemId]!.text.trim());
    if (closing == null || received == null) return null;
    // Kod kafe i točenog pića su ulaz i ostatak u gramima ili mililitrima,
    // a utrošeno u porcijama.
    return (l.opening + received - closing) ~/ l.portion;
  }

  Future<void> _save() async {
    final changes = <ItemCorrection>[];
    for (final l in widget.lines) {
      final closing = int.tryParse(_closing[l.itemId]!.text.trim());
      final received = int.tryParse(_received[l.itemId]!.text.trim());
      if (closing == null || received == null) {
        showError(context, 'Provjerite brojeve za ${l.name}.');
        return;
      }
      if (closing != l.closing || received != l.received) {
        changes.add(
          ItemCorrection(
            itemId: l.itemId,
            closing: closing != l.closing ? closing : null,
            received: received != l.received ? received : null,
          ),
        );
      }
    }
    if (changes.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() => _busy = true);
    final data = AdminScope.of(context);
    final saved = await guard(
      context,
      () => data.correctShift(widget.shift.id, changes, note: _note.text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    const header = TextStyle(
      color: SankoColors.muted,
      fontSize: 12,
      fontWeight: FontWeight.w700,
    );
    final compact = isCompact(context);
    Widget field(
      TextEditingController c,
      String key, {
      double? width = 100,
      String? label,
    }) => SizedBox(
      width: width,
      child: TextField(
        key: ValueKey(key),
        controller: c,
        textAlign: TextAlign.right,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d*'))],
        decoration: InputDecoration(isDense: true, labelText: label),
        onChanged: (_) => setState(() {}),
      ),
    );
    Widget consumedText(ObracunLine l, int? consumed) {
      final changed = consumed != l.consumed;
      return Text(
        consumed == null ? '–' : '$consumed',
        textAlign: TextAlign.right,
        style: TextStyle(
          fontFeatures: tabularFigures,
          fontWeight: changed ? FontWeight.w800 : FontWeight.w400,
          color: changed ? SankoColors.navy : SankoColors.muted,
        ),
      );
    }

    return AlertDialog(
      title: Text(
        'Ispravka smjene ${widget.shift.seq} (${widget.shift.workerName})',
      ),
      content: _DialogBody(
        width: 640,
        height: 520,
        header: [
          const Text(
            'Promijenite ostatak ili primljeno gdje je greška. Ispravljen ostatak '
            'postaje početno stanje u sljedećoj smjeni, a svaka promjena se zapisuje.',
          ),
          const SizedBox(height: 14),
          if (!compact)
            const Row(
              children: [
                Expanded(child: Text('Artikal', style: header)),
                SizedBox(
                  width: 100,
                  child: Text(
                    'Primljeno',
                    style: header,
                    textAlign: TextAlign.right,
                  ),
                ),
                SizedBox(width: 12),
                SizedBox(
                  width: 100,
                  child: Text(
                    'Ostatak',
                    style: header,
                    textAlign: TextAlign.right,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    'Utrošeno',
                    style: header,
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 6),
        ],
        itemCount: widget.lines.length,
        itemBuilder: (context, i) {
          final l = widget.lines[i];
          final consumed = _consumed(l);
          // Telefon: naziv, pa polja ispod njega.
          if (compact) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Jedinica je uz naziv: u uskom polju se oznaka ne bi vidjela cijela.
                  Text(
                    l.kind == ItemKind.counter
                        ? '${l.name} (${l.unit.symbol})'
                        : l.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: field(
                          _received[l.itemId]!,
                          'primljeno-${l.itemId}',
                          width: null,
                          label: 'Primljeno',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: field(
                          _closing[l.itemId]!,
                          'ostatak-${l.itemId}',
                          width: null,
                          label: 'Ostatak',
                        ),
                      ),
                      SizedBox(
                        width: 84,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            const Text(
                              'utrošeno',
                              style: TextStyle(
                                color: SankoColors.muted,
                                fontSize: 11,
                              ),
                            ),
                            consumedText(l, consumed),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                field(_received[l.itemId]!, 'primljeno-${l.itemId}'),
                const SizedBox(width: 12),
                field(_closing[l.itemId]!, 'ostatak-${l.itemId}'),
                SizedBox(width: 90, child: consumedText(l, consumed)),
              ],
            ),
          );
        },
        footer: [
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              labelText: 'Razlog ispravke (npr. greška u brojanju)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Sačuvaj ispravku'),
        ),
      ],
    );
  }
}

typedef _Segment = ({String? id, String title, String sub, bool open});

/// Izbor cijelog dana ili jedne smjene: kartice u dva reda teksta (smjena, pa ko i
/// kada). Prelamaju se u redove, pa se uvijek vide sve smjene: na telefonu dvije
/// u redu, na širem ekranu jedna do druge.
class _ShiftSwitcher extends StatelessWidget {
  const _ShiftSwitcher({
    required this.segments,
    required this.selected,
    required this.onSelect,
  });

  final List<_Segment> segments;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 8.0;
        final width = c.maxWidth < 560 ? (c.maxWidth - gap) / 2 : 210.0;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final s in segments)
              SizedBox(width: width, child: _segment(s, s.id == selected)),
          ],
        );
      },
    );
  }

  Widget _segment(_Segment s, bool on) {
    return Material(
      color: on ? SankoColors.navy : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: on ? SankoColors.navy : SankoColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onSelect(s.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      s.title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: on ? Colors.white : SankoColors.ink,
                      ),
                    ),
                  ),
                  if (s.open) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: SankoColors.waiting.withValues(
                          alpha: on ? 0.25 : 0.2,
                        ),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        'u toku',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: on
                              ? SankoColors.waiting
                              : SankoColors.warnText,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                s.sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.25,
                  fontFeatures: tabularFigures,
                  color: on ? Colors.white70 : SankoColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Jedan od tri glavna iznosa obračuna.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.amount,
    this.highlight = false,
  });

  final String label;
  final int amount;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 208,
      height: 116,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: highlight ? SankoColors.navy : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: highlight ? SankoColors.navy : SankoColors.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: highlight ? SankoColors.brass : SankoColors.muted,
            ),
          ),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  fmtMoney(amount),
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    fontFeatures: tabularFigures,
                    color: highlight ? Colors.white : SankoColors.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'KM',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: highlight ? Colors.white70 : SankoColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ukupna zarada: za predati minus nabavna vrijednost svih prodanih artikala.
class _ProfitStat extends StatelessWidget {
  const _ProfitStat({required this.obracun});

  final Obracun obracun;

  @override
  Widget build(BuildContext context) {
    final missing = obracun.missingCost;
    final note = !obracun.hasCosts
        ? 'upišite nabavne cijene'
        : missing.isEmpty
        ? 'za predati − nabavna ${fmtKm(obracun.purchase)}'
        : 'bez nabavne cijene: ${missing.map((l) => l.name).join(', ')}';
    return Tooltip(
      message:
          'Za predati minus nabavna vrijednost svih prodanih artikala.\n'
          'Nabavna vrijednost prodanog: ${fmtKm(obracun.purchase)}',
      child: Container(
        width: 208,
        height: 116,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: SankoColors.profit.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Ukupna zarada',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: SankoColors.profit,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(
                // Bez nabavnih cijena zarada bi bila isto što i promet, pa se
                // ne pokazuje broj koji zavarava.
                obracun.hasCosts ? fmtKm(obracun.totalProfit) : '—',
                style: TextStyle(
                  fontSize: 28,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  fontFeatures: tabularFigures,
                  color: obracun.hasCosts ? SankoColors.ink : SankoColors.muted,
                ),
              ),
            ),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: missing.isEmpty
                    ? SankoColors.muted
                    : SankoColors.warnText,
                fontWeight: missing.isEmpty ? FontWeight.w500 : FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tabela kao u knjizi šanka; na širokom ekranu se dijeli u dvije kolone.
/// Predano gotovinom i karticama, i razlika prema za predati.
class _HandoverStat extends StatelessWidget {
  const _HandoverStat({required this.obracun});

  final Obracun obracun;

  @override
  Widget build(BuildContext context) {
    final difference = obracun.difference!;
    final error = Theme.of(context).colorScheme.error;
    final (label, color) = difference < 0
        ? ('Manjak', error)
        : difference > 0
        ? ('Višak', SankoColors.ink)
        : ('Tačno predano', SankoColors.muted);
    return Container(
      width: 250,
      height: 116,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: difference < 0 ? error.withValues(alpha: 0.08) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: difference < 0 ? error : SankoColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Predano',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: SankoColors.muted,
            ),
          ),
          Text(
            fmtKm(obracun.handedOver!),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              fontFeatures: tabularFigures,
            ),
          ),
          Text(
            'gotovina ${fmtMoney(obracun.cash!)}, kartice ${fmtMoney(obracun.card ?? 0)}',
            style: const TextStyle(fontSize: 12, color: SankoColors.muted),
          ),
          const Spacer(),
          Text(
            difference == 0 ? label : '$label ${fmtKm(difference.abs())}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Sadržaj dijaloga sa listom artikala. Na računaru je zaglavlje iznad liste koja ima
/// svoj klizač; na telefonu se zaglavlje, lista i podnožje pomjeraju zajedno, u visini
/// koja ostane iznad tastature.
class _DialogBody extends StatelessWidget {
  const _DialogBody({
    required this.width,
    required this.height,
    required this.header,
    required this.itemCount,
    required this.itemBuilder,
    this.footer = const [],
  });

  final double width;
  final double height;
  final List<Widget> header;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    if (!isCompact(context)) {
      return SizedBox(
        width: width,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...header,
            Expanded(
              child: ListView.separated(
                itemCount: itemCount,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: itemBuilder,
              ),
            ),
            ...footer,
          ],
        ),
      );
    }
    // Naslov, dugmad i rubovi dijaloga zauzimaju oko 260 tačaka.
    final media = MediaQuery.of(context);
    final free = media.size.height - media.viewInsets.bottom - 260;
    return SizedBox(
      width: width,
      height: free.clamp(160.0, height * 1.4),
      child: ListView(
        children: [
          ...header,
          for (var i = 0; i < itemCount; i++) ...[
            if (i > 0) const Divider(),
            itemBuilder(context, i),
          ],
          ...footer,
        ],
      ),
    );
  }
}

/// Polje za iznos u KM; prazno znači nula.
class _MoneyField extends StatelessWidget {
  const _MoneyField({
    required this.controller,
    required this.label,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    // Na telefonu tri polja stanu u red bez oznake valute.
    final compact = isCompact(context);
    return SizedBox(
      width: compact ? null : 150,
      child: TextField(
        controller: controller,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          // U uskom polju oznaka stane cijela samo kad je mala, iznad iznosa.
          floatingLabelBehavior: compact ? FloatingLabelBehavior.always : null,
          contentPadding: compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 14)
              : null,
          suffixText: compact ? null : 'KM',
        ),
        onChanged: (_) => onChanged?.call(),
      ),
    );
  }
}

/// Polja za kuhinju i predaju: na telefonu u jednom redu, na računaru jedno do drugog.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({required this.fields});

  final List<Widget> fields;

  @override
  Widget build(BuildContext context) {
    if (!isCompact(context)) {
      return Wrap(spacing: 12, runSpacing: 12, children: fields);
    }
    return Row(
      children: [
        for (final (i, f) in fields.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: f),
        ],
      ],
    );
  }
}

/// Iznos iz polja u feninzima; prazno je nula, null kad nije ispravan.
int? _money(TextEditingController c) =>
    c.text.trim().isEmpty ? 0 : parseMoney(c.text.replaceAll(' ', ''));

/// Gazda upisuje ili ispravlja kuhinju i predaju zaključene smjene.
class _HandoverDialog extends StatefulWidget {
  const _HandoverDialog({required this.shift, required this.obracun});

  final Shift shift;
  final Obracun obracun;

  @override
  State<_HandoverDialog> createState() => _HandoverDialogState();
}

class _HandoverDialogState extends State<_HandoverDialog> {
  late final _kitchen = TextEditingController(
    text: fmtMoney(widget.obracun.kitchen).replaceAll('.', ''),
  );
  late final _cash = TextEditingController(
    text: widget.obracun.cash == null
        ? ''
        : fmtMoney(widget.obracun.cash!).replaceAll('.', ''),
  );
  late final _card = TextEditingController(
    text: widget.obracun.card == null
        ? ''
        : fmtMoney(widget.obracun.card!).replaceAll('.', ''),
  );
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_kitchen, _cash, _card, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final kitchen = _money(_kitchen);
    final cash = _money(_cash);
    final card = _money(_card);
    if (kitchen == null || cash == null || card == null) {
      showError(context, 'Iznos nije ispravan. Primjer: 120,50');
      return;
    }
    setState(() => _busy = true);
    final data = AdminScope.of(context);
    final saved = await guard(
      context,
      () => data.setHandover(
        widget.shift.id,
        Handover(kitchen: kitchen, cash: cash, card: card),
        note: _note.text,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final kitchen = _money(_kitchen);
    final cash = _money(_cash);
    final card = _money(_card);
    final preview = kitchen == null || cash == null || card == null
        ? null
        : widget.obracun.withHandover(kitchen: kitchen, cash: cash, card: card);
    return AlertDialog(
      scrollable: true,
      title: Text(
        'Kuhinja i predaja, smjena ${widget.shift.seq} (${widget.shift.workerName})',
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Upišite iznos kuhinje i koliko je novca predano. Svaka promjena se zapisuje.',
            ),
            const SizedBox(height: 16),
            _MoneyRow(
              fields: [
                _MoneyField(
                  controller: _kitchen,
                  label: 'Kuhinja',
                  onChanged: () => setState(() {}),
                ),
                _MoneyField(
                  controller: _cash,
                  label: 'Gotovina',
                  onChanged: () => setState(() {}),
                ),
                _MoneyField(
                  controller: _card,
                  label: 'Kartice',
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (preview != null)
              Text(
                'Za predati ${fmtKm(preview.total)}, predano ${fmtKm(preview.handedOver!)}: '
                '${preview.difference! < 0
                    ? 'manjak ${fmtKm(-preview.difference!)}'
                    : preview.difference! > 0
                    ? 'višak ${fmtKm(preview.difference!)}'
                    : 'tačno'}.',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Razlog',
                helperText: 'npr. konobar donio ostatak novca',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Odustani'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Sačuvaj'),
        ),
      ],
    );
  }
}

/// Upozorenje na nisku zalihu na današnjem obračunu.
class _LowStockNote extends StatelessWidget {
  const _LowStockNote({required this.forecasts});

  final List<StockForecast> forecasts;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: SankoColors.waiting.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            size: 18,
            color: SankoColors.ink,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Niska zaliha: '
              '${forecasts.map((f) => '${f.level.name} (${stockText(f)})').join(', ')}.',
              style: const TextStyle(color: SankoColors.ink, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnusualNote extends StatelessWidget {
  const _UnusualNote({required this.perShift});

  final bool perShift;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: SankoColors.waiting.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.flag_outlined, size: 18, color: SankoColors.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Označeni artikli imaju mnogo veću potrošnju nego inače '
              '(prosjek ${perShift ? 'po smjeni' : 'po danu'} zadnjih 30 dana). '
              'Provjerite brojanje i ulaz.',
              style: const TextStyle(color: SankoColors.ink, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _ObracunTables extends StatelessWidget {
  const _ObracunTables({
    required this.lines,
    required this.expected,
    required this.perShift,
    required this.onOpen,
  });

  /// Klik na artikal otvara njegovu historiju.
  final void Function(ObracunLine line) onOpen;

  final List<ObracunLine> lines;

  /// Uobičajena potrošnja za artikle čija je potrošnja neobično velika.
  final Map<String, double> expected;
  final bool perShift;

  @override
  Widget build(BuildContext context) {
    if (isCompact(context)) {
      return _ObracunCards(
        lines: lines,
        expected: expected,
        perShift: perShift,
        onOpen: onOpen,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // U uskom prozoru tabela zadržava čitljivu širinu i pomjera se vodoravno.
        if (constraints.maxWidth < 780) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 780,
              child: _ObracunTable(
                lines: lines,
                firstNumber: 1,
                expected: expected,
                perShift: perShift,
                onOpen: onOpen,
              ),
            ),
          );
        }
        // Ispod ove širine brojevi u dvije kolone ne stanu, pa ostaje jedna tabela.
        if (constraints.maxWidth < 1450) {
          return Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: _ObracunTable(
                lines: lines,
                firstNumber: 1,
                expected: expected,
                perShift: perShift,
                onOpen: onOpen,
              ),
            ),
          );
        }
        final half = (lines.length + 1) ~/ 2;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ObracunTable(
                lines: lines.sublist(0, half),
                firstNumber: 1,
                expected: expected,
                perShift: perShift,
                onOpen: onOpen,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _ObracunTable(
                lines: lines.sublist(half),
                firstNumber: half + 1,
                expected: expected,
                perShift: perShift,
                onOpen: onOpen,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ObracunTable extends StatelessWidget {
  const _ObracunTable({
    required this.lines,
    required this.firstNumber,
    required this.expected,
    required this.perShift,
    required this.onOpen,
  });

  final void Function(ObracunLine line) onOpen;

  final List<ObracunLine> lines;
  final int firstNumber;
  final Map<String, double> expected;
  final bool perShift;

  @override
  Widget build(BuildContext context) {
    const header = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 12,
      color: SankoColors.muted,
    );
    const number = TextStyle(
      fontSize: 14,
      fontFeatures: tabularFigures,
      color: SankoColors.ink,
    );

    Widget cell(
      String s, {
      TextStyle style = number,
      bool right = true,
      int maxLines = 1,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Text(
        s,
        style: style,
        textAlign: right ? TextAlign.right : TextAlign.left,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      ),
    );
    String qty(int? v) => v == null ? '–' : '$v';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Table(
        border: const TableBorder(
          horizontalInside: BorderSide(color: SankoColors.line),
        ),
        columnWidths: const {
          0: FixedColumnWidth(48),
          1: FlexColumnWidth(2.2),
          2: FlexColumnWidth(),
          3: FlexColumnWidth(),
          4: FlexColumnWidth(),
          5: FlexColumnWidth(),
          6: FlexColumnWidth(),
          7: FlexColumnWidth(0.9),
          8: FlexColumnWidth(1.2),
          9: FlexColumnWidth(1.3),
        },
        children: [
          TableRow(
            decoration: const BoxDecoration(color: SankoColors.paper),
            children: [
              cell('#', style: header),
              cell('Naziv artikla', style: header, right: false),
              cell('Ostatak prije', style: header),
              cell('Primljeno', style: header),
              cell('Ukupno', style: header),
              cell('Utrošeno', style: header),
              cell('Ostatak', style: header),
              cell('Cijena', style: header),
              cell('Iznos', style: header),
              // Prodajna minus nabavna vrijednost prodanog artikla.
              cell('Zarada po artiklu', style: header, maxLines: 2),
            ],
          ),
          for (final (i, l) in lines.indexed)
            TableRow(
              decoration: l.hasAnomaly
                  ? const BoxDecoration(color: Color(0xFFFDECEC))
                  : expected.containsKey(l.itemId)
                  ? BoxDecoration(
                      color: SankoColors.waiting.withValues(alpha: 0.18),
                    )
                  : null,
              children: [
                for (final c in <Widget>[
                  cell(
                    '${firstNumber + i}',
                    style: number.copyWith(color: SankoColors.muted),
                  ),
                  Tooltip(
                    message: 'Kada je prodano',
                    child: Row(
                      children: [
                        Flexible(
                          child: cell(
                            l.name,
                            right: false,
                            style: number.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const Icon(
                          Icons.schedule,
                          size: 15,
                          color: SankoColors.muted,
                        ),
                      ],
                    ),
                  ),
                  cell('${l.opening}'),
                  cell(l.received == 0 ? '' : '${l.received}'),
                  cell('${l.total}'),
                  if (expected.containsKey(l.itemId))
                    Tooltip(
                      message:
                          'Inače oko ${fmtAvg(expected[l.itemId]!)} '
                          '${perShift ? 'po smjeni' : 'po danu'}',
                      child: cell(
                        qty(l.consumed),
                        style: number.copyWith(fontWeight: FontWeight.w800),
                      ),
                    )
                  else
                    cell(qty(l.consumed)),
                  cell(qty(l.closing)),
                  cell(
                    fmtMoney(l.price),
                    style: number.copyWith(color: SankoColors.muted),
                  ),
                  cell(
                    l.amount == null || l.amount == 0
                        ? '–'
                        : fmtMoney(l.amount!),
                    style: number.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Tooltip(
                    message: l.cost == null
                        ? 'Nema nabavne cijene; upišite je u Artiklima'
                        : 'Nabavna vrijednost ${l.purchase == null ? '–' : fmtKm(l.purchase!)}',
                    child: cell(
                      l.profit == null || l.consumed == 0
                          ? '–'
                          : fmtMoney(l.profit!),
                      style: number.copyWith(
                        fontWeight: FontWeight.w700,
                        color: SankoColors.profit,
                      ),
                    ),
                  ),
                ])
                  TableRowInkWell(onTap: () => onOpen(l), child: c),
              ],
            ),
        ],
      ),
    );
  }
}

class _Expenses extends StatelessWidget {
  const _Expenses({
    required this.shifts,
    required this.expenses,
    required this.showShift,
  });

  final List<Shift> shifts;
  final Map<String, List<Expense>> expenses;
  final bool showShift;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final s in shifts)
        for (final e in expenses[s.id]!) (s, e),
    ];
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    final compact = isCompact(context);
    return Card(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compact ? 0 : 116),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Rashod po stavkama',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: SankoColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              if (rows.isEmpty)
                const Text('Nema rashoda', style: TextStyle(fontSize: 15)),
              for (final (s, e) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(fmtTime(e.createdAt), style: muted),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.description,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            // Telefon: ime ide ispod opisa, da ga ne istisne.
                            if (showShift && compact)
                              Text(s.workerName, style: muted),
                          ],
                        ),
                      ),
                      if (compact)
                        const SizedBox(width: 12)
                      else if (showShift)
                        Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Text(s.workerName, style: muted),
                        ),
                      Text(
                        fmtMoney(e.amount),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Smjena koja još nije zaključena, sa dugmetom da je gazda zaključi.
class _OpenShiftNote extends StatelessWidget {
  const _OpenShiftNote({required this.shift, required this.onClose});

  final Shift shift;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final compact = isCompact(context);
    final text = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.schedule, size: 18, color: SankoColors.ink),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Smjena ${shift.seq} (${shift.workerName}) još nije zaključena, '
            'pa utrošeno i iznos za nju nisu konačni.',
            style: const TextStyle(color: SankoColors.ink, fontSize: 14),
          ),
        ),
      ],
    );
    final button = FilledButton(
      onPressed: onClose,
      child: const Text('Zaključi smjenu'),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: SankoColors.waiting.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [text, const SizedBox(height: 12), button],
            )
          : Row(
              children: [
                Expanded(child: text),
                const SizedBox(width: 12),
                button,
              ],
            ),
    );
  }
}

/// Iznosi obračuna na telefonu: jedna kartica umjesto pet velikih.
class _CompactSummary extends StatelessWidget {
  const _CompactSummary({required this.obracun});

  final Obracun obracun;

  @override
  Widget build(BuildContext context) {
    final difference = obracun.difference;
    const red = Color(0xFFFF8A80);
    Widget row(String label, String value, {String? sub}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                ),
                if (sub != null)
                  Text(
                    sub,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
              ],
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );
    Widget pill(String label, String value, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        decoration: BoxDecoration(
          color: SankoColors.navyRaised,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final missing = obracun.missingCost;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          decoration: BoxDecoration(
            color: SankoColors.navy,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Za predati',
                style: TextStyle(
                  color: SankoColors.brass,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  fmtKm(obracun.total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 38,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  pill(
                    'Zarada',
                    obracun.hasCosts
                        ? fmtKm(obracun.totalProfit)
                        : 'bez nabavnih',
                    obracun.hasCosts ? SankoColors.ok : Colors.white54,
                  ),
                  const SizedBox(width: 8),
                  if (difference == null)
                    pill('Predaja', 'nije unesena', Colors.white54)
                  else if (difference < 0)
                    pill('Predaja', 'Manjak ${fmtKm(-difference)}', red)
                  else if (difference > 0)
                    pill(
                      'Predaja',
                      'Višak ${fmtKm(difference)}',
                      SankoColors.waiting,
                    )
                  else
                    pill('Predaja', 'Tačno', SankoColors.ok),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(color: Colors.white12, height: 1),
              const SizedBox(height: 8),
              row('Šank', fmtKm(obracun.sank)),
              row('Kuhinja', fmtKm(obracun.kitchen)),
              row(
                'Rashod',
                '${obracun.expenses > 0 ? '− ' : ''}${fmtKm(obracun.expenses)}',
              ),
              if (obracun.handedOver != null)
                row(
                  'Predano',
                  fmtKm(obracun.handedOver!),
                  sub:
                      'gotovina ${fmtMoney(obracun.cash!)}, '
                      'kartice ${fmtMoney(obracun.card ?? 0)}',
                ),
            ],
          ),
        ),
        if (obracun.hasCosts && missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            child: Text(
              'Zarada bez: ${missing.map((l) => l.name).join(', ')} (nema nabavne cijene)',
              style: const TextStyle(
                fontSize: 12,
                color: SankoColors.warnText,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }
}

/// Artikli obračuna na telefonu: kartica po artiklu umjesto tabele. Prvo se vide
/// samo artikli koji su prodani, primljeni ili traže pažnju.
class _ObracunCards extends StatefulWidget {
  const _ObracunCards({
    required this.lines,
    required this.expected,
    required this.perShift,
    required this.onOpen,
  });

  final void Function(ObracunLine line) onOpen;

  final List<ObracunLine> lines;
  final Map<String, double> expected;
  final bool perShift;

  @override
  State<_ObracunCards> createState() => _ObracunCardsState();
}

class _ObracunCardsState extends State<_ObracunCards> {
  bool _all = false;

  bool _matters(ObracunLine l) =>
      (l.consumed ?? 0) != 0 ||
      l.received != 0 ||
      l.hasAnomaly ||
      widget.expected.containsKey(l.itemId);

  String _detail(ObracunLine l) {
    final sold = l.consumed == null
        ? ''
        : ' · ${l.kind == ItemKind.counter ? 'porcija' : 'utrošeno'} '
              '${l.consumed} × ${fmtMoney(l.price)}';
    if (l.kind == ItemKind.counter) {
      final received = l.received == 0
          ? ''
          : ' + ${fmtQty(l.received, l.unit)}';
      final end = l.closing == null ? '' : ' → ${fmtQty(l.closing!, l.unit)}';
      return '${fmtQty(l.opening, l.unit)}$received$end$sold';
    }
    final received = l.received == 0 ? '' : ' + ${l.received}';
    final end = l.closing == null ? '' : ' → ${l.closing}';
    return '${l.opening}$received$end$sold';
  }

  @override
  Widget build(BuildContext context) {
    final shown = _all ? widget.lines : widget.lines.where(_matters).toList();
    final hidden = widget.lines.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Artikli',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            if (_all || hidden > 0)
              TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Samo prodano' : 'Svi artikli (+$hidden)'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (shown.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text('Još ništa nije prodano.'),
            ),
          )
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, l) in shown.indexed) ...[
                  if (i > 0) const Divider(),
                  InkWell(onTap: () => widget.onOpen(l), child: _card(l)),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _card(ObracunLine l) {
    final usual = widget.expected[l.itemId];
    return Container(
      color: l.hasAnomaly
          ? const Color(0xFFFDECEC)
          : usual != null
          ? SankoColors.waiting.withValues(alpha: 0.18)
          : null,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                l.amount == null || l.amount == 0 ? '–' : fmtMoney(l.amount!),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            _detail(l),
            style: const TextStyle(
              color: SankoColors.muted,
              fontSize: 13,
              fontFeatures: tabularFigures,
            ),
          ),
          if (l.profit != null && (l.consumed ?? 0) != 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Zarada po artiklu ${fmtKm(l.profit!)}',
                style: const TextStyle(
                  color: SankoColors.profit,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
          if (l.hasAnomaly)
            const Padding(
              padding: EdgeInsets.only(top: 3),
              child: Text(
                'Prebrojano više nego što je moglo biti',
                style: TextStyle(
                  color: Color(0xFFB3261E),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else if (usual != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Neobično mnogo: inače oko ${fmtAvg(usual)} '
                '${widget.perShift ? 'po smjeni' : 'po danu'}',
                style: const TextStyle(
                  color: SankoColors.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
