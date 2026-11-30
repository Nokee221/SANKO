import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';

void main() {
  test('vrijednost robe na zalihi po nabavnoj i prodajnoj cijeni', () {
    const kola = StockRow(
      itemId: 'k',
      name: 'KOLA',
      kind: ItemKind.stock,
      qty: 24,
      price: 350,
      cost: 120,
    );
    expect(kola.costValue, 24 * 120);
    expect(kola.saleValue, 24 * 350);
    expect(kola.profit, 24 * 230);

    // Kafa: 1.010 g po 40 KM/kg, porcija 20 g po 2,50 KM: 50 cijelih porcija.
    const kafa = StockRow(
      itemId: 'c',
      name: 'KAFA',
      kind: ItemKind.counter,
      qty: 1010,
      portion: 20,
      price: 250,
      cost: 4000,
    );
    expect(kafa.costValue, 4040);
    expect(kafa.saleValue, 50 * 250);

    // Bez nabavne cijene nema ni zarade; manjak u minusu ne vrijedi ništa.
    const dus = StockRow(
      itemId: 'd',
      name: 'ĐUS',
      kind: ItemKind.stock,
      qty: -3,
      price: 350,
    );
    expect(dus.costValue, isNull);
    expect(dus.profit, isNull);
    expect(dus.saleValue, 0);
  });
}
