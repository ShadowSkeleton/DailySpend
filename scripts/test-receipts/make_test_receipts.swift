// Generates fictional receipt photos for manually testing DailySpend's scanner.
//
//   swift scripts/test-receipts/make_test_receipts.swift
//
// Every store, person, and amount is invented. Totals are computed here, so the
// expected values in docs/test-receipts/README.md always match the images.
import AppKit
import CoreImage

struct Row {
    /// Printed in a column of its own, left of every name.
    var quantity: String?
    var left: String
    var middle = ""
    var right = ""
    var centered = false
}

struct Receipt {
    let file: String
    let rows: [Row]
    var tilt: CGFloat = 0
    var faded = false
    var quality = 0.82
}

func usd(_ cents: Int) -> String {
    (cents < 0 ? "-" : "") + String(format: "%d.%02d", abs(cents) / 100, abs(cents) % 100)
}

func euro(_ cents: Int) -> String {
    String(format: "%d,%02d €", cents / 100, cents % 100)
}

func center(_ text: String) -> Row { Row(left: text, centered: true) }
func item(_ name: String, _ cents: Int, quantity: String = "") -> Row { Row(left: name, middle: quantity, right: usd(cents)) }
func percent(_ cents: Int, _ basisPoints: Int) -> Int { Int((Double(cents) * Double(basisPoints) / 10_000).rounded()) }

var receipts: [Receipt] = []

// 01 — Restaurant with a printed suggested-tip table that was not charged.
do {
    let lines = [("Dumplings", 1800, "2"), ("Spicy Beef Noodles", 1650, ""), ("Jasmine Tea", 450, "")]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 900)
    receipts.append(Receipt(file: "01-restaurant-suggested-tip", rows: [
        center("HARBOR NOODLE HOUSE"), center("88 Pier St, Seattle WA"), center("(206) 555-0142"),
        Row(left: "10/24/2026", right: "7:42 PM"), Row(left: "Server: Kim", right: "Table 12"),
    ] + lines.map { item($0.0, $0.1, quantity: $0.2) } + [
        item("Subtotal", subtotal), item("Tax 9%", tax), item("Total", subtotal + tax),
        Row(left: "Suggested Tip:", middle: "18% $\(usd(percent(subtotal, 1800)))", right: "20% $\(usd(percent(subtotal, 2000)))"),
        Row(left: "VISA ****1234", right: usd(subtotal + tax)), center("Thank you!")
    ], tilt: -0.02))
}

// 02 — Restaurant merchant copy with a tip already charged.
do {
    let lines = [("Margherita Pizza", 1600), ("Rigatoni Vodka", 1900), ("Caesar Salad", 1300)]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 888)
    let tip = 900
    receipts.append(Receipt(file: "02-restaurant-tip-charged", rows: [
        center("OSTERIA LUME"), center("410 Grand Ave, Brooklyn NY"), Row(left: "Oct 23 2026", right: "8:15 PM"),
    ] + lines.map { item($0.0, $0.1) } + [
        item("Subtotal", subtotal), item("Sales Tax", tax), item("Tip", tip), item("TOTAL", subtotal + tax + tip),
        Row(left: "MASTERCARD ****8890", right: usd(subtotal + tax + tip)), center("MERCHANT COPY")
    ], tilt: 0.015))
}

