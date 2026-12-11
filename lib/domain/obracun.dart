import '../data/models.dart';

/// Nabavna vrijednost [consumed] prodanih, u feninzima; null bez nabavne cijene.
/// Artikal na komad: [cost] je cijena komada. Artikal po porciji: [cost] je cijena
/// 1 kg ili 1 l, a porcija ima [portion] grama ili mililitara.
int? purchaseOf({
  required int consumed,
  required ItemKind kind,
  required int portion,
  required int? cost,
  ItemUnit unit = ItemUnit.g,
}) {
  if (cost == null) return null;
  if (kind == ItemKind.counter) {
    return (consumed * portion * cost / 1000).round();
  }
  // Namirnica na komad ima cijenu komada, inače 1 kg ili 1 l.
  if (kind == ItemKind.namirnica) {
    return (consumed * cost / (unit == ItemUnit.kom ? 1 : 1000)).round();
  }
  return consumed * cost;
}

/// Jedan red obračuna, kao red u knjizi šanka.
class ObracunLine {
  const ObracunLine({
    required this.itemId,
    required this.name,
    required this.kind,
    required this.price,
    required this.opening,
    required this.received,
    required this.closing,
    required this.consumed,
    required this.amount,
    this.portion = 1,
    this.cost,
    this.purchase,
    this.unit = ItemUnit.g,
    this.pack,
  });

  /// Red za jednu smjenu. Dok stanje nije uneseno, utrošeno i iznos su null.
  factory ObracunLine.forShift({
    required String itemId,
    required String name,
    required ItemKind kind,
    required int price,
    required int opening,
    required int received,
    required int? closing,
    int portion = 1,
    int? cost,
    ItemUnit unit = ItemUnit.g,
    int? pack,
  }) {
    // Kafa i točeno piće se vode u gramima ili mililitrima: prodane porcije su
    // potrošena količina kroz količinu jedne porcije.
    final consumed = closing == null
        ? null
        : (opening + received - closing) ~/ portion;
    return ObracunLine(
      itemId: itemId,
      name: name,
      kind: kind,
      price: price,
      opening: opening,
      received: received,
      closing: closing,
      consumed: consumed,
      amount: consumed == null ? null : consumed * price,
      portion: portion,
      cost: cost,
      unit: unit,
      pack: pack,
      purchase: consumed == null
          ? null
          : purchaseOf(
              consumed: consumed,
              kind: kind,
              portion: portion,
              cost: cost,
              unit: unit,
            ),
    );
  }

  final String itemId;
  final String name;
  final ItemKind kind;
  final int price;

  /// Grama ili mililitara po porciji kod artikla po porciji; inače 1.
  final int portion;

  /// Jedinica zalihe kod artikla po porciji.
  final ItemUnit unit;

  /// Veličina flaše u jedinicama, kad konobar prima robu na flaše; inače null.
  final int? pack;

  /// Ostatak iz prethodne smjene; kod artikla po porciji u gramima ili mililitrima.
  final int opening;
  final int received;
  final int? closing;
  final int? consumed;
  final int? amount;

  /// Nabavna cijena: komada, a kod kafe u gramima 1 kg; null kad je gazda nije upisao.
  final int? cost;

  /// Nabavna vrijednost prodanog; null dok stanje nije uneseno ili bez nabavne cijene.
  final int? purchase;

  /// Zarada na artiklu: prodajna minus nabavna vrijednost prodanog.
  int? get profit =>
      amount == null || purchase == null ? null : amount! - purchase!;

  int get total => opening + received;

  /// Prebrojano je više nego što je moglo biti: zaboravljen ulaz ili greška u brojanju.
  /// Gleda grame, a ne porcije, da ne promakne višak manji od jedne porcije.
  bool get hasAnomaly => closing != null && closing! > total;
}

class Obracun {
  const Obracun({
    required this.lines,
    required this.expenses,
    this.kitchen = 0,
    this.cash,
    this.card,
    int? difference,
  }) : _difference = difference;

  final List<ObracunLine> lines;

  /// Zbir rashoda u feninzima.
  final int expenses;

  /// Iznos kuhinje koji konobar unese pri zaključenju; ulazi u za predati.
  final int kitchen;

  /// Predana gotovina i kartice; null dok smjena nije zaključena s predajom.
  final int? cash;
  final int? card;

