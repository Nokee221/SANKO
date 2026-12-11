import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../domain/stats.dart';
import '../format.dart';
import '../theme.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';

/// Stanje i procjena zalihe: zadnje zaključeno stanje, i za koliko dana je dovoljno.
class _StanjeData {
  const _StanjeData(this.stock, this.forecasts);

  final PreviousStock stock;

  /// Procjena po artiklu (samo artikli na komad), po id-u artikla.
  final Map<String, StockForecast> forecasts;
}

enum _Filter { all, low, pieces, counter, kitchen }

/// Koliko je čega ostalo nakon zadnje zaključene smjene, sa pretragom, filterom
/// za nisku zalihu i trakom koja pokazuje za koliko dana je roba dovoljna.
class StanjePage extends StatefulWidget {
  const StanjePage({super.key});

  @override
  State<StanjePage> createState() => _StanjePageState();
}

class _StanjePageState extends State<StanjePage> {
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isLow(StockRow r, Map<String, StockForecast> f) =>
      r.qty <= 0 || (f[r.itemId]?.isLow ?? false);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          title: 'Stanje',
          children: [
            const Spacer(),
            IconButton(
              tooltip: 'Osvježi',
              icon: const Icon(Icons.refresh),
              onPressed: () => AdminScope.of(context).refresh(),
            ),
          ],
        ),
        Expanded(
          child: AdminLoader<_StanjeData>(
            load: (data) async {
              final today = dateOnly(DateTime.now());
              final history = ItemStats.compute(
                await data.statLines(
                  today.subtract(const Duration(days: 30)),
                  today.subtract(const Duration(days: 1)),
                ),
              );
              final forecasts = forecastStock(
                await data.currentStock(),
                history,
                minimums: {
                  for (final i in await data.items())
                    if (i.minQty != null) i.id: i.minQty!,
                },
              );
              return _StanjeData(await data.previousStock(), {
                for (final f in forecasts) f.level.itemId: f,
              });
            },
            builder: (context, d) {
              final stock = d.stock;
              if (stock.rows.isEmpty) {
                return const EmptyState(text: 'Još nema artikala.');
              }
              final shift = stock.shift;
              final query = _search.text.trim().toLowerCase();
              final low = stock.rows
                  .where((r) => _isLow(r, d.forecasts))
                  .length;
              final rows = [
                for (final r in stock.rows)
                  if ((query.isEmpty || r.name.toLowerCase().contains(query)) &&
                      switch (_filter) {
                        _Filter.all => true,
                        _Filter.low => _isLow(r, d.forecasts),
                        _Filter.pieces => r.kind == ItemKind.stock,
                        _Filter.counter => r.kind == ItemKind.counter,
                        _Filter.kitchen => r.kind == ItemKind.namirnica,
                      })
                    r,
              ];
              return ListView(
                padding: pagePadding(context),
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shift == null
                                ? 'Još nema zaključene smjene; prikazano je početno stanje.'
                                : 'Ostalo nakon smjene ${shift.seq}, ${shift.workerName} · '
                                      '${weekdayName(shift.businessDate)}, ${fmtDate(shift.businessDate)}'
                                      '${shift.closedAt == null ? '' : ' u ${fmtTime(shift.closedAt!)}'}',
                            style: const TextStyle(
                              color: SankoColors.muted,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _Totals(
                            rows: [
                              for (final r in stock.rows)
                                if (r.kind.isBar) r,
                            ],
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'Traži artikal',
                              prefixIcon: const Icon(Icons.search),
                              isDense: true,
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Obriši pretragu',
                                      icon: const Icon(Icons.close),
                                      onPressed: () => setState(_search.clear),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final chip in [
                                  _chip(_Filter.all, 'Sve'),
                                  _chip(
                                    _Filter.low,
                                    'Nisko $low',
                                    danger: low > 0,
                                  ),
                                  _chip(_Filter.pieces, 'Na komad'),
                                  _chip(_Filter.counter, 'Kafa i točeno'),
                                  if (stock.rows.any(
                                    (r) => r.kind == ItemKind.namirnica,
                                  ))
                                    _chip(_Filter.kitchen, 'Namirnice'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: chip,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (rows.isEmpty)
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Nijedan artikal ne odgovara.',
                                  style: TextStyle(color: SankoColors.muted),
                                ),
                              ),
                            ),
                          // Piće šanka i namirnice kuhinje su odvojeni: namirnice
                          // se ne prodaju, pa za njih važi samo vrijednost robe.
                          ...() {
                            final bar = [
                              for (final r in rows)
                                if (r.kind.isBar) r,
                            ];
                            final kitchen = [
                              for (final r in rows)
                                if (r.kind == ItemKind.namirnica) r,
                            ];
                            final both = bar.isNotEmpty && kitchen.isNotEmpty;
                            return [
                              if (bar.isNotEmpty) ...[
                                if (both)
                                  const _SectionTitle(
                                    icon: Icons.local_bar_outlined,
                                    title: 'Šank',
                                  ),
                                _table(bar, d),
                              ],
                              if (kitchen.isNotEmpty) ...[
                                if (bar.isNotEmpty) const SizedBox(height: 20),
                                _SectionTitle(
                                  icon: Icons.restaurant_outlined,
                                  title: 'Kuhinja · namirnice',
                                  trailing: _kitchenValue(stock.rows),
                                ),
                                _table(kitchen, d),
                              ],
                            ];
                          }(),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// Vrijednost svih namirnica po nabavnoj cijeni.
  String _kitchenValue(List<StockRow> rows) {
    final kitchen = rows.where((r) => r.kind == ItemKind.namirnica);
    final value = kitchen.fold(0, (sum, r) => sum + (r.costValue ?? 0));
    final missing = kitchen.any((r) => r.cost == null && r.qty > 0);
    return 'Roba u kuhinji: ${fmtKm(value)}'
        '${missing ? ' (neke namirnice nemaju nabavnu cijenu)' : ''}';
  }

  /// Tabela jedne grupe. Široko: kolone za stanje i vrijednosti; usko (telefon):
  /// naziv, traka zalihe i količina, a vrijednosti na dodir reda.
  Widget _table(List<StockRow> rows, _StanjeData d) {
    final kitchen = rows.first.kind == ItemKind.namirnica;
    return Card(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 680;
          return Column(
            children: [
              if (wide) ...[_TableHeader(kitchen: kitchen), const Divider()],
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) const Divider(),
                wide
                    ? _TableRow(row: r)
                    : _Row(
                        row: r,
                        forecast: d.forecasts[r.itemId],
                        low: _isLow(r, d.forecasts),
                      ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _chip(_Filter f, String label, {bool danger = false}) {
    final on = _filter == f;
    final error = Theme.of(context).colorScheme.error;
    return ChoiceChip(
      selected: on,
      showCheckmark: false,
      label: Text(label),
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        color: on
            ? Colors.white
            : danger
            ? error
            : SankoColors.ink,
      ),
      selectedColor: danger ? error : SankoColors.navy,
      backgroundColor: danger ? error.withValues(alpha: 0.08) : Colors.white,
      side: BorderSide(
        color: on
            ? Colors.transparent
            : danger
            ? error.withValues(alpha: 0.4)
            : SankoColors.line,
      ),
      shape: const StadiumBorder(),
      onSelected: (_) => setState(() => _filter = f),
    );
  }
}

const _qtyWidth = 120.0;
const _moneyWidth = 140.0;

/// Naslov grupe na stranici: Šank ili Kuhinja, sa zbirom desno.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title, this.trailing});

  final IconData icon;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: SankoColors.muted),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: const TextStyle(
                color: SankoColors.muted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

/// Nazivi kolona tabele stanja; namirnice nemaju prodajnu cijenu ni zaradu.
class _TableHeader extends StatelessWidget {
  const _TableHeader({this.kitchen = false});

  final bool kitchen;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: SankoColors.muted,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );
    Widget cell(String text, double width) => SizedBox(
      width: width,
      child: Text(text, textAlign: TextAlign.right, style: style),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(kitchen ? 'Namirnica' : 'Artikal', style: style),
          ),
          cell('Na stanju', _qtyWidth),
          if (kitchen)
            cell('Vrijednost robe', _moneyWidth * 3)
          else ...[
            cell('Nabavna', _moneyWidth),
            cell('Prodajna', _moneyWidth),
            cell('Zarada', _moneyWidth),
          ],
        ],
      ),
    );
  }
}

/// Jedan artikal u tabeli: zaliha i njena vrijednost, svaka u svojoj koloni.
class _TableRow extends StatelessWidget {
  const _TableRow({required this.row});

  final StockRow row;

  @override
  Widget build(BuildContext context) {
    final perPortion = row.kind.usesUnit;
    final costValue = row.costValue;
    final profit = row.profit;
    const muted = TextStyle(color: SankoColors.muted, fontSize: 13);
    Widget money(int? amount, {Color? color, bool bold = false}) => SizedBox(
      width: _moneyWidth,
      child: Text(
        amount == null ? '–' : fmtKm(amount),
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 15,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: tabularFigures,
          color: amount == null ? SankoColors.muted : color ?? SankoColors.ink,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (row.cost == null)
                  const Text('nabavna cijena nije upisana', style: muted),
              ],
            ),
          ),
          SizedBox(
            width: _qtyWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  perPortion ? fmtQty(row.qty, row.unit) : '${row.qty}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabularFigures,
                    color: row.qty <= 0
                        ? Theme.of(context).colorScheme.error
                        : SankoColors.ink,
                  ),
                ),
                if (perPortion && row.portion > 1)
                  Text('oko ${row.qty ~/ row.portion} porcija', style: muted),
              ],
            ),
          ),
          if (row.kind == ItemKind.namirnica)
            SizedBox(
              width: _moneyWidth * 3,
              child: Align(
                alignment: Alignment.centerRight,
                child: money(costValue, bold: true),
              ),
            )
          else ...[
            money(costValue),
            money(row.saleValue),
            money(profit, color: SankoColors.profit, bold: true),
          ],
        ],
      ),
    );
  }
}