// 03 — Long grocery receipt with quantities, coupons, and tax on some items.
do {
    let lines: [(String, Int, String)] = [
        ("BANANAS", 129, ""), ("AVOCADO", 258, "2 @ 1.29"), ("ORGANIC MILK 1GAL", 549, ""),
        ("SOURDOUGH LOAF", 449, ""), ("FREE RANGE EGGS 12CT", 499, ""), ("GREEK YOGURT", 189, ""),
        ("BABY SPINACH", 349, ""), ("CHICKEN THIGHS", 1124, ""), ("PASTA PENNE", 358, "2 @ 1.79"),
        ("MARINARA SAUCE", 399, ""), ("PARMESAN WEDGE", 699, ""), ("APPLES GALA", 412, ""),
        ("OAT CEREAL", 529, ""), ("PAPER TOWELS*", 899, ""), ("DISH SOAP*", 349, ""),
        ("SPARKLING WATER*", 599, "")
    ]
    let coupons = [("COUPON EGGS", -100), ("MEMBER SAVINGS", -50)]
    let itemsTotal = lines.reduce(0) { $0 + $1.1 }
    let subtotal = itemsTotal + coupons.reduce(0) { $0 + $1.1 }
    let tax = percent(899 + 349 + 599, 875)
    receipts.append(Receipt(file: "03-grocery-long-coupons", rows: [
        center("GREEN BASKET MARKET"), center("Store #214  Portland OR"), Row(left: "10-22-2026", right: "18:04"),
    ] + lines.map { item($0.0, $0.1, quantity: $0.2) } + coupons.map { item($0.0, $0.1) } + [
        item("SUBTOTAL", subtotal), item("TAX 8.75% (*)", tax), item("TOTAL", subtotal + tax),
        item("DEBIT", subtotal + tax), item("CHANGE", 0), center("* taxable item")
    ], tilt: -0.03))
}

// 04 — Pharmacy with a multi-unit line and a reward coupon.
do {
    let subtotal = 949 + 1299 + 698 - 200
    let tax = 189
    receipts.append(Receipt(file: "04-pharmacy-unit-price", rows: [
        center("WELLWAY PHARMACY"), Row(left: "#4521", right: "1200 Market St"), Row(left: "OCT 21 2026", right: "3:12PM"),
        item("PAIN RELIEF 24CT", 949), item("VITAMIN D3", 1299), Row(left: "2 @ 3.49", middle: "COUGH DROPS", right: usd(698)),
        item("REWARD", -200), item("SUBTOTAL", subtotal), item("SALES TAX 8.5%", tax), item("TOTAL", subtotal + tax),
        item("CREDIT", subtotal + tax)
    ], tilt: -0.025))
}

// 05 — Café with a charged tip.
receipts.append(Receipt(file: "05-cafe-tip", rows: [
    center("BLUE DOOR COFFEE"), Row(left: "Oct 22, 2026", right: "08:15"),
    item("Latte", 575), item("Croissant", 425), item("Subtotal", 1000), item("Tax", 90), item("Tip", 200),
    item("Total", 1290), item("Card", 1290)
]))

// 06 — Chinese hotpot with a service charge.
receipts.append(Receipt(file: "06-chinese-hotpot-service", rows: [
    center("蜀香火锅"), Row(left: "2026-10-20", right: "19:30"),
    Row(left: "番茄锅底", middle: "1", right: "68.00"), Row(left: "肥牛", middle: "2", right: "96.00"),
    Row(left: "虾滑", middle: "1", right: "38.00"), Row(left: "小计", right: "202.00"),
    Row(left: "服务费 10%", right: "20.20"), Row(left: "合计", right: "222.20"), Row(left: "微信支付", right: "222.20")
], tilt: 0.02))

// 07 — Chinese supermarket with a discount.
receipts.append(Receipt(file: "07-chinese-supermarket", rows: [
    center("惠民超市"), center("欢迎光临"), Row(left: "2026-10-19", right: "10:05"),
    Row(left: "鸡蛋 10枚", right: "12.80"), Row(left: "大米 5kg", right: "39.90"), Row(left: "酱油", right: "9.50"),
    Row(left: "苹果", middle: "1.25kg", right: "14.95"), Row(left: "牛奶", middle: "2", right: "11.00"),
    Row(left: "合计", right: "88.15"), Row(left: "会员优惠", right: "-5.00"), Row(left: "实付", right: "83.15"),
    Row(left: "支付宝", right: "83.15")
], tilt: -0.015))

