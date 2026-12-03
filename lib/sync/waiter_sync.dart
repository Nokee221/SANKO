import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/kasa.dart';
import '../data/models.dart';
import '../data/orders.dart';
import '../data/repository.dart';
import 'remote_shift.dart';
import 'waiter_backend.dart';

const _venueCodeKey = 'venue_code';
const _venueNameKey = 'venue_name';
const _sessionWorkerKey = 'session_worker_id';
const _noticeKey = 'notice';

/// Veza telefona sa serverom: prijava, početak smjene i slanje unosa.
/// Unos tokom smjene ide u lokalnu bazu; odavde se šalje čim ima mreže.
class WaiterSync extends ChangeNotifier {
  WaiterSync(this._repo, this._backend, {bool autoSync = true})
    : _autoSync = autoSync;

  final Repository _repo;
  final WaiterBackend _backend;
  final bool _autoSync;

  Timer? _debounce;
  Timer? _retry;
  bool _pushing = false;

  String? _venueCode;
  String? _venueName;
  String? _sessionWorkerId;
  bool _hasUnsent = false;
  String? _lastError;

  /// Kod lokala za koji je telefon podešen; null dok se ne unese.
  String? get venueCode => _venueCode;
  String? get venueName => _venueName;

  /// Ima unosa koji još nisu stigli na server.
  bool get hasUnsent => _hasUnsent;

  /// Zadnja greška kojom je server odbio slanje; null kad je sve u redu ili samo nema mreže.
  String? get lastError => _lastError;

