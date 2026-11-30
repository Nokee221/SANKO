import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../format.dart';
import '../theme.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';

/// Koliko je čega ostalo nakon zadnje zaključene smjene.
class StanjePage extends StatelessWidget {
  const StanjePage({super.key});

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
          child: AdminLoader<PreviousStock>(
            load: (data) => data.previousStock(),
            builder: (context, stock) {
              if (stock.rows.isEmpty) {
                return const EmptyState(text: 'Još nema artikala.');
              }
              final shift = stock.shift;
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
                          _Totals(rows: stock.rows),
                          const SizedBox(height: 12),
                          Card(
                            // Široko: kolone za stanje, nabavnu, prodajnu i zaradu.
                            // Usko (telefon): vrijednosti ispod naziva artikla.
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final wide = constraints.maxWidth >= 680;
                                return Column(
                                  children: [
                                    if (wide) ...[
                                      const _TableHeader(),
                                      const Divider(),
                                    ],
                                    for (final (i, r)
                                        in stock.rows.indexed) ...[
                                      if (i > 0) const Divider(),
                                      wide ? _TableRow(row: r) : _Row(row: r),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ),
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
}

const _qtyWidth = 120.0;
const _moneyWidth = 140.0;

/// Nazivi kolona tabele stanja.
class _TableHeader extends StatelessWidget {
  const _TableHeader();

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
          const Expanded(child: Text('Artikal', style: style)),
          cell('Na stanju', _qtyWidth),
          cell('Nabavna', _moneyWidth),
          cell('Prodajna', _moneyWidth),
          cell('Zarada', _moneyWidth),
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
    final perPortion = row.kind == ItemKind.counter;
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
          money(costValue),
          money(row.saleValue),
          money(profit, color: SankoColors.profit, bold: true),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row});

  final StockRow row;

  @override
  Widget build(BuildContext context) {
    // Kafa i točeno piće: zaliha u gramima ili litrima i koliko je to porcija.
    final perPortion = row.kind == ItemKind.counter;
    final costValue = row.costValue;
    final profit = row.profit;
    const small = TextStyle(color: SankoColors.muted, fontSize: 13);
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
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: costValue == null
                            ? 'Nabavna: nije upisana'
                            : 'Nabavna ${fmtKm(costValue)}',
                      ),
                      TextSpan(text: ' · Prodajna ${fmtKm(row.saleValue)}'),
                      if (profit != null)
                        TextSpan(
                          text: ' · zarada ${fmtKm(profit)}',
                          style: const TextStyle(
                            color: SankoColors.profit,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  style: small,
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                perPortion ? fmtQty(row.qty, row.unit) : '${row.qty}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabularFigures,
                  color: row.qty <= 0
                      ? Theme.of(context).colorScheme.error
                      : SankoColors.ink,
                ),
              ),
              if (perPortion && row.portion > 1)
                Text('oko ${row.qty ~/ row.portion} porcija', style: small),
            ],
          ),
        ],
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