/// Na telefonu: naziv, traka zalihe (za koliko dana je dovoljno) i količina.
/// Vrijednosti robe se vide na dodir reda.
class _Row extends StatelessWidget {
  const _Row({required this.row, required this.forecast, required this.low});

  final StockRow row;
  final StockForecast? forecast;
  final bool low;

  /// Traka je puna za dvije sedmice zalihe.
  static const _fullDays = 14.0;

  @override
  Widget build(BuildContext context) {
    // Kafa i točeno piće: zaliha u gramima ili litrima i koliko je to porcija.
    final perPortion = row.kind.usesUnit;
    final error = Theme.of(context).colorScheme.error;
    const small = TextStyle(color: SankoColors.muted, fontSize: 13);
    final days = forecast?.daysLeft;
    final note = row.qty <= 0
        ? 'nema na stanju'
        : perPortion && row.portion > 1
        ? 'oko ${row.qty ~/ row.portion} porcija'
        : days == null
        ? null
        : days < 1
        ? 'troši se danas'
        : 'dovoljno za oko ${days.round()} '
              '${plural(days.round(), 'dan', 'dana', 'dana')}';
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => _RowDetails(row: row, note: note),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          row.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (low) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Text(
                            'nisko',
                            style: TextStyle(
                              color: error,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (days != null && row.qty > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(100),
                      child: LinearProgressIndicator(
                        value: (days / _fullDays).clamp(0.04, 1.0),
                        minHeight: 5,
                        backgroundColor: SankoColors.paper,
                        color: low ? error : SankoColors.profit,
                      ),
                    ),
                  ],
                  if (note != null) ...[
                    const SizedBox(height: 4),
                    Text(note, style: small),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 16),
            Text(
              perPortion ? fmtQty(row.qty, row.unit) : '${row.qty}',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFeatures: tabularFigures,
                color: low ? error : SankoColors.ink,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, color: SankoColors.line),
          ],
        ),
      ),
    );
  }
}

