# DexLanka Pro mobile

DexLanka Pro is a Flutter client for the existing DexLanka ERP Java service. The phone and web app use the same workspace accounts and business records. Keep this project separate from the Java checkout. No database, API proxy, or server credentials belong in the mobile build.

## Run

This checkout includes the Android and iOS projects. It was tested with Flutter 3.44.4 and Dart 3.12.2.

```sh
flutter pub get
flutter run
```

The default server is [erp.dexlanka.com](https://erp.dexlanka.com). Sign in with a workspace account. **Confirmed stock movements, receipts, count entries and approvals change the connected ERP.** Password resets and initial two-step verification enrollment must be completed on the web. The app accepts authenticator or recovery codes for enrolled accounts. Platform operators use the web console.

To use a separate environment, supply the server origin without the API path.

```sh
flutter run --dart-define=ERP_ORIGIN=https://your-erp.example
```

The client appends `/api`. It allows HTTPS or HTTP on loopback for local tests. The Android emulator's loopback belongs to the emulator itself. Use an HTTPS test server for device testing.

## Connected workflows

| Area | Behavior |
| --- | --- |
| Sign-in | Spring form login, CSRF bootstrap, session cookie rotation, MFA, expiry and sign-out. Session cookies stay in memory unless you enable biometric unlock. |
| Home | The past seven Colombo business days of net POS sales and receipt counts across accessible workspace registers, operations metrics, low stock from the server snapshot and submitted purchase orders. Pull to refresh. |
| Sell | The till, for administrators, sales staff and cashiers. Tap or scan products, take cash or card, give the change shown and print. |
| Sales | Search receipts by number or customer. Tap a receipt for its items, payments and returns. Cashier access follows the server's receipt restrictions. |
| Approvals | From Home, decide supplier payments, write-offs, leave requests and timesheets. Returning or rejecting needs a reason. You cannot decide your own documents. |
| Stock | Search lots by SKU, item or lot number. Review warehouse, quantity, reserved, available, expiry and quality status. Restricted warehouse users skip company-wide reads. |
| Orders | Search and filter purchase orders. Review supplier, amounts, line items and submitter. Eligible approvers confirm the action before posting. A retry on the same review screen reuses the command key. |
| Account | Choose system, light or dark appearance for this run. Switch among permitted workspaces and companies. The app clears the previous view and reloads the session profile. |

The server controls module access, role permissions, company scope and the independent approval rule. Missing modules are hidden. An unavailable request displays an error and never substitutes sample records.

## Reports and directories

Open **Account → Reports and directories**. The available views follow the ERP plan, role and warehouse scope. All views use the current company. They are read-only except the till cash review. The server sets the default reporting periods; reports with a date button accept your own. Tap a row for its figures, then **Open details** for the full record.

- Review customer and supplier balances by age.
- Follow till sales by day, till sessions, cake and pickup orders, expiring stock and waste.
- Review a shift counted outside the allowed cash difference: accept the count or enter a recount. This closes the shift and posts the difference.
- See reorder suggestions, quality inspections and problems, maintenance work and machine downtime.
- Compare branches by net sales or margin. Review inventory valuation by warehouse.
- Review profit and loss, the balance sheet and trial balance. Expand a statement section for account amounts.
- Browse warehouses and search products, suppliers, customers, employees, sales orders and manufacturing orders.

## Languages

Screens keep English wording. `tr()` and `Words` in `lib/erp/core/language.dart` show the Sinhala or Tamil entry of
`lib/erp/core/phrases.dart`; wording without an entry stays English. Add an entry for each new text.

## Approvals, attention and staff time

- **Needs attention** on Home lists what the ERP snapshot flags, most urgent first. Tap a line to open its list.
- **Approvals** on Home covers supplier payments, write-offs, journals, stock adjustments, manufacturing orders, leave and timesheets. You cannot decide your own documents. Stock adjustments and manufacturing orders can be approved here, but cancelled only on the web.
- **Account → My time and leave** clocks you in and out, submits your timesheet and requests or cancels leave. The ERP records the time. Your account must be linked to an employee.


## Selling when the website is down

1. **Before**: open **Sell** once a day while connected. "Ready for offline" under the till's name means the prices and
   200 receipt numbers are on this device. In the menu, set an **Offline code**.
2. **During**: keep selling. The till says "Offline" and takes cash, and card with the terminal's approval code. If the
   app was closed, choose **Sell offline** on the sign-in page and enter the code. This works for 24 hours after the
   last connection, and only on a shift that was already open.
3. **After**: the app sends the sales by itself once the ERP answers. After **Sell offline**, sign in first. Close the
   shift when nothing is waiting. Sales the ERP flags are for a manager to review on the web.

Do not remove the app, clear its data or change phones while sales are waiting: they exist only on that device.

## Shop and warehouse workflows

- **Scan a product** in Stock using the scanner icon. Use the camera or type the barcode, including leading zeroes. DexLanka Pro asks the item catalog for the SKU, unit and base quantity. Access depends on the ERP product lookup permission.
- **Receive goods** from an approved or partially received purchase order in Orders. Select the receiving warehouse and delivery note, enter base quantities or scan packs, and optionally enter supplier lots and expiry dates. The ERP receives stock into quarantine for inspection.
- **Move a lot** from Stock using Transfer. Choose a destination for a single lot, save the draft, assign any required serials and post. Scan or type one serial per line. Open the warehouse icon in the header for unposted drafts.
- **Transfer between branches** from Stock operations. Choose the branches and one item, create the draft, dispatch it, and open it at receipt. Enter shortages and damage with reasons. Receipt confirms all remaining units arrived in good condition. The ERP accounts for losses.
- **Count stock** in Stock operations. Open a count or start a blind count. Blank entries leave quantities unchanged. Zero is a valid count. Reopen a fully entered count to submit it for review.
- **Ask DexLanka** using the sparkle icon. The existing Ask ERP service returns questions, answers, facts and source references for your role. Follow-ups include up to three earlier exchanges. The mobile assistant does not execute actions. The server controls any external model use.
- **Biometric unlock** is optional in Account. After enrolling a strong biometric on the device, enable it while signed in. A protected session cookie can resume an unexpired session after restarting the app. DexLanka Pro checks the identity with the ERP before displaying records. It never saves passwords or verification codes. Signing out or changing company or workspace clears the saved session.

### Printers

**Account → Printers** lists this phone's printers and whether each one is connected. Tap **Add a printer** to set one up. The printer must be on the same network, by cable or Wi-Fi. Choose it, print a test
and confirm that the paper is right. **Print a copy** on a receipt then prints without asking again. Administrators,
Sales and Cashiers can print copies, as on the web.

### Offline entry and sync

While signed in, use the download icon in a receiving or counting form to prepare a blank copy. Open it under **Stock operations → Saved work** during a connection loss. Manual entry remains available. Camera product lookup requires connectivity. Save offline to keep completed entries in device-protected storage. If you restart the app, sign in online to the original account and company before reopening work.

After reconnecting, open each saved entry, review it, then choose **Sync count** or **Post receipt**. Counts use the ERP queue owner headers and line versions. A version conflict leaves the job on the device for review. The Java server does not accept goods receipts through the queue endpoint, so receipts use the normal authenticated posting route after confirmation. An interrupted send retains the same idempotency key. Retry the saved entry to reuse its original key. Discard only removes local data.

The original design preview remains available through `flutter run --dart-define=DEXLANKA_PREVIEW=true`. It has simulated sign-in and in-memory examples.

## Verify and build

```sh
tool/gates.sh
flutter build apk --debug
flutter build ios --simulator --debug
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. The application ID is `com.dexlanka.pro` on Android and iOS. Configure release signing and distribution assets before publishing. The Android template currently uses a development signing key.

For an integration check, start the existing Java ERP JAR on loopback with a fresh disposable database. Run this from a temporary directory with a compatible JDK.

```sh
java -jar /path/to/ERP/services/erp-api/target/erp-api-0.1.0.jar \
  --spring.profiles.active=demo --server.address=127.0.0.1 --server.port=18742 \
  --app.demo.show-sample-accounts=true --app.demo.sample-accounts=admin,cakerbakers-owner
```

Wait until demo seeding finishes. In the mobile project, run `dart tool/local_smoke.dart 18742`. The script uses the local demo's published sample accounts, checks the available reports and directories on both plans and switches companies where available. Append `--approve-demo-order` once on a fresh database to approve the seeded purchase order, replay the same key and verify the final server status. Use `--approvals-demo` to decide one sample document of each kind and `--staff-demo` to clock in and out and to request and cancel leave. `--review-demo` needs a sample shift already closed with a cash difference. Use `--work-demo` for a draft purchase order, inspections, maintenance, downtime and a shop-floor operation. Use `--stock-demo` to exercise the local assistant, barcode lookup, receipt replay, conflicting counts, warehouse posting and branch dispatch and receipt. These options modify only the disposable demo. For the iOS simulator on the same Mac, `flutter run -d <simulator-id> -t tool/device_smoke.dart` uses port 18742, verifies native secure storage and barcode lookup, and displays the demo overview. `tool/device_walk.dart` opens every screen of the real app on a simulator, saves a picture of each and lists layout errors; its header explains the setup. Run the default entry point again to restore the hosted build. Stop the demo server after testing.

### Release signing

Android reads `android/key.properties`, which Git ignores. Create the key once and keep a copy somewhere safe: without it
the store does not accept updates.

```sh
keytool -genkey -v -keystore android/upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

```properties
storeFile=upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

`flutter build appbundle --release` then makes the store file. Without `key.properties` a release build is signed with
the debug key and only runs on test devices. For iOS, choose the developer team in Xcode under Signing & Capabilities.

## Code

- `lib/main.dart` selects the connected app by default.
- `lib/erp/core` holds the Java HTTP contract, access checks, protected device storage and shared components.
- `lib/erp/features` holds one folder per connected area: session, home, records, sales, approvals, staff, stock, reports and assistant.
- `lib/theme` and `lib/widgets` provide reusable DexLanka Pro styling and components.
- `lib/app.dart`, `lib/screens`, `lib/sheets`, `lib/data` and `lib/state` retain the design preview and its demo rules.
- [`docs/ROADMAP.md`](docs/ROADMAP.md) lists what is built and what is missing. `.claude/` holds the project skills.

Inter and JetBrains Mono (SIL Open Font License) and Material Symbols Rounded (Apache 2.0) are bundled with their licenses in `assets/fonts`.