// 08 — Euro café: decimal commas and VAT already included in the total.
receipts.append(Receipt(file: "08-euro-cafe-vat-included", rows: [
    center("CAFÉ LUMIÈRE"), center("12 rue des Lilas, Paris"), Row(left: "24/10/2026", right: "09:40"),
    Row(left: "Croissant", right: euro(250)), Row(left: "Café crème", right: euro(420)), Row(left: "Jus d'orange", right: euro(530)),
    Row(left: "TOTAL TTC", right: euro(1200)), Row(left: "dont TVA 10%", right: euro(109)), Row(left: "CB", right: euro(1200)),
    center("Merci !")
], tilt: 0.01))

// 09 — Ride receipt with a booking fee and tip.
receipts.append(Receipt(file: "09-ride-fee-tip", rows: [
    center("METRO RIDE"), center("Thanks for riding, Jordan"), center("October 19, 2026"),
    item("Trip fare", 1840), item("Booking fee", 285), item("Tip", 193), item("Total", 2318),
    Row(left: "Visa ****4021", right: usd(2318))
]))

// 10 — Group dinner for itemized splitting, with an automatic service charge.
do {
    let lines: [(String, Int, String)] = [
        ("Pad Thai", 2800, "2"), ("Green Curry", 1550, ""), ("Spring Rolls", 800, ""),
        ("Thai Iced Tea", 1350, "3"), ("Mango Sticky Rice", 900, "")
    ]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 888)
    let service = percent(subtotal, 1800)
    receipts.append(Receipt(file: "10-group-dinner-service-charge", rows: [
        center("LUCKY THAI KITCHEN"), Row(left: "10/25/2026", right: "7:05 PM"), Row(left: "Party of 4", right: "Table 7"),
    ] + lines.map { item($0.0, $0.1, quantity: $0.2) } + [
        item("Subtotal", subtotal), item("Tax", tax), item("Service Charge 18%", service),
        item("Total", subtotal + tax + service), center("Service charge added for parties of 4+")
    ], tilt: 0.025))
}

// 11 — Faded thermal paper.
receipts.append(Receipt(file: "11-faded-deli", rows: [
    center("CORNER DELI"), Row(left: "10/18/2026", right: "12:31"),
    item("Turkey Club", 1150), item("Tomato Soup", 525), item("Lemonade", 375),
    item("Subtotal", 2050), item("Tax", 179), item("TOTAL", 2229)
], tilt: -0.01, faded: true))

// 12 — Not a receipt: a shopping list with no prices.
receipts.append(Receipt(file: "12-not-a-receipt", rows: [
    center("Shopping list"), Row(left: "- milk"), Row(left: "- eggs"), Row(left: "- bread"),
    Row(left: "- apples"), Row(left: "- call mom about Sunday")
], tilt: 0.03))

// MARK: - Rendering

let outputDirectory = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath + "/docs/test-receipts"
try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

// 16 — Restaurant whose tip guide is figured on the total after tax, so a
// split must follow the receipt rather than assume the bill before tax.
do {
    let lines = [("Chicken Tikka Masala", 2150), ("Garlic Naan", 650), ("Mango Lassi", 1200)]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 1025)
    let total = subtotal + tax
    receipts.append(Receipt(file: "16-restaurant-tip-after-tax", rows: [
        center("SAFFRON TABLE"), center("1520 Mission St, San Francisco CA"),
        Row(left: "10/24/2026", right: "8:05 PM"), Row(left: "Server: Priya", right: "Table 4"),
    ] + lines.map { item($0.0, $0.1) } + [
        item("Subtotal", subtotal), item("Tax 10.25%", tax), item("Total", total),
        center("TIP GUIDE (on total)")
    ] + [15, 18, 20].map { rate in
        Row(left: "\(rate)%  Tip $\(usd(percent(total, rate * 100)))", right: "Total $\(usd(total + percent(total, rate * 100)))")
    } + [
        Row(left: "Tip: ________"), Row(left: "Total: ________"), center("Thank you!")
    ], tilt: 0.015))
}

