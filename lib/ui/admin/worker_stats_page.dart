import 'package:flutter/material.dart';

import '../../data/errors.dart';
import '../../data/kasa.dart';
import '../../data/models.dart';
import '../../domain/report.dart';
import '../format.dart';
import '../theme.dart';
import 'layout.dart';
import 'scope.dart';
import 'widgets.dart';

const _months = [
  'januar',
  'februar',
  'mart',
  'april',
  'maj',
  'juni',
  'juli',
  'august',
  'septembar',
  'oktobar',
  'novembar',
  'decembar',
];

DateTime _lastDay(DateTime month) => DateTime(month.year, month.month + 1, 0);

/// Šta je učitano za mjesec: narudžbe konobara i smjene koje je vodio (predaja).
/// [stats] je null dok na serveru nema funkcije za statistiku.
typedef _Data = ({WorkerStats? stats, List<ShiftSummary> led});

/// Statistika jednog konobara za gazdu, po mjesecima: koliko je prodao, koliko
/// narudžbi, kad i šta prodaje, storna i manjak u smjenama koje je vodio.
class WorkerStatsPage extends StatefulWidget {
  const WorkerStatsPage({super.key, required this.worker});

  final Worker worker;

  static Future<void> open(BuildContext context, Worker worker) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WorkerStatsPage(worker: worker),
        ),
      );

  @override
  State<WorkerStatsPage> createState() => _WorkerStatsPageState();
}

class _WorkerStatsPageState extends State<WorkerStatsPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final thisMonth = DateTime(DateTime.now().year, DateTime.now().month);
    final compact = isCompact(context);
    final worker = widget.worker;
    return Scaffold(
      backgroundColor: SankoColors.paper,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 32, 0),
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Radnici'),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          PageHeader(
            title: worker.name,
            children: [
              IconButton(
                tooltip: 'Prethodni mjesec',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1),
                ),
              ),
              SizedBox(
                width: 140,
                child: Text(
                  '${_months[_month.month - 1]} ${_month.year}.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Sljedeći mjesec',
                icon: const Icon(Icons.chevron_right),
                onPressed: _month == thisMonth
                    ? null
                    : () => setState(
                        () => _month = DateTime(_month.year, _month.month + 1),
                      ),
              ),
            ],
          ),
          Expanded(
            child: AdminLoader<_Data>(
              load: (data) async {
                WorkerStats? stats;
                try {
                  stats = await data.workerStats(
                    worker.id,
                    _month,
                    _lastDay(_month),
                  );
                } on SankoException catch (e) {
                  // Baza bez skripte za statistiku: ostaje predaja iz smjena.
                  if (!e.message.contains('admin_worker_stats')) rethrow;
                }
                final summaries = await data.shiftSummaries(
                  _month,
                  _lastDay(_month),
                );
                return (
                  stats: stats,
                  led: [
                    for (final s in summaries)
                      if (s.workerId == worker.id) s,
                  ],
                );
              },
              builder: (context, d) => _Body(month: _month, data: d),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.month, required this.data});

  final DateTime month;
  final _Data data;

  @override
  Widget build(BuildContext context) {
    final stats = data.stats;
    final led = data.led;
    if ((stats == null || stats.isEmpty) && led.isEmpty) {
      return EmptyState(
        text: stats == null
            ? 'Statistika još nije uključena na serveru.'
            : 'U ovom mjesecu nema narudžbi ni smjena.',
      );
    }
    final compact = isCompact(context);
    final gap = compact ? 12.0 : 16.0;
    final panels = <Widget>[
      if (stats != null && stats.days.isNotEmpty)
        _Panel(
          title: 'Prodaja po danu',
          child: _DayBars(month: month, days: stats.days),
        ),
      if (stats != null && stats.hours.isNotEmpty)
        _Panel(
          title: 'Kad prodaje',
          subtitle: 'prodaja po satu kucanja narudžbe',
          child: _HourBars(hours: stats.hours),
        ),
      if (stats != null && stats.items.isNotEmpty)
        _Panel(
          title: 'Šta prodaje',
          subtitle:
              '${stats.itemCount} ${plural(stats.itemCount, 'artikal', 'artikla', 'artikala')} '
              'u ${stats.orders} ${plural(stats.orders, 'narudžbi', 'narudžbe', 'narudžbi')}',
          child: _TopItems(items: stats.items, total: stats.sold),
        ),
      if (led.isNotEmpty)
        _Panel(
          title: 'Smjene koje je vodio',
          subtitle: 'predaja para na kraju smjene',
          child: _LedShifts(shifts: led),
        ),
    ];
    return ListView(
      padding: pagePadding(context),
      children: [
        if (stats == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Narudžbe po konobaru se vide kad se na serveru pokrene skripta '
              'za statistiku. Ispod su smjene koje je vodio.',
              style: TextStyle(color: SankoColors.warnText),
            ),
          ),
        _Kpis(stats: stats, led: led),
        for (final p in panels) ...[SizedBox(height: gap), p],
      ],
    );
  }
}

