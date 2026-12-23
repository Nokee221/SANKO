import 'package:flutter/material.dart';

import '../../data/admin_data.dart';
import '../../data/models.dart';
import '../../data/orders.dart';
import '../../domain/obracun.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'layout.dart';

/// Historija artikla: kada je, koliko i ko ga je kucao u datim smjenama.
///
/// Na računaru se otvara kao panel sa desne strane, na telefonu odozdo.
Future<void> showItemHistory(
  BuildContext context, {
  required AdminData data,
  required ObracunLine line,
  required List<Shift> shifts,
}) {
  final body = ItemHistory(data: data, line: line, shifts: shifts);
  if (isCompact(context)) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.4,
        maxChildSize: 1,
        builder: (_, scroll) =>
            ItemHistory(data: data, line: line, shifts: shifts, scroll: scroll),
      ),
    );
  }
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Zatvori',
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, _, _) => Align(
      alignment: Alignment.centerRight,
      child: Material(
        color: Colors.white,
        elevation: 8,
        child: SizedBox(
          width: 480,
          height: double.infinity,
          child: SafeArea(child: body),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
}

class ItemHistory extends StatefulWidget {
  const ItemHistory({
    super.key,
    required this.data,
    required this.line,
    required this.shifts,
    this.scroll,
  });

  final AdminData data;
  final ObracunLine line;

  /// Smjene koje se gledaju: jedna, ili sve smjene dana.
  final List<Shift> shifts;
  final ScrollController? scroll;

  @override
  State<ItemHistory> createState() => _ItemHistoryState();
}

class _ItemHistoryState extends State<ItemHistory> {
  late final Future<List<Order>> _orders = widget.data
      .itemOrders(widget.shifts, widget.line.itemId)
      .then(
        (list) => [
          // Narudžba pripada smjeni u čije je vrijeme kucana.
          for (final o in list)
            if (_shiftOf(o) != null) o,
        ],
      );

  Shift? _shiftOf(Order o) => widget.shifts
      .where(
        (s) =>
            !o.createdAt.isBefore(s.openedAt) &&
            (s.closedAt == null || !o.createdAt.isAfter(s.closedAt!)),
      )
      .firstOrNull;

  String get _unit => widget.line.kind == ItemKind.counter ? 'porc.' : 'kom';

  @override
  Widget build(BuildContext context) {
    final single = widget.shifts.length == 1 ? widget.shifts.single : null;
    final period = single == null
        ? '${weekdayName(widget.shifts.first.openedAt)}, '
              '${fmtDate(widget.shifts.first.openedAt)} · cijeli dan'
        : 'Smjena ${single.seq} · ${single.workerName} · '
              '${fmtTime(single.openedAt)}–'
              '${single.closedAt == null ? 'u toku' : fmtTime(single.closedAt!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.line.name,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      period,
                      style: const TextStyle(
                        color: SankoColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Zatvori',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Order>>(
            future: _orders,
            builder: (context, snap) {
              if (snap.hasError) {
                return const _Message(
                  'Historija se nije mogla učitati. Provjerite internet i '
                  'pokušajte ponovo.',
                );
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return _content(snap.data!);
            },
          ),
        ),
      ],
    );
  }

  Widget _content(List<Order> orders) {
    if (orders.isEmpty) {
      return _Message(
        widget.line.consumed != null && widget.line.consumed! > 0
            ? 'Za ovaj artikal nema kucanih narudžbi. Prodaja '
                  '(${widget.line.consumed} $_unit) je izračunata iz stanja.'
            : 'Ovaj artikal nije kucan u ovom periodu.',
      );
    }
    final sold = [
      for (final o in orders)
        if (!o.isCancelled) o,
    ];
    int qty(Order o) => o.lines.fold(0, (sum, l) => sum + l.qty);
    final total = sold.fold(0, (sum, o) => sum + qty(o));

    // Prodaja po satu, od prvog do zadnjeg sata sa prodajom.
    final byHour = <DateTime, int>{};
    DateTime hourOf(DateTime t) => DateTime(t.year, t.month, t.day, t.hour);
    if (sold.isNotEmpty) {
      final last = hourOf(sold.last.createdAt);
      for (
        var h = hourOf(sold.first.createdAt);
        !h.isAfter(last);
        h = h.add(const Duration(hours: 1))
      ) {
        byHour[h] = 0;
      }
      for (final o in sold) {
        byHour.update(hourOf(o.createdAt), (n) => n + qty(o));
      }
    }
    final peak = byHour.entries.fold<MapEntry<DateTime, int>?>(
      null,
      (best, e) => best == null || e.value > best.value ? e : best,
    );
    final counted = widget.line.consumed;
    final multipleShifts = widget.shifts.length > 1;

    return ListView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset(context)),
      children: [
        Row(
          children: [
            for (final (i, (label, value)) in [
              ('Kucano', '$total $_unit'),
              if (sold.isNotEmpty) ...[
                ('Prva', fmtTime(sold.first.createdAt)),
                ('Zadnja', fmtTime(sold.last.createdAt)),
                ('Najviše', '${peak!.key.hour}–${(peak.key.hour + 1) % 24}h'),
              ],
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _Fact(label: label, value: value),
              ),
            ],
          ],
        ),
        if (counted != null && counted != total) ...[
          const SizedBox(height: 10),
          Text(
            'Po brojanju stanja utrošeno $counted $_unit, a kucano $total '
            '(razlika ${counted - total > 0 ? '+' : ''}${counted - total}).',
            style: const TextStyle(
              color: SankoColors.warnText,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (byHour.length > 1) ...[
          const SizedBox(height: 18),
          const Text(
            'Po satima',
            style: TextStyle(color: SankoColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 6),
          _HourBars(byHour: byHour, peak: peak!.value),
        ],
        const SizedBox(height: 18),
        Text(
          '${orders.length} '
          '${plural(orders.length, 'narudžba', 'narudžbe', 'narudžbi')}',
          style: const TextStyle(color: SankoColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 4),
        // Najnovije prve.
        for (final o in orders.reversed)
          _OrderRow(
            order: o,
            qty: qty(o),
            unit: _unit,
            shift: multipleShifts ? _shiftOf(o) : null,
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: SankoColors.muted, fontSize: 15),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: SankoColors.paper,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: SankoColors.muted, fontSize: 12),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    ),
  );
}

/// Stupac za svaki sat; najjači sat je istaknut.
class _HourBars extends StatelessWidget {
  const _HourBars({required this.byHour, required this.peak});

  final Map<DateTime, int> byHour;
  final int peak;

  @override
  Widget build(BuildContext context) {
    const height = 80.0;
    const small = TextStyle(
      color: SankoColors.muted,
      fontSize: 11,
      fontFeatures: tabularFigures,
    );
    return Column(
      children: [
        SizedBox(
          height: height + 16,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final e in byHour.entries)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (e.value > 0) Text('${e.value}', style: small),
                        Container(
                          height: peak == 0 ? 0 : height * e.value / peak,
                          decoration: BoxDecoration(
                            color: e.value == peak
                                ? SankoColors.brass
                                : SankoColors.navy.withValues(alpha: 0.75),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        const SizedBox(height: 3),
        Row(
          children: [
            for (final h in byHour.keys)
              Expanded(
                child: Text(
                  // Kod mnogo sati piše se svaki drugi.
                  byHour.length > 12 && h.hour.isOdd ? '' : '${h.hour}h',
                  textAlign: TextAlign.center,
                  style: small,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.order,
    required this.qty,
    required this.unit,
    this.shift,
  });

  final Order order;
  final int qty;
  final String unit;

  /// Smjena se piše samo kad se gleda cijeli dan sa više smjena.
  final Shift? shift;

  @override
  Widget build(BuildContext context) {
    final cancelled = order.isCancelled;
    final color = cancelled ? SankoColors.muted : SankoColors.ink;
    final strike = cancelled ? TextDecoration.lineThrough : null;
    final variants = {
      for (final l in order.lines)
        if (l.variant.isNotEmpty) l.variant,
    };
    final details = [
      order.workerName,
      if (shift != null) 'smjena ${shift!.seq}',
      if (variants.isNotEmpty) variants.join('; '),
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: SankoColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 54,
            child: Text(
              fmtTime(order.createdAt),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                fontFeatures: tabularFigures,
                color: color,
                decoration: strike,
              ),
            ),
          ),
          SizedBox(
            width: 70,
            child: Text(
              '$qty $unit',
              style: TextStyle(
                fontSize: 15,
                fontFeatures: tabularFigures,
                color: color,
                decoration: strike,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(details, style: TextStyle(fontSize: 15, color: color)),
                if (cancelled)
                  Text(
                    'Storno ${fmtTime(order.cancelledAt!)}'
                    '${order.cancelReason == null ? '' : ': ${order.cancelReason}'}',
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            order.tableName ?? '#${order.number}',
            style: const TextStyle(color: SankoColors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
