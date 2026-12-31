import '../data/demo_data.dart';
import '../data/models.dart';

enum TransferStage { form, sending, tracking }

class TransferItem {
  TransferItem(this.product, this.quantity);

  final Product product;
  int quantity;
}

/// Stock transfer TR-1186 between the two DexLanka Pro Wholesale warehouses.
class Transfer {
  Transfer({
    this.from = Site.houston,
    this.to = Site.dallas,
    List<TransferItem>? items,
    this.isDraftedByAi = false,
  }) : items = items ?? [TransferItem(productById('esp'), 400), TransferItem(productById('col'), 120)];

  static const caseSize = 12;

  /// The demo delivery arrives two bags short of House Espresso.
  static const shortEspressoBags = 2;
  static const lastStep = 5;

  Site from, to;
  final List<TransferItem> items;
  final bool isDraftedByAi;
  TransferStage stage = TransferStage.form;

  /// 0 requested, 1 approved, 2 dispatched, 3 in transit, 4 received, 5 reconciled.
  int step = 0;

  int get units => items.fold(0, (sum, item) => sum + item.quantity);
  double get value => items.fold(0, (sum, item) => sum + item.quantity * item.product.cost);
  double get weightKg => items.fold(0, (sum, item) => sum + item.quantity * item.product.weightKg);
  bool get hasEspresso => items.any((item) => item.product.id == 'esp');
  bool get isActive => stage == TransferStage.tracking && step < lastStep;
  bool get isClosed => step >= lastStep;
  bool get hasVariance => step >= 4 && hasEspresso;

  int receivedQuantity(TransferItem item) =>
      item.product.id == 'esp' ? item.quantity - shortEspressoBags : item.quantity;

  TransferItem? itemFor(String productId) {
    for (final item in items) {
      if (item.product.id == productId) return item;
    }
    return null;
  }

  int get _espressoOrdered => itemFor('esp')?.quantity ?? 0;

  double get varianceValue => shortEspressoBags * productById('esp').cost;

  String get espressoReceipt => '${_espressoOrdered - shortEspressoBags} of $_espressoOrdered House Espresso';

  List<({String title, String detail})> get steps => [
        (title: 'Requested', detail: 'Daniel Reyes · just now'),
        (title: 'Approved', detail: 'Auto-approved · owner policy, logged'),
        (title: 'Dispatched', detail: '${from.label} · picked and loaded'),
        (title: 'In transit', detail: 'DexLanka Pro fleet · truck 3 · ETA Nov 18'),
        (title: 'Received', detail: '${to.label} · ${hasEspresso ? espressoReceipt : 'all lines matched'}'),
        (
          title: 'Reconciled',
          detail: hasEspresso ? '2 bags short → transit shrinkage \$${varianceValue.toStringAsFixed(2)}' : 'No variance'
        ),
      ];

  String get nextActionLabel => switch (step) {
        1 => 'Mark dispatched',
        2 => 'Mark in transit',
        3 => 'Mark received',
        _ => 'Reconcile variance',
      };
}

Product productById(String id) => products.firstWhere((product) => product.id == id);
