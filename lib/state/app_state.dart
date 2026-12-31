import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'receiving.dart';
import 'transfer.dart';

enum AppTab { home, inventory, operations, insights, more }

enum InventoryFilter { all, low, expiring, excess, serial }

typedef ToastMessage = ({String text, IconData icon, Tone tone});

/// Everything the app knows. In memory only: a restart brings back the demo data.
class AppState extends ChangeNotifier {
  // Shell ------------------------------------------------------------------

  AppTab tab = AppTab.home;
  ThemeMode themeMode = ThemeMode.system;
  ToastMessage? toast;
  Timer? _toastTimer;
  bool _isDisposed = false;

  void selectTab(AppTab value) {
    tab = value;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    notifyListeners();
  }

  void showToast(String text, {IconData icon = AppIcons.checkCircle, Tone tone = Tone.ok}) {
    toast = (text: text, icon: icon, tone: tone);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2800), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void hideToast() {
    _toastTimer?.cancel();
    toast = null;
    notifyListeners();
  }

  // Dashboard scope --------------------------------------------------------

  Company company = companies.first;
  Branch? branch;
  ReportPeriod period = periods[1];
  bool isLoading = false;
  Timer? _loadTimer;

  void selectCompany(Company value) {
    company = value;
    branch = null;
    _reload();
  }

  void selectBranch(Branch? value) {
    branch = value;
    _reload();
  }

  void selectPeriod(ReportPeriod value) {
    period = value;
    notifyListeners();
  }

  void _reload() {
    isLoading = true;
    _loadTimer?.cancel();
    _loadTimer = Timer(const Duration(milliseconds: 700), () {
      isLoading = false;
      notifyListeners();
    });
    notifyListeners();
  }

  double get _baseRevenue => branch?.revenue ?? company.revenue;
  double get _branchShare => branch == null ? 1 : branch!.revenue / company.revenue;

  double get revenue => _baseRevenue * period.factor;
  double get revenueChange =>
      (branch?.change ?? company.revenueChange) + (period.revenueChange - companies.first.revenueChange);
  double get previousRevenue => revenue / (1 + revenueChange / 100);
  double get grossProfit => revenue * company.grossMargin / 100;
  double get grossProfitChange => company.grossProfitChange + (period.profitChange - companies.first.grossProfitChange);
  double get inventoryValue => branch?.inventoryValue ?? company.inventoryValue;
  double get netProfit => company.netProfit * _branchShare * period.factor;
  int get orderCount => (company.orders * _branchShare * period.factor).round();

  /// Chart points scaled from the group series to the selected scope.
  List<double> get chartCurrent => _scaled(period.current);
  List<double> get chartPrevious => _scaled(period.previous);

  List<double> _scaled(List<double> series) {
    final scale = _baseRevenue / companies.first.revenue * 1000;
    return [for (final value in series) value * scale];
  }

  List<LedgerTransaction> get recentTransactions =>
      transactions.where((t) => company.isGroup || t.companyId == company.id).take(5).toList();

  List<StockAlert> get visibleAlerts {
    final espresso = productById('esp');
    final level = stockOf(espresso, Site.dallas);
    return [
      for (final alert in stockAlerts)
        if ((company.isGroup || alert.companyId == company.id) && (branch == null || alert.branchId == branch!.id))
          if (!alert.isLive)
            alert
          else if (level.available < level.reorderPoint)
            alert.withStock(
              available: level.available,
              daysLeft: math.max(0, level.available / espresso.dailyDemand),
              coverage: (level.available / level.reorderPoint * 60).clamp(0, 100).toDouble(),
            ),
    ];
  }

  // Approvals --------------------------------------------------------------

  final List<Approval> pendingApprovals = [...approvals];

  void resolveApproval(Approval approval) {
    pendingApprovals.remove(approval);
    notifyListeners();
  }

  // Inventory --------------------------------------------------------------

  Site site = Site.dallas;
  InventoryFilter filter = InventoryFilter.all;
  String query = '';
  final Map<Site, Map<String, int>> _adjustments = {for (final site in Site.values) site: {}};

  void selectSite(Site value) {
    site = value;
    notifyListeners();
  }

  void setFilter(InventoryFilter value) {
    filter = value;
    notifyListeners();
  }

  void setQuery(String value) {
    query = value;
    notifyListeners();
  }

