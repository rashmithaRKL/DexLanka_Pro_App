import 'package:dexlanka_pro/data/demo_data.dart';
import 'package:dexlanka_pro/data/models.dart';
import 'package:dexlanka_pro/sheets/ask_sheet.dart';
import 'package:dexlanka_pro/state/app_state.dart';
import 'package:dexlanka_pro/state/receiving.dart';
import 'package:dexlanka_pro/state/transfer.dart';
import 'package:dexlanka_pro/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final espresso = productById('esp');

  test('formats money and changes', () {
    expect(formatMoney(2841560), r'$2,841,560');
    expect(formatMoney(-57.6, cents: true), '−\$57.60');
    expect(formatCompactMoney(2841560), r'$2.84M');
    expect(formatCompactMoney(21866000, currency: 'MXN'), 'MXN 21.87M');
    expect(formatPercentChange(-14.2), '−14.2%');
    expect(formatSigned(1240), '+1,240');
  });

  test('branch scope changes the dashboard figures', () {
    final app = AppState();
    final retail = companies.firstWhere((company) => company.id == 'retail');
    app.selectCompany(retail);
    expect(app.revenue, 897200);
    app.selectBranch(retail.branches.last);
    expect(app.revenue, 187200);
    expect(app.revenueChange.toStringAsFixed(1), '-14.2');
    expect(app.visibleAlerts.length, 1);
    app.dispose();
  });

  test('a transfer moves stock at dispatch and receipt', () {
    final app = AppState()
      ..startTransfer(Transfer())
      ..transfer!.stage = TransferStage.tracking
      ..transfer!.step = 1;
    expect(app.statusOf(espresso, Site.dallas), StockStatus.low);

    app.advanceTransfer();
    expect(app.stockOf(espresso, Site.houston).onHand, 780);
    expect(app.incomingFor(espresso, Site.dallas), 400);

    app
      ..advanceTransfer()
      ..advanceTransfer();
    expect(app.stockOf(espresso, Site.dallas).onHand, 710);
    expect(app.statusOf(espresso, Site.dallas), StockStatus.ok);
    expect(app.incomingFor(espresso, Site.dallas), 0);
    app.dispose();
  });

  test('a transfer cannot exceed the stock at the source', () {
    final app = AppState()
      ..startTransfer(Transfer(items: [TransferItem(espresso, 5000)]));
    expect(app.canSubmitTransfer, false);
    app.updateTransfer((transfer) => transfer.items.single.quantity = 1136);
    expect(app.canSubmitTransfer, true);
    app.dispose();
  });

  test(
    'a receipt needs every line, and offline receipts do not change stock',
    () {
      final app = AppState()..openReceiving();
      final kettle = productById('ktl');
      app.postReceipt();
      expect(app.receiving!.stage, ReceivingStage.verify);

      app.updateReceiving((receiving) {
        receiving.isOffline = true;
        for (final line in receiving.lines) {
          line.isVerified = true;
        }
      });
      app.postReceipt();
      expect(app.receiving!.sync, SyncStatus.local);
      expect(app.stockOf(kettle, Site.dallas).onHand, 58);
      app.dispose();
    },
  );

  test('Ask DexLanka checks for delete requests first', () {
    expect(
      topicForQuestion('Delete last month’s stock adjustments'),
      AiTopic.deletion,
    );
    expect(topicForQuestion('What will run out?'), AiTopic.stock);
    expect(topicForQuestion('hello'), null);
  });
}
