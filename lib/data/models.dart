import 'dart:typed_data';

/// Vrsta artikla: zaliha se broji na komad, a kafa i točeno piće ("brojač") se vode u
/// gramima ili mililitrima ([ItemUnit]) i prodaju po porciji od [Item.portion] jedinica.
///
/// Kuhinja: [jelo] se kuca, ali nema svoje stanje; [namirnica] se ne prodaje, nego je
/// prodano jelo skida po normativu ([RecipeLine]).
enum ItemKind {
  stock,
  counter,
  jelo,
  namirnica;

  /// Artikal šanka: broji se i ulazi u iznos šanka.
  bool get isBar => this == stock || this == counter;

  /// Vodi se u gramima, mililitrima ili komadima po [ItemUnit] (kafa, točeno, namirnica).
  bool get usesUnit => this == counter || this == namirnica;
}

/// Jedinica zalihe artikla koji se prodaje po porciji: kafa u gramima, točeno piće
/// u mililitrima. Računa se isto: porcija skida svoju količinu, a nabavna cijena je
/// za 1000 jedinica (1 kg ili 1 l).
enum ItemUnit {
  g('g', 'grama'),
  ml('ml', 'mililitara'),

  /// Samo namirnice: lepinja, jaje.
  kom('kom', 'komada');

  const ItemUnit(this.symbol, this.plural);

  final String symbol;
  final String plural;

  /// Veća jedinica, za koju se upisuje nabavna cijena.
  String get large => switch (this) {
    g => 'kg',
    ml => 'l',
    kom => 'kom',
  };

  /// Koliko jedinica čini [large]: nabavna cijena je za 1000 g ili ml, a za komad 1.
  int get perLarge => this == kom ? 1 : 1000;

  static ItemUnit parse(Object? value) => switch (value) {
    'ml' => ml,
    'kom' => kom,
    _ => g,
  };
}

/// Normativ: koliko jedinica namirnice ide u jedno jelo.
class RecipeLine {
  const RecipeLine({required this.ingredientId, required this.qty});

  final String ingredientId;
  final int qty;
}

/// Konobar kuca narudžbe i vodi knjigu šanka; šank samo prima narudžbe.
enum WorkerRole {
  konobar('Konobar'),
  sank('Šank'),

  /// Lokal sa kuhinjom: kuhar vidi samo jela iz narudžbi.
  kuhar('Kuhar');

  const WorkerRole(this.label);

  final String label;

  static WorkerRole parse(Object? value) => switch (value) {
    'sank' => sank,
    'kuhar' => kuhar,
    _ => konobar,
  };
}

class Worker {
  const Worker({
    required this.id,
    required this.name,
    this.pin = '',
    this.active = true,
    this.role = WorkerRole.konobar,
    this.canLead = false,
  });

  final String id;
  final String name;

  /// Kasa način: gazda ga je označio kao šefa smjene (može otvoriti i preuzeti
  /// smjenu). Ovo je dozvola, ne raspored.
  final bool canLead;

  /// Poznat samo na telefonu radnika; u admin panelu je prazan.
  final String pin;
  final bool active;
  final WorkerRole role;

  factory Worker.fromRow(Map<String, Object?> r) => Worker(
    id: r['id'] as String,
    name: r['name'] as String,
    pin: r['pin'] as String,
    active: r['active'] == 1,
    role: WorkerRole.parse(r['role']),
  );
}

class Item {
  const Item({
    required this.id,
    required this.name,
    required this.kind,
    required this.price,
    this.initialQty = 0,
    this.sortOrder = 0,
    this.active = true,
    this.imageId,
    this.minQty,
    this.parQty,
    this.portion = 1,
    this.cost,
    this.unit = ItemUnit.g,
    this.pack,
  });

  final String id;
  final String name;
  final ItemKind kind;

  /// Količina po porciji kod artikla koji se vodi u gramima ili mililitrima
  /// (kafa: 20 g, rakija: 30 ml); inače 1.
  final int portion;

  /// Jedinica zalihe kod artikla po porciji.
  final ItemUnit unit;

  /// Veličina flaše ili pakovanja u jedinicama (npr. 700 ml); konobar tada prima
  /// robu na flaše. null znači da se ulaz upisuje u gramima ili mililitrima.
  final int? pack;

  /// Nabavna cijena u feninzima: komada, a kod artikla po porciji za 1 kg ili 1 l;
  /// null ako nije upisana.
  final int? cost;

  /// Zaliha na kojoj artikal ide na listu za narudžbu; null znači da se ne prati.
  final int? minQty;

  /// Do koliko se naručuje; bez nje se naručuje do dvostrukog minimuma.
  final int? parQty;

  /// Slika iz kataloga; null znači da artikal nema sliku.
  final String? imageId;

  /// Cijena u feninzima.
  final int price;
  final int initialQty;
  final int sortOrder;
  final bool active;

