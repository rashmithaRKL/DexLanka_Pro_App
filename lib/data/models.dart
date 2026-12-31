import 'package:flutter/widgets.dart' show IconData;

import '../theme/app_theme.dart' show Tone;

/// Warehouses that belong to DexLanka Pro Wholesale and can transfer between them.
enum Site {
  dallas('dal', 'Dallas DC'),
  houston('hou', 'Houston DC');

  const Site(this.id, this.label);
  final String id;
  final String label;

  Site get other => this == Site.dallas ? Site.houston : Site.dallas;

  static Site? byId(String id) {
    for (final site in values) {
      if (site.id == id) return site;
    }
    return null;
  }
}

class Company {
  const Company({
    required this.id,
    required this.name,
    required this.label,
    required this.currency,
    required this.icon,
    required this.subtitle,
    required this.revenue,
    required this.revenueChange,
    required this.grossMargin,
    required this.grossMarginChange,
    required this.grossProfitChange,
    required this.inventoryValue,
    required this.inventoryChange,
    required this.receivables,
    required this.receivablesChange,
    required this.overdue,
    required this.payables,
    required this.payablesChange,
    required this.dueSoon,
    required this.netProfit,
    required this.orders,
    required this.orderLabel,
    required this.skuCount,
    required this.health,
    required this.deadSkus,
    required this.deadValue,
    required this.warehouses,
    required this.branches,
    required this.salesMix,
  });

  final String id, name, label, currency, subtitle, orderLabel;
  final IconData icon;
  final double revenue, revenueChange, grossMargin, grossMarginChange, grossProfitChange;
  final double inventoryValue, inventoryChange, receivables, receivablesChange, overdue;
  final double payables, payablesChange, dueSoon, netProfit, deadValue;
  final int orders, skuCount, deadSkus;

  /// SKU counts: healthy, low, out, excess, expiring.
  final List<int> health;
  final List<String> warehouses;
  final List<Branch> branches;
  final List<MixSlice> salesMix;

  bool get isGroup => id == 'all';
}

class Branch {
  const Branch({
    required this.id,
    required this.name,
    required this.revenue,
    required this.change,
    required this.inventoryValue,
    required this.warehouses,
  });

  final String id, name;
  final double revenue, change, inventoryValue;
  final List<String> warehouses;
}

class MixSlice {
  const MixSlice(this.name, this.value, this.change);
  final String name;
  final double value, change;
}

class ReportPeriod {
  const ReportPeriod({
    required this.key,
    required this.label,
    required this.comparison,
    required this.factor,
    required this.revenueChange,
    required this.profitChange,
    required this.current,
    required this.previous,
    required this.pointLabels,
    required this.previousLabel,
    required this.axis,
  });

  final String key, label, comparison, previousLabel;
  final double factor, revenueChange, profitChange;

  /// Group revenue in thousands of USD, one value per chart point.
  final List<double> current, previous;
  final List<String> pointLabels, axis;
}

class StockLevel {
  const StockLevel({required this.onHand, required this.reserved, required this.reorderPoint, required this.max});

  final int onHand, reserved, reorderPoint, max;
  int get available => onHand - reserved;

  StockLevel adjust(int delta) =>
      StockLevel(onHand: onHand + delta, reserved: reserved, reorderPoint: reorderPoint, max: max);
}

enum StockStatus {
  ok('In stock', Tone.ok),
  low('Low', Tone.danger),
  out('Out of stock', Tone.danger),
  excess('Excess', Tone.accent),
  expiring('Expiring', Tone.warn);

  const StockStatus(this.label, this.tone);
  final String label;
  final Tone tone;

  bool get needsStock => this == low || this == out;
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.size,
    required this.sku,
    required this.barcode,
    required this.icon,
    required this.category,
    required this.tracking,
    required this.unit,
    required this.cost,
    required this.wholesalePrice,
    required this.retailPrice,
    required this.dailyDemand,
    required this.weightKg,
    required this.stock,
    required this.hasExpiringBatch,
    required this.otherCompanies,
    required this.weeklySales,
  });

  final String id, name, size, sku, barcode, category, tracking, unit, otherCompanies;
  final IconData icon;
  final double cost, wholesalePrice, retailPrice, dailyDemand, weightKg;
  final Map<Site, StockLevel> stock;
  final bool hasExpiringBatch;
  final List<int> weeklySales;

  bool get isSerialTracked => tracking == 'Serial';
}

class Batch {
  const Batch(this.id, this.origin, this.expiry, this.quantity, this.bin, {this.expiring = false});
  final String id, origin, expiry, bin;
  final int quantity;
  final bool expiring;
}

class StockAlert {
  const StockAlert({
    required this.productId,
    required this.name,
    required this.location,
    required this.companyId,
    required this.branchId,
    required this.available,
    required this.daysLeft,
    required this.coverage,
    this.canTransfer = false,
    this.isLive = false,
  });

