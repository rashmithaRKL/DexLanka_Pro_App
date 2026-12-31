# DexLanka Pro mobile roadmap

Compared with the DexLanka ERP web app and its API on 31 December 2026. "Ready" means the server already has the
endpoints. Update this file when a feature ships.

## Built

Sign-in with MFA and biometric unlock, home, receipts with detail, stock lots, barcode lookup, purchase orders (approve
and receive), transfers, stock counts, offline entry, Ask DexLanka, customer and supplier balances, cake and pickup
orders, expiring stock, waste, financial reports and directories.

- **Approvals**: supplier payments, write-offs, journals, stock adjustments, manufacturing orders, leave, timesheets.
- **Needs attention**: the groups of the web bell, with counts. The web also lists each record behind a group.
- **Date filters** on till sales, branches, profit and loss, trial balance, balance sheet, balances owed and waste.
- **Detail pages** for sales orders, manufacturing orders, products, customers and suppliers.
- **Till sessions** with cash difference review and recount.
- **My time and leave**: clock in and out, own timesheet, leave requests.
- **Purchase orders**: draft from a reorder suggestion, then submit for approval.
- **Quality**: inspection results with the readings of the inspection plan. Quality problems are read-only.
- **Maintenance**: request a repair, approve, start, checklist, hours, complete, cancel; report and close downtime.
- **Shop floor**: work center queues; start, pause, resume, setup done, report and finish an operation.
- **Branch filter** on till sales, waste and expiring stock.
- **Sinhala and Tamil**, chosen on the sign-in screen or in Account. `lib/erp/core/phrases.dart` holds the wording. Some
  longer messages, and texts the ERP itself sends, are still in English.

## Missing

| Feature | What it needs |
| --- | --- |
| Native check of the Sinhala and Tamil wording | A speaker of each language. The ERP marks its own dictionaries the same way |
| Return or cancel stock adjustments and manufacturing orders from Approvals | No return step on the server; cancelling is final and stays on the web |
| Maintenance scheduling, assignees and spare parts | Ready on the server; done on the web today |
| Push notifications | **Backend work**: the ERP has email, SMS and WhatsApp but no device registration. Also a Firebase project and an Apple push key from the owner |

## Before a store release

- The Android upload key (README, "Release signing") and an Apple developer team for iOS.
- Camera scanning and biometrics on a physical phone.
- A signed-in check on the hosted server by the owner.
- Crash reporting and a privacy statement for camera and biometric use.
