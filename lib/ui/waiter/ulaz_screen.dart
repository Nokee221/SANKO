import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models.dart';
import '../../domain/obracun.dart';
import '../common.dart';
import '../format.dart';
import '../theme.dart';
import 'item_tile.dart';
import 'number_pad.dart';
import 'scope.dart';

/// Okvir zajednički za Ulaz, Rashod, Stanje i Predaju: tamno zaobljeno zaglavlje
/// kao na početnoj (nazad, naziv, opis i po želji najbitnije brojke), a glavno
/// dugme na dnu u boji unosa.
class ModeScaffold extends StatelessWidget {
  const ModeScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.body,
    this.bottom,
    this.narrow = false,
    this.header = const [],
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final Widget body;
  final Widget? bottom;

  /// Brojke u zaglavlju, ispod naziva (npr. za predati i razlika u predaji).
  final List<Widget> header;

  /// Forma, ne mreža artikala: u prozoru računara ostaje uska, na sredini.
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: SankoColors.navy,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const BackButton(color: Colors.white),
                          const SizedBox(width: 4),
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(icon, color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    height: 1.1,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (header.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 12, top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: header,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: narrow ? ReadableWidth(child: body) : body),
        ],
      ),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                // Širina kartica iznad, koje imaju razmak od 16 sa svake strane.
                child: narrow
                    ? ReadableWidth(maxWidth: 720 - 32, child: bottom!)
                    : bottom,
              ),
            ),
    );
  }
}

/// Brojka u tamnom zaglavlju unosa: mali naziv i iznos.
class HeaderStat extends StatelessWidget {
  const HeaderStat({
    super.key,
    required this.label,
    required this.value,
    this.color = Colors.white,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: SankoColors.navyRaised,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Glavno dugme na dnu ekrana unosa, u boji tog unosa.
class ModeButton extends StatelessWidget {
  const ModeButton({
    super.key,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// Mreža kvadratića artikala. Visina prati sadržaj (slika, naziv u dva reda i broj),
/// pa ništa ne ispada ni na uskom telefonu ni kad je uključen veći tekst.
SliverGridDelegate itemGridDelegate(
  BuildContext context, {
  required bool withImages,
}) => SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 130,
  mainAxisSpacing: 10,
  crossAxisSpacing: 10,
  mainAxisExtent:
      (withImages ? 72 : 40) + MediaQuery.textScalerOf(context).scale(61),
);

class _UlazData {
  const _UlazData(this.lines, this.draft, this.images);

  final List<ObracunLine> lines;
  final Map<String, int> draft;

  /// Slike artikala po artiklu.
  final Map<String, Uint8List> images;
}

String _signed(int qty) => qty > 0 ? '+$qty' : '$qty';

/// Primljena količina; točeno piće u litrima ("+4,2 l"), ostalo kao broj.
String _signedQty(ObracunLine line, int qty) =>
    line.kind.usesUnit && line.unit == ItemUnit.ml
    ? '${qty > 0 ? '+' : ''}${fmtLiters(qty)}'
    : _signed(qty);

/// Točeno piće sa upisanom flašom prima se na flaše, ako je dosadašnji unos
/// cijeli broj flaša; inače u mililitrima.
bool _inBottles(ObracunLine line, int? current) =>
    line.kind == ItemKind.counter &&
    line.unit == ItemUnit.ml &&
    line.pack != null &&
    (current == null || current % line.pack! == 0);

/// Unos primljene robe. Jedan ulaz je jedna dostava: unese se, pa zaključi.
class UlazScreen extends StatelessWidget {
  const UlazScreen({super.key, required this.shiftId});

  final String shiftId;

  Future<void> _edit(
    BuildContext context,
    ObracunLine line,
    int? current,
  ) async {
    final bottles = _inBottles(line, current);
    // Namirnica na komad se prima kao komadi pića.
    final counter = line.kind.usesUnit && line.unit != ItemUnit.kom;
    final result = await showQtyPad(
      context,
      mode: bottles
          ? 'Primljeno flaša'
          : counter
          ? 'Primljeno ${line.unit.plural}'
          : 'Primljena količina',
      itemName: line.name,
      color: ModeColors.ulaz,
      hint: bottles
          ? 'Flaša od ${fmtLiters(line.pack!)}. Za ispravku minus (+/−)'
          : !counter
          ? 'Za povrat ili ispravku unesite minus (+/−)'
          : line.unit == ItemUnit.ml
          ? 'U mililitrima, npr. 700 za flašu od 0,7 l. Za ispravku minus (+/−)'
          : 'U gramima, npr. 1000 za paket od 1 kg. Za ispravku minus (+/−)',
      initial: bottles && current != null ? current ~/ line.pack! : current,
      allowNegative: true,
    );
    if (result == null || !context.mounted) return;
    // Flaše se upisuju kao mililitri, da se zaliha vodi u jednoj jedinici.
    // Prazan unos (null) briše artikal iz ulaza.
    final value = result.value;
    final qty = bottles && value != null ? value * line.pack! : value;
    await guard(
      context,
      () => RepoScope.of(context).setDraftReceiptQty(shiftId, line.itemId, qty),
    );
  }

  Future<void> _close(BuildContext context, _UlazData data) async {
    final entered = data.lines
        .where((l) => data.draft.containsKey(l.itemId))
        .toList();
    final ok = await confirm(
      context,
      title: 'Zaključiti ulaz?',
      action: 'Zaključi ulaz',
      color: ModeColors.ulaz,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in entered)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l.name),
                  Text(
                    _signedQty(l, data.draft[l.itemId]!),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          const Text('Nakon zaključenja se ovaj ulaz ne može mijenjati.'),
        ],
      ),
    );
    if (!ok || !context.mounted) return;
    final closed = await guard(
      context,
      () => RepoScope.of(context).closeDraftReceipt(shiftId),
    );
    if (closed && context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_UlazData>(
      load: (repo) async => _UlazData(
        (await repo.obracunForShift(shiftId, ingredients: true)).lines,
        await repo.draftReceipt(shiftId),
        await repo.lineImages(shiftId),
      ),
      builder: (context, data) => ModeScaffold(
        title: 'Ulaz robe',
        subtitle: 'Roba koja je stigla',
        icon: Icons.local_shipping_outlined,
        color: ModeColors.ulaz,
        bottom: ModeButton(
          color: ModeColors.ulaz,
          onPressed: data.draft.isEmpty ? null : () => _close(context, data),
          label: data.draft.isEmpty
              ? 'Dodirnite artikal koji je stigao'
              : 'Zaključi ulaz (${data.draft.length})',
        ),
        body: RefreshIndicator(
          color: ModeColors.ulaz,
          onRefresh: () => refreshWithMessage(context, quiet: true),
          child: GridView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            gridDelegate: itemGridDelegate(
              context,
              withImages: data.images.isNotEmpty,
            ),
            children: [
              for (final l in data.lines)
                ItemTile(
                  name: l.name,
                  image: data.images[l.itemId],
                  color: ModeColors.ulaz,
                  value: data.draft.containsKey(l.itemId)
                      ? _signedQty(l, data.draft[l.itemId]!)
                      : null,
                  note: l.received != 0
                      ? 'ranije ${_signedQty(l, l.received)}'
                      : !l.kind.usesUnit || l.unit == ItemUnit.kom
                      ? null
                      : l.unit == ItemUnit.g
                      ? 'u gramima'
                      : l.pack != null
                      ? 'flaše od ${fmtLiters(l.pack!)}'
                      : 'u mililitrima',
                  onTap: () => _edit(context, l, data.draft[l.itemId]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
