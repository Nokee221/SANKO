import 'package:flutter/foundation.dart';

import '../domain/obracun.dart';
import '../domain/report.dart';
import '../domain/stats.dart';
import 'errors.dart';
import 'kasa.dart';
import 'models.dart';
import 'orders.dart';

/// Podaci jednog lokala kako ih vidi admin panel. Javlja promjene kao [Listenable].
abstract interface class AdminData implements Listenable {
  Future<List<Worker>> workers();
  Future<void> addWorker({
    required String name,
    required String pin,
    WorkerRole role,
  });
  Future<void> removeWorker(String id);

  /// Mijenja ulogu radnika; radnik se odjavljuje sa telefona.
  Future<void> setWorkerRole(String id, WorkerRole role);

  /// Novi PIN radniku koji je zaboravio svoj (stari se ne može pročitati);
  /// radnik se odjavljuje sa telefona.
  Future<void> setWorkerPin(String id, String pin);

  /// Odjavljuje radnika sa svih uređaja (npr. pokvaren telefon u smjeni); vraća
  /// broj odjavljenih uređaja.
  Future<int> logoutWorker(String id);

  /// Kasa način: označava radnika kao šefa smjene.
  Future<void> setWorkerLead(String id, bool lead);

  /// Lokal ima uključeno više konobara u smjeni (uključuje prodavac); samo tada
  /// gazda označava šefove smjene.
  Future<bool> multiWaiter();

  /// Stolovi lokala, za narudžbe.
  Future<List<VenueTable>> tables();

  /// Dodaje stolove redom iza postojećih.
  Future<void> addTables(List<String> names);
  Future<void> removeTable(String id);

  Future<List<Item>> items();

  /// Artikal je već bio u nekoj smjeni; njegovo početno stanje se više ne može mijenjati.
  Future<bool> itemHasHistory(String id);

  /// [id] je oznaka novog artikla, kad je pozivalac treba odmah (npr. za normativ jela).
  Future<void> addItem({
    String? id,
    required String name,
    required ItemKind kind,
    required int price,
    int initialQty,
    String? imageId,
    int? minQty,
    int? parQty,
    int portion,
    int? cost,
    ItemUnit unit,
    int? pack,
  });

  /// Upisuje više artikala odjednom, redom iza postojećih; npr. uvoz iz Excela.
  Future<void> addItems(List<NewItem> items);
  Future<void> updateItem(Item item);
  Future<void> removeItem(String id);

  /// Lokal ima kuhinju: gazda može dodavati jela i namirnice (uključuje prodavac).
  Future<bool> kitchenMode();

  /// Normativ jela [dishId]: koliko koje namirnice ide u jednu porciju.
  Future<List<RecipeLine>> recipe(String dishId);

  /// Zamjenjuje normativ jela; važi za jela kucana od sada.
  Future<void> setRecipe(String dishId, List<RecipeLine> lines);
  Future<void> seedDemoItems();

  /// Zajednički katalog slika iz kojeg gazda bira sliku artikla.
  Future<List<CatalogImage>> catalogImages();

  Future<List<Shift>> shiftsOn(DateTime day);
  Future<Obracun> obracunForShift(String shiftId);
  Future<List<Expense>> expenses(String shiftId);

  /// Utrošeno i primljeno po artiklu u zaključenim smjenama od [from] do [to], uključivo.
  Future<List<StatLine>> statLines(DateTime from, DateTime to);

  /// Ispravlja zaključenu smjenu; ispravljen ostatak postaje početno stanje sljedeće smjene.
  Future<void> correctShift(
    String shiftId,
    List<ItemCorrection> changes, {
    String? note,
  });

  /// Zapisi o ispravkama datih smjena, najstarije prvo.
  Future<List<ShiftCorrection>> corrections(List<String> shiftIds);

  /// Stornirane narudžbe kucane u vrijeme datih smjena, najstarije prvo.
  Future<List<Order>> cancelledOrders(List<Shift> shifts);

  /// Narudžbe sa artiklom [itemId] kucane u vrijeme datih smjena, najstarije prve,
  /// zajedno sa storniranim. U svakoj narudžbi su samo stavke tog artikla.
  Future<List<Order>> itemOrders(List<Shift> shifts, String itemId);