  /// Red iz Supabasea.
  factory Item.fromRemote(Map<String, dynamic> r) => Item(
    id: r['id'] as String,
    name: r['name'] as String,
    kind: ItemKind.values.byName(r['kind'] as String),
    price: r['price'] as int,
    initialQty: r['initial_qty'] as int,
    sortOrder: r['sort_order'] as int,
    imageId: r['image_id'] as String?,
    active: r['active'] as bool,
    minQty: r['min_qty'] as int?,
    parQty: r['par_qty'] as int?,
    portion: r['portion'] as int? ?? 1,
    cost: r['cost'] as int?,
    unit: ItemUnit.parse(r['unit']),
    pack: r['pack'] as int?,
  );

  factory Item.fromRow(Map<String, Object?> r) => Item(
    id: r['id'] as String,
    name: r['name'] as String,
    kind: ItemKind.values.byName(r['kind'] as String),
    price: r['price'] as int,
    initialQty: r['initial_qty'] as int,
    sortOrder: r['sort_order'] as int,
    imageId: r['image_id'] as String?,
    active: r['active'] == 1,
    minQty: r['min_qty'] as int?,
    parQty: r['par_qty'] as int?,
    portion: r['portion'] as int? ?? 1,
    cost: r['cost'] as int?,
    unit: ItemUnit.parse(r['unit']),
    pack: r['pack'] as int?,
  );
}

class Shift {
  const Shift({
    required this.id,
    required this.workerId,
    required this.workerName,
    required this.businessDate,
    required this.seq,
    required this.openedAt,
    this.closedAt,
    this.closedByAdmin = false,
    this.standIn = false,
  });

  final String id;
  final String workerId;
  final String workerName;

  /// Dan kojem smjena pripada (dan otvaranja), bez vremena.
  final DateTime businessDate;

  /// Redni broj smjene u danu, od 1.
  final int seq;
  final DateTime openedAt;
  final DateTime? closedAt;

  /// Smjenu je iz admin panela zaključio gazda, a ne konobar.
  final bool closedByAdmin;

  /// Kasa način: smjenu je vodila zamjena šefa (šefa nije bilo).
  final bool standIn;

  bool get isClosed => closedAt != null;

  /// Red iz Supabasea.
  factory Shift.fromRemote(Map<String, dynamic> r) => Shift(
    id: r['id'] as String,
    workerId: r['worker_id'] as String,
    workerName: r['worker_name'] as String,
    businessDate: DateTime.parse(r['business_date'] as String),
    seq: r['seq'] as int,
    openedAt: DateTime.parse(r['opened_at'] as String).toLocal(),
    closedAt: r['closed_at'] == null
        ? null
        : DateTime.parse(r['closed_at'] as String).toLocal(),
    closedByAdmin: r['closed_by_admin'] as bool? ?? false,
    standIn: r['stand_in'] as bool? ?? false,
  );

  factory Shift.fromRow(Map<String, Object?> r) => Shift(
    id: r['id'] as String,
    workerId: r['worker_id'] as String,
    workerName: r['worker_name'] as String,
    businessDate: DateTime.parse(r['business_date'] as String),
    seq: r['seq'] as int,
    openedAt: DateTime.fromMillisecondsSinceEpoch(r['opened_at'] as int),
    closedAt: r['closed_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r['closed_at'] as int),
    closedByAdmin: r['closed_by_admin'] == 1,
  );
}

class Expense {
  const Expense({
    required this.id,
    required this.shiftId,
    required this.description,
    required this.amount,
    required this.createdAt,
  });

  final String id;
  final String shiftId;
  final String description;

  /// Iznos u feninzima.
  final int amount;
  final DateTime createdAt;

  /// Red iz Supabasea.
  factory Expense.fromRemote(Map<String, dynamic> r) => Expense(
    id: r['id'] as String,
    shiftId: r['shift_id'] as String,
    description: r['description'] as String,
    amount: r['amount'] as int,
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
  );

  factory Expense.fromRow(Map<String, Object?> r) => Expense(
    id: r['id'] as String,
    shiftId: r['shift_id'] as String,
    description: r['description'] as String,
    amount: r['amount'] as int,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
  );
}

/// Artikal koji tek treba upisati, npr. iz uvezene tabele.
class NewItem {
  const NewItem({
    required this.name,
    required this.kind,
    required this.price,
    this.initialQty = 0,
    this.imageId,
    this.portion = 1,
    this.cost,
    this.unit = ItemUnit.g,
  });

  final String name;
  final ItemKind kind;
  final int price;
  final int initialQty;
  final String? imageId;
  final int portion;
  final int? cost;
  final ItemUnit unit;
}

/// Slika iz zajedničkog kataloga.
class CatalogImage {
  const CatalogImage({
    required this.id,
    required this.name,
    required this.bytes,
  });

  final String id;
  final String name;
  final Uint8List bytes;
}

/// Izmjena jednog artikla u ispravci zaključene smjene; null znači bez promjene.
class ItemCorrection {
  const ItemCorrection({required this.itemId, this.closing, this.received});

  final String itemId;

  /// Novi ostatak (prebrojano stanje).
  final int? closing;

  /// Nova ukupna primljena količina u smjeni.
  final int? received;
}

/// Kuhinja i predaja novca na kraju smjene, u feninzima.
class Handover {
  const Handover({
    required this.kitchen,
    required this.cash,
    required this.card,
  });

