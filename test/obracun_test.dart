import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/domain/obracun.dart';

void main() {
  ObracunLine kafa({required int closing}) => ObracunLine.forShift(
    itemId: 'kafa',
    name: 'KAFA',
    kind: ItemKind.counter,
    price: 200,
    opening: 1000,
    received: 0,
    closing: closing,
    portion: 20,
  );

  test('kafa se naplaćuje po porciji, a ne po gramu', () {
    final l = kafa(closing: 0);
    expect(l.consumed, 50);
    expect(l.amount, 50 * 200);
  });

  test('višak manji od jedne porcije je i dalje anomalija', () {
    final l = kafa(closing: 1010);
    expect(l.consumed, 0);
    expect(l.hasAnomaly, isTrue);
    expect(kafa(closing: 1000).hasAnomaly, isFalse);
  });

  test('zarada po artiklu i ukupna zarada iz za predati', () {
    // Pivo: 10 prodano po 3,00, nabavna 1,20 → zarada 18,00.
    final pivo = ObracunLine.forShift(
      itemId: 'pivo',
      name: 'PIVO',
      kind: ItemKind.stock,
      price: 300,
      opening: 20,
      received: 0,
      closing: 10,
      cost: 120,
    );
    // Kafa: 50 porcija po 2,00, 1 kg po 20,00 → nabavna 20,00, zarada 80,00.
    final kafa = ObracunLine.forShift(
      itemId: 'kafa',
      name: 'KAFA',
      kind: ItemKind.counter,
      price: 200,
      opening: 1000,
      received: 0,
      closing: 0,
      portion: 20,
      cost: 2000,
    );
    // Sok bez nabavne cijene: zarada po artiklu nije poznata.
    final sok = ObracunLine.forShift(
      itemId: 'sok',
      name: 'SOK',
      kind: ItemKind.stock,
      price: 250,
      opening: 4,
      received: 0,
      closing: 2,
    );
    expect(pivo.profit, 1800);
    expect(kafa.profit, 8000);
    expect(sok.profit, isNull);

    final o = Obracun(lines: [pivo, kafa, sok], expenses: 500, kitchen: 1500);
    // Za predati: 30,00 + 100,00 + 5,00 šank, + 15,00 kuhinja − 5,00 rashod.
    expect(o.total, 14500);
    expect(o.purchase, 1200 + 2000);
    expect(o.totalProfit, 14500 - 3200);
  });
}
