# DailySpend 2.1 — store text

Small on purpose: 2.1 isn't 3.0. One message only: *iPhone Duo gets its own
DailySpend, not an enlarged iPhone app and not the iPad layout.* The Chinese is
written first, in the owner's tone. Lengths were counted against the App Store's
limits (subtitle 30, promotional text 170, What's New 4,000).

## Promotional text

**中文** (the owner's own, 67 characters)

> 专为 iPhone Duo 打造。双页各自独立又彼此呼应，这边选分类，那边看支出。不是放大版的 iPhone，也不是缩小的 iPad。

**English** (149 characters)

> Made for iPhone Duo. Two pages, each its own, always in step: pick a category here, see your spending there. Not a bigger iPhone. Not a smaller iPad.

## What's New

**中文** (the owner's own, 230 characters)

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

**English** (680 characters)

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

## One sentence for the description

Goes after the opening paragraph.

> 在 iPhone Duo 上，展开就多一页：这边选分类，那边看支出；立在桌上，一起把账分清。

> On iPhone Duo, opening it adds a second page: pick a category on one side and see your spending on the other, or stand it on the table and split the bill together.

## Subtitle

2.0 went out with the old one. Set the new one in App Information with this
version: `拍小票记账，按菜算分账` (11) / `Scan Receipts & Split Bills` (27).

## One post for Xiaohongshu

**给 iPhone Duo 做了一本双页账本**

```text
展开手机，左边是这个月，右边是花掉的每一笔。
点一下“餐饮”，右边就只剩吃饭的钱。

合上，是一台好好记账的小手机。
立在桌上，金额朝着朋友，谁付多少，自己看。

不是把 iPhone 版放大，也不是把 iPad 版缩小。
熟悉的功能一个不少，只是多了一页。

账本还是只归你管：小票在手机上读，图片不保存，也不上传。

DailySpend 2.1，App Store 可以更新了。

#iPhoneDuo #记账 #记账App #AA制 #折叠屏 #独立开发
```

## Screenshots

iPhone Duo only, in `AppStoreScreenshots/2.1/iPhone-Duo/` (kept out of git), 2853 ×
2007, the size Apple lists for the inner display, landscape. Finished app,
made-up data. With them, the product page shows a badge saying the app is made
for iPhone Duo. The other sizes keep their 2.0 pictures.

| File | English | 中文 |
|---|---|---|
| `01-two-pages` | Open it, and a second page joins in. Pick a category on one side, see your spending on the other. | 展开，就多一页。这边选分类，那边看支出。 |
| `02-on-the-table` | Stand it on the table. The amount faces everyone, and the buttons stay at your hand. | 立在桌上，金额朝着大家。按钮在你手边。 |
| `03-insights` | Your month at a glance. The trend on one side, the breakdown on the other. | 这个月花多少，一眼有数。这边看走势，那边看构成。 |
| `04-closed` | Close it, and carry on. What you were typing is still there. | 合上手机，内容也还在。记到一半，合上接着记。 |

## Claims to keep true

- It was tested on Apple's iPhone Duo simulator, not on a real iPhone Duo. Don't
  say or show otherwise until someone has tried it on one.
- Reading item by item needs Apple Intelligence, which isn't available everywhere.
- "Receipts are read on this iPhone; pictures are never saved or sent" also
  covers receipts dropped in from another app.
- Dropping a receipt works on an open iPhone Duo beside another app, not on iPad.
