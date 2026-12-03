/// Kasa način lokala: više konobara u jednoj smjeni. Smjenu vodi šef smjene: on
/// broji stanje i pare. Ostali konobari uđu u njegovu smjenu, kucaju narudžbe i na
/// kraju završe svoju smjenu (potvrde šta su prodali), bez brojanja para.
library;

/// Smjena lokala kako je vidi prijavljeni konobar.
class VenueShift {
  const VenueShift({
    required this.kasaMode,
    this.canLead = true,
    this.shiftId,
    this.seq,
    this.chiefName,
    this.openedAt,
    this.chief = false,
    this.member,
    this.standIn = false,
    this.hasBar = true,
  });

  factory VenueShift.fromJson(Map<String, dynamic> j) {
    final shift = j['shift'] as Map<String, dynamic>?;
    final member = j['member'] as Map<String, dynamic>?;
    return VenueShift(
      kasaMode: j['kasa_mode'] as bool? ?? false,
      canLead: j['can_lead'] as bool? ?? true,
      shiftId: shift?['id'] as String?,
      seq: shift?['seq'] as int?,
      chiefName: shift?['worker_name'] as String?,
      openedAt: shift == null
          ? null
          : DateTime.parse(shift['opened_at'] as String).toLocal(),
      chief: j['chief'] as bool? ?? false,
      member: member == null ? null : ShiftMember.fromJson(member),
      standIn: shift?['stand_in'] as bool? ?? false,
      hasBar: j['has_bar'] as bool? ?? true,
    );
  }

  /// Lokal radi sa više konobara i provjerom stanja na serveru.
  final bool kasaMode;

  /// Prijavljeni konobar može otvoriti ili preuzeti smjenu (gazda ga je označio
  /// kao šefa, ili lokal nema označenih).
  final bool canLead;

  /// Otvorena smjena lokala; null kad je nema.
  final String? shiftId;

  /// Redni broj smjene u danu.
  final int? seq;
  final String? chiefName;
  final DateTime? openedAt;

  /// Prijavljeni konobar vodi ovu smjenu.
  final bool chief;

  /// Smjenu vodi zamjena šefa (šefa nije bilo); šef je može preuzeti.
  final bool standIn;

  /// Lokal ima šankera. Bez njega narudžbe ne idu nikome, nego ih konobar sam
  /// označi kao gotove u „Moje narudžbe”.
  final bool hasBar;

  /// Ime onoga ko vodi smjenu, sa oznakom zamjene.
  String get chiefLabel =>
      standIn ? '$chiefName (zamjena šefa)' : (chiefName ?? '');

  /// Prijavljeni konobar je ušao u smjenu; null dok nije ušao.
  final ShiftMember? member;

  bool get isOpen => shiftId != null;

  /// Smjenu vodi neko drugi, a lokal dozvoljava više konobara.
  bool get canJoin => kasaMode && isOpen && !chief;
}

/// Konobar koji je ušao u smjenu šefa.
class ShiftMember {
  const ShiftMember({required this.joinedAt, this.finishedAt});

  factory ShiftMember.fromJson(Map<String, dynamic> j) => ShiftMember(
    joinedAt: DateTime.parse(j['joined_at'] as String).toLocal(),
    finishedAt: j['finished_at'] == null
        ? null
        : DateTime.parse(j['finished_at'] as String).toLocal(),
  );

  final DateTime joinedAt;

  /// Konobar je završio svoju smjenu: potvrdio prodaju, više ne kuca.
  final DateTime? finishedAt;

  bool get finished => finishedAt != null;
}

/// Koliko je konobar prodao jednog artikla u smjeni.
class WorkerItem {
  const WorkerItem({
    required this.itemId,
    required this.name,
    required this.qty,
    required this.amount,
  });

  factory WorkerItem.fromJson(Map<String, dynamic> j) => WorkerItem(
    itemId: j['item_id'] as String,
    name: j['item_name'] as String,
    qty: (j['qty'] as num).toInt(),
    amount: (j['amount'] as num).toInt(),
  );

  final String itemId;
  final String name;
  final int qty;

  /// U feninzima.
  final int amount;
}

/// Konobar u smjeni: šta je prodao (narudžbe bez storna) i je li završio.
class ShiftWorker {
  const ShiftWorker({
    required this.workerId,
    required this.name,
    required this.chief,
    required this.sold,
    this.finishedAt,
    this.orders = 0,
    this.items = const [],
  });

  factory ShiftWorker.fromJson(Map<String, dynamic> j) => ShiftWorker(
    workerId: j['worker_id'] as String,
    name: j['worker_name'] as String,
    chief: j['chief'] as bool? ?? false,
    sold: (j['sold'] as num? ?? 0).toInt(),
    finishedAt: j['finished_at'] == null
        ? null
        : DateTime.parse(j['finished_at'] as String).toLocal(),
    orders: (j['orders'] as num? ?? 0).toInt(),
    items: [
      for (final i in j['items'] as List? ?? const [])
        WorkerItem.fromJson(i as Map<String, dynamic>),
    ],
  );

  final String workerId;
  final String name;

  /// Šef smjene broji pare cijele smjene.
  final bool chief;

  /// Prodaja iz narudžbi, u feninzima.
  final int sold;
  final DateTime? finishedAt;

  /// Broj narudžbi bez storna.
  final int orders;

  /// Prodano po artiklu, najprodavanije prvo.
  final List<WorkerItem> items;

  bool get finished => finishedAt != null;

  /// Prosječna narudžba u feninzima; 0 bez narudžbi.
  int get averageOrder => orders == 0 ? 0 : (sold / orders).round();
}
