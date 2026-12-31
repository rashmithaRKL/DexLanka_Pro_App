# DexLanka Pro mobile roadmap

Compared with the DexLanka ERP web app and its API on 31 December 2026. "Ready" means the server already has the
endpoints. Update this file when a feature ships.

## Built

Sign-in with MFA and biometric unlock, home, receipts with detail, stock lots, barcode lookup, purchase orders (approve
and receive), transfers, stock counts, offline entry, Ask DexLanka, customer and supplier balances, cake and pickup
orders, expiring stock, waste, financial reports and directories.

- **Approvals**: supplier payments, write-offs, journals, stock adjustments, manufacturing orders, leave, timesheets.
- **Needs attention**: the main groups of the web bell. Not included: dunning, costing, tax, period close, shop servers,
  licence and subscription notices, late sales deliveries.
- **Date filters** on till sales, branches, profit and loss, trial balance, balance sheet, balances owed and waste.
- **Detail pages** for sales orders, manufacturing orders, products, customers and suppliers.
- **Till sessions** with cash difference review and recount.
- **My time and leave**: clock in and out, own timesheet, leave requests.
- **Lists**: reorder suggestions, quality inspections, quality problems, maintenance work, machine downtime.

## Missing, in suggested order

| # | Feature | Server |
| --- | --- | --- |
| 1 | Sinhala and Tamil | The web has a catalog for shop screens; the app has no localization yet and its texts need a native check |
| 2 | Draft purchase orders from reorder suggestions | Ready |
| 3 | Record quality inspections, maintenance progress and shop-floor output (lists are read-only today) | Ready |
| 4 | Branch filter on till sales, waste and expiry | Ready |
| 5 | Return or cancel stock adjustments and manufacturing orders from Approvals | No return step on the server; cancelling is final and stays on the web |
| 6 | Push notifications | **Needs backend work**: the ERP has email, SMS and WhatsApp but no device registration |

## Before a store release

- Release signing for Android and iOS. The APK is a debug build.
- Camera scanning and biometrics on a physical phone.
- A signed-in check on the hosted server by the owner.
- Crash reporting and a privacy statement for camera and biometric use.
