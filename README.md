<div align="center">

<img src="DailySpend/Assets.xcassets/AppIcon.appiconset/logo.png" alt="DailySpend app icon" width="112">

# DailySpend

**Snap it. Say it. Split it. See it.**

An expense tracker and bill splitter for iPhone, iPhone Duo, and iPad that does the typing for you, entirely on your device.

[![Download on the App Store](https://img.shields.io/badge/App_Store-Download-0D96F6?style=for-the-badge&logo=apple&logoColor=white)](https://apps.apple.com/us/app/dailyspend-spend-split/id6756170183)
&nbsp;
[![CI](https://github.com/ShadowSkeleton/DailySpend/actions/workflows/ci.yml/badge.svg)](https://github.com/ShadowSkeleton/DailySpend/actions/workflows/ci.yml)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-F05138?logo=swift&logoColor=white)
![No tracking](https://img.shields.io/badge/privacy-no%20account%20·%20no%20ads%20·%20no%20tracking-2BB5A3)

<img src="docs/images/readme/header.jpg" alt="DailySpend: scan receipts, split by item, log in plain words, see your month" width="100%">

</div>

## New in 2.1: made for iPhone Duo

Two pages, each its own, always in step: pick a category here, see your spending there. Not a bigger iPhone. Not a smaller iPad.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/images/readme/duo-01-two-pages.jpg" alt="DailySpend on an open iPhone Duo: categories on the left page, the expenses of the chosen one on the right" width="400"></td>
    <td align="center" width="50%"><img src="docs/images/readme/duo-02-on-the-table.jpg" alt="Split Bill on an iPhone Duo standing on a table: each person's amount on the upper half, the controls on the lower" width="400"></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/readme/duo-03-insights.jpg" alt="Insights on an open iPhone Duo: the trend on the left page, the breakdown on the right" width="400"></td>
    <td align="center"><img src="docs/images/readme/duo-04-closed.jpg" alt="New Expense on the closed iPhone Duo, with the amount still there" width="400"></td>
  </tr>
</table>

**On every iPhone and iPad**, 2.1 also brings:

- **Receipts read with more care.** Add-ons stay with their dish, two of a dish are two, and a receipt paid in cash records the amount due.
- **Repeating expenses you can move.** Changing the date changes what comes next. What is already there stays.
- **Backups you can rely on.** Every new backup is checked before the app says it is saved.
- **A rare freeze is gone**, and the amount you type is the amount that gets saved.

Coming from 2.0 or 1.0, install it over the app you have; your expenses, limits, and backups stay as they are. Every change is in the [changelog](CHANGELOG.md), and the [App Store](https://apps.apple.com/us/app/dailyspend-spend-split/id6756170183) shows the version that is out now.

## New to DailySpend?

Version 2.0 made DailySpend what it is today, and all of it is still here:

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/images/readme/01-scan-receipt.jpg" alt="Scanning a receipt fills in a new expense" width="230"><br><b>Snap a receipt</b><br><sub>Store, date, items, tax, tip, and total, read on the device. You check, then save.</sub></td>
    <td align="center" width="33%"><img src="docs/images/readme/02-split-by-item.jpg" alt="Splitting a receipt by item" width="230"><br><b>Split by item</b><br><sub>Tap who shared each dish. Tax and tip are divided to the cent.</sub></td>
    <td align="center" width="33%"><img src="docs/images/readme/03-quick-add.jpg" alt="Quick Add fills an expense from a sentence" width="230"><br><b>Say it in plain words</b><br><sub>"Lunch with Alex 25" or "昨天打车 23 块" becomes a ready-to-save expense.</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/readme/04-insights.jpg" alt="Insights compares this month with last month" width="230"><br><b>See your month</b><br><sub>This month against the same days last month, in one sentence.</sub></td>
    <td align="center"><img src="docs/images/readme/05-budget.jpg" alt="Budgets and category limits" width="230"><br><b>Budgets you can see</b><br><sub>Monthly and category limits with gentle reminders.</sub></td>
    <td align="center"><img src="docs/images/readme/08-split-shares.jpg" alt="Each person's share of a split bill" width="230"><br><b>Everyone's share, to the cent</b><br><sub>Each person's total with tax and tip, ready to send as a receipt.</sub></td>
  </tr>
</table>

Plus **Siri, Shortcuts, and Controls**: log an expense, scan a receipt, or ask what you've spent. Controls work in Control Center, on the Lock Screen, and with the Action button.

## Features

**Track spending.** Add, edit, and categorize expenses with dates, notes, and daily, weekly, monthly, or yearly repeats. Charts, category breakdowns, and activity history. Overall and per-category budgets with optional reminders.

**Scan receipts.** Use the camera or a photo. With Apple Intelligence (iOS 26 or later on a supported device), Apple's on-device model organizes the receipt and DailySpend checks every amount against the printed text and totals. Where that isn't available, DailySpend reads the total. On an open iPhone Duo you can also drop in a picture or PDF from another app. Every scan fills a form to **review**; nothing is saved until you do. If something looks off, scanning the whole receipt again usually fixes it.

**Split fairly.** Divide a total evenly, or list items and tap who shared each one. Tax and percentage or fixed tips are included, and rounding cents are allocated so every share adds up to the bill. Export a per-person receipt and record your own share as an expense. DailySpend calculates who owes what; it never moves money or connects to a bank.

**Widgets.** Quick Add opens a new expense. Small and medium dashboard widgets show spending and budget status.

**Privacy.** No sign-up, ads, subscriptions, in-app purchases, analytics, or tracking. Expenses stay on the device, with private iCloud sync if you turn it on. Optional App Lock with Face ID or passcode. Passphrase-encrypted backups (CryptoKit); the passphrase is never stored. Receipt images are never saved or sent anywhere; the store and items you keep in an expense's note stay with that expense.

Read the [privacy policy](https://jingruifeng.dev/DailySpend/privacy/) and the [support page](https://jingruifeng.dev/DailySpend/support/).

> **Good to know:** iCloud sync isn't a backup history, because deletions sync too. CSV exports are readable spreadsheets, not encrypted backups.

## Build and run

| | |
|---|---|
| Deployment target | iOS / iPadOS 17.0 |
| Toolchain | Xcode 27.3. CI uses Xcode 26.6, which builds the app without the iPhone Duo layouts. |
| Frameworks | SwiftUI, SwiftData, CloudKit, Swift Charts, Vision, VisionKit, Foundation Models (on-device, iOS 26+), App Intents, WidgetKit, LocalAuthentication, CryptoKit |

```bash
git clone https://github.com/ShadowSkeleton/DailySpend.git
cd DailySpend
open DailySpend.xcodeproj
```

Select the shared **DailySpend** scheme and a simulator, then run. Apple Intelligence features turn on only where the device supports them; everything else works back to iOS 17. For a signed device build, set your own development team.

<details>
<summary><b>App identity (don't rename)</b></summary>

The public name is DailySpend, but these identifiers stay as they are because they identify the shipped app, its storage, and its shared widget data:

| Purpose | Identifier |
|---|---|
| App bundle | `com.jackson.LoveLedger` |
| Private iCloud container | `iCloud.com.jackson.LoveLedger` |
| App Group | `group.com.jackson.LoveLedger` |
| Widget extension | `com.jackson.LoveLedger.LoveLedgerWidget` |

A fork needs its own registered identifiers and signing; it can't use this app's private CloudKit container. For TestFlight builds against production iCloud, deploy the tested CloudKit schema to Production and verify sync on signed devices.

</details>

## Tests

Every pull request that touches the app runs the full **Debug** and **Release** suites on GitHub's iPhone 17e simulator, with synthetic data, signing disabled, and no secrets. A change to text or website files only leaves the app out: the same two checks then only look at the repository itself. In Xcode, press **Command-U** for the Debug suite.

<details>
<summary><b>Run the same tests as CI</b></summary>

```bash
python3 scripts/ci/run_tests.py --configuration Debug --xcode-version 27.3 --ios-major 27 --output-dir /private/tmp/dailyspend-ci
python3 scripts/ci/run_tests.py --configuration Release --xcode-version 27.3 --ios-major 27 --output-dir /private/tmp/dailyspend-ci
```

Give your own Xcode version and an installed iOS version. The script needs Python 3.10 or later, makes a new simulator, and deletes only that one. Add `--device "iPhone Duo"` for the foldable. Release leaves out the UI tests that rely on Debug-only launch arguments, such as demo data and a synthetic receipt in place of the camera; they are listed in the script.

</details>

Automated checks cover exact-cent splits, receipt reading and its checks, backup encryption and validation, data migration, widget snapshots, and the main screens. Camera, Face ID, notifications, signed iCloud sync, and upgrading a real installation are checked on devices before each release; see [`docs/releases/`](docs/releases/).

## Project guide

| Path | Purpose |
|---|---|
| `DailySpend/Expense.swift`, `Money.swift`, `MoneyStoreMigration.swift` | Expense model, exact-cent arithmetic, migration |
| `DailySpend/HomeViews.swift`, `TransactionViews.swift` | Dashboard and entry/edit flows |
| `DailySpend/ReceiptDraft.swift` | Receipt values and the checks applied to model output |
| `DailySpend/ReceiptIntelligence.swift`, `ReceiptScanFlow.swift` | Text recognition, the on-device model, and the scan UI |
| `DailySpend/SplitBillLogic.swift`, `SplitBillView.swift`, `SplitBillComponents.swift` | Split calculations, receipt export, split controls |
| `DailySpend/SettingsView.swift`, `SecureBackupCodec.swift` | Settings, About, backup and restore |
| `DailySpend/DuoSupport.swift`, `HomePages.swift`, `InsightsPages.swift`, `SplitBillPages.swift`, `SettingsPages.swift` | iPhone Duo: the fold, and the screens on two pages |
| `DailySpend/WidgetSnapshot.swift`, `DailySpendWidget/` | Shared widget data and UI |
| `DailySpendTests/`, `DailySpendUITests/` | Automated tests |
| `docs/` | Support and privacy pages, release reports, and guides |

Contributing: follow the [development workflow](docs/DEVELOPMENT_WORKFLOW.md) and [definition of done](docs/DEFINITION_OF_DONE.md).

<details>
<summary><b>Release and testing docs</b></summary>

- 2.1: [App Store Connect texts and steps](docs/marketing/V2_1_APP_STORE_CONNECT.md), [quality report](docs/releases/2.1-20-QUALITY.md), and [data safety report](docs/releases/2.1-20-DATA_SAFETY.md)
- [2.0 build, TestFlight, and App Store guide](docs/RELEASE_GUIDE_2.0.md); the steps in Xcode are the same for later versions
- [All release reports](docs/releases/) (quality and data safety, per build)
- [TestFlight notes](docs/TESTFLIGHT_NOTES.md) and [tester data workflow](docs/TESTER_DATA_WORKFLOW.md)
- [2.0 manual test plan](docs/V2_MANUAL_TEST_PLAN.md) and [fictional test receipts](docs/test-receipts/README.md)
- [Owner test plan](docs/PRE_UPLOAD_TEST_PLAN.md) and [App Store release checklist](docs/APP_STORE_RELEASE_CHECKLIST.md)
- [2.0 marketing kit](docs/marketing/V2_MARKETING.md) and [storefront kit](docs/marketing/V2_STOREFRONT.md)
- Try a development build beside the App Store app: `scripts/device-test/install-on-device.sh <device-udid>` installs "DailySpend Test" with its own empty data and no iCloud.

</details>

---

<div align="center">
<sub>Made by <b>Jackson Feng</b> · Support: jacksonfeng0130@yahoo.com</sub>
</div>
