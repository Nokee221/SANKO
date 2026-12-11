import '../data/kasa.dart';
import '../data/models.dart';
import '../data/orders.dart';
import 'remote_shift.dart';

/// Rezultat prijave konobara na serveru.
class LoginResult {
  const LoginResult.ok({
    required String this.workerId,
    required String this.workerName,
    required String this.venueName,
    this.role = WorkerRole.konobar,
  }) : error = null,
       code = null;

  const LoginResult.rejected(String this.error, {this.code})
    : workerId = null,
      workerName = null,
      venueName = null,
      role = WorkerRole.konobar;

  /// Poruka servera kad prijava nije prihvaćena; null kad jeste.
  final String? error;

  /// Razlog odbijanja: 'wrong_pin', 'locked' ili 'expired'; starija baza ga ne šalje.
  final String? code;

  /// Server je odbio baš ovaj PIN, a ne npr. zaključao prijavu zbog tuđih pokušaja.
  bool get wrongPin =>
      code == 'wrong_pin' ||
      (code == null && error == 'Pogrešan kod lokala ili PIN.');
  final String? workerId;
  final String? workerName;
  final String? venueName;
  final WorkerRole role;

  bool get ok => error == null;
}

/// Server kako ga vidi telefon konobara. Sve metode bacaju OfflineException
/// kad server nije dostupan i SankoException kad server odbije zahtjev.
abstract interface class WaiterBackend {
  Future<LoginResult> login(String venueCode, String pin);

  /// Otvara smjenu za prijavljenog radnika (ili vraća njegovu već otvorenu) sa cijelim stanjem.
  Future<RemoteShift> startShift(String newShiftId);

  /// Kasa način, zamjena šefa: otvara smjenu iako radnik nije označen kao šef.
  Future<RemoteShift> startShiftStandIn(String newShiftId);

  Future<RemoteShift> fetchShift(String shiftId);

  /// Kad je zaključena smjena bilo kojeg radnika istog lokala; null dok je otvorena.
  /// Smjena koje na serveru nema (npr. obrisani probni podaci) vraća se kao zaključena sada.
  Future<DateTime?> shiftClosedAt(String shiftId);

  /// Da li server još ima smjenu; gazda je može obrisati sa svim obračunima.
  Future<bool> shiftExists(String shiftId);

  /// Vodi li ovaj uređaj još smjenu prijavljenog radnika; false kad ju je isti radnik
  /// nastavio na drugom uređaju. Starija baza bez ove provjere uvijek daje true.
  Future<bool> shiftOnThisDevice(String shiftId);

  /// Slike iz kataloga po oznakama.
  Future<List<CatalogImage>> fetchImages(List<String> ids);

  /// Šalje cijelo stanje smjene; poziv se može ponavljati bez štete.
  Future<void> pushShift(Map<String, Object?> payload);

  /// Artikli i stolovi lokala za kucanje narudžbe.
  Future<Menu> fetchMenu();

  /// Šalje narudžbu na šank; ponovljeno slanje iste narudžbe je ne udvostručuje.
  Future<Order> placeOrder(NewOrder order);

  /// Sa [mine] narudžbe prijavljenog konobara od danas, najnovije prve;
  /// inače narudžbe lokala koje šank još nije završio, najstarije prve.
  Future<List<Order>> fetchOrders({required bool mine});

  /// Šank označava narudžbu kao gotovu, ili je vraća ako je povučena greškom.
  /// U lokalu sa kuharom to završava samo pića; narudžba je gotova kad je gotova
  /// i kuhinja.
  Future<void> setOrderDone(String orderId, {required bool done});

  /// Kuhinja: narudžbe sa jelima koja još nisu gotova, najstarije prve; samo jela.
  Future<List<Order>> fetchKitchenOrders();

  /// Kuhinja označava jela narudžbe kao gotova, ili ih vraća.
  Future<void> setKitchenDone(String orderId, {required bool done});

  /// Jela koja kuhinja danas nema.
  Future<Set<String>> fetchSoldOut();

  /// Kuhar označava jelo sa „Nema danas” ili ga vraća.
  Future<void> setSoldOut(String itemId, {required bool soldOut});

  /// Šanker preuzima narudžbu ([claim]) ili je pušta; vraća narudžbu kakva je sada.
  Future<Order> claimOrder(String orderId, {required bool claim});

  /// Konobar stornira svoju narudžbu iz smjene u toku; vraća storniranu narudžbu.
  Future<Order> cancelOrder(String orderId, String reason);

  /// Narudžbe lokala stornirane poslije [since] (zadnji dan); prazno kad baza to ne zna.
  Future<List<Order>> fetchCancelledSince(DateTime since);

  /// Kasa način: smjena lokala kako je vidi prijavljeni konobar.
  Future<VenueShift> fetchVenueShift();

  /// Kasa način: konobar se pridružuje smjeni koju vodi šef.
  Future<VenueShift> joinShift();

  /// Kasa način: konobar završava svoju smjenu (potvrdi prodaju, bez para).
  Future<void> memberFinish(String shiftId);

  /// Odjava ovog uređaja na serveru; poslije nje uređaj nema prijave dok se neko
  /// ponovo ne prijavi PIN-om.
  Future<void> logout();

  /// Kasa način: šef smjene preuzima otvorenu smjenu; poslije toga je telefon
  /// preuzima sa [startShift].
  Future<void> takeOverShift(String shiftId);

  /// Narudžbe prijavljenog konobara u smjeni, najnovije prve.
  Future<List<Order>> fetchMyShiftOrders(String shiftId);

  /// Konobari u smjeni sa prodajom i predajom; šef prvi.
  Future<List<ShiftWorker>> fetchShiftWorkers(String shiftId);

  /// Kasa način: koliko porcija je ostalo po artiklu u otvorenoj smjeni lokala;
  /// prazno kad lokal ne provjerava stanje.
  Future<Map<String, int>> fetchStock();

  /// Koliko je čega naručeno u lokalu od početka smjene, sa svih telefona, po artiklu.
  Future<Map<String, int>> fetchShiftOrdered(String shiftId);
}
