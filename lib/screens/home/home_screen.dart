import 'package:flutter/material.dart';

import '../../data/demo_data.dart';
import '../../data/models.dart';
import '../../navigation/app_navigator.dart';
import '../../navigation/reveal.dart';
import '../../sheets/approval_sheet.dart';
import '../../sheets/ask_atlas_sheet.dart';
import '../../sheets/notifications_sheet.dart';
import '../../sheets/scope_sheet.dart';
import '../../state/app_state.dart';
import '../../theme/app_icons.dart';
import '../../theme/atlas_theme.dart';
import '../../utils/format.dart';
import '../../widgets/basics.dart';
import '../../widgets/charts.dart';
import '../shell.dart';
import '../welcome_screen.dart';
import 'health_sections.dart';
import 'revenue_card.dart';
import 'transactions_section.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const TabScroll(
        storageKey: 'home',
        gap: 22,
        children: [
          _Header(),
          _Greeting(),
          Column(children: [RevenueCard(), SizedBox(height: 14), _KpiGrid()]),
          _QuickActions(),
          _Approvals(),
          _Insights(),
          SalesMixSection(),
          InventoryHealthSection(),
          WarehousePerformanceSection(),
          TransactionsSection(),
        ],
      );
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final branch = app.branch;
    return Row(
      children: [
        Expanded(
          child: Tap(
            label: 'Switch company, now ${app.company.label}',
            onTap: () => showScopeSheet(context),
            child: Row(
              children: [
                const Hero(tag: 'atlas-logo', child: AtlasLogo()),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Txt(app.company.isGroup ? app.company.name : app.company.label,
                                size: 17, weight: semi, tracking: -0.02, maxLines: 1),
                          ),
                          Icon(AppIcons.expandMore, size: 22, color: c.text2),
                        ],
                      ),
                      Txt(
                        branch == null
                            ? app.company.subtitle
                            : '${branch.name} · ${app.company.label} · ${app.company.currency}',
                        size: 12,
                        color: c.text2,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Tap(
          label: 'Notifications',
          onTap: () => showNotificationsSheet(context),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle, boxShadow: c.cardShadow),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(AppIcons.notifications, size: 22, color: c.text),
                Positioned(
                  top: 8,
                  right: 9,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: c.danger,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.surface, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tap(
          label: 'Profile',
          onTap: () => context.nav.goToTab(AppTab.more),
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.accentTint, shape: BoxShape.circle),
            child: Txt('DR', weight: semi, color: c.accentInk),
          ),
        ),
      ],
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final company = app.company;
    final branchLabel = app.branch?.name ??
        (company.isGroup
            ? 'All locations'
            : company.branches.length > 1
                ? 'All branches'
                : company.branches.first.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Txt('Good morning, Daniel', size: 26, height: 1.2, weight: semi, tracking: -0.03),
        const SizedBox(height: 3),
        Txt('Monday, Nov 16 · data as of 6:45 AM', size: 13, color: c.text2),
        const SizedBox(height: 12),
        AtlasCard(
          radius: 12,
          child: Row(
            children: [
              Expanded(child: _ScopeField(label: 'Company', value: company.label, icon: AppIcons.domain)),
              Container(width: 1, height: 32, color: c.line),
              Expanded(child: _ScopeField(label: 'Branch', value: branchLabel, icon: AppIcons.locationOn)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScopeField extends StatelessWidget {
  const _ScopeField({required this.label, required this.value, required this.icon});

  final String label, value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tap(
      onTap: () => showScopeSheet(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.accentInk),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt.eyebrow(label, size: 10, weight: semi, color: c.text2),
                  Txt(value, size: 13, weight: semi, maxLines: 1),
                ],
              ),
            ),
            Icon(AppIcons.unfoldMore, size: 18, color: c.text3),
          ],
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final nav = context.nav;
    final company = app.company;
    final currency = company.currency;
    String money(double value) => formatCompactMoney(value, currency: currency);
    void later(String page) =>
        app.showToast('$page opens in the web ERP · next pass', icon: AppIcons.openInNew, tone: Tone.accent);

    final cards = [
      _KpiCard(
        label: 'Gross profit',
        value: money(app.grossProfit),
        change: app.grossProfitChange,
        changeTone: app.grossProfitChange >= 0 ? Tone.ok : Tone.danger,
        comparison: app.period.comparison,
        trend: grossProfitTrend,
        stroke: c.ok,
        caption:
            '${company.grossMargin.toStringAsFixed(1)}% margin · ${formatNumber(company.grossMarginChange, decimals: 1)} pts',
        captionTone: Tone.warn,
        onTap: () => showAskAtlas(context, topic: AiTopic.margin),
      ),
      _KpiCard(
        label: 'Inventory value',
        value: money(app.inventoryValue),
        change: company.inventoryChange,
        comparison: 'vs Oct 15',
        trend: inventoryTrend,
        stroke: c.accent,
        caption: '${formatNumber(company.skuCount)} SKUs · as of today',
        onTap: () => nav.goToTab(AppTab.inventory),
      ),
      _KpiCard(
        label: 'Receivables',
        value: money(company.receivables),
        change: company.receivablesChange,
        comparison: 'vs Oct 15',
        trend: receivablesTrend,
        stroke: c.accent,
        caption: company.overdue > 0 ? '${money(company.overdue)} overdue 30+ days' : 'Nothing overdue',
        captionTone: company.overdue > 0 ? Tone.danger : Tone.ok,
        onTap: () => later('Receivables aging'),
      ),
      _KpiCard(
        label: 'Payables',
        value: money(company.payables),
        change: company.payablesChange,
        comparison: 'vs Oct 15',
        trend: payablesTrend,
        stroke: c.accent,
        caption: '${money(company.dueSoon)} due in 7 days',
        onTap: () => later('Payables schedule'),
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(children: [Expanded(child: cards[i]), const SizedBox(width: 10), Expanded(child: cards[i + 1])]),
        ],
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.change,
    required this.comparison,
    required this.trend,
    required this.stroke,
    required this.caption,
    required this.onTap,
    this.changeTone = Tone.neutral,
    this.captionTone = Tone.neutral,
  });

  final String label, value, comparison, caption;
  final double change;
  final List<double> trend;
  final Color stroke;
  final Tone changeTone, captionTone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tap(
      onTap: onTap,
      child: AtlasCard(
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Txt(label, size: 12, weight: medium, color: c.text2, maxLines: 1)),
                Icon(AppIcons.chevronRight, size: 16, color: c.text3),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Txt(value, size: 22, weight: semi, tracking: -0.025),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Txt(formatPercentChange(change), size: 12, weight: semi, color: c.inkOf(changeTone)),
                const SizedBox(width: 6),
                Expanded(child: Txt(comparison, size: 12, color: c.text2, maxLines: 1)),
              ],
            ),
            const SizedBox(height: 7),
            Sparkline(values: trend, color: stroke),
            const SizedBox(height: 7),
            Txt(caption, size: 11.5, weight: medium, color: c.inkOf(captionTone), maxLines: 1),
          ],
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final nav = context.nav;
    final pending = app.pendingApprovals.length;
    void soon(String what) =>
        app.showToast('$what are next in the build queue', icon: AppIcons.construction, tone: Tone.accent);

    final actions = <Widget>[
      _QuickAction('Scan', AppIcons.qrCodeScanner, onTap: (rect) => nav.openScanner(origin: rect)),
      _QuickAction('Receive', AppIcons.moveToInbox, onTap: (_) => nav.openReceiving()),
      _QuickAction('Transfer', AppIcons.swapHoriz, onTap: (_) => nav.openTransfer()),
      _QuickAction('Approvals', AppIcons.approval,
          badge: pending, onTap: (rect) => openNextApproval(context, origin: rect)),
      _QuickAction('Purchase order', AppIcons.addShoppingCart, isLive: false, onTap: (_) => soon('Purchase orders')),
      _QuickAction('Sales order', AppIcons.requestQuote, isLive: false, onTap: (_) => soon('Sales orders')),
      _QuickAction('Warehouses', AppIcons.warehouse, onTap: (_) => nav.openWarehouse(Site.dallas)),
      _QuickAction('Reports', AppIcons.barChart, onTap: (_) => nav.goToTab(AppTab.insights)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Quick actions'),
        const SizedBox(height: 12),
        for (var i = 0; i < actions.length; i += 4) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final action in actions.sublist(i, i + 4)) Expanded(child: action)],
          ),
        ],
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(this.label, this.icon, {required this.onTap, this.badge = 0, this.isLive = true});

  final String label;
  final IconData icon;
  final int badge;

  /// Actions that are not built yet use a quieter color.
  final bool isLive;
  final void Function(Rect? origin) onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tileKey = GlobalObjectKey('quick-action-$label');
    return Tap(
      onTap: () => onTap(globalRectOf(tileKey.currentContext!)),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                key: tileKey,
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: c.cardShadow,
                ),
                child: Icon(icon, size: 24, color: isLive ? c.accentInk : c.text2),
              ),
              if (badge > 0)
                Positioned(
                  top: -5,
                  right: -5,
                  child: Container(
                    height: 21,
                    constraints: const BoxConstraints(minWidth: 21),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.danger,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: c.bg, width: 2),
                    ),
                    child: Txt('$badge', size: 10.5, weight: bold, color: Colors.white, height: 1),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Txt(label, size: 11.5, weight: medium, height: 1.2, align: TextAlign.center),
        ],
      ),
    );
  }
}

