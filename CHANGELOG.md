# Changelog

Versions as submitted to the App Store. Build numbers are the ones uploaded to
App Store Connect; check there for what is actually live.

## 2.1 (21)

What testers found in build 20, fixed before the App Store. Everything from
2.1 (20) below is part of it.

### Fixed

- **A long receipt was shared as a black picture.** With five people and a dozen
  dishes, the picture from By Item was taller than an iPhone can draw. It is now
  drawn a little smaller, and complete.
- With even more people or dishes, sharing always ended with "Please try again".
  Very long bills now show people side by side.
- **Receipts that break a dish's name over several lines** and print "1/Serving"
  before the price are read right. Each line used to count as a dish and take the
  next one's price. They are also read faster. Needs Apple Intelligence.

- A rare way for the app to stop on iOS 18 to 26.3, from a fault in Swift itself,
  can no longer happen. Nobody reported it; older systems showed it in tests.

### New

- **Save Image** when you share a split receipt. iOS asks once whether DailySpend
  may add to Photos. It can't see your photos.
- While a receipt is read, the picture shows each step: a magnifying glass finds
  the items, the total is outlined, and every line is ticked off.
- **On an open iPhone Duo, this happens on your own receipt,** without the table
  it lies on: cut out along its own edges, straight, and in even light. The glass
  goes along its dishes, its total is outlined, and at the end all of it is in
  sight with every line ticked. Two receipts in one photo stay as they are.
- The receipt is always on the left page, wherever a scan starts. In Split Bill it
  used to be on the right.
- It then goes on to the form or the bill without a jump; before, the month could
  flash up in between.

### Privacy Policy

Says when DailySpend asks to add a picture to Photos. Nothing else changed.

Nothing about how expenses and budgets are stored has changed, and backups keep
their format.

## 2.1 (20)

**Made for iPhone Duo.** Everything from 2.0.1 and 2.0.2 below is new here too
for anyone coming from 2.0: neither was released on its own.

### New, on iPhone Duo

- **Open, there are two pages.** Home shows the month and its expenses, Insights
  the trend and the breakdown, Split Bill the bill and the people, Settings both
  of its groups. What you pick on one page changes the other.
- **New Expense opens beside the month.** After a scan, the receipt is there
  too, with its total outlined, until the expense is saved.
- **Standing on a table,** Split Bill shows what each person pays on the half
  that faces everyone.
- **Closed,** New Expense uses the whole outer screen, and the amount stays in
  sight.
- **Opening it** slides your expenses out of the fold. With Reduce Motion they
  fade in.
- **Beside another app,** drop a receipt photo or PDF into DailySpend, or drag a
  person's share out. Nothing is saved until you have checked it.
- What you are typing stays when the phone opens, closes, or turns.

### Fixed, on every iPhone

- Changing the date of a repeating expense made every entry since then a second
  time: a rent moved from the 15th to the 16th doubled the whole year. Now what is
  there stays, and only what comes next changes. The same goes for changing how
  often it repeats, and for turning it off and on again.
- After a trip to another time zone, a monthly expense could be added twice for
  the same month.
- Share Receipt in By Item left out an item that was typed but not added with +
  yet, though the bill counted it.
- A scan asked for from Control Center or Siri while a form was open never
  started. It starts when the form is closed.
- Cancelling while a photo was still loading said it couldn't be opened.
- Quick Split couldn't read the total of a scan when Number Format in iOS
  Settings differs from the region's.
- Siri takes no amount that New Expense wouldn't.
- With thousands of expenses, Home and Insights react faster.
- Saving a backup could hang when Files was closed and opened again within the
  same minute. Every backup now has a name of its own.
- Some backups were saved but couldn't be restored: with two limits for one
  category, the same expense twice after restoring on two phones that sync, or a
  budget with a third decimal. Such files from 2.0 can be restored now, and every
  new backup is checked before the app says it is saved.
- An amount of six digits or more pushed New Expense off the screen.
- After iOS's passcode sheet is closed, App Lock waits for a tap on Unlock
  instead of asking again at once.
- The whole Category Limits row in Settings can be tapped.
- A scan started right after cancelling another shows its progress.
- After turning the phone, Start Over in Split Bill stays what it is.
- Insights in Chinese no longer ends with an English sentence, and counts one
  transaction as one.

### Privacy Policy

What DailySpend does with your data is the same as before. The policy, in the app
and on the website, now also says how to delete your data from iCloud, what the
developer receives when you write an email, and how a receipt is shown on iPhone
Duo. The website has it in Chinese, too.

Nothing about how expenses and budgets are stored has changed, and backups keep
their format.

## 2.0.2 (19)

Scanning reads dishes better. Needs Apple Intelligence, except where noted.

### Improved

- **Add-ons stay with their dish.** "Extra Noodles 2.50" and "Soft Egg 2.00"
  under a noodle soup are part of its price in By Item, and "No Cilantro" isn't
  a dish. This also works on receipts in Chinese and on ones that only indent
  their add-ons.
- **Two of a dish are two.** "2x Cheeseburger 25.98" becomes two lines of 12.99,
  also when the 2 is in a column of its own, printed after the name, or left out
  by text recognition.
- **A second look before a second photo.** Where a quantity or price wasn't
  read, or the numbers don't add up, DailySpend looks at that part of the same
  photo again, up close.