// 17 — Chinese noodle shop paid with a 200 note: the amount due (应收金额),
// the cash handed over (现金), and the change (找零) are all printed.
do {
    let lines = [("红烧牛肉面", 3800, "1"), ("凉拌黄瓜", 1260, "1"), ("小笼包", 6000, "2")]
    let due = lines.reduce(0) { $0 + $1.1 }
    receipts.append(Receipt(file: "17-chinese-cash-change", rows: [
        center("老王面馆"), Row(left: "2026-12-18", right: "12:10"),
    ] + lines.map { item($0.0, $0.1, quantity: $0.2) } + [
        item("应收金额", due), item("现金", 20000), item("找零", 20000 - due), center("谢谢惠顾")
    ], tilt: 0.012))
}

// 18 — Deli paid with a $20 bill, with a cashew item that isn't cash.
do {
    let lines = [("Everything Bagel", 425), ("Cashew Latte", 650), ("Tomato Soup", 625)]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 888)
    let total = subtotal + tax
    receipts.append(Receipt(file: "18-deli-cash-change", rows: [
        center("CORNER BAGEL CO"), center("62 Vine St, Hoboken NJ"), Row(left: "12/18/2026", right: "8:32 AM"),
    ] + lines.map { item($0.0, $0.1) } + [
        item("Subtotal", subtotal), item("Tax", tax), item("Total", total),
        item("Cash", 2000), item("Change Due", 2000 - total), center("Thank you!")
    ], tilt: -0.015))
}

// 19 — Café paid with exact cash, so the cash row repeats the total.
do {
    let lines = [("Drip Coffee", 325), ("Blueberry Muffin", 450)]
    let subtotal = lines.reduce(0) { $0 + $1.1 }
    let tax = percent(subtotal, 888)
    receipts.append(Receipt(file: "19-cafe-exact-cash", rows: [
        center("MAPLE STREET CAFE"), Row(left: "Dec 17, 2026", right: "09:05"),
    ] + lines.map { item($0.0, $0.1) } + [
        item("Subtotal", subtotal), item("Tax", tax), item("Total", subtotal + tax),
        item("Cash", subtotal + tax), item("Change", 0), center("Have a nice day")
    ], tilt: 0.01))
}

// MARK: - Add-ons and quantities (2.0.2)

/// A dish or an add-on. `printed` is the quantity as this store prints it.
struct Line {
    var name: String
    var cents: Int?
    var printed = ""
}

/// Adds a receipt whose sums are figured out here.
func addReceipt(_ file: String, header: [Row], _ lines: [Line], taxRate: Int? = nil, tipRate: Int? = nil, symbol: String = "",
                tilt: CGFloat, row: (Line) -> Row, footer: ((Int) -> [Row])? = nil) {
    func price(_ cents: Int) -> String { symbol + usd(cents) }
    let subtotal = lines.reduce(0) { $0 + ($1.cents ?? 0) }
    var end: [Row]
    if let footer {
        end = footer(subtotal)
    } else {
        let tax = percent(subtotal, taxRate ?? 0), tip = percent(subtotal, tipRate ?? 0)
        end = [Row(left: "Subtotal", right: price(subtotal)), Row(left: "Tax", right: price(tax))]
        if tip > 0 { end.append(Row(left: "Tip", right: price(tip))) }
        end += [Row(left: "Total", right: price(subtotal + tax + tip)), Row(left: "Visa ****4021", right: price(subtotal + tax + tip)), center("Thank you!")]
    }
    receipts.append(Receipt(file: file, rows: header + lines.map(row) + end, tilt: tilt, quality: 0.6))
}

func leading(_ symbol: String = "") -> (Line) -> Row {
    { Row(left: $0.printed + $0.name, right: $0.cents.map { symbol + usd($0) } ?? "") }
}
func inColumn(_ line: Line) -> Row { Row(quantity: line.printed, left: line.name, right: line.cents.map(usd) ?? "") }
func afterName(_ line: Line) -> Row { Row(left: line.name, middle: line.printed, right: line.cents.map(usd) ?? "") }