  final int? _difference;

  bool get isComplete => lines.every((l) => l.closing != null);

  int get sank => lines.fold(0, (sum, l) => sum + (l.amount ?? 0));

  /// Nabavna vrijednost prodanog, za artikle koji imaju nabavnu cijenu.
  int get purchase => lines.fold(0, (sum, l) => sum + (l.purchase ?? 0));

  /// Zarada šanka: prodajna minus nabavna vrijednost, samo za artikle sa nabavnom cijenom.
  int get profit => lines.fold(0, (sum, l) => sum + (l.profit ?? 0));

  /// Prodani artikli bez nabavne cijene; njihova zarada nije poznata.
  List<ObracunLine> get missingCost => [
    for (final l in lines)
      if (l.cost == null && (l.consumed ?? 0) != 0) l,
  ];

  /// Ima li ijedan artikal nabavnu cijenu; bez nje se zarada ne prikazuje.
  bool get hasCosts => lines.any((l) => l.cost != null);

  /// Za predati: šank i kuhinja, umanjeno za rashod.
  int get total => sank + kitchen - expenses;

  /// Ukupna zarada: za predati minus nabavna vrijednost svih prodanih artikala.
  /// Artikal bez nabavne cijene ulazi cijelim iznosom, kao da je nabavka besplatna.
  int get totalProfit => total - purchase;

  /// Predano ukupno; null bez predaje.
  int? get handedOver => cash == null ? null : cash! + (card ?? 0);

  /// Predano minus za predati: minus je manjak, plus višak; null bez predaje.
  int? get difference {
    if (_difference != null) return _difference;
    final handed = handedOver;
    return handed == null ? null : handed - total;
  }

  /// Obračun jedne smjene sa njenom kuhinjom i predajom.
  Obracun withHandover({required int kitchen, int? cash, int? card}) => Obracun(
    lines: lines,
    expenses: expenses,
    kitchen: kitchen,
    cash: cash,
    card: card,
  );

  /// Spaja smjene jednog dana (poredane po redu) u dnevni obračun.
  /// Početno stanje je iz prve smjene u kojoj se artikal pojavio, krajnje iz zadnje.
  /// Ako je zadnja smjena još otvorena, utrošeno i iznos pokrivaju samo zaključene.
  factory Obracun.forDay(List<Obracun> shifts) {
    final order = <String>[];
    final byItem = <String, ObracunLine>{};
    for (final shift in shifts) {
      for (final l in shift.lines) {
        final prev = byItem[l.itemId];
        if (prev == null) {
          order.add(l.itemId);
          byItem[l.itemId] = l;
          continue;
        }
        // Smjena koja je još otvorena ne ulazi u utrošeno i iznos dok se ne prebroji.
        int? sum(int? a, int? b) =>
            a == null && b == null ? null : (a ?? 0) + (b ?? 0);
        byItem[l.itemId] = ObracunLine(
          itemId: l.itemId,
          name: l.name,
          kind: l.kind,
          price: l.price,
          opening: prev.opening,
          received: prev.received + l.received,
          closing: l.closing,
          consumed: sum(prev.consumed, l.consumed),
          amount: sum(prev.amount, l.amount),
          portion: l.portion,
          cost: l.cost ?? prev.cost,
          purchase: sum(prev.purchase, l.purchase),
          unit: l.unit,
          pack: l.pack,
        );
      }
    }
    // Razlika dana je zbir razlika smjena koje imaju predaju; manjak jedne
    // ne smije nestati u zbiru sa smjenom bez predaje.
    final handed = shifts.where((s) => s.cash != null).toList();
    int sumOf(Iterable<int> values) => values.fold(0, (a, b) => a + b);
    return Obracun(
      lines: [for (final id in order) byItem[id]!],
      expenses: sumOf(shifts.map((s) => s.expenses)),
      kitchen: sumOf(shifts.map((s) => s.kitchen)),
      cash: handed.isEmpty ? null : sumOf(handed.map((s) => s.cash!)),
      card: handed.isEmpty ? null : sumOf(handed.map((s) => s.card ?? 0)),
      difference: handed.isEmpty
          ? null
          : sumOf(handed.map((s) => s.difference!)),
    );
  }
}
