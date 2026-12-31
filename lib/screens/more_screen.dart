import 'package:flutter/material.dart';

import '../data/models.dart';
import '../navigation/app_navigator.dart';
import '../sheets/approval_sheet.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/basics.dart';
import 'shell.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final nav = context.nav;
    final pending = app.pendingApprovals.length;
    return TabScroll(
      storageKey: 'more',
      gap: 16,
      children: [
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.hero, shape: BoxShape.circle),
              child: const Txt('DR', size: 17, weight: semi, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Txt('Daniel Reyes', size: 18, weight: semi),
                  Txt('Owner · DexLanka Pro Holdings · ${context.isIos ? 'Face ID' : 'Fingerprint'} on',
                      size: 12.5, color: c.text2),
                ],
              ),
            ),
          ],
        ),
        DexCard(
          radius: 16,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Txt('Appearance', size: 13, weight: semi),
              const SizedBox(height: 10),
              SlidingTabs(
                labels: const ['Light', 'Dark'],
                icons: const [AppIcons.lightMode, AppIcons.darkMode],
                index: c.isDark ? 1 : 0,
                onChanged: (i) => app.setThemeMode(i == 1 ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
          ),
        ),
        _Group('Operate', [
          _Item('Products', '1,284 SKUs', AppIcons.inventory2, () => nav.goToTab(AppTab.inventory)),
          _Item('Warehouses', '7 locations', AppIcons.warehouse, () => nav.openWarehouse(Site.dallas)),
          const _Item('Suppliers', '86 active', AppIcons.localShipping),
          const _Item('Customers', '412 accounts', AppIcons.groups),
          const _Item('Purchasing', '146 open POs', AppIcons.shoppingCart),
          const _Item('Sales', '1,932 orders this month', AppIcons.pointOfSale),
          const _Item('Manufacturing', 'DexLanka Pro Manufactura only', AppIcons.factory),
        ]),
        _Group('Finance & people', [
          const _Item('Finance', 'Ledgers · statements · banking', AppIcons.accountBalance),
          const _Item('Employees', '138 people', AppIcons.badge),
          _Item('Approvals', pending > 0 ? '$pending waiting on you' : 'All caught up', AppIcons.approval,
              () => openNextApproval(context)),
          _Item('Reports', '24 saved', AppIcons.barChart, () => nav.goToTab(AppTab.insights)),
          const _Item('Integrations', 'Shopify · Stripe · FedEx', AppIcons.hub),
          _Item('Replay welcome', 'Onboarding + sign-in', AppIcons.autoAwesome, nav.replayWelcome),
        ]),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.items);

  final String title;
  final List<_Item> items;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Txt.eyebrow(title, color: context.colors.text2),
          ),
          const SizedBox(height: 8),
          DexCard(radius: 16, child: DividedColumn(children: items)),
        ],
      );
}

class _Item extends StatelessWidget {
  const _Item(this.title, this.detail, this.icon, [this.onTap]);

  final String title, detail;
  final IconData icon;

  /// Null for modules that are not built yet.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tap(
      onTap: onTap ??
          () => context.readApp
              .showToast('$title is in the next build pass', icon: AppIcons.construction, tone: Tone.accent),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: c.accentInk),
            const SizedBox(width: 12),
            Txt(title, weight: semi),
            const SizedBox(width: 12),
            Expanded(child: Txt(detail, size: 12, color: c.text2, maxLines: 1, align: TextAlign.right)),
            const SizedBox(width: 4),
            Icon(AppIcons.chevronRight, size: 18, color: c.text3),
          ],
        ),
      ),
    );
  }
}