// 20 — Noodle shop: add-ons with and without a price under each dish.
addReceipt("20-noodles-add-ons", header: [center("LUCKY BOWL NOODLES"), center("214 Mott St, New York NY"), Row(left: "12/19/2026", right: "7:20 PM")], [
    Line(name: "Beef Noodle Soup", cents: 1550, printed: "1 "), Line(name: "   + Extra Noodles", cents: 250), Line(name: "   + Soft Egg", cents: 200), Line(name: "   + No Cilantro"),
    Line(name: "Pork Dumplings", cents: 2190, printed: "2 "), Line(name: "   + Spicy"), Line(name: "Iced Lemon Tea", cents: 450, printed: "1 ")
], taxRate: 888, tipRate: 1800, tilt: 0.015, row: leading())

// 21 — Burger counter: "2x" before the name, add-ons without a plus sign.
addReceipt("21-burgers-two-of-a-dish", header: [center("PATTY & RYE"), Row(left: "Order 58", right: "To Go"), Row(left: "12/19/2026", right: "12:44 PM")], [
    Line(name: "Cheeseburger", cents: 2598, printed: "2x "), Line(name: "   Add Bacon", cents: 300), Line(name: "   No Onion"),
    Line(name: "Curly Fries", cents: 495, printed: "1x "), Line(name: "Root Beer", cents: 885, printed: "3x ")
], taxRate: 825, symbol: "$", tilt: -0.02, row: leading("$"))

// 22 — Tea bar: sweetness and ice, which cost nothing, and paid toppings.
addReceipt("22-boba-toppings", header: [center("PEARL LANE TEA"), Row(left: "12/20/2026", right: "3:05 PM"), Row(left: "Order #A32")], [
    Line(name: "Oolong Milk Tea", cents: 1150, printed: "x2"), Line(name: "  Less Ice, 50% Sugar"), Line(name: "  Pudding", cents: 150),
    Line(name: "Mango Green Tea", cents: 595, printed: "x1"), Line(name: "  No Ice"), Line(name: "  Lychee Jelly", cents: 75)
], taxRate: 888, tilt: 0.01, row: afterName)

// 23 — Korean barbecue: quantities in a column of their own.
addReceipt("23-barbecue-quantity-column", header: [center("SEOUL EMBER BBQ"), Row(left: "Table 9", right: "Guests 4"), Row(left: "12/18/2026", right: "8:31 PM")], [
    Line(name: "Short Rib", cents: 7800, printed: "2"), Line(name: "Bibimbap", cents: 1500, printed: "1"), Line(name: "  Add Egg", cents: 200),
    Line(name: "Kimchi Pancake", cents: 1300, printed: "1"), Line(name: "Barley Tea", cents: 1000, printed: "4")
], taxRate: 888, tipRate: 2000, tilt: 0.012, row: inColumn)

// 24 — Diner: quantities between the name and the price.
addReceipt("24-diner-quantity-after-name", header: [center("WAFFLE BARN"), Row(left: "Check 8810", right: "Booth 6"), Row(left: "12/20/2026", right: "9:12 AM")], [
    Line(name: "Eggs Benedict", cents: 3300, printed: "2"), Line(name: "French Toast", cents: 1375, printed: "1"),
    Line(name: "Drip Coffee", cents: 975, printed: "3"), Line(name: "Hash Browns", cents: 475, printed: "1")
], taxRate: 825, tipRate: 1800, tilt: -0.012, row: afterName)

// 25 — Chinese noodle shop: 加… costs extra, 不要… doesn't.
addReceipt("25-chinese-add-ons", header: [center("巷口小面馆"), Row(left: "桌号 7", right: "2人"), Row(left: "2026-12-15", right: "18:22")], [
    Line(name: "红油抄手", cents: 3600, printed: "2"), Line(name: "  不要辣"), Line(name: "担担面", cents: 1600, printed: "1"),
    Line(name: "  加煎蛋", cents: 300), Line(name: "冰豆浆", cents: 1200, printed: "3")
], tilt: 0.015, row: afterName) { [item("合计", $0), item("微信支付", $0), center("谢谢惠顾")] }