/// Vrijednost jednog artikla na zalihi: nabavna, prodajna i zarada.
class _RowDetails extends StatelessWidget {
  const _RowDetails({required this.row, required this.note});

  final StockRow row;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final perPortion = row.kind.usesUnit;
    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: SankoColors.muted, fontSize: 15),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              fontFeatures: tabularFigures,
              color: color ?? SankoColors.ink,
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            if (note != null)
              Text(note!, style: const TextStyle(color: SankoColors.muted)),
            const SizedBox(height: 12),
            line(
              'Na stanju',
              perPortion ? fmtQty(row.qty, row.unit) : '${row.qty} kom',
            ),
            const Divider(),
            line(
              row.kind == ItemKind.namirnica
                  ? 'Vrijednost robe'
                  : 'Nabavna vrijednost',
              row.costValue == null ? 'nije upisana' : fmtKm(row.costValue!),
              color: row.costValue == null ? SankoColors.warnText : null,
            ),
            if (row.kind != ItemKind.namirnica)
              line('Prodajna vrijednost', fmtKm(row.saleValue)),
            if (row.profit != null && row.kind != ItemKind.namirnica)
              line(
                'Zarada kad se proda',
                fmtKm(row.profit!),
                color: SankoColors.profit,
              ),
          ],
        ),
      ),
    );
  }
}

/// Vrijednost cijele robe na zalihi: koliko je plaćena, koliko vrijedi u prodaji
/// i razlika, po sadašnjim cijenama artikala.
class _Totals extends StatelessWidget {
  const _Totals({required this.rows});

  final List<StockRow> rows;

  @override
  Widget build(BuildContext context) {
    final withCost = rows.where((r) => r.cost != null).toList();
    final missing = rows.where((r) => r.cost == null && r.qty > 0).toList();
    final cost = withCost.fold(0, (sum, r) => sum + r.costValue!);
    final saleWithCost = withCost.fold(0, (sum, r) => sum + r.saleValue);
    final sale = rows.fold(0, (sum, r) => sum + r.saleValue);

    Widget stat(String label, int? amount, {Color? color, String? note}) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: SankoColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  amount == null ? '–' : fmtKm(amount),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabularFigures,
                    color: color ?? SankoColors.ink,
                  ),
                ),
              ),
              if (note != null)
                Text(
                  note,
                  style: const TextStyle(
                    color: SankoColors.muted,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat(
                  'Roba po nabavnoj cijeni',
                  cost,
                  note: withCost.isEmpty
                      ? 'nijedan artikal nema nabavnu'
                      : null,
                ),
                const SizedBox(width: 16),
                stat('Roba po prodajnoj cijeni', sale),
                if (withCost.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  stat(
                    'Zarada kad se proda',
                    saleWithCost - cost,
                    color: SankoColors.profit,
                  ),
                ],
              ],
            ),
            if (missing.isNotEmpty && withCost.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Bez nabavne cijene (nisu u nabavnoj vrijednosti ni zaradi): '
                '${missing.map((r) => r.name).join(', ')}.',
                style: const TextStyle(
                  color: SankoColors.warnText,
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
