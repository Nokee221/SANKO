import 'models.dart';

/// Sto lokala; gazda ih unosi, a lokal bez stolova kuca narudžbe samo sa brojem.
class VenueTable {
  const VenueTable({required this.id, required this.name});

  final String id;
  final String name;

  factory VenueTable.fromJson(Map<String, dynamic> j) =>
      VenueTable(id: j['id'] as String, name: j['name'] as String);
}

/// Artikal kako ga konobar vidi pri kucanju narudžbe.
class MenuItem {
  const MenuItem({
    required this.id,
    required this.name,
    required this.price,
    this.kind = ItemKind.stock,
    this.imageId,
  });

  final String id;
  final String name;

  /// Cijena u feninzima.
  final int price;
  final ItemKind kind;
  final String? imageId;

  factory MenuItem.fromJson(Map<String, dynamic> j) => MenuItem(
    id: j['id'] as String,
    name: j['name'] as String,
    price: j['price'] as int,
    kind: ItemKind.values.byName(j['kind'] as String? ?? 'stock'),
    imageId: j['image_id'] as String?,
  );
}

/// Artikli i stolovi za kucanje narudžbe.
class Menu {
  const Menu({required this.items, required this.tables});

  final List<MenuItem> items;
  final List<VenueTable> tables;

  factory Menu.fromJson(Map<String, dynamic> j) => Menu(
    items: [
      for (final i in j['items'] as List)
        MenuItem.fromJson(i as Map<String, dynamic>),
    ],
    tables: [
      for (final t in j['tables'] as List)
        VenueTable.fromJson(t as Map<String, dynamic>),
    ],
  );
}

class OrderLine {
  const OrderLine({
    required this.itemId,
    required this.name,
    required this.price,
    required this.qty,
    this.variant = '',
    this.kitchen = false,
  });

  final String itemId;
  final String name;
  final int price;
  final int qty;

  /// Jelo koje sprema kuhinja (lokal sa kuharom); ostalo ide na šank.
  final bool kitchen;

  /// Izbor uz stavku, npr. "Duža, Sa mlijekom"; prazno kad ga nema.
  final String variant;

  /// Naziv sa izborom: "KAFA (Duža, Sa mlijekom)".
  String get label => variant.isEmpty ? name : '$name ($variant)';

  int get amount => price * qty;

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(
    itemId: j['item_id'] as String,
    name: j['name'] as String,
    price: j['price'] as int,
    qty: j['qty'] as int,
    variant: j['variant'] as String? ?? '',
    kitchen: j['kitchen'] as bool? ?? false,
  );
}

/// Narudžba sa stola; šank je označi kao gotovu kad je spremi.
class Order {
  const Order({
    required this.id,
    required this.number,
    required this.workerName,
    required this.createdAt,
    required this.lines,
    this.tableName,
    this.note,
    this.doneAt,
    this.barDoneAt,
    this.kitchenDoneAt,
    this.claimedById,
    this.claimedByName,
    this.cancelledAt,
    this.cancelReason,
  });

  final String id;

  /// Redni broj narudžbe u danu.
  final int number;
  final String workerName;
  final String? tableName;
  final String? note;
  final DateTime createdAt;

  /// Cijela narudžba je gotova (šank i kuhinja).
  final DateTime? doneAt;

  /// Šank je završio pića; kuhinja jela. Narudžba bez jela za kuhinju je gotova
  /// čim je šank završi.
  final DateTime? barDoneAt;
  final DateTime? kitchenDoneAt;
  final List<OrderLine> lines;

  /// Ima jela koja sprema kuhinja.
  bool get hasKitchen => lines.any((l) => l.kitchen);

  /// Ima ono što sprema šank.
  bool get hasBarLines => lines.any((l) => !l.kitchen);

  bool get isBarDone => barDoneAt != null || isDone;
  bool get isKitchenDone => kitchenDoneAt != null || isDone;

  /// Šanker koji je preuzeo narudžbu i sprema je; null dok je niko nije preuzeo.
  final String? claimedById;
  final String? claimedByName;

