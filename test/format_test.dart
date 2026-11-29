import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/data/models.dart';
import 'package:sanko/ui/format.dart';

void main() {
  test('litri se čitaju kao mililitri', () {
    expect(parseLiters('0,03'), 30);
    expect(parseLiters('0.5'), 500);
    expect(parseLiters('0,7'), 700);
    expect(parseLiters('1'), 1000);
    expect(parseLiters(' 12,5 '), 12500);
    expect(parseLiters('0,0005'), isNull, reason: 'najviše tri decimale');
    expect(parseLiters('abc'), isNull);
    expect(parseLiters(''), isNull);
  });

  test('mililitri se ispisuju u litrima bez suvišnih nula', () {
    expect(litersText(30), '0,03');
    expect(litersText(700), '0,7');
    expect(litersText(1000), '1');
    expect(litersText(12500), '12,5');
    expect(litersText(1250000), '1.250');
    expect(litersText(-300), '-0,3');
    expect(fmtQty(8400, ItemUnit.ml), '8,4 l');
    expect(fmtQty(145000, ItemUnit.g), '145.000 g');
    expect(fmtPortion(30, ItemUnit.ml), '0,03 l');
    expect(fmtPortion(20, ItemUnit.g), '20 g');
  });
}