  /// Lokal sa kuhinjom: prodana jela po smjeni (id smjene), iz narudžbi bez storna.
  Future<Map<String, List<KitchenSale>>> kitchenSales(List<Shift> shifts);

  /// Kasa način: konobari po smjeni (šef prvi) sa prodajom i predajom; samo
  /// smjene u kojima je bilo više konobara.
  Future<Map<String, List<ShiftWorker>>> shiftWorkers(List<String> shiftIds);

  /// Statistika konobara iz narudžbi, za radne dane od [from] do [to].
  Future<WorkerStats> workerStats(String workerId, DateTime from, DateTime to);

  /// Sabira [qty] sa početnim stanjem artikla koji još nema zaključenu smjenu i sa
  /// početnim stanjem smjene u toku, ako je artikal u njoj.
  Future<void> addOpeningStock(String itemId, int qty);

  /// Trenutna zaliha artikala koji se broje na komad.
  Future<List<StockLevel>> currentStock();

  /// Koliko je čega ostalo nakon zadnje zaključene smjene. Artikal koji još nije
  /// bio ni u jednoj zaključenoj smjeni ima početno stanje.
  Future<PreviousStock> previousStock();

  /// Zaključuje smjenu umjesto konobara. [counts] je stanje po artiklu koje gazda unosi;
  /// za ostale artikle važi ono što je telefon već poslao. Uz [handover] se upisuje
  /// i kuhinja i predaja novca.
  Future<void> adminCloseShift(
    String shiftId,
    Map<String, int> counts, {
    Handover? handover,
  });

  /// Ispravlja kuhinju i predaju zaključene smjene; promjena se zapisuje.
  Future<void> setHandover(String shiftId, Handover handover, {String? note});

  /// Zbirovi zaključenih smjena od [from] do [to], uključivo, najstarije prve.
  Future<List<ShiftSummary>> shiftSummaries(DateTime from, DateTime to);

  /// Veza lokala sa Telegramom za obavještenja.
  Future<TelegramStatus> telegramStatus();

  /// Link koji gazda otvori u Telegramu da poveže razgovor sa lokalom.
  Future<String> telegramLink();

  /// Gasi obavještenja za sve povezane razgovore lokala.
  Future<void> telegramUnlink();

  /// Ponovo učitava prikaz, npr. na dugme "Osvježi".
  void refresh();
}

/// Napomena uz ispravku kojom gazda dodaje robu na stanje iz Artikala.
const addStockNote = 'Dodano na stanje iz Artikala';

extension AddStock on AdminData {
  /// Dodaje [qty] na stanje artikla; sabira se sa onim što već ima.
  ///
  /// Roba se upisuje kao ulaz u zadnju zaključenu smjenu, a ostatak te smjene raste
  /// za isto toliko. Prodano se zato ne mijenja, a smjena u toku počinje od većeg
  /// stanja i telefon ga preuzme pri sinhronizaciji. Artikal koji još nije bio ni u
  /// jednoj zaključenoj smjeni dobija veće početno stanje, i on i smjena u toku.
  Future<void> addStock(Item item, int qty) async {
    if (qty <= 0) throw SankoException('Količina mora biti veća od nule.');
    final last = (await previousStock()).shift;
    if (last != null) {
      final line = (await obracunForShift(
        last.id,
      )).lines.where((l) => l.itemId == item.id).firstOrNull;
      if (line != null && line.closing != null) {
        await correctShift(last.id, [
          ItemCorrection(
            itemId: item.id,
            received: line.received + qty,
            closing: line.closing! + qty,
          ),
        ], note: addStockNote);
        return;
      }
    }
    // Artikal još nema zaključenu smjenu, npr. dodan je usred smjene u toku.
    await addOpeningStock(item.id, qty);
  }
}

/// Normativ mora imati različite namirnice i količine veće od nule.
void checkRecipe(List<RecipeLine> lines) {
  if (lines.any((l) => l.qty <= 0)) {
    throw SankoException('Količina namirnice mora biti veća od nule.');
  }
  if ({for (final l in lines) l.ingredientId}.length != lines.length) {
    throw SankoException('Ista namirnica je dva puta u normativu.');
  }
}
