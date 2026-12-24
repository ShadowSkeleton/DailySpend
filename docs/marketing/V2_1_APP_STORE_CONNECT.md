# DailySpend 2.1 — everything App Store Connect asks for

One sheet, in the order of the pages. Copy what is in the boxes. The thinking
behind the texts is in [V2_1_MARKETING.md](V2_1_MARKETING.md); each click is in
[RELEASE_GUIDE_2.0.md](../RELEASE_GUIDE_2.0.md), with 2.1 (20) for 2.0 (16).

## 1. Upload

- Xcode 27.3, `main` after the last pull request, version **2.1**, build **20**.
- **Any iOS Device (arm64)** → Product → Archive → Distribute App → App Store
  Connect. Not "TestFlight Internal Only": that build could never go public.
- **Missing Compliance?** Answer as for 2.0. The encryption is the same: Apple's
  own CryptoKit, for backups only.
- Release the tested build itself. If testing leads to a change, that becomes
  build 21, and testers get it before the App Store does.

## 2. TestFlight

**What to Test**: the text for 2.1 (20) in [TESTFLIGHT_NOTES.md](../TESTFLIGHT_NOTES.md).

**Beta App Description**

```text
DailySpend is a free app for tracking spending and splitting bills. Version 2.1 is made for iPhone Duo, and reads receipts more closely on every iPhone.

Before you install a beta or go back to the App Store version, make a backup: Settings → Data Management → Create Encrypted Backup. Save it outside the app and keep the passphrase. Never delete DailySpend to change versions; install the new one over it.

The beta replaces the App Store version on this iPhone. Both use the same iCloud data, so a change on one device reaches the others. Send feedback through TestFlight, and hide private details in screenshots.
```

```text
DailySpend 是一款免费的记账与分账 App。2.1 专为 iPhone Duo 打造，每台 iPhone 读小票也更细心。

安装测试版，或换回 App Store 版本之前，请先备份：“设置”→“数据管理”→“创建加密备份”。文件存到 App 之外，密码另外记好。换版本时不要删除 DailySpend，直接覆盖安装。

测试版会替换这台 iPhone 上的正式版。两个版本共用你的 iCloud 数据，一台设备上的改动，其他设备也会看到。欢迎通过 TestFlight 反馈，截图时请遮住个人信息。
```

## 3. App Information

| Field | English (U.S.) | 简体中文 |
|---|---|---|
| Name (30) | `DailySpend - Spend & Split` | unchanged |
| Subtitle (30) | `Scan Receipts & Split Bills` | `拍小票记账，按菜算分账` |
| Privacy Policy URL | `https://jingruifeng.dev/DailySpend/privacy/` | `https://jingruifeng.dev/DailySpend/zh/privacy/` * |

Category, content rights, and age rating stay as they are. 2.1 adds nothing that
changes an answer.

## 4. Version 2.1

| Field | English (U.S.) | 简体中文 |
|---|---|---|
| Support URL | `https://jingruifeng.dev/DailySpend/support/` | `https://jingruifeng.dev/DailySpend/zh/support/` * |
| Marketing URL | `https://jingruifeng.dev/DailySpend/` | `https://jingruifeng.dev/DailySpend/zh/` * |
| Copyright | `2026 Jackson Feng` | the same |

\* The Chinese pages exist once the website pull request is merged. Until then,
use the English address for both.

**Promotional Text** (170)

```text
Made for iPhone Duo. Two pages, each its own, always in step: pick a category here, see your spending there. Not a bigger iPhone. Not a smaller iPad.
```

```text
专为 iPhone Duo 打造。双页各自独立又彼此呼应，这边选分类，那边看支出。不是放大版的 iPhone，也不是缩小的 iPad。
```

**Keywords** (100, unchanged since 2.0)

```text
receipt,scanner,budget,expense,tracker,bill,splitter,tip,calculator,money,finance,shared,group,siri
```

```text
记账,收据,扫描,预算,分账,AA,账本,花费,支出,小费,省钱,理财,消费,账单,家庭
```

**What's New in This Version** (4,000)

```text
Made for iPhone Duo

Open it, and a second page joins in. Pick a category on one side, see your spending on the other. Close it, and what you were typing is still there.
Stand it on the table: the amount faces everyone, and the buttons stay at your hand.
With another app beside it, drop a receipt right in.

Every iPhone pays closer attention now:
- Add-ons stay with their dish, and two of a dish are two.
- Paid in cash? The amount due is recorded, not the bill you handed over.
- Your amount stays just as you typed it, and that is what gets saved.
- Fixed a rare freeze when New Expense opens.

Reading item by item needs Apple Intelligence. Check the amount before you save.
```

