import 'package:atlas_erp/theme/atlas_theme.dart';
import 'package:atlas_erp/widgets/basics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the quantity stepper reports taps', (tester) async {
    var quantity = 12;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAtlasTheme(AtlasColors.light),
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