  Future<void> init() async {
    _venueCode = await _repo.meta(_venueCodeKey);
    _venueName = await _repo.meta(_venueNameKey);
    _sessionWorkerId = await _repo.meta(_sessionWorkerKey);
    _notice = await _repo.meta(_noticeKey);
    _hasUnsent = await _repo.hasUnsent();
    if (_autoSync) {
      _repo.addListener(_schedulePush);
      // Šalje unose i preuzima artikle koje je gazda u međuvremenu dodao.
      _retry = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
      unawaited(pushNow());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _repo.removeListener(_schedulePush);
    _debounce?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  Future<void> setVenueCode(String? code) async {
    _venueCode = code?.trim().toUpperCase();
    _venueName = null;
    await _repo.setMeta(_venueCodeKey, _venueCode);
    await _repo.setMeta(_venueNameKey, null);
    notifyListeners();
  }

  /// Prijava PIN-om. Sa mrežom odlučuje server; bez mreže prolazi samo radnik
  /// koji se na ovom telefonu već jednom uspješno prijavio.
  Future<Worker> login(String pin) async {
    final LoginResult result;
    try {
      result = await _backend.login(_venueCode!, pin);
    } on OfflineException {
      final cached = await _repo.workerByPin(pin);
      if (cached == null) {
        throw SankoException(
          'Nema interneta. Prva prijava na ovom telefonu traži internet.',
        );
      }
      // Na serveru je telefon možda prijavljen kao drugi radnik; prijava se
      // ponavlja čim se mreža vrati, da unosi ovog radnika odu na server.
      _pendingLogin = cached.id == _sessionWorkerId ? null : (cached.id, pin);
      return cached;
    }
    _pendingLogin = null;
    if (!result.ok) {
      // Zaključana prijava ili istekla pretplata ne znače da PIN ne valja.
      if (result.wrongPin) await _repo.forgetPin(pin);
      throw SankoException(result.error!);
    }
    await _repo.cacheWorker(
      id: result.workerId!,
      name: result.workerName!,
      pin: pin,
      role: result.role,
    );
    _sessionWorkerId = result.workerId;
    _venueName = result.venueName;
    await _repo.setMeta(_sessionWorkerKey, _sessionWorkerId);
    await _repo.setMeta(_venueNameKey, _venueName);
    notifyListeners();
    unawaited(pushNow());
    _refreshing = refresh(images: true);
    return Worker(
      id: result.workerId!,
      name: result.workerName!,
      pin: pin,
      role: result.role,
    );
  }

  Future<String?> _refreshing = Future.value();

  /// Radnik prijavljen bez mreže dok je telefon na serveru prijavljen kao drugi.
  (String, String)? _pendingLogin;

  /// Poruka konobaru o smjeni koju je server riješio drugačije nego telefon
  /// (npr. gazda ju je zaključio); stoji dok je konobar ne skloni.
  String? get notice => _notice;
  String? _notice;

  Future<void> _setNotice(String? text) async {
    _notice = text;
    await _repo.setMeta(_noticeKey, text);
    notifyListeners();
  }

  Future<void> dismissNotice() => _setNotice(null);

  /// Osvježavanje otvorene smjene i slika koje je pokrenula zadnja prijava;
  /// prijava ga ne čeka, da konobar odmah uđe.
  Future<void> get pendingRefresh => _refreshing;

  /// Otvara smjenu na serveru i preuzima je na telefon. Traži internet, jer server
  /// garantuje jednu otvorenu smjenu po lokalu i daje stanje iz prethodne.
  Future<Shift> startShift(Worker worker, {bool standIn = false}) async {
    try {
      // Telefon je na serveru možda još prijavljen kao drugi radnik (prijava bez mreže).
      if (_sessionWorkerId != worker.id) await login(worker.pin);
      if (_sessionWorkerId != worker.id) throw const OfflineException();
      final id = const Uuid().v4();
      final remote = standIn
          ? await _backend.startShiftStandIn(id)
          : await _backend.startShift(id);
      await _repo.importShift(remote);
      await _syncImages(refresh: true);
      return await _repo.shiftById(remote.id);
    } on OfflineException {
      throw SankoException('Za početak smjene je potreban internet.');
    }
  }

  /// Narudžbe idu odmah na šank, pa traže internet. Ako je telefon na serveru
  /// prijavljen kao drugi radnik (prijava bez mreže), prvo se ponovo prijavljuje.
  Future<T> _online<T>(
    Worker worker,
    String offlineMessage,
    Future<T> Function() call,
  ) async {
    try {
      if (_sessionWorkerId != worker.id) await login(worker.pin);
      if (_sessionWorkerId != worker.id) throw const OfflineException();
      return await call();
    } on OfflineException {
      throw NoConnectionException(offlineMessage);
    }
  }

  /// Artikli i stolovi za kucanje, sa slikama artikala po oznaci slike.
  Future<(Menu, Map<String, Uint8List>)> menu(Worker worker) =>
      _online(worker, 'Nema interneta. Narudžbe traže internet.', () async {
        final menu = await _backend.fetchMenu();
        final ids = {
          for (final i in menu.items)
            if (i.imageId != null) i.imageId!,
        };
        var images = await _repo.imagesByIds(ids);
        final missing = ids.difference(images.keys.toSet()).toList();
        if (missing.isNotEmpty) {
          await _repo.saveImages(await _backend.fetchImages(missing));
          images = await _repo.imagesByIds(ids);
        }
        return (menu, images);
      });

  Future<Order> placeOrder(Worker worker, NewOrder order) async {
    final placed = await _online(
      worker,
      'Nema veze sa serverom. Narudžba možda nije stigla na šank; pošaljite je ponovo.',
      () => _backend.placeOrder(order),
    );
    // Prodano u STANJU se odmah računa i sa ove narudžbe, bez čekanja da se STANJE otvori.
    unawaited(_loadOrderedForOpenShift());
    return placed;
  }

  /// Koliko se čega još može naručiti, po artiklu; prvo se povuku narudžbe sa svih
  /// uređaja. Prazno kad ovaj uređaj ne vodi smjenu: tada se ne provjerava.
  Future<Map<String, int>> portionsLeft() async {
    // Obračun: narudžbe ne diraju stanje, pa se ni ne provjerava.
    if (!await salesFromOrders()) return const {};
    final open = await _repo.openShift();
    if (open == null) {
      // Konobar pridružen šefovoj smjeni (kasa način): stanje daje server.
      try {
        return await _backend.fetchStock();
      } on OfflineException {
        return const {};
      } on SankoException {
        return const {};
      }
    }
    await loadOrdered(open.id);
    return _repo.portionsLeft(open.id);
  }

  Future<void> _loadOrderedForOpenShift() async {
    try {
      final open = await _repo.openShift();
      if (open != null) await loadOrdered(open.id);
    } catch (e) {
      // Ne smeta narudžbi; STANJE ga ponovo učita kad se otvori.
      debugPrint('Prodano iz narudžbi nije osvježeno: $e');
    }
  }

  Future<List<Order>> orders(Worker worker, {required bool mine}) => _online(
    worker,
    'Nema interneta. Narudžbe se ne mogu učitati.',
    () => _backend.fetchOrders(mine: mine),
  );

  Future<void> setOrderDone(
    Worker worker,
    String orderId, {
    required bool done,
  }) => _online(
    worker,
    'Nema interneta. Narudžba nije označena; pokušajte ponovo.',
    () => _backend.setOrderDone(orderId, done: done),
  );

  Future<Order> claimOrder(
    Worker worker,
    String orderId, {
    required bool claim,
  }) => _online(
    worker,
    'Nema interneta. Narudžba nije preuzeta; pokušajte ponovo.',
    () => _backend.claimOrder(orderId, claim: claim),
  );

  /// Kasa način: smjena lokala za prijavljenog konobara; null bez interneta.
  Future<VenueShift?> venueShift(Worker worker) async {
    try {
      final shift = await _online(
        worker,
        'Nema interneta.',
        () => _backend.fetchVenueShift(),
      );
      var changed = false;
      if (shift.hasBar != _hasBar) {
        _hasBar = shift.hasBar;
        changed = true;
      }
      if (shift.salesFromOrders != _salesFromOrders) {
        _salesFromOrders = shift.salesFromOrders;
        await _repo.setMeta(
          _workModeKey,
          shift.salesFromOrders ? 'kasa' : 'obracun',
        );
        changed = true;
      }
      if (changed) notifyListeners();
      return shift;
    } on NoConnectionException {
      return null;
    }
  }

  /// Lokal ima šankera, kako je server zadnji put javio. Bez šankera narudžba ne
  /// ide nikome: konobar je sam označi kao gotovu u „Moje narudžbe”.
  bool get hasBar => _hasBar;
  bool _hasBar = true;

  /// Način rada lokala kako ga je server zadnji put javio (čuva se i bez mreže):
  /// true je kasa (prodano iz narudžbi), false obračun (roba se broji na kraju).
  Future<bool> salesFromOrders() async =>
      _salesFromOrders ??= await _repo.meta(_workModeKey) == 'kasa';
  bool? _salesFromOrders;
  static const _workModeKey = 'work_mode';

  /// Odjava sa uređaja. Prvo se pošalje sve sa telefona, pa se prijava briše i na
  /// serveru, da se radnik može prijaviti na drugom uređaju. Bez mreže, ili dok ima
  /// neposlanog, prijava na serveru ostaje; tada je briše sljedeća prijava na ovom
  /// uređaju ili gazda u Radnicima.
  Future<void> logout() async {
    _pendingLogin = null;
    if (_sessionWorkerId == null) return;
    await pushNow();
    if (await _repo.hasUnsent()) return;
    try {
      await _backend.logout();
    } on OfflineException {
      return;
    } on SankoException {
      return;
    }
    _sessionWorkerId = null;
    await _repo.setMeta(_sessionWorkerKey, null);
    notifyListeners();
  }

  Future<VenueShift> joinShift(Worker worker) => _online(
    worker,
    'Nema interneta. Za ulazak u smjenu je potreban internet.',
    () => _backend.joinShift(),
  );

  Future<void> memberFinish(Worker worker, String shiftId) => _online(
    worker,
    'Nema interneta. Smjena nije završena; pokušajte ponovo.',
    () => _backend.memberFinish(shiftId),
  );

  /// Šef smjene preuzima smjenu: od sada je vodi ovaj telefon.
  Future<Shift> takeOverShift(Worker worker, String shiftId) async {
    await _online(
      worker,
      'Nema interneta. Za preuzimanje smjene je potreban internet.',
      () => _backend.takeOverShift(shiftId),
    );
    return startShift(worker);
  }

  /// Smjenu ovog telefona je preuzeo drugi šef (kasa način): telefon je pušta, a
  /// konobar ostaje u smjeni kao konobar. Vraća true kad je smjena puštena.
  Future<bool> releaseIfTakenOver(Worker worker, Shift local) async {
    final venue = await venueShift(worker);
    if (venue == null || !venue.kasaMode || venue.shiftId != local.id) {
      return false;
    }
    if (venue.chief) return false;
    await _repo.dropShift(local.id);
    await _setNotice(
      'Smjenu sada vodi ${venue.chiefName}. Vi ste u smjeni kao konobar; '
      'unosi sa ovog telefona koji tada nisu bili poslani nisu uračunati.',
    );
    return true;
  }

  /// Konobari koji su ušli u smjenu, a još je nisu završili; prazno bez kasa
  /// načina ili bez interneta.
  Future<List<String>> unfinishedMembers(String shiftId) async {
    try {
      return [
        for (final w in await _backend.fetchShiftWorkers(shiftId))
          if (!w.chief && !w.finished) w.name,
      ];
    } on OfflineException {
      return const [];
    } on SankoException {
      return const [];
    }
  }

  Future<List<Order>> myShiftOrders(Worker worker, String shiftId) => _online(
    worker,
    'Nema interneta. Narudžbe se ne mogu učitati.',
    () => _backend.fetchMyShiftOrders(shiftId),
  );

  Future<List<ShiftWorker>> shiftWorkers(Worker worker, String shiftId) =>
      _online(
        worker,
        'Nema interneta. Konobari se ne mogu učitati.',
        () => _backend.fetchShiftWorkers(shiftId),
      );

  /// Storno narudžbe; prodano se odmah osvježi, pa se roba vrati na STANJE.
  Future<Order> cancelOrder(
    Worker worker,
    String orderId,
    String reason,
  ) async {
    final order = await _online(
      worker,
      'Nema interneta. Narudžba nije stornirana; pokušajte ponovo.',
      () => _backend.cancelOrder(orderId, reason),
    );
    await _loadOrderedForOpenShift();
    return order;
  }

  /// Učitava koliko je čega naručeno u lokalu od početka smjene i upisuje to kao
  /// prodano, osim gdje je konobar prodano ručno ispravio. Vraća poruku kad nije
  /// uspjelo; tada ostaje prodano sa zadnjeg učitavanja.
  Future<String?> loadOrdered(String shiftId) async {
    // Obračun: prodano se dobija brojanjem na kraju smjene, ne iz narudžbi.
    if (!await salesFromOrders()) return null;
    try {
      await _repo.setOrdered(
        shiftId,
        await _backend.fetchShiftOrdered(shiftId),
      );
      return null;
    } on OfflineException {
      return 'Nema interneta. Prodano iz narudžbi nije osvježeno.';
    } on SankoException catch (e) {
      final workerId = _sessionWorkerId;
      try {
        if (workerId != null && await _dropDeletedShift(workerId)) {
          return 'Gazda je obrisao ovu smjenu. Vratite se i započnite novu.';
        }
      } on Exception {
        // Ostaje prvobitna poruka.
      }
      return 'Narudžbe nisu učitane: ${e.message}';
    }
  }

  /// Preuzima slike artikala koje telefon još nema. Sa [refresh] ponovo preuzima
  /// sve, jer prodavac može zamijeniti sliku pod istim nazivom (npr. probnu pravom).
  Future<void> _syncImages({bool refresh = false}) async {
    final ids = refresh
        ? await _repo.usedImageIds()
        : await _repo.missingImageIds();
    if (ids.isEmpty) return;
    await _repo.saveImages(await _backend.fetchImages(ids));
  }

  /// Šalje neposlane unose i preuzima otvorenu smjenu sa servera: artikle koje je gazda
  /// dodao, ispravljena početna stanja i slike. Lokalni unosi ostaju netaknuti.
  /// Sa [images] ponovo preuzima i sve slike, ne samo one koje nedostaju.
  /// Ako je na telefonu ostala otvorena smjena drugog radnika, provjerava je li je gazda
  /// u međuvremenu zaključio. Vraća poruku za korisnika kad osvježavanje nije uspjelo
  /// ili tuđa smjena i dalje blokira, inače null.
  Future<String?> refresh({bool images = false}) async {
    if (_pendingLogin case (_, final pin)) {
      try {
        await login(pin);
        if (_pendingLogin != null) {
          return 'Nema interneta. Artikli će se osvježiti kad se veza vrati.';
        }
        // Prijava je pokrenula slanje i osvježavanje; sačekaj ih.
        return await _refreshing;
      } on SankoException catch (e) {
        return e.message;
      }
    }
    final workerId = _sessionWorkerId;
    if (workerId == null) return null;
    try {
      if (await _dropDeletedShift(workerId)) return null;
    } on OfflineException {
      return 'Nema interneta. Artikli će se osvježiti kad se veza vrati.';
    } on SankoException catch (e) {
      return e.message;
    }
    await pushNow();
    try {
      final open = await _repo.openShift();
      if (open == null) return null;
      if (open.workerId != workerId) return await _releaseForeign(open);
      await _repo.importShift(await _backend.fetchShift(open.id));
      await _syncImages(refresh: images);
      return null;
    } on OfflineException {
      return 'Nema interneta. Artikli će se osvježiti kad se veza vrati.';
    } on SankoException catch (e) {
      return e.message;
    }
  }

  /// Gazda je obrisao obračune, pa server više nema smjenu koju ovaj uređaj vodi kao
  /// otvorenu. Ona se tada briše i sa uređaja, a konobar započinje novu; bez toga
  /// narudžbe se ne bi računale u STANJE. Vraća true kad je smjena obrisana.
  Future<bool> _dropDeletedShift(String workerId) async {
    final open = await _repo.openShift();
    if (open == null || open.workerId != workerId) return false;
    if (await _backend.shiftExists(open.id)) return false;
    await _repo.dropShift(open.id);
    _hasUnsent = await _repo.hasUnsent();
    await _setNotice(
      'Gazda je obrisao smjenu ${open.seq}. Započnite novu smjenu.',
    );
    return true;
  }

  /// Tuđu smjenu koju je gazda zaključio na serveru i telefon vodi kao zaključenu.
  /// Neposlani unosi te smjene šalju se samo pod prijavom njenog radnika, pa dok ih ima
  /// smjena ostaje otvorena, da se ne izgube.
  Future<String?> _releaseForeign(Shift open) async {
    if (await _repo.shiftHasUnsent(open.id)) {
      return 'Na telefonu su neposlani unosi. Neka se ${open.workerName} prijavi da se pošalju.';
    }
    final closedAt = await _backend.shiftClosedAt(open.id);
    if (closedAt == null ||
        !await _repo.markClosedOnServer(open.id, closedAt)) {
      return 'Smjenu još nije zaključio/la ${open.workerName}.';
    }
    return null;
  }

  /// Server nije primio smjenu onako kako je telefon šalje. Telefon preuzima stanje sa
  /// servera i konobaru ostavlja poruku, da ništa ne nestane bez objašnjenja.
  Future<void> _resolveConflict(
    RemoteShift shift,
    ShiftConflictException e,
  ) async {
    final [y, m, d] = shift.businessDate.split('-');
    final label = '${shift.seq} od $d.$m.$y.';
    switch (e.conflict) {
      case ShiftConflict.closedByAdmin:
        await _repo.importShift(
          await _backend.fetchShift(shift.id),
          force: true,
        );
        await _setNotice(
          'Gazda je zaključio smjenu $label Unosi koji tada nisu bili poslani '
          'nisu uračunati; javite gazdi ako nešto fali.',
        );
      case ShiftConflict.takenOver:
        final remote = await _backend.fetchShift(shift.id);
        if (remote.closedAt != null) {
          await _repo.importShift(remote, force: true);
        } else {
          await _repo.dropShift(shift.id);
        }
        await _setNotice(
          'Smjena $label nastavljena je na drugom telefonu. Unosi sa ovog telefona '
          'koji tada nisu bili poslani nisu uračunati.',
        );
      case ShiftConflict.missingCounts:
        await _repo.reopenShift(shift.id);
        await _repo.importShift(await _backend.fetchShift(shift.id));
        await _setNotice('${e.message} Smjena je ponovo otvorena.');
    }
  }

  void _schedulePush() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), pushNow);
    _refreshUnsent();
  }

  Future<void> _refreshUnsent() async {
    final unsent = await _repo.hasUnsent();
    if (unsent == _hasUnsent) return;
    _hasUnsent = unsent;
    notifyListeners();
  }

  /// Šalje sve neposlane smjene radnika za kojeg je telefon prijavljen na serveru.
  /// Bez mreže ne radi ništa; unosi ostaju označeni i šalju se sljedeći put.
  Future<void> pushNow() async {
    final workerId = _sessionWorkerId;
    if (_pushing || workerId == null) return;
    _pushing = true;
    try {
      final dirty = await _repo.dirtyShifts(workerId);
      for (final MapEntry(key: shiftId, value: revision) in dirty.entries) {
        final shift = await _repo.exportShift(shiftId);
        try {
          await _backend.pushShift(shift.toPayload());
        } on ShiftConflictException catch (e) {
          await _resolveConflict(shift, e);
          continue;
        }
        await _repo.markClean(shiftId, revision);
        // Gazda je možda usred smjene dodao artikal; preuzmi stavke koje nedostaju.
        if (shift.closedAt == null) {
          await _repo.importShift(await _backend.fetchShift(shiftId));
        }
      }
      await _syncImages();
      _lastError = null;
    } on OfflineException {
      // Nema mreže; pokušava se ponovo kasnije.
    } on SankoException catch (e) {
      _lastError = e.message;
    } finally {
      _pushing = false;
      _hasUnsent = await _repo.hasUnsent();
      notifyListeners();
    }
  }
}
