# DexLanka Pro mobile roadmap

Compared with the DexLanka ERP web app and its API on 31 December 2026. "Ready" means the server already has the
endpoints. Update this file when a feature ships.

## Built

Sign-in with MFA, a new password in place of a temporary one, and biometric unlock, home, receipts with detail, stock lots, barcode lookup, purchase orders (approve
and receive), transfers, stock counts, offline entry, Ask DexLanka, customer and supplier balances, cake and pickup
orders, expiring stock, waste, financial reports and directories.

- **Approvals**: supplier payments, write-offs, journals, stock adjustments, manufacturing orders, leave, timesheets.
  Waiting stock adjustments and draft manufacturing orders can also be cancelled for good; the ERP has no return step.
- **Needs attention**: the groups of the web bell, with counts. The web also lists each record behind a group.
- **Date filters** on till sales, branches, profit and loss, trial balance, balance sheet, balances owed and waste.
- **Detail pages** for sales orders, manufacturing orders, products, customers and suppliers.
- **Till sessions** with cash difference review and recount.
- **My time and leave**: clock in and out, own timesheet, leave requests.
- **Purchase orders**: draft from a reorder suggestion, then submit for approval.
- **Quality**: inspection results with the readings of the inspection plan. Quality problems are read-only.
- **Maintenance**: request a repair, approve, schedule with a technician, start, checklist with notes, spare parts,
  hours, complete, cancel; report, close and correct downtime; maintenance plans, the work orders they make due, and
  meter readings.
- **Shop floor**: work center queues; start, pause, resume, setup done, report and finish an operation.
- **Branch filter** on till sales, waste and expiring stock.
- **Receipt printing** on network printers without a driver or printer SDK (`lib/erp/core/printing/`). The phone finds
  the printer, works out its command language, draws the receipt (Sinhala and Tamil included) and sends it to port 9100.
  A printer whose address changed is found again by its hardware address. Each print is a COPY that the ERP records.
  **Account → Printers** shows which printers are connected and which one prints receipts.
  `tool/fake_printer.dart` saves jobs as pictures. Not included: USB and Bluetooth printers, AirPrint, and the DPL,
  SBPL, PCL and PostScript languages.
- **Point of sale** (`lib/erp/features/pos/`): product buttons, search and scanning, discounts, sales set aside,
  supervisor approval, cash, card or both, change, receipt printing, opening and closing a shift. When the ERP does not
  answer, the till goes on with the prices and receipt numbers the ERP gave this device (`OFFLINE_TILL.md` in the ERP),
  then sends each sale once. An offline code opens the till when the app starts without the ERP.
  `tool/till_check.dart` checks prices and outages against the demo ERP.
  Only on the web: bank transfer, credit and named customers, returns, cake orders, cash in and out, and recovering a
  shift left open. The ERP gives no offline prices for a till with more than 5,000 priced items.
- **Crash reports** from released builds to the owner's Firebase project `dexlanka-pro` (`lib/erp/core/crash.dart`). They
  hold the kind of failure and the place in the code, never what the server sent. `tool/crash_check.dart` sends a test.
- **Sinhala and Tamil**, chosen on the sign-in screen or in Account. `lib/erp/core/phrases.dart` holds the wording. Texts
  the ERP itself sends (its messages, account names, record notes) stay as the ERP writes them.

## Missing

| Feature | What it needs |
| --- | --- |
| Native check of the Sinhala and Tamil wording | A speaker of each language. The ERP marks its own dictionaries the same way |
| Push notifications | **Backend work**: the ERP has email, SMS and WhatsApp but no device registration. The Firebase project exists; iPhones also need an Apple push key from the owner |

## Before a store release

- The Android upload key (README, "Release signing") and an Apple developer team for iOS.
- A day of real selling on one till, with the internet switched off for a while, before every shop uses it.
- Camera scanning and biometrics on a physical phone.
- Printing on each printer model in use. Only the pretend printer has been tested.
- When the Android target moves to 37: ask for the local network permission, or the printer search finds nothing.
- A signed-in check on the hosted server by the owner.
- The owner's review of `docs/PRIVACY.md`, then a public page for it: both stores ask for a link.
