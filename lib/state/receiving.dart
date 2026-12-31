import '../data/demo_data.dart';
import '../data/models.dart';

enum ReceivingStage { verify, posting, done, putAway }

enum SyncStatus { none, local, syncing, synced }

class ReceivedLine {
  ReceivedLine(this.order, {this.isVerified = false}) : quantity = order.expected;

  final PurchaseOrderLine order;
  int quantity;
  bool isVerified;
  String? reason;

  int get difference => quantity - order.expected;
  bool get canConfirm => difference == 0 || reason != null;

  List<String> get reasonOptions =>
      difference < 0 ? const ['Short shipped', 'Damaged in transit'] : const ['Over-shipped', 'Wrong item'];
}

/// Receiving session for PO-24118.
class Receiving {
  Receiving() {
    lines = [
      for (final order in purchaseOrderLines) ReceivedLine(order, isVerified: order == purchaseOrderLines.first),
    ];
    openLineId = lines.firstWhere((line) => !line.isVerified).order.productId;
  }

  late final List<ReceivedLine> lines;
  String? openLineId;
  bool isOffline = false;
  ReceivingStage stage = ReceivingStage.verify;
  SyncStatus sync = SyncStatus.none;
  final Set<String> storedLineIds = {};

  int get verifiedCount => lines.where((line) => line.isVerified).length;
  bool get allVerified => verifiedCount == lines.length;

  /// Everything is stored and the server has the receipt.
  bool get isFinished => stage == ReceivingStage.putAway && allStored && sync == SyncStatus.synced;
  bool get allStored => storedLineIds.length == lines.length;
  int get units => lines.fold(0, (sum, line) => sum + line.quantity);
  double get value => lines.fold(0, (sum, line) => sum + line.quantity * line.order.cost);
  List<ReceivedLine> get discrepancies => lines.where((line) => line.difference != 0).toList();
}