  final String? productId;
  final String name, location, companyId, branchId;
  final int available;
  final double daysLeft, coverage;
  final bool canTransfer;

  /// Recalculated from current stock, so it clears after a transfer arrives.
  final bool isLive;

  StockAlert withStock({required int available, required double daysLeft, required double coverage}) => StockAlert(
        productId: productId,
        name: name,
        location: location,
        companyId: companyId,
        branchId: branchId,
        available: available,
        daysLeft: daysLeft,
        coverage: coverage,
        canTransfer: canTransfer,
        isLive: isLive,
      );
}

class WarehouseStats {
  const WarehouseStats({
    required this.id,
    required this.name,
    required this.company,
    required this.icon,
    required this.utilization,
    required this.accuracy,
    required this.openPicks,
    required this.onTime,
  });

  final String id, name, company;
  final IconData icon;
  final int utilization, openPicks;
  final double accuracy, onTime;
}

enum MoneyFlow { incoming, outgoing, transfer }

class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.party,
    required this.what,
    required this.when,
    required this.companyId,
    required this.currency,
    required this.amount,
    required this.quantity,
    required this.icon,
    required this.flow,
    required this.status,
    required this.journal,
    required this.note,
  });

  final String id, party, what, when, companyId, currency, status;
  final double? amount;
  final String? quantity, note;
  final IconData icon;
  final MoneyFlow flow;
  final List<JournalEntry> journal;
}

class JournalEntry {
  const JournalEntry(this.side, this.account, this.amount);
  final String side, account;
  final double amount;
}

class Approval {
  const Approval({
    required this.id,
    required this.kind,
    required this.icon,
    required this.party,
    required this.what,
    required this.amount,
    required this.isNegative,
    required this.requestedBy,
    required this.age,
    required this.reasons,
  });

  final String id, kind, party, what, amount, requestedBy, age;
  final IconData icon;
  final bool isNegative;
  final List<ApprovalReason> reasons;
}

class ApprovalReason {
  const ApprovalReason(this.icon, this.text, this.tone);
  final IconData icon;
  final String text;
  final Tone tone;
}

enum AiTopic { stock, margin, branches, deletion }

enum AiAction { draftTransfer, draftPriceUpdate, openInsights }

class AiAnswer {
  const AiAnswer({
    required this.topic,
    required this.question,
    required this.steps,
    required this.answer,
    required this.rows,
    required this.sources,
    required this.confidence,
    required this.proposal,
    required this.action,
    required this.isBlocked,
  });

  final AiTopic topic;
  final String question, answer, confidence;
  final List<String> steps, sources;
  final List<AiRow> rows;
  final String? proposal;
  final AiAction? action;
  final bool isBlocked;
}

class AiRow {
  const AiRow(this.label, this.detail, this.value);
  final String label, detail, value;

  bool get isNegative => value.contains('−') || value.contains('Out');
}

class DexNotification {
  const DexNotification({
    required this.priority,
    required this.tone,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.productId,
    this.topic,
  });

  final String priority, title, subtitle;
  final Tone tone;
  final IconData icon;
  final String? productId;
  final AiTopic? topic;
}

class PurchaseOrderLine {
  const PurchaseOrderLine({
    required this.productId,
    required this.name,
    required this.sku,
    required this.expected,
    required this.step,
    required this.pack,
    required this.cost,
    required this.bin,
  });

  final String productId, name, sku, pack, bin;
  final int expected, step;
  final double cost;
}

class WarehouseDetail {
  const WarehouseDetail({
    required this.name,
    required this.company,
    required this.address,
    required this.value,
    required this.skuCount,
    required this.accuracy,
    required this.utilization,
    required this.bins,
    required this.inbound,
    required this.inboundNote,
    required this.outbound,
    required this.outboundNote,
    required this.picks,
    required this.packs,
    required this.transfers,
    required this.zones,
    required this.docks,
    required this.team,
  });

  final String name, company, address, bins, inbound, inboundNote, outbound, outboundNote;
  final double value, accuracy;
  final int skuCount, utilization, picks, packs, transfers;
  final List<Zone> zones;
  final List<DockSlot> docks;
  final List<TeamMember> team;
}

class Zone {
  const Zone(this.code, this.name, this.fill);
  final String code, name;
  final int fill;
}

class DockSlot {
  const DockSlot({
    required this.time,
    required this.title,
    required this.detail,
    required this.status,
    required this.tone,
    this.isReceivable = false,
  });

  final String time, title, detail, status;
  final Tone tone;
  final bool isReceivable;
}

class TeamMember {
  const TeamMember(this.name, this.task, this.progress);
  final String name, task;
  final int progress;

  String get initials => name.split(' ').map((part) => part[0]).join();
}