class _Approvals extends StatelessWidget {
  const _Approvals();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pending = context.app.pendingApprovals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Pending approvals',
          badge: pending.isEmpty
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: c.warnTint, borderRadius: BorderRadius.circular(99)),
                  child: Txt('${pending.length}', size: 12, weight: bold, color: c.warnInk),
                ),
          trailing: Txt('Policy-routed to you', size: 12, color: c.text2),
        ),
        const SizedBox(height: 10),
        if (pending.isEmpty)
          const MessageCard(
            leading: IconTile(AppIcons.taskAlt, size: 52, iconSize: 26, radius: 26, tone: Tone.ok),
            title: 'You’re all caught up',
            body: 'New requests appear here and in notifications. Every decision is in the audit log.',
          )
        else ...[
          _ApprovalCard(pending.first),
          if (pending.length > 1) ...[
            const SizedBox(height: 10),
            AtlasCard(
              radius: 16,
              child: DividedColumn(
                children: [for (final approval in pending.skip(1).take(2)) _ApprovalRow(approval)],
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard(this.approval);

  final Approval approval;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    void open({required bool approve}) =>
        showApprovalSheet(context, approval, startWithReject: !approve, origin: globalRectOf(context));
    return AtlasCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(approval.icon, size: 40, iconSize: 21, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt('${approval.kind} · ${approval.id}',
                        size: 10.5, mono: true, weight: medium, color: c.text2, maxLines: 1),
                    const SizedBox(height: 2),
                    Txt(approval.party, size: 15, weight: semi),
                    const SizedBox(height: 2),
                    Txt(approval.what, size: 12.5, height: 1.4, color: c.text2),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Txt(approval.amount, size: 16, weight: semi, color: approval.isNegative ? c.dangerInk : c.text),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final reason in approval.reasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child:
                        IconLine(reason.icon, reason.text, size: 12.5, color: c.text, iconColor: c.inkOf(reason.tone)),
                  ),
                Txt('Requested by ${approval.requestedBy} · ${approval.age}', size: 11.5, color: c.text2),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AtlasButton('Reject', height: 46, kind: ButtonKind.outline, onTap: () => open(approve: false)),
              ),
              const SizedBox(width: 8),
              Expanded(child: AtlasButton('Approve', height: 46, onTap: () => open(approve: true))),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApprovalRow extends StatelessWidget {
  const _ApprovalRow(this.approval);

  final Approval approval;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tap(
      onTap: () => showApprovalSheet(context, approval, origin: globalRectOf(context)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(approval.icon, size: 20, color: c.text2),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt('${approval.kind} · ${approval.party}', size: 13.5, weight: semi, maxLines: 1),
                  Txt(approval.what, size: 12, color: c.text2, maxLines: 1),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Txt(approval.amount, size: 13.5, weight: semi, color: approval.isNegative ? c.dangerInk : c.text),
            Icon(AppIcons.chevronRight, size: 18, color: c.text3),
          ],
        ),
      ),
    );
  }
}

