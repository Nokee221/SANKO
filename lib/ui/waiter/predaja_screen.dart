import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../domain/obracun.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'scope.dart';
import 'ulaz_screen.dart';

/// Zadnji korak smjene: kuhinja i novac koji konobar predaje. Aplikacija odmah
/// pokazuje manjak ili višak. Zatvara se sa `true` kad je smjena zaključena.
class PredajaScreen extends StatefulWidget {
  const PredajaScreen({super.key, required this.shiftId});

  final String shiftId;

  @override
  State<PredajaScreen> createState() => _PredajaScreenState();
}

class _PredajaScreenState extends State<PredajaScreen> {
  final _kitchen = TextEditingController();
  final _cash = TextEditingController();
  final _card = TextEditingController();

  /// Način rada obračun: šta je naručeno u smjeni, za poređenje sa prebrojanim.
  int? _ordered;

  /// Lokal sa kuhinjom: iznos kuhinje iz kucanih jela; tada se ne upisuje ručno.
  List<KitchenSale>? _dishes;

  int? get _kitchenFromOrders =>
      _dishes?.fold<int>(0, (sum, s) => sum + s.amount);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final sync = SyncScope.of(context);
      final ordered = await sync.orderedAmount(widget.shiftId);
      final dishes = await sync.kitchenSales(widget.shiftId);
      if (mounted) {
        setState(() {
          _ordered = ordered;
          _dishes = dishes;
        });
      }
    });
  }

  int? get _kitchenAmount => _kitchenFromOrders ?? _amount(_kitchen);

  @override
  void dispose() {
    _kitchen.dispose();
    _cash.dispose();
    _card.dispose();
    super.dispose();
  }

  /// Prazno polje je nula; null kad iznos nije ispravan.
  int? _amount(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseMoney(c.text.replaceAll(' ', ''));

  /// Predaja sa trenutno unesenim iznosima; null dok gotovina nije unesena ili neki iznos ne valja.
  Handover? get _handover {
    final kitchen = _kitchenAmount;
    final card = _amount(_card);
    final cash = _cash.text.trim().isEmpty ? null : _amount(_cash);
    if (kitchen == null || card == null || cash == null) return null;
    return Handover(kitchen: kitchen, cash: cash, card: card);
  }

  Future<void> _close(Obracun obracun, Handover handover) async {
    final result = obracun.withHandover(
      kitchen: handover.kitchen,
      cash: handover.cash,
      card: handover.card,
    );
    // Rashod veći od prodaje: ne predaje se ništa, a manjak u kasi nije „višak” (bug 20).
    final overspent = result.total < 0;
    final difference = overspent ? result.handedOver! : result.difference!;
    final anomalies = obracun.lines.where((l) => l.hasAnomaly).toList();
    // Kasa način: konobari koji još nisu završili svoju smjenu.
    final unfinished = await SyncScope.of(
      context,
    ).unfinishedMembers(widget.shiftId);
    if (!mounted) return;
    final ok = await confirm(
      context,
      title: 'Zaključiti smjenu?',
      action: 'Zaključi smjenu',
      color: ModeColors.stanje,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            overspent
                ? 'Rashod je veći od prodaje za ${fmtKm(-result.total)}; '
                      'to vidi i gazda.'
                : 'Za predati: ${fmtKm(result.total)}',
          ),
          Text('Predajete: ${fmtKm(result.handedOver!)}'),
          if (difference != 0) ...[
            const SizedBox(height: 8),
            Text(
              difference < 0
                  ? 'Manjak ${fmtKm(-difference)} vidi i gazda.'
                  : 'Višak ${fmtKm(difference)} vidi i gazda.',
              style: TextStyle(
                color: difference < 0
                    ? Theme.of(context).colorScheme.error
                    : WaiterColors.text,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
          if (_orderedNote(obracun) case final note?) ...[
            const SizedBox(height: 8),
            Text(note, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
          if (anomalies.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Prebrojano je više nego što je bilo: '
              '${anomalies.map((l) => l.name).join(', ')}.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (unfinished.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Još nisu završili svoju smjenu: ${unfinished.join(', ')}. '
              'Njihove narudžbe poslije zaključenja ne ulaze u ovu smjenu.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          const Text('Nakon zaključenja se smjena više ne može mijenjati.'),
        ],
      ),
    );
    if (!ok || !mounted) return;
    final closed = await guard(
      context,
      () =>
          RepoScope.of(context).closeShift(widget.shiftId, handover: handover),
    );
    if (closed && mounted) Navigator.pop(context, true);
  }

  /// Po narudžbama je drugačije nego po prebrojanom stanju; null kad je isto ili
  /// se ne zna. Za predaju važi prebrojano stanje.
  String? _orderedNote(Obracun obracun) {
    final ordered = _ordered;
    if (ordered == null || ordered == obracun.sank) return null;
    final diff = ordered - obracun.sank;
    return 'Po narudžbama ${fmtKm(ordered)}, po prebrojanom stanju '
        '${fmtKm(obracun.sank)}: razlika ${fmtKm(diff.abs())}. '
        '${diff > 0 ? 'Naručeno je više nego što fali na stanju: provjerite brojanje i ulaz robe.' : 'Sa stanja je otišlo više nego što je naručeno: dio robe je izašao bez narudžbe.'} '
        'Za predaju važi prebrojano stanje; razliku vidi i gazda.';
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    bool autofocus = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.right,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        fontFeatures: tabularFigures,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: 'KM',
        fillColor: WaiterColors.raised,
        errorText: _amount(controller) == null
            ? 'Neispravan iznos. Primjer: 120,50'
            : null,
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Loader<Obracun>(
      load: (repo) => repo.obracunForShift(widget.shiftId),
      builder: (context, obracun) {
        final handover = _handover;
        final kitchen = _kitchenAmount ?? 0;
        final total = obracun.sank + kitchen - obracun.expenses;
        // Rashod veći od prodaje: predaje se ništa (bug 20 iz izvještaja 07.12.).
        final overspent = total < 0;
        final difference = handover == null
            ? null
            : handover.cash + handover.card - (overspent ? 0 : total);
        final anomalies = obracun.lines.where((l) => l.hasAnomaly).toList();
        return ModeScaffold(
          narrow: true,
          title: 'Predaja',
          subtitle: 'Kuhinja i novac na kraju smjene',
          header: [
            Text(
              overspent ? 'Rashod je veći od prodaje za' : 'Za predati',
              style: const TextStyle(color: Colors.white60, fontSize: 14),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fmtKm(overspent ? -total : total),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: HeaderStat(
                    label: 'Predano',
                    value: handover == null
                        ? '–'
                        : fmtKm(handover.cash + handover.card),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _Difference(difference: difference)),
              ],
            ),
          ],
          icon: Icons.payments_outlined,
          color: ModeColors.stanje,
          bottom: ModeButton(
            color: ModeColors.stanje,
            onPressed: handover == null
                ? null
                : () => _close(obracun, handover),
            label: handover != null
                ? 'Zaključi smjenu'
                : _cash.text.trim().isEmpty
                ? 'Unesite gotovinu'
                : 'Provjerite iznose',
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_orderedNote(obracun) case final note?) ...[
                _Note(color: Theme.of(context).colorScheme.error, text: note),
                const SizedBox(height: 12),
              ],
              if (anomalies.isNotEmpty) ...[
                _Note(
                  color: Theme.of(context).colorScheme.error,
                  text:
                      'Prebrojano je više nego što je bilo. Provjerite brojanje ili ULAZ: '
                      '${anomalies.map((l) => '${l.name} (bilo ${l.total}, uneseno ${l.closing})').join(', ')}.',
                ),
                const SizedBox(height: 12),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    children: [
                      _field(_cash, 'Gotovina', autofocus: true),
                      const SizedBox(height: 10),
                      _field(_card, 'Kartice', hint: '0,00'),
                      // Kuhinja iz narudžbi se ne upisuje; vidi se u zbiru ispod.
                      if (_kitchenFromOrders == null) ...[
                        const SizedBox(height: 10),
                        _field(_kitchen, 'Kuhinja', hint: '0,00'),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  children: [
                    _Row(label: 'Šank', amount: obracun.sank),
                    if (_ordered case final ordered?) ...[
                      const SizedBox(height: 6),
                      _Row(label: 'Šank po narudžbama', amount: ordered),
                    ],
                    const SizedBox(height: 6),
                    if (kitchen != 0 || _kitchenFromOrders != null) ...[
                      _Row(
                        label: _kitchenFromOrders == null
                            ? 'Kuhinja'
                            : 'Kuhinja (kucana jela)',
                        amount: kitchen,
                      ),
                      // Koja jela su prodana, sitno ispod iznosa.
                      for (final d in _dishes ?? const <KitchenSale>[])
                        Padding(
                          padding: const EdgeInsets.only(left: 12, top: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${d.qty}× ${d.name}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: WaiterColors.muted,
                                  ),
                                ),
                              ),
                              Text(
                                fmtKm(d.amount),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: WaiterColors.muted,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 6),
                    ],
                    _Row(label: 'Rashod', amount: -obracun.expenses),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 15, color: WaiterColors.muted),
          ),
        ),
        Text(
          fmtKm(amount),
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            fontFeatures: tabularFigures,
            color: WaiterColors.text,
          ),
        ),
      ],
    );
  }
}

/// Manjak, višak ili tačno, odmah dok konobar kuca; u zaglavlju pored predanog.
class _Difference extends StatelessWidget {
  const _Difference({required this.difference});

  /// Null dok gotovina nije unesena.
  final int? difference;

  @override
  Widget build(BuildContext context) {
    final d = difference;
    if (d == null) return const HeaderStat(label: 'Razlika', value: '–');
    final (label, color) = d < 0
        ? ('Manjak', const Color(0xFFFF8A80))
        : d > 0
        ? ('Višak', SankoColors.waiting)
        : ('Tačno', SankoColors.ok);
    return HeaderStat(
      label: label,
      value: d == 0 ? 'predano sve' : fmtKm(d.abs()),
      color: color,
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