  void clearInventoryFilters() {
    query = '';
    filter = InventoryFilter.all;
    notifyListeners();
  }

  StockLevel stockOf(Product product, Site site) => product.stock[site]!.adjust(_adjustments[site]![product.id] ?? 0);

  void _adjust(Site site, String productId, int delta) =>
      _adjustments[site]!.update(productId, (value) => value + delta, ifAbsent: () => delta);

  StockStatus statusOf(Product product, Site site) {
    final level = stockOf(product, site);
    if (level.available <= 0) return StockStatus.out;
    if (level.available < level.reorderPoint) return StockStatus.low;
    if (product.hasExpiringBatch && site == Site.dallas) return StockStatus.expiring;
    if (level.onHand > level.max) return StockStatus.excess;
    return StockStatus.ok;
  }

  bool matchesFilter(Product product, InventoryFilter filter) {
    final status = statusOf(product, site);
    return switch (filter) {
      InventoryFilter.all => true,
      InventoryFilter.low => status.needsStock,
      InventoryFilter.expiring => status == StockStatus.expiring,
      InventoryFilter.excess => status == StockStatus.excess,
      InventoryFilter.serial => product.isSerialTracked,
    };
  }

  List<Product> get visibleProducts {
    String normalize(String text) => text.toLowerCase().replaceAll(RegExp(r'\s'), '');
    final term = normalize(query);
    return [
      for (final product in products)
        if (matchesFilter(product, filter))
          if (term.isEmpty ||
              normalize('${product.name}${product.size}${product.sku}${product.barcode}').contains(term))
            product,
    ];
  }

  /// Units on a dispatched transfer that has not been received yet.
  int incomingFor(Product product, Site site) {
    final active = transfer;
    if (active == null || active.stage != TransferStage.tracking || active.to != site) return 0;
    if (active.step < 2 || active.step >= 4) return 0;
    return active.itemFor(product.id)?.quantity ?? 0;
  }

  List<({String title, String detail, int quantity})> movementsOf(Product product, Site site) {
    final movements = <({String title, String detail, int quantity})>[];
    final active = transfer;
    final item = active?.itemFor(product.id);
    if (active != null && item != null && active.stage == TransferStage.tracking) {
      if (site == active.to && active.step >= 4) {
        movements.add((
          title: 'Transfer in · TR-1186',
          detail: 'From ${active.from.label} · just now',
          quantity: active.receivedQuantity(item),
        ));
      }
      if (site == active.from && active.step >= 2) {
        movements.add((
          title: 'Transfer out · TR-1186',
          detail: 'To ${active.to.label} · just now',
          quantity: -item.quantity,
        ));
      }
    }
    if (site == Site.dallas && receiving?.sync == SyncStatus.synced) {
      for (final line in receiving!.lines) {
        if (line.order.productId == product.id) {
          movements.add((
            title: 'Received · GRN-77131',
            detail: 'PO-24118 Kettleworks Ltd. · just now',
            quantity: line.quantity,
          ));
        }
      }
    }
    if (product.id == 'esp') {
      movements.addAll(const [
        (title: 'Picked · SO-58210', detail: 'Blue Door Cafés · today 8:12 AM', quantity: -48),
        (title: 'Picked · SO-58197', detail: 'Cuppa Collective · Nov 14', quantity: -120),
        (title: 'Received · GRN-77104', detail: 'Intercompany from DexLanka Pro Manufactura · Nov 10', quantity: 192),
        (title: 'Adjusted · ADJ-3381', detail: 'Damaged · approved by Ana P. · Nov 9', quantity: -12),
        (title: 'Transfer in · TR-1179', detail: 'From Houston DC · Nov 6', quantity: 240),
      ]);
    } else {
      int units(double days, int least) => math.max(least, (product.dailyDemand * days).round());
      movements.addAll([
        (title: 'Picked · SO-58210', detail: 'Blue Door Cafés · today 8:12 AM', quantity: -units(0.7, 1)),
        (title: 'Received · GRN-77104', detail: 'Nov 10', quantity: units(6, 2)),
        (title: 'Picked · SO-58190', detail: 'Nov 8', quantity: -units(1.5, 1)),
      ]);
    }
    return movements;
  }

  // Receiving --------------------------------------------------------------

  Receiving? receiving;

