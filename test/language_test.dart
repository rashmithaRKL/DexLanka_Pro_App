import 'package:dexlanka_pro/erp/core/language.dart';
import 'package:dexlanka_pro/erp/core/phrases.dart';
import 'package:dexlanka_pro/erp/features/session/connected_app.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connected_app_test.dart' show TestApi;

void main() {
  tearDown(() => language = 'en');

  test('wording is translated around values and records are left alone', () {
    expect(tr('Approve'), 'Approve');
    language = 'si';
    expect(tr('Approve'), phrases['Approve']!.$1);
    expect(tr('Page 3'), 'පිටුව 3');
    expect(tr('IN_PROGRESS'), phrases['IN PROGRESS']!.$1);
    expect(tr('MWO-1  ·  Approve'), 'MWO-1  ·  ${phrases["Approve"]!.$1}');
    language = 'ta';
    expect(
      tr('7 pcs available, reorder at 10'),
      'உள்ளது 7 pcs, மறு ஆர்டர் அளவு 10',
    );
    for (final record in ['Ready to eat', 'Bread is running again from now.']) {
      expect(tr(record), record);
    }
  });

  test('every translation keeps its values', () {
    final slot = RegExp(r'\{\d\}');
    Set<String?> slots(String text) => {
      for (final match in slot.allMatches(text)) match[0],
    };
    for (final MapEntry(:key, value: (si, ta)) in phrases.entries) {
      expect(slots(si), slots(key), reason: key);
      expect(slots(ta), slots(key), reason: key);
      expect(si.trim().isNotEmpty && ta.trim().isNotEmpty, isTrue);
    }
  });

  testWidgets('the language can be chosen before signing in', (tester) async {
    await tester.pumpWidget(ConnectedApp(createClient: TestApi.new));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('தமிழ்'));
    await tester.tap(find.text('தமிழ்'));
    await tester.pumpAndSettle();
    expect(find.text(phrases['Password']!.$2), findsWidgets);
    // The way back stays readable.
    expect(find.text('English'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
