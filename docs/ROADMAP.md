# Atlas mobile roadmap

Compared with the DexLanka ERP web app and its API on 31 December 2026. "Ready" means the server already has the
endpoints. Update this file when a feature ships.

## Built

Sign-in with MFA and biometric unlock, home, receipts with detail, stock lots, barcode lookup, purchase orders (approve
and receive), transfers, stock counts, offline entry, Ask Atlas, approvals (supplier payments, write-offs, leave,
timesheets), customer and supplier balances, till sessions, cake and pickup orders, expiring stock, waste, financial
reports and directories.

## Missing, in suggested order

| # | Feature | Server |
| --- | --- | --- |
| 1 | Approvals for stock adjustments, manufacturing orders and manual journals | Ready, contracts to check |
| 2 | Attention list matching the web bell: late orders, recalls, breakdowns, backups | Ready in `/api/state` |
| 3 | Date and branch filters on sales, waste and financial reports | Ready |
| 4 | Detail pages for sales orders, manufacturing orders, customers and products | Ready |
| 5 | Till close review: cash difference and manager recount | Ready |
| 6 | Reorder suggestions to a draft purchase order | Ready |
| 7 | Clock in and out, own timesheet and leave requests for staff | Ready |
| 8 | Sinhala and Tamil | Web has the translations; the app has no localization yet |
| 9 | Push notifications | **Needs backend work**: the ERP has email, SMS and WhatsApp but no device registration |
| 10 | Quality inspections, maintenance and shop-floor screens | Ready |

## Before a store release

- Release signing for Android and iOS. The APK is a debug build.
- Camera scanning and biometrics on a physical phone.
- A signed-in check on the hosted server by the owner.
- Crash reporting and a privacy statement for camera and biometric use.
