import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sanko/ui/waiter/number_pad.dart';

void main() {
  testWidgets('na računaru se brojevi kucaju i tastaturom', (tester) async {
    final typed = <String>[];
    var corner = 0;
    var enter = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NumberPad(
            onDigit: typed.add,
            onBackspace: () => typed.add('<'),
            cornerLabel: '+/−',
            onCorner: () => corner++,
            onEnter: () => enter++,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad2);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);

    expect(typed, ['4', '2', '<']);
    expect(corner, 1);
    expect(enter, 1);
  });

  testWidgets('količina se potvrđuje Enterom', (tester) async {
    QtyResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showQtyPad(
              context,
              mode: 'Ulaz',
              itemName: 'KOLA',
              color: Colors.green,
            ),
            child: const Text('otvori'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvori'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result?.value, 24);
  });
}
