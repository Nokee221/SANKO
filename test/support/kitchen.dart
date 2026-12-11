import 'package:sanko/data/models.dart';
import 'package:sanko/data/repository.dart';

/// Meso u gramima, lepinje na komad i ćevapi (250 g mesa + 1 lepinja) po 12 KM.
Future<Map<String, String>> addKitchen(Repository repo) async {
  await repo.addItem(
    name: 'MESO',
    kind: ItemKind.namirnica,
    price: 0,
    initialQty: 5000,
    cost: 1800,
    unit: ItemUnit.g,
  );
  await repo.addItem(
    name: 'LEPINJA',
    kind: ItemKind.namirnica,
    price: 0,
    initialQty: 40,
    cost: 50,
    unit: ItemUnit.kom,
  );
  await repo.addItem(
    id: 'cevapi',
    name: 'ĆEVAPI 10',
    kind: ItemKind.jelo,
    price: 1200,
  );
  final ids = {for (final i in await repo.items()) i.name: i.id};
  await repo.setRecipe('cevapi', [
    RecipeLine(ingredientId: ids['MESO']!, qty: 250),
    RecipeLine(ingredientId: ids['LEPINJA']!, qty: 1),
  ]);
  return ids;
}