  final int kitchen;
  final int cash;
  final int card;
}

/// Telegram veza lokala: bot na serveru (null dok nije podešen) i povezani razgovori.
class TelegramStatus {
  const TelegramStatus({required this.bot, required this.chats});

  factory TelegramStatus.fromJson(Map<String, dynamic> j) => TelegramStatus(
    bot: j['bot'] as String?,
    chats: [
      for (final c in j['chats'] as List)
        (
          title: c['title'] as String? ?? 'Telegram',
          linkedAt: DateTime.parse(c['created_at'] as String).toLocal(),
        ),
    ],
  );

  final String? bot;
  final List<({String title, DateTime linkedAt})> chats;
}

/// Šta je ispravljeno: ostatak ili primljeno artikla, ili kuhinja i predaja smjene.
enum CorrectionField {
  closing('ostatak'),
  received('primljeno'),
  kitchen('kuhinja'),
  cash('gotovina'),
  card('kartice');

  const CorrectionField(this.label);

  final String label;

  /// Iznos u feninzima, a ne količina.
  bool get isMoney => index >= kitchen.index;
}

/// Zapis o jednoj ispravci zaključene smjene.
class ShiftCorrection {
  const ShiftCorrection({
    required this.shiftId,
    required this.itemName,
    required this.field,
    required this.oldValue,
    required this.newValue,
    required this.note,
    required this.correctedAt,
  });

  factory ShiftCorrection.fromRemote(Map<String, dynamic> r) => ShiftCorrection(
    shiftId: r['shift_id'] as String,
    itemName: r['item_name'] as String,
    field: CorrectionField.values.byName(r['field'] as String),
    oldValue: r['old_value'] as int?,
    newValue: r['new_value'] as int,
    note: r['note'] as String?,
    correctedAt: DateTime.parse(r['corrected_at'] as String).toLocal(),
  );

  final String shiftId;

  /// Naziv artikla, ili "Kuhinja", "Gotovina", "Kartice" za predaju.
  final String itemName;
  final CorrectionField field;

  /// null kad vrijednost ranije nije bila unesena (npr. predaja stare smjene).
  final int? oldValue;
  final int newValue;
  final String? note;
  final DateTime correctedAt;
}

/// Koliko je artikla ostalo nakon zadnje zaključene smjene; kafa u gramima, a točeno
/// piće u mililitrima.
class StockRow {
  const StockRow({
    required this.itemId,
    required this.name,
    required this.kind,
    required this.qty,
    this.portion = 1,
    this.imageId,
    this.unit = ItemUnit.g,
    this.price = 0,
    this.cost,
  });

  final String itemId;
  final String name;
  final ItemKind kind;
  final int qty;
  final int portion;
  final String? imageId;
  final ItemUnit unit;

  /// Prodajna cijena komada ili porcije, u feninzima.
  final int price;

  /// Nabavna cijena komada, ili 1 kg / 1 l za kafu i točeno; null kad nije upisana.
  final int? cost;

  /// Zaliha koja se broji u vrijednost: manjak u minusu ne smanjuje vrijednost robe.
  int get _onHand => qty < 0 ? 0 : qty;

  /// Cijelih porcija na zalihi (kafa, točeno) ili komada.
  int get units => kind == ItemKind.counter
      ? (portion > 0 ? _onHand ~/ portion : 0)
      : _onHand;

  /// Koliko je roba na zalihi plaćena, po sadašnjoj nabavnoj cijeni.
  int? get costValue => cost == null
      ? null
      : kind.usesUnit
      ? (_onHand * cost! / unit.perLarge).round()
      : _onHand * cost!;

  /// Koliko se za robu na zalihi dobije kad se proda po sadašnjoj cijeni.
  int get saleValue => units * price;

  /// Zarada kad se zaliha proda; null bez nabavne cijene.
  int? get profit => costValue == null ? null : saleValue - costValue!;
}

/// Stanje lokala nakon zadnje zaključene smjene; [shift] je null dok smjene nije bilo.
class PreviousStock {
  const PreviousStock({required this.rows, this.shift});

  final Shift? shift;
  final List<StockRow> rows;
}

/// Jelo prodano u smjeni, iz narudžbi bez storna.
class KitchenSale {
  const KitchenSale({
    required this.itemId,
    required this.name,
    required this.qty,
    required this.amount,
  });

  final String itemId;
  final String name;
  final int qty;

  /// U feninzima.
  final int amount;

  /// Zbir istih jela iz više smjena, najprodavanije prvo.
  static List<KitchenSale> merge(Iterable<List<KitchenSale>> lists) {
    final byId = <String, KitchenSale>{};
    for (final list in lists) {
      for (final s in list) {
        final old = byId[s.itemId];
        byId[s.itemId] = old == null
            ? s
            : KitchenSale(
                itemId: s.itemId,
                name: s.name,
                qty: old.qty + s.qty,
                amount: old.amount + s.amount,
              );
      }
    }
    return byId.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
  }
}