  /// Continues an unfinished receipt, otherwise starts a new one.
  void openReceiving() {
    if (receiving == null || receiving!.isFinished) receiving = Receiving();
    notifyListeners();
  }

  void updateReceiving(void Function(Receiving receiving) change) {
    final current = receiving;
    if (current == null) return;
    change(current);
    notifyListeners();
  }

  void postReceipt() {
    final current = receiving!;
    if (!current.allVerified) {
      return showToast('Verify every line before posting', icon: AppIcons.error, tone: Tone.danger);
    }
    if (current.isOffline) {
      current
        ..stage = ReceivingStage.done
        ..sync = SyncStatus.local;
      return showToast('Saved on this device · posts when you’re back online',
          icon: AppIcons.smartphone, tone: Tone.warn);
    }
    current.stage = ReceivingStage.posting;
    notifyListeners();
    _after(1100, () {
      current.stage = ReceivingStage.done;
      _confirmReceipt(current);
      showToast('GRN-77131 posted · stock and ledger updated');
    });
  }

  void syncReceipt() {
    final current = receiving!;
    if (current.sync != SyncStatus.local) return;
    current
      ..isOffline = false
      ..sync = SyncStatus.syncing;
    notifyListeners();
    _after(1500, () {
      _confirmReceipt(current);
      showToast('Server confirmed GRN-77131 · no conflicts', icon: AppIcons.cloudDone);
    });
  }

  void _confirmReceipt(Receiving receipt) {
    receipt.sync = SyncStatus.synced;
    for (final line in receipt.lines) {
      _adjust(Site.dallas, line.order.productId, line.quantity);
    }
  }

  // Transfers --------------------------------------------------------------

  Transfer? transfer;

  void startTransfer(Transfer value) {
    transfer = value;
    notifyListeners();
  }

  /// Opens the transfer that is already on its way, otherwise a new form.
  void openTransfer() {
    if (transfer == null || transfer!.isClosed) transfer = Transfer();
    notifyListeners();
  }

  void updateTransfer(void Function(Transfer transfer) change) {
    final current = transfer;
    if (current == null) return;
    change(current);
    notifyListeners();
  }

  String? transferError(TransferItem item) {
    if (item.quantity <= 0) return 'Enter a quantity';
    final from = transfer!.from;
    final available = stockOf(item.product, from).available;
    return item.quantity > available ? 'Only $available available at ${from.label}' : null;
  }

  bool get canSubmitTransfer =>
      transfer!.items.isNotEmpty && transfer!.items.every((item) => transferError(item) == null);

  void submitTransfer() {
    final current = transfer!;
    if (!canSubmitTransfer) {
      return showToast(current.items.isEmpty ? 'Add at least one product first' : 'Fix the highlighted lines first',
          icon: AppIcons.error, tone: Tone.danger);
    }
    current.stage = TransferStage.sending;
    notifyListeners();
    _after(900, () {
      current
        ..stage = TransferStage.tracking
        ..step = 1;
      showToast('TR-1186 requested · auto-approved by policy');
    });
  }

  /// Moves the transfer one step on. Stock leaves at dispatch and lands at receipt.
  void advanceTransfer() {
    final current = transfer!;
    if (current.stage != TransferStage.tracking || current.isClosed) return;
    current.step++;
    if (current.step == 2) {
      for (final item in current.items) {
        _adjust(current.from, item.product.id, -item.quantity);
      }
    } else if (current.step == 4) {
      for (final item in current.items) {
        _adjust(current.to, item.product.id, current.receivedQuantity(item));
      }
    }
    if (current.isClosed) {
      showToast(
        current.hasEspresso ? 'TR-1186 closed · 2-bag variance posted to shrinkage' : 'TR-1186 closed · no variance',
        icon: AppIcons.taskAlt,
      );
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------------

  void _after(int milliseconds, VoidCallback action) {
    Timer(Duration(milliseconds: milliseconds), () {
      if (!_isDisposed) action();
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    _toastTimer?.cancel();
    _loadTimer?.cancel();
    super.dispose();
  }
}

/// Makes [AppState] available with `context.app`. Widgets that read it rebuild on change.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
}

extension AppStateContext on BuildContext {
  AppState get app => dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For callbacks: reads the state without subscribing to it.
  AppState get readApp => getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