class _Insights extends StatelessWidget {
  const _Insights();

  static const _items = [
    (
      AiTopic.margin,
      AppIcons.percent,
      'Margin squeeze',
      'Gross margin fell 1.4 pts to 37.6%',
      'Green coffee landed cost is up 11% since October; wholesale price lists haven’t moved.',
      'Explain the drop',
    ),
    (
      AiTopic.stock,
      AppIcons.inventory2,
      'Stockout risk',
      '4 products run out within 14 days',
      'House Espresso at Dallas DC goes first — Houston DC has 1,136 bags available.',
      'See forecast',
    ),
    (
      AiTopic.branches,
      AppIcons.storefront,
      'Branch trend',
      'Uptown store is down 14.2% this month',
      'Weekday transactions fell 19%; basket size is unchanged.',
      'Compare branches',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Atlas insights',
          leading: Icon(AppIcons.autoAwesome, size: 20, fill: 1, color: c.ai),
          trailing: LinkText('Ask Atlas', color: c.aiInk, onTap: () => showAskAtlas(context)),
        ),
        const SizedBox(height: 6),
        AtlasCard(
          child: DividedColumn(
            children: [
              for (final (topic, icon, kind, title, body, action) in _items)
                Tap(
                  onTap: () => showAskAtlas(context, topic: topic),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconTile(icon, tone: Tone.ai),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Txt.eyebrow(kind, size: 10, color: c.aiInk),
                              const SizedBox(height: 3),
                              Txt(title, weight: semi, height: 1.3),
                              const SizedBox(height: 3),
                              Txt(body, size: 12.5, height: 1.4, color: c.text2),
                              const SizedBox(height: 6),
                              Txt('$action →', size: 12.5, weight: semi, color: c.aiInk),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Container(
                color: c.bg,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: const IconLine(AppIcons.verifiedUser, 'Read-only analysis · figures link to posted records',
                    size: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