// 26 — Chinese takeout: packing and delivery fees, and money off the total.
addReceipt("26-chinese-takeout-fees", header: [center("蜀味小厨"), Row(left: "外卖订单 #36"), Row(left: "2026-12-16", right: "12:05")], [
    Line(name: "宫保鸡丁饭", cents: 5600, printed: "x2"), Line(name: "酸辣土豆丝", cents: 1800, printed: "x1"), Line(name: "可乐", cents: 1000, printed: "x2")
], tilt: -0.015, row: afterName) { [item("打包费", 400), item("配送费", 500), item("满减优惠", -1200), item("实付", $0 + 400 + 500 - 1200)] }

// 27 — Tea shop that prints whole yuan, so no price has cents.
addReceipt("27-chinese-tea-whole-yuan", header: [center("半糖茶铺"), Row(left: "取餐号 118"), Row(left: "2026-12-15", right: "14:30")], [
    Line(name: "桂花乌龙", cents: 3200, printed: "x2"), Line(name: "  加椰果", cents: 400), Line(name: "芋泥鲜奶", cents: 2100, printed: "x1")
], tilt: -0.015, row: { Row(left: $0.name, middle: $0.printed, right: $0.cents.map { "¥\($0 / 100)" } ?? "") }) {
    [Row(left: "合计", right: "¥\($0 / 100)"), Row(left: "实付", right: "¥\($0 / 100)"), center("请尽快饮用")]
}

// 28 — Pharmacy that prints each name above its quantity and prices.
receipts.append(Receipt(file: "28-chinese-pharmacy-name-above", rows: [
    center("康宁大药房"), Row(left: "2026-12-14", right: "19:08"), Row(left: "数量", middle: "单价", right: "金额"),
    Row(left: "维生素C片"), Row(left: "1", middle: "15.80", right: "15.80"),
    Row(left: "创可贴"), Row(left: "3", middle: "6.90", right: "20.70"),
    Row(left: "医用口罩"), Row(left: "2", middle: "9.90", right: "19.80"),
    Row(left: "总金额", right: "56.30"), Row(left: "支付宝", right: "56.30"), center("祝您健康")
], tilt: 0.012, quality: 0.6))

// 29 — Grocery store: the weight or "3 @ 1.69" is printed under the name.
receipts.append(Receipt(file: "29-grocery-price-below", rows: [
    center("NORTHGATE FOODS"), Row(left: "12/15/2026", right: "5:10 PM"),
    Row(left: "ORANGES"), Row(left: "  2.60 lb @ 1.49/lb", right: usd(387)), Row(left: "PASTA 1LB"), Row(left: "  3 @ 1.69", right: usd(507)),
    item("OLIVE OIL", 1099), item("BAGELS 6CT", 449), item("SUBTOTAL", 2442), item("TAX", 0), item("TOTAL", 2442), item("DEBIT", 2442)
], tilt: 0.015, quality: 0.6))

// 30 — Hot pot: the amount due is the total less a member discount.
do {
    let lines = [Line(name: "番茄锅底", cents: 5800, printed: "1"), Line(name: "肥牛", cents: 9600, printed: "2"), Line(name: "鸭血", cents: 4200, printed: "3"), Line(name: "茶位费", cents: 1600, printed: "4")]
    addReceipt("30-chinese-member-discount", header: [center("山城老火锅"), Row(left: "台号 A3", right: "4人"), Row(left: "2026-12-17", right: "20:14")],
               lines, tilt: -0.012, row: afterName) { [item("消费合计", $0), item("会员折扣", -2120), item("应付金额", $0 - 2120), item("微信支付", $0 - 2120)] }
}