class _Kpis extends StatelessWidget {
  const _Kpis({required this.stats, required this.led});

  final WorkerStats? stats;
  final List<ShiftSummary> led;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final report = WorkerReport(name: '', shifts: led, anomalies: 0);
    return LayoutBuilder(
      builder: (context, c) {
        final compact = isCompact(context);
        final spacing = compact ? 12.0 : 14.0;
        final full = compact ? c.maxWidth : 260.0;
        final half = compact ? (c.maxWidth - spacing) / 2 : 210.0;
        final share = s?.share;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            if (s != null) ...[
              _Kpi(
                width: full,
                label: 'Prodao iz narudžbi',
                value: fmtKm(s.sold),
                note: share == null
                    ? 'bez storniranih narudžbi'
                    : '${fmtAvg(share * 100)} % prodaje lokala',
                highlight: true,
              ),
              _Kpi(
                width: half,
                label: 'Narudžbi',
                value: '${s.orders}',
                note: 'prosječno ${fmtKm(s.averageOrder)}',
              ),
              _Kpi(
                width: half,
                label: 'Smjena',
                value: '${s.shifts}',
                note: s.shifts == 0
                    ? 'nije radio u smjeni'
                    : 'prosječno ${fmtKm(s.perShift)}',
              ),
              _Kpi(
                width: half,
                label: 'Storno',
                value: '${s.cancelled}',
                note: s.cancelled == 0
                    ? 'nijedna narudžba'
                    : fmtKm(s.cancelledAmount),
              ),
            ],
            if (led.isNotEmpty)
              _Kpi(
                width: half,
                label: 'Manjak u predaji',
                value: fmtKm(report.shortage),
                note: [
                  'vodio ${led.length} '
                      '${plural(led.length, 'smjenu', 'smjene', 'smjena')}',
                  if (report.surplus > 0) 'višak ${fmtKm(report.surplus)}',
                ].join(' · '),
                alert: report.shortage > 0,
              ),
          ],
        );
      },
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.width,
    required this.label,
    required this.value,
    required this.note,
    this.highlight = false,
    this.alert = false,
  });

  final double width;
  final String label;
  final String value;
  final String note;
  final bool highlight;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: highlight
            ? SankoColors.navy
            : alert
            ? error.withValues(alpha: 0.08)
            : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: highlight
              ? SankoColors.navy
              : alert
              ? error
              : SankoColors.line,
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
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: highlight ? 30 : 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                fontFeatures: tabularFigures,
                color: highlight ? Colors.white : SankoColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            style: TextStyle(
              fontSize: 12,
              color: highlight ? Colors.white70 : SankoColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: const TextStyle(fontSize: 13, color: SankoColors.muted),
              ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _DayBars extends StatelessWidget {
  const _DayBars({required this.month, required this.days});

  final DateTime month;
  final Map<DateTime, int> days;

  @override
  Widget build(BuildContext context) {
    final count = _lastDay(month).day;
    DateTime day(int i) => DateTime(month.year, month.month, i + 1);
    return _Bars(
      labels: [
        for (var d = 1; d <= count; d++) d == 1 || d % 5 == 0 ? '$d' : '',
      ],
      values: [for (var i = 0; i < count; i++) days[day(i)] ?? 0],
      tooltip: (i, v) => '${fmtDate(day(i))}: ${fmtKm(v)}',
    );
  }
}

class _HourBars extends StatelessWidget {
  const _HourBars({required this.hours});

  final Map<int, int> hours;

  @override
  Widget build(BuildContext context) {
    // Samo sati od prve do zadnje narudžbe; noć poslije ponoći ide na kraj.
    final order = [for (var h = 6; h < 30; h++) h % 24];
    final used = [
      for (final h in order)
        if (hours.containsKey(h)) h,
    ];
    final from = order.indexOf(used.first);
    final to = order.indexOf(used.last);
    final shown = order.sublist(from, to + 1);
    return _Bars(
      labels: [for (final h in shown) h % 2 == 0 ? '$h' : ''],
      values: [for (final h in shown) hours[h] ?? 0],
      tooltip: (i, v) => '${shown[i]}–${(shown[i] + 1) % 24} h: ${fmtKm(v)}',
    );
  }
}

/// Stubići jedne serije; vrijednost na prelazu mišem, uz najveći je napisana.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.labels,
    required this.values,
    required this.tooltip,
  });

  final List<String> labels;
  final List<int> values;
  final String Function(int index, int value) tooltip;

  static const _height = 140.0;

  @override
  Widget build(BuildContext context) {
    final max = values.fold(0, (a, b) => b > a ? b : a);
    final top = values.indexOf(max);
    // Grafikon ima stalnu visinu, pa brojevi uz stubiće ne prate veći tekst telefona.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: Column(
        children: [
          SizedBox(
            height: _height + 22,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, v) in values.indexed)
                  Expanded(
                    child: Tooltip(
                      message: tooltip(i, v),
                      waitDuration: Duration.zero,
                      child: Container(
                        color: Colors.transparent,
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (i == top && max > 0)
                              SizedBox(
                                height: 14,
                                child: OverflowBox(
                                  minWidth: 0,
                                  maxWidth: 80,
                                  child: Text(
                                    fmtMoney(v).split(',').first,
                                    softWrap: false,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: SankoColors.ink,
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 4),
                            Container(
                              height: max == 0 ? 0 : _height * v / max,
                              constraints: const BoxConstraints(maxWidth: 28),
                              decoration: BoxDecoration(
                                color: i == top
                                    ? SankoColors.navy
                                    : SankoColors.navy.withValues(alpha: 0.7),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(height: 1, color: SankoColors.line),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final l in labels)
                Expanded(
                  child: SizedBox(
                    height: 14,
                    child: OverflowBox(
                      minWidth: 0,
                      maxWidth: 80,
                      child: Text(
                        l,
                        textAlign: TextAlign.center,
                        softWrap: false,
                        style: const TextStyle(
                          fontSize: 11,
                          color: SankoColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Najprodavaniji artikli sa trakom udjela u njegovoj prodaji; ostali na dugme.
class _TopItems extends StatefulWidget {
  const _TopItems({required this.items, required this.total});

  final List<WorkerItem> items;
  final int total;

  @override
  State<_TopItems> createState() => _TopItemsState();
}

class _TopItemsState extends State<_TopItems> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    const top = 8;
    final items = _all ? widget.items : widget.items.take(top).toList();
    final maxQty = widget.items.first.qty;
    return Column(
      children: [
        for (final (i, item) in items.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '${i + 1}.',
                  style: const TextStyle(
                    color: SankoColors.muted,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${item.qty}×',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                        SizedBox(
                          width: MediaQuery.textScalerOf(context).scale(92),
                          child: Text(
                            fmtKm(item.amount),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              color: SankoColors.muted,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: maxQty == 0 ? 0 : item.qty / maxQty,
                        minHeight: 6,
                        color: SankoColors.brass,
                        backgroundColor: SankoColors.paper,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        if (widget.items.length > top) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(
                _all ? 'Prikaži manje' : 'Svi artikli (${widget.items.length})',
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LedShifts extends StatelessWidget {
  const _LedShifts({required this.shifts});

  final List<ShiftSummary> shifts;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Column(
      children: [
        for (final (i, s) in shifts.reversed.indexed) ...[
          if (i > 0) const Divider(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  // Telefon: datum i smjena u dva reda, bez dana u sedmici.
                  isCompact(context)
                      ? '${fmtDate(s.businessDate)}\n${s.seq}. smjena'
                      : '${weekdayName(s.businessDate)}, '
                            '${fmtDate(s.businessDate)} · ${s.seq}. smjena',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              // Telefon: iznos i razlika jedno ispod drugog, da datum ostane cijel.
              if (isCompact(context))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [_revenue(s), _difference(s, error)],
                )
              else ...[
                _revenue(s),
                SizedBox(width: 110, child: _difference(s, error)),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _revenue(ShiftSummary s) => Text(
    fmtKm(s.revenue),
    style: const TextStyle(fontFeatures: tabularFigures),
  );

  Widget _difference(ShiftSummary s, Color error) => Text(
    switch (s.difference) {
      null => 'bez predaje',
      0 => 'tačno',
      final d when d < 0 => 'manjak ${fmtMoney(-d)}',
      final d => 'višak ${fmtMoney(d)}',
    },
    textAlign: TextAlign.right,
    style: TextStyle(
      fontWeight: FontWeight.w700,
      fontFeatures: tabularFigures,
      color: switch (s.difference) {
        null => SankoColors.muted,
        final d when d < 0 => error,
        _ => SankoColors.profit,
      },
    ),
  );
}