```text
专为 iPhone Duo 打造

展开，就多一页。这边选分类，那边看支出。合上手机，正在输入的内容也还在。
立在桌上，金额朝着大家，按钮在你手边。
旁边开着别的 App，收据直接拖进来。

每台 iPhone 都更细心了：
- 加料跟着菜走，点两份就是两份。
- 现金付款，记的是应付金额，不是递出去的那张钞票。
- 原样保留你填的金额，输入多少就记多少。
- 修复了打开“记一笔”时偶尔卡住的问题。

逐项识别需要 Apple 智能。保存前，再看一眼金额。
```

**Description** (4,000). Only the second paragraph is new. Anything else that is
on the page now stays.

```text
DailySpend is the simplest way to track spending and split bills with friends. Scan a receipt, or just type "Lunch with Alex 25", and DailySpend fills in the rest. Everything is worked out on your iPhone: no account, no ads.

On iPhone Duo, opening it adds a second page: pick a category on one side and see your spending on the other, or stand it on the table and split the bill together.

SNAP A RECEIPT
Tap scan and the amount, store, date, and category are filled in. You check it, then save.

SPLIT IT FAIRLY
Scan a restaurant bill into Split Bill. Use Quick Split for the total and tip, or By Item to tap who shared each dish. Tax and tip are divided to the cent.

SAY IT, DON'T TYPE IT
Quick Add understands everyday sentences. Siri, Shortcuts, Control Center, and the Action button log an expense or open the scanner in one step.

SEE YOUR MONTH
Insights opens with a quick look: how this month compares with the same days last month, and which category moved most. Charts and details are a tap away.

STAYS YOURS
Budgets, widgets, App Lock with Face ID, encrypted backups, and optional iCloud sync across your devices. DailySpend doesn't collect your data.

Item-by-item scanning and some summaries use Apple Intelligence on supported devices with iOS 26 or later. Every device can scan totals and use all other features.
```

```text
DailySpend 是记账和朋友 AA 分账最顺手的方式。小票拍一下，或者输入一句“和 Alex 吃午饭 25”，其余的它自己会填。所有计算全在你的 iPhone 上本地完成：不用建账号，也没有广告。

在 iPhone Duo 上，展开就多一页：这边选分类，那边看支出；立在桌上，一起把账分清。

小票拍一下，账目自己填
轻点扫描，金额、商家、日期和分类自动就位。看一眼，确认保存。

按菜算账，谁也不吃亏
在“分账”里扫一下餐厅小票。“快速分账”帮你填好总额和小费；“按项分账”点选每道菜由谁分摊，连税带小费精确到分。

会说话，就会记账
一句话记账听得懂日常说法。配合 Siri、快捷指令、控制中心和操作按钮，一步就能记账或打开扫描。

这个月花多少，一眼有数
“统计”页顶部就是速览：对比上月同期是省了还是飘了，哪个分类变化最大，一目了然。图表和明细，轻点即现。

你的账本，只归你管
预算管理、桌面小组件、面容 ID 应用锁、加密备份，还有可选的 iCloud 多设备同步。DailySpend 从不收集你的数据。

按项扫描和部分智能总结功能由 Apple 智能驱动，需在运行 iOS 26 或更高版本的受支持设备上使用。所有设备均可扫描总额及使用其他全部功能。
```

**Screenshots**, for each language

| Slot | Files in `AppStoreScreenshots/` | To do |
|---|---|---|
| iPhone Duo, inner display, 2853 × 2007 | `2.1/iPhone-Duo/en` or `zh`, `01` to `04` | add |
| iPhone | `2.0/iPhone-6.3/en` or `zh` | stay |
| iPad 13-inch | `2.0/iPad-13/en` or `zh` | stay |

## 5. App Review

- **Sign-in required:** off. Contact: your own.
- **App Privacy:** Data Not Collected, no tracking. Unchanged: 2.1 sends nothing
  anywhere, and iCloud data is in the person's own private database.
- **Notes:**

```text
DailySpend has no account, no ads, and no purchases.

New in 2.1, on iPhone Duo:
- Open the phone: Home, Split Bill, Insights, and Settings show two pages. Tap a category on the left page of Home, and the right page lists its expenses.
- Stand the phone half open on a table and open Split Bill: the amounts are on the upper half, the buttons on the lower one. The button with the iPhone symbol switches to the usual view.
- With another app beside DailySpend, drag a picture or PDF of a receipt onto Home, New Expense, or Split Bill. It is read like a picked photo, and nothing is saved until the person taps Save.
All other iPhones and iPad keep the layout they had.

Receipts are read on the device. The camera is used only when the person scans one, and pictures are not kept. Reading each item needs Apple Intelligence; other devices read the total. iCloud sync is optional and uses the person's private database.

To see it with data: tap + on Home and save a few expenses. In Split Bill, choose By Item and add two items.
```

## 6. Release

- **Manually release this version**, with **Phased Release for Automatic
  Updates**. It takes seven days and can be paused if something turns up.
- Release after the website pull request is merged: its privacy policy matches
  2.1, the one online today doesn't quite.
- After release: install it from the App Store over the beta on your own iPhone
  first, and compare the number of expenses and the month's total. Then tell the
  testers. Leave the beta available until they have moved.