- **Fees and money off are counted.** Packing and delivery fees, a member
  discount, or two taxes explain the total when they add up to it to the cent.
- **Prices without cents** (¥38) are now checked like any others.
- A receipt in another currency no longer suggests scanning again only for that.

### Fixed

These apply to every iPhone.

- **A rare freeze when New Expense opens.** The keyboard didn't come up and the
  app had to be closed. For about a second after a tap, iOS 27 keeps drawing the
  glass of the + button, and a keyboard set up in that time could wait for it
  forever. The keyboard now comes up together with the form, before that can
  happen, and the button that hides it appears once the keyboard is up.
- **Budgets, item prices, tax, and tips keep what you type**, as New Expense has
  since 2.0.1. Deleting digits from 1,234.5 until "1,2" was left could save 1.
- With the budget set to 0, the daily reminder no longer says all of the month's
  spending is over budget.

A receipt can still be misread, mostly when print is faint or far away. Check the
amount before saving. Saved expenses are not changed.

## 2.0.1 (18)

### Fixed

- **Receipts paid in cash record the amount due.** On iPhones without Apple
  Intelligence, a Chinese receipt with 应收金额 110.60 and 现金 200.00 was read
  as 200.00. DailySpend now checks the cash and the change against the amount
  due, and corrects the total when they show it was the cash. Printed layouts
  vary, and prices without cents (¥38) are not checked yet, so the amount is
  still worth a look before saving.
- **The amount you type is the amount saved.** On a slower or busy iPhone,
  New Expense could turn "4" into "4.00" while you were still typing, so 45
  became 4.005 and 12.34 was saved as 1.00. Deleting digits from a large
  amount could also save too little: "1,2" was saved as 1.00. And with a
  number format other than your region's (Settings > General > Language &
  Region), a typed 12,50 could be saved as 1,250.00.
- **A scan always finishes.** If the on-device model takes too long, DailySpend
  stops waiting and reads the total only. Long receipts get more time.
- **Receipt dates printed without a year** use the most recent one, so a
  December receipt scanned in January lands in December.

Saved expenses are not changed. If you scanned a cash receipt before, or an
amount looks too small or far too large, check it.

## 2.0 (17)

**Snap it. Say it. Split it. See it.** DailySpend 2.0 takes the typing out
of expense tracking. Everything runs on your iPhone.

### New

- **Scan a receipt.** Tap the scan button on Home, or pick a photo. On
  devices with Apple Intelligence, Apple's on-device model reads the store,
  date, items, tax, tip, and total; DailySpend checks the arithmetic and
  fills a New Expense form for you to review. Other devices still read the
  total.
- **Split from a receipt.** Quick Split takes the total and any tip; By Item
  takes every line, tax, and tip. Tap names on an item to choose who shares
  it; "2 × Dumplings" becomes two lines so different people can take each.
- **Quick Add in plain words.** Type "Lunch with Alex 25" or "昨天打车 23 块"
  and the amount, category, date, and any split fill in.
- **Siri, Shortcuts, and Controls.** Log an expense, scan a receipt, or ask
  what you've spent this month. Scan Receipt and Add Expense controls for
  Control Center, the Lock Screen, and the Action button.
- **Insights quick look.** This month against the same days last month, in
  one sentence, with Details for the exact numbers.
- **A one-time tour** of what's new, with a Back Up Now button for people
  who already have data.

### Improved

- New Expense keeps the categories right above the number pad while you type
  an amount (TestFlight feedback on build 16).
- After a scan, DailySpend reminds you that a fresh scan of the whole receipt,
  flat and in good light, usually fixes a misread.
- A "None" tip option and a combined Custom tip (% or fixed); the currency
  symbol beside the amount; a reset icon for starting a new split.
- Tilted photos are straightened; Chinese receipts are read with automatic
  language detection; store and pharmacy receipts get no restaurant tip.
- Chinese text for strings that were English-only.

### Fixed

- Category Limits no longer rounds a saved limit with cents to a whole number.
- The "Add your first expense" button shows its plus icon again.

### Data

No stored data format changed: expenses, budgets, backups, and iCloud records
use the same fields as 1.0. Receipt images and text are never stored or sent
anywhere. Reviews: [quality](docs/releases/2.0-17-QUALITY.md),
[data safety](docs/releases/2.0-17-DATA_SAFETY.md).

## 1.0 (14) — September 2026

- **New wallet branding:** a mint/teal wallet icon and a refreshed About page.
- **More dependable editing:** full-card transaction tap targets and
  coordinated Add/Edit presentation; widget Quick Add waits for an open edit.
- **Clearer transaction rows:** red destructive swipe actions, multiline
  notes, and natural recurring labels.
- **Better split receipts:** shared subtotals expand into each person's item
  amounts with participant names; long names wrap; tall receipts export
  reliably.
- **Polished amount entry:** the currency symbol beside the bill amount, a
  keyboard dismiss action, and decimal-comma input that keeps cents.
- **Widgets and privacy:** exact-cent snapshots, clear empty and stale states,
  and hidden balances when App Lock is on.
- **Safer data handling:** validated backup imports, replacement-restore
  safeguards, CSV formula protection, and rollback of failed recurring saves.
