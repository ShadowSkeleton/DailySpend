<div align="center">

<img src="docs/images/readme/icon.png" alt="DailySpend app icon" width="120">

# DailySpend

**An expense tracker and bill splitter for iPhone, iPhone Duo, and iPad.**<br>
Free and private. Receipts are read on your device.

<a href="https://apps.apple.com/us/app/dailyspend-spend-split/id6756170183"><picture><source media="(prefers-color-scheme: dark)" srcset="https://tools.applemediaservices.com/api/badges/download-on-the-app-store/white/en-us?size=250x83"><img src="https://tools.applemediaservices.com/api/badges/download-on-the-app-store/black/en-us?size=250x83" alt="Download on the App Store" width="162" height="54"></picture></a>

[![Version on the App Store](https://img.shields.io/itunes/v/6756170183?style=for-the-badge&label=App%20Store&logo=appstore&logoColor=white&color=00B8A5&labelColor=1F2A30)](https://apps.apple.com/us/app/dailyspend-spend-split/id6756170183)
[![Tests on main](https://img.shields.io/github/actions/workflow/status/ShadowSkeleton/DailySpend/ci.yml?style=for-the-badge&branch=main&label=Tests&logo=githubactions&logoColor=white&labelColor=1F2A30)](https://github.com/ShadowSkeleton/DailySpend/actions/workflows/ci.yml)
[![iOS and iPadOS 17 or later](https://img.shields.io/badge/iOS%20%C2%B7%20iPadOS-17%2B-00B8A5?style=for-the-badge&logo=apple&logoColor=white&labelColor=1F2A30)](#build-and-run)
<br>
[![Built with SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-F05138?style=for-the-badge&logo=swift&logoColor=white&labelColor=1F2A30)](#build-and-run)
[![Third-party code: none](https://img.shields.io/badge/Third--party%20code-none-00B8A5?style=for-the-badge&labelColor=1F2A30)](#private-by-design)
[![Ads and tracking: none](https://img.shields.io/badge/Ads%20%C2%B7%20tracking-none-00B8A5?style=for-the-badge&labelColor=1F2A30)](#private-by-design)

[What it does](#what-it-does) · [New in 2.1](#new-in-21) · [How it reads a receipt](#how-it-reads-a-receipt) · [Privacy](#private-by-design) · [Build](#build-and-run) · [Tests](#tests) · [Website](https://jingruifeng.dev/DailySpend/)

<br>

<img src="docs/images/readme/hero.png" alt="Snap it. Say it. Split it. See it. DailySpend on an open iPhone Duo, between a scanned receipt and a split bill on two iPhones" width="100%">

</div>

## What it does

<table>
  <tr>
    <td align="center" valign="top" width="33%"><img src="docs/images/readme/phone-01-scan-receipt.png" alt="Scanning a receipt fills in a new expense" width="210"><br><b>Snap a receipt</b><br><sub>Store, date, items, tax, tip, and total fill themselves in. You check, then save.</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/readme/phone-02-split-by-item.png" alt="Splitting a receipt by item" width="210"><br><b>Split by item</b><br><sub>Tap who shared each dish. Tax and tip are divided to the cent.</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/readme/phone-03-quick-add.png" alt="Quick Add fills an expense from a sentence" width="210"><br><b>Say it in plain words</b><br><sub>"Lunch with Alex 25" or "昨天打车 23 块" becomes a ready-to-save expense.</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/images/readme/phone-04-insights.png" alt="Insights compares this month with last month" width="210"><br><b>See your month</b><br><sub>This month against the same days last month, in one sentence.</sub></td>
    <td align="center" valign="top"><img src="docs/images/readme/phone-05-budget.png" alt="Budgets and category limits" width="210"><br><b>Budgets you can see</b><br><sub>Monthly and category limits with gentle reminders.</sub></td>
    <td align="center" valign="top"><img src="docs/images/readme/phone-08-split-shares.png" alt="Each person's share of a split bill" width="210"><br><b>Everyone's share, to the cent</b><br><sub>Each person's total with tax and tip, ready to send as a receipt.</sub></td>
  </tr>
</table>

And around the app:

- **Siri, Shortcuts, and Controls.** Log an expense, scan a receipt, or ask what you've spent. Controls work in Control Center, on the Lock Screen, and with the Action button.
- **Widgets.** Quick Add opens a new expense. Two dashboard sizes show your spending and budget.
- **Repeating expenses.** Daily, weekly, monthly, or yearly.
- **Your data, in your hands.** Encrypted backups, and CSV for a spreadsheet.
- **English and 简体中文**, throughout.

DailySpend works out who owes what. It never moves money or connects to a bank.

## New in 2.1

**Made for iPhone Duo.** Two pages, each its own, always in step: pick a category here, see your spending there. Not a bigger iPhone. Not a smaller iPad.

<table>
  <tr>
    <td align="center" valign="top" width="50%"><img src="docs/images/readme/duo-01-two-pages.jpg" alt="DailySpend on an open iPhone Duo: categories on the left page, the expenses of the chosen one on the right" width="400"></td>
    <td align="center" valign="top" width="50%"><img src="docs/images/readme/duo-02-on-the-table.jpg" alt="Split Bill on an iPhone Duo standing on a table: each person's amount on the upper half, the controls on the lower" width="400"></td>
  </tr>
  <tr>
    <td align="center" valign="top"><img src="docs/images/readme/duo-03-insights.jpg" alt="Insights on an open iPhone Duo: the trend on the left page, the breakdown on the right" width="400"></td>
    <td align="center" valign="top"><img src="docs/images/readme/duo-04-closed.jpg" alt="New Expense on the closed iPhone Duo, with the amount still there" width="400"></td>
  </tr>
</table>

**On every iPhone and iPad:**

- **Receipts read with more care.** Add-ons stay with their dish, two of a dish are two, and a receipt paid in cash records the amount due.
- **You see it being read.** The items are found, the total is outlined, and every line is ticked off.
- **Save Image.** Keep a split receipt in Photos. iOS lets DailySpend add it, not see your library.
- **Repeating expenses you can move.** Changing the date changes what comes next. What is already there stays.
- **Backups you can rely on.** Every new backup is checked before the app says it is saved.

Coming from 2.0 or 1.0, install it over the app you have; your expenses, limits, and backups stay as they are. Every change is in the [changelog](CHANGELOG.md). The badge at the top shows the version that is on the App Store now.

## How it reads a receipt

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/how-it-reads-dark.svg">
  <img src="docs/images/readme/how-it-reads-light.svg" alt="Your receipt, from the camera or a photo, becomes text. With Apple Intelligence, the on-device model finds the items, tax, tip, and total, which are checked against the print. On every other device, the total is read from the text. You review it, then save." width="100%">
</picture>

<br>

<table>
  <tr>
    <td align="center" valign="top" width="50%"><img src="docs/images/readme/duo-05-finding-items.png" alt="Reading a sample receipt on an open iPhone Duo: a magnifying glass goes along the dishes" width="400"><br><sub>Finding the items</sub></td>
    <td align="center" valign="top" width="50%"><img src="docs/images/readme/duo-06-the-total.png" alt="The same receipt with its total outlined" width="400"><br><sub>Spotting the total</sub></td>
  </tr>
</table>

Every scan fills in a form, and nothing is saved until you save it. Items need Apple Intelligence (iOS 26 or later on a supported device); everywhere else DailySpend reads the total. On an open iPhone Duo you can also drop in a picture or PDF from another app.

## Private by design

| Topic | In DailySpend |
|:---|:---|
| **Account** | None. Open the app and start. |
| **Ads, analytics, tracking** | None. No subscriptions or in-app purchases either. |
| **Third-party code** | None. The app is built only with Apple's frameworks. |
| **Our servers** | We have none. Expenses are on your device and, when iCloud is on for the app, in your own private iCloud. |
| **Scanned receipts** | The picture is never saved or sent anywhere. The store and items stay in the expense's note, if you keep them. |
| **Backups** | Encrypted with a passphrase that is never stored. |
| **App Lock** | Optional, with Face ID or your passcode. |

Read the [privacy policy](https://jingruifeng.dev/DailySpend/privacy/), or get help on the [support page](https://jingruifeng.dev/DailySpend/support/).

> [!NOTE]
> iCloud sync isn't a backup history, because deletions sync too. CSV files can be read by anyone who has them; only backups are encrypted.

## Build and run

```bash
git clone https://github.com/ShadowSkeleton/DailySpend.git
cd DailySpend
open DailySpend.xcodeproj
```

Select the shared **DailySpend** scheme and a simulator, then run. There are no packages to fetch. For a signed device build, set your own development team.

| Part | Details |
|:---|:---|
| **Runs on** | iOS and iPadOS 17 or later. Apple Intelligence features turn on only where the device supports them. |
| **Xcode** | 27.3. CI uses 26.6, which builds the app without the iPhone Duo layouts. |
| **Interface** | SwiftUI, Swift Charts, WidgetKit, App Intents |
| **Data** | SwiftData, CloudKit, CryptoKit, LocalAuthentication |
| **Reading receipts** | Vision, VisionKit, Foundation Models (on the device, iOS 26 or later) |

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

| Check | What it covers |
|:---|:---|
| **Unit tests** | More than 360: exact cents, receipt reading and its checks, backup encryption, migration, widget data |
| **Screen tests** | More than 70: the main screens on iPhone, and on iPhone Duo open, closed, and standing |
| **Every pull request** | Debug and Release on GitHub's Macs, with invented data, signing disabled, and no secrets. A change to text alone doesn't start them. |
| **Before every release** | Updates from older versions, older systems, and a [quality and data safety report](docs/releases/) that also says what failed or wasn't tested |
| **By hand, on a device** | Camera, Face ID, notifications, iCloud sync, and updating a real installation |

In Xcode, press **Command-U** for the Debug suite.

<details>
<summary><b>Run the same tests as CI</b></summary>

```bash
python3 scripts/ci/run_tests.py --configuration Debug --xcode-version 27.3 --ios-major 27 --output-dir /private/tmp/dailyspend-ci
python3 scripts/ci/run_tests.py --configuration Release --xcode-version 27.3 --ios-major 27 --output-dir /private/tmp/dailyspend-ci
```

Give your own Xcode version and an installed iOS version. The script needs Python 3.10 or later, makes a new simulator, and deletes only that one. Add `--device "iPhone Duo"` for the foldable. Release leaves out the UI tests that rely on Debug-only launch arguments, such as demo data and a synthetic receipt in place of the camera; they are listed in the script.

</details>

## Project guide

| Path | Purpose |
|:---|:---|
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

- 2.1: [App Store Connect texts and steps](docs/marketing/V2_1_APP_STORE_CONNECT.md), [quality report](docs/releases/2.1-21-QUALITY.md), and [data safety report](docs/releases/2.1-21-DATA_SAFETY.md)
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

<sub>Made by <b>Jackson Feng</b> · [Website](https://jingruifeng.dev/DailySpend/) · [Privacy](https://jingruifeng.dev/DailySpend/privacy/) · [Support](https://jingruifeng.dev/DailySpend/support/) · jacksonfeng0130@yahoo.com</sub>

<sub>Apple, the Apple logo, App Store, iPhone, iPad, and Siri are trademarks of Apple Inc.</sub>

</div>
