import 'package:dexlanka_pro/theme/app_theme.dart';
import 'package:dexlanka_pro/widgets/basics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the quantity stepper reports taps', (tester) async {
    var quantity = 12;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(DexColors.light),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => QuantityStepper(
              value: quantity,
              onDecrease: () => setState(() => quantity--),
              onIncrease: () => setState(() => quantity++),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Increase'));
    await tester.pump();
    expect(find.text('13'), findsOneWidget);
  });
}