// 31 — Restaurant that breaks long names after 20 characters, with "1/Serving"
// between the name and the price and the Chinese name below.
do {
    func dish(_ name: String, _ chinese: String, _ printed: String, _ cents: Int) -> [Row] {
        var rest = Substring(name), rows: [Row] = []
        while !rest.isEmpty {
            rows.append(Row(left: rest.prefix(20).trimmingCharacters(in: .whitespaces), middle: rows.isEmpty ? printed : "", right: rows.isEmpty ? usd(cents) : ""))
            rest = rest.dropFirst(20)
        }
        return rows + [Row(left: chinese)]
    }
    let subtotal = 18500, tax = percent(subtotal, 888)
    receipts.append(Receipt(file: "31-wrapped-names-per-serving", rows: [
        center("LANTERN PAVILION"), center("灯笼阁"), Row(left: "Table A12", right: "Guests:4"), Row(left: "2026-12-28", right: "18:20"),
        Row(left: "Dishes", middle: "Qty", right: "Total")
    ] + dish("Signature Pickled Cabbage Fish", "招牌酸菜鱼", "1/Mild", 5800) + dish("Stir-Fried Cauliflower with Smoked Pork", "熏肉炒花菜", "1/Serving", 1700)
      + dish("A Bowl of Steamed Jasmine Rice", "一碗米饭", "4/Serving", 800) + dish("Harbor Lager", "海港啤酒", "3/Bottle", 1800)
      + dish("Signature Pickled Cabbage Fish", "招牌酸菜鱼", "1/Spicy", 5800) + dish("Wok-Seared Black Pepper Beef", "黑椒牛肉粒", "1/Serving", 2600) + [
        item("Subtotal", subtotal), item("Tax", tax), item("Total", subtotal + tax), item("Paid", 0), center("We need your feedback")
    ], tilt: 0.012, quality: 0.6))
}

for receipt in receipts {
    let paperWidth: CGFloat = 760
    let rowHeight: CGFloat = 46
    let paperHeight = CGFloat(receipt.rows.count) * rowHeight + 170
    let canvas = CGSize(width: paperWidth + 260, height: paperHeight + 260)
    let image = NSImage(size: canvas)
    image.lockFocus()
    NSGradient(starting: NSColor(calibratedWhite: 0.36, alpha: 1), ending: NSColor(calibratedWhite: 0.24, alpha: 1))?
        .draw(in: NSRect(origin: .zero, size: canvas), angle: 90)
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
    context.rotate(by: receipt.tilt)
    context.translateBy(x: -paperWidth / 2, y: -paperHeight / 2)
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor(calibratedRed: 0.985, green: 0.975, blue: 0.95, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: paperWidth, height: paperHeight).fill()
    context.setShadow(offset: .zero, blur: 0, color: nil)

    let ink = receipt.faded ? NSColor(calibratedWhite: 0.55, alpha: 1) : NSColor(calibratedWhite: 0.12, alpha: 1)
    let font = NSFont(name: "Menlo", size: 27) ?? NSFont.monospacedSystemFont(ofSize: 27, weight: .regular)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
    for (index, row) in receipt.rows.enumerated() {
        let y = paperHeight - 95 - CGFloat(index) * rowHeight
        if row.centered {
            let text = row.left as NSString
            text.draw(at: NSPoint(x: (paperWidth - text.size(withAttributes: attributes).width) / 2, y: y), withAttributes: attributes)
            continue
        }
        if let quantity = row.quantity {
            (quantity as NSString).draw(at: NSPoint(x: 50, y: y), withAttributes: attributes)
        }
        (row.left as NSString).draw(at: NSPoint(x: row.quantity == nil ? 50 : 125, y: y), withAttributes: attributes)
        if !row.middle.isEmpty {
            (row.middle as NSString).draw(at: NSPoint(x: paperWidth * 0.52, y: y), withAttributes: attributes)
        }
        let right = row.right as NSString
        right.draw(at: NSPoint(x: paperWidth - 50 - right.size(withAttributes: attributes).width, y: y), withAttributes: attributes)
    }
    image.unlockFocus()

    var cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    if receipt.faded, let blurred = CIFilter(name: "CIGaussianBlur", parameters: [
        kCIInputImageKey: CIImage(cgImage: cgImage), kCIInputRadiusKey: 1.6
    ])?.outputImage?.cropped(to: CIImage(cgImage: cgImage).extent) {
        cgImage = CIContext().createCGImage(blurred, from: blurred.extent) ?? cgImage
    }
    let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [.compressionFactor: receipt.quality])!
    try data.write(to: URL(fileURLWithPath: "\(outputDirectory)/\(receipt.file).jpg"))
    print("wrote \(receipt.file).jpg")
}
