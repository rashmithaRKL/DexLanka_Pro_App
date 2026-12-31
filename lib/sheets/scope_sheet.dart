import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../data/models.dart';
import '../navigation/reveal.dart';
import '../state/app_state.dart';
import '../theme/app_icons.dart';
import '../theme/atlas_theme.dart';
import '../widgets/basics.dart';

/// Pick the company, then optionally a branch, that the dashboard shows.
void showScopeSheet(BuildContext context) => showAtlasSheet<void>(context, builder: (_) => const _ScopeSheet());

class _ScopeSheet extends StatelessWidget {
  const _ScopeSheet();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final selected = app.company;
    void selectBranch(Branch? branch) {
      Navigator.of(context).pop();
      app.selectBranch(branch);
    }

    return SheetBody(
      children: [
        const Txt('Switch company', size: 18, weight: semi),
        const SizedBox(height: 6),
        DividedColumn(children: [for (final company in companies) _CompanyRow(company)]),
        const SizedBox(height: 12),
        if (selected.isGroup)
          Txt(
            'All companies is a consolidated, read-only view. Pick a company to filter by branch or to create documents.',
            size: 12,
            height: 1.45,
            color: context.colors.text2,
          )
        else if (selected.branches.length > 1) ...[
          const Txt('Branch', size: 13, weight: semi),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoicePill(
                  label: 'All branches', height: 38, isSelected: app.branch == null, onTap: () => selectBranch(null)),
              for (final branch in selected.branches)
                ChoicePill(
                  label: branch.name,
                  height: 38,
                  isSelected: app.branch == branch,
                  onTap: () => selectBranch(branch),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CompanyRow extends StatelessWidget {
  const _CompanyRow(this.company);

  final Company company;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app;
    final isSelected = app.company == company;
    return Tap(
      selected: isSelected,
      onTap: () {
        Navigator.of(context).pop();
        app.selectCompany(company);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            IconTile(company.icon, radius: 10, background: c.subtle, color: c.accentInk),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt(company.isGroup ? company.label : company.name, weight: semi),
                  Txt(company.isGroup ? 'Consolidated · read-only' : company.subtitle, size: 12, color: c.text2),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusBadge(company.currency, tone: company.currency == 'MXN' ? Tone.warn : Tone.neutral, size: 11),
            SizedBox(
              width: 30,
              child: isSelected
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: Icon(AppIcons.check, size: 22, color: c.accentInk),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