  bool get isClaimed => claimedById != null;

  /// Storno: narudžba ne ulazi u prodano; razlog upisuje konobar.
  final DateTime? cancelledAt;
  final String? cancelReason;

  bool get isCancelled => cancelledAt != null;

  Order copyWith({
    DateTime? Function()? doneAt,
    DateTime? Function()? barDoneAt,
    DateTime? Function()? kitchenDoneAt,
    List<OrderLine>? lines,
    String? Function()? claimedById,
    String? Function()? claimedByName,
    DateTime? Function()? cancelledAt,
    String? Function()? cancelReason,
  }) => Order(
    id: id,
    number: number,
    workerName: workerName,
    tableName: tableName,
    note: note,
    createdAt: createdAt,
    doneAt: doneAt == null ? this.doneAt : doneAt(),
    barDoneAt: barDoneAt == null ? this.barDoneAt : barDoneAt(),
    kitchenDoneAt: kitchenDoneAt == null ? this.kitchenDoneAt : kitchenDoneAt(),
    lines: lines ?? this.lines,
    claimedById: claimedById == null ? this.claimedById : claimedById(),
    claimedByName: claimedByName == null ? this.claimedByName : claimedByName(),
    cancelledAt: cancelledAt == null ? this.cancelledAt : cancelledAt(),
    cancelReason: cancelReason == null ? this.cancelReason : cancelReason(),
  );

  bool get isDone => doneAt != null;
  int get total => lines.fold(0, (sum, l) => sum + l.amount);
  int get itemCount => lines.fold(0, (sum, l) => sum + l.qty);

  /// Sto, ili redni broj kad narudžba nema sto.
  String get title => tableName ?? 'Narudžba $number';

  factory Order.fromJson(Map<String, dynamic> j) => Order(
    id: j['id'] as String,
    number: j['number'] as int,
    workerName: j['worker_name'] as String,
    tableName: j['table_name'] as String?,
    note: j['note'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    doneAt: j['done_at'] == null
        ? null
        : DateTime.parse(j['done_at'] as String).toLocal(),
    barDoneAt: _time(j['bar_done_at']),
    kitchenDoneAt: _time(j['kitchen_done_at']),
    claimedById: j['claimed_by'] as String?,
    claimedByName: j['claimed_by_name'] as String?,
    cancelledAt: j['cancelled_at'] == null
        ? null
        : DateTime.parse(j['cancelled_at'] as String).toLocal(),
    cancelReason: j['cancel_reason'] as String?,
    lines: [
      for (final l in j['lines'] as List)
        OrderLine.fromJson(l as Map<String, dynamic>),
    ],
  );
}

DateTime? _time(Object? v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

/// Stavka korpe: artikal sa izborom; ista kafa sa drugim izborom je druga stavka.
class CartKey {
  const CartKey(this.itemId, [this.variant = '']);

  final String itemId;
  final String variant;

  @override
  bool operator ==(Object other) =>
      other is CartKey && other.itemId == itemId && other.variant == variant;

  @override
  int get hashCode => Object.hash(itemId, variant);
}

/// Narudžba koju konobar šalje. Oznaku pravi telefon, pa ponovljeno slanje ne pravi duplikat.
class NewOrder {
  const NewOrder({
    required this.id,
    this.quantities = const {},
    this.lines = const {},
    this.tableId,
    this.note,
  });

  final String id;
  final String? tableId;
  final String? note;

  /// Količina po artiklu bez izbora.
  final Map<String, int> quantities;

  /// Količina po stavci sa izborom, redom kako su kucane.
  final Map<CartKey, int> lines;

  Map<String, Object?> toPayload() => {
    'id': id,
    'table_id': tableId,
    'note': note,
    'lines': [
      for (final e in quantities.entries)
        if (e.value > 0) {'item_id': e.key, 'variant': '', 'qty': e.value},
      for (final e in lines.entries)
        if (e.value > 0)
          {'item_id': e.key.itemId, 'variant': e.key.variant, 'qty': e.value},
    ],
  };
}
