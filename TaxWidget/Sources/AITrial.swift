#if DEBUG
import Foundation
import ReceiptReader
import SwiftUI
import TaxEngine

/// Compares the rules alone with the rules plus Apple's model: launch with -samples YES -aiTrial YES and read the console.
/// The receipts are made up. Pictures placed in tmp/trial are read too.
struct AITrial: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "aiTrial") }
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ProgressView("Comparing scanners. Please keep this open for a minute.")
            .task { await Self.run(); exit(0) }
            .onChange(of: phase) { Self.say("   screen: \(phase)") }
    }

    private struct Case { let name: String, lines: [String], types: String, store: String?, cents: [Int]? }
    // g general, f groceries, p prepared food, a ammunition
    private static let cases: [Case] = [
        .init(name: "Denver market", lines: ["CORNER MARKET", "100 Main St", "Denver, CO 80202", "12/01/2026", "CHIX THIGH BNLS 8.99", "ORG BABY SPINACH 3.49", "TIDE PODS 32CT 13.99", "DUCT TAPE 5.01", "GRK YGRT VAN 4.29", "SUBTOTAL 35.77", "TAX 1.74", "TOTAL 37.51"], types: "ffggf", store: "corner market", cents: nil),
        .init(name: "Fort Collins grocer", lines: ["PRAIRIE FOODS", "1 Main St, Fort Collins, CO 80525", "12/02/2026", "GRND BF 80/20 7.50", "SALMON FLT 12.50", "KTTY LITTER 14.00", "AA BATT 8PK 9.00", "SUBTOTAL 43.00", "TAX 2.37", "TOTAL 45.37"], types: "ffgg", store: "prairie foods", cents: nil),
        .init(name: "Coffee shop, no clues", lines: ["BLUE MESA COFFEE", "2 Main St, Boulder, CO 80302", "12/03/2026", "LG OAT LATTE 6.25", "BRKFST BURRITO 9.75", "SUBTOTAL 16.00", "TOTAL 17.50"], types: "pp", store: "blue mesa coffee", cents: nil),
        .init(name: "Vape shop", lines: ["CLOUD NINE", "3 Main St, Loveland, CO 80537", "12/04/2026", "NIC SALT 30ML MANGO 19.99", "COIL 5PK 0.8 14.99", "SUBTOTAL 34.98", "TAX 2.47", "TOTAL 37.45"], types: "vg", store: "cloud nine", cents: nil),
        .init(name: "Sporting goods with ammunition", lines: ["HIGH PLAINS OUTFITTERS", "4 Main St, Fort Collins, CO 80525", "12/05/2026", "FED 223 55G FMJ 20 18.00", "WOOL SOCKS 22.00", "CCI 22LR 40GR 100 12.00", "SUBTOTAL 52.00", "SALES TAX 4.32", "TOTAL 58.27"], types: "aga", store: "high plains outfitters", cents: nil),
        .init(name: "Hardware, food-like names", lines: ["FRONT RANGE HARDWARE", "5 Main St, Longmont, CO 80501", "12/06/2026", "APPLE USB CABLE 19.00", "BUTTER KNIFE SET 24.00", "EGG TIMER 7.00", "SUBTOTAL 50.00", "TAX 4.43", "TOTAL 54.43"], types: "ggg", store: "front range hardware", cents: nil),
        .init(name: "Prices apart from items", lines: ["PINE STREET HOME", "6 Main St, Denver, CO 80202", "12/07/2026", "TABLE LAMP", "THROW RUG", "PICTURE FRAME", "24.00", "18.50", "7.50", "SUBTOTAL", "50.00", "TAX", "4.58", "TOTAL", "54.58"], types: "ggg", store: "pine street home", cents: [2400, 1850, 750]),
        .init(name: "Item missing from the rules", lines: ["GREEN DOOR GIFTS", "7 Main St, Denver, CO 80202", "12/08/2026", "CANDLE SOY 14.00", "TAX FREE TOTE 16.00", "MUG 10.00", "SUBTOTAL 40.00", "TAX 3.66", "TOTAL 43.66"], types: "ggg", store: "green door gifts", cents: [1400, 1600, 1000]),
        .init(name: "Pharmacy", lines: ["MILE HIGH DRUG", "8 Main St, Denver, CO 80202", "12/09/2026", "IBUPROFEN 200MG 100 9.00", "SHAMPOO 12OZ 6.00", "FROZ PIZZA PEPP 7.00", "SUBTOTAL 22.00", "TAX 1.37", "TOTAL 23.37"], types: "ggf", store: "mile high drug", cents: nil),
        .init(name: "Vape shop, wrong tax", lines: ["FOGGY BOTTLE", "3 Main St, Loveland, CO 80537", "12/04/2026", "LOST MARY MT15000 BLU RAZZ 22.99", "GEEK BAR PULSE 19.99", "SUBTOTAL 42.98", "TAX 5.00", "TOTAL 47.98"], types: "vv", store: "foggy bottle", cents: nil),
        .init(name: "Boulder vape", lines: ["HILL SMOKE", "3 Main St, Boulder, CO 80302", "12/04/2026", "JUUL PODS VA TOBACCO 20.00", "LIGHTER 5.00", "SUBTOTAL 25.00", "SALES TAX 2.30", "ESD TAX 8.00", "TOTAL 35.30"], types: "vg", store: "hill smoke", cents: nil),
        .init(name: "Gas station pouches", lines: ["QUICK FUEL", "3 Main St, Longmont, CO 80501", "12/04/2026", "ZYN COOL MINT 6MG 6.00", "MARLBORO RED KS 10.00", "WTR 1L 4.00", "SUBTOTAL 20.00", "TAX 1.29", "TOTAL 21.29"], types: "ncg", store: "quick fuel", cents: nil),
        .init(name: "Smoke shop", lines: ["EAGLE SMOKES", "3 Main St, Denver, CO 80202", "12/04/2026", "NEWPORT MENTHOL 100 11.00", "GRIZZLY WINTERGREEN LC 8.00", "BACKWOODS HONEY 5PK 9.00", "BIC LIGHTER 2.00", "SUBTOTAL 30.00", "TAX 2.18", "TOTAL 32.18"], types: "cttg", store: "eagle smokes", cents: nil),
        // Written after the instructions were tuned on the ones above.
        .init(name: "New: big shop", lines: ["VALLEY FRESH", "9 Main St, Denver, CO 80202", "12/10/2026", "STRWBRY 1LB 4.99", "PNT BTR CRMY 5.29", "HNY NUT CRL 6.49", "PPR TWL 6RL 11.99", "DOG FD 15LB 24.99", "SHRP CHDR 7.79", "BLCH 81OZ 6.59", "SUBTOTAL 68.13", "TAX 3.99", "TOTAL 72.12"], types: "fffggfg", store: "valley fresh", cents: nil),
        .init(name: "New: bakery", lines: ["SUGAR PINE BAKERY", "10 Main St, Fort Collins, CO 80525", "12/11/2026", "ALMND CROISSANT 5.50", "HOT CHAI 5.00", "SUBTOTAL 10.50", "TAX 0.87", "TOTAL 11.37"], types: "pp", store: "sugar pine bakery", cents: nil),
        .init(name: "New: clothes", lines: ["ASPEN THREADS", "11 Main St, Denver, CO 80202", "12/12/2026", "MNS CREW TEE 18.00", "LTHR BELT 32.00", "CHERRY RED SCARF 20.00", "SUBTOTAL 70.00", "TAX 6.41", "TOTAL 76.41"], types: "ggg", store: "aspen threads", cents: nil),
        .init(name: "New: shotgun shells", lines: ["ELKHORN SUPPLY", "12 Main St, Fort Collins, CO 80525", "12/13/2026", "WIN 12GA 7.5 SHOT 25 16.00", "FLASHLIGHT 24.00", "RAIN JKT 50.00", "SUBTOTAL 90.00", "SALES TAX 7.47", "TOTAL 98.51"], types: "agg", store: "elkhorn supply", cents: nil),
        // The store charged a little too much, so no types fit exactly.
        .init(name: "Newer: odd tax", lines: ["RED ROCK TOOL", "13 Main St, Longmont, CO 80501", "12/14/2026", "RICE COOKER 30.00", "EGG WHISK 8.00", "GLOVES 12.00", "SUBTOTAL 50.00", "TAX 4.52", "TOTAL 54.52"], types: "ggg", store: "red rock tool", cents: nil),
        .init(name: "Newer: small grocery run", lines: ["MESA PANTRY", "14 Main St, Fort Collins, CO 80525", "12/15/2026", "WHL WHT BRD 4.00", "TRKY SLCD 9.00", "ORNG JCE 6.00", "FOIL 75FT 8.00", "SUBTOTAL 27.00", "TAX 1.09", "TOTAL 28.09"], types: "fffg", store: "mesa pantry", cents: nil),
        .init(name: "Newer: long names", lines: ["Order placed December 16, 2026", "Ship to", "15 Main St, Denver, CO 80202", "Wireless Charging Stand 3 in 1 Foldable Travel Dock with Ada 40.00", "Stainless Steel Insulated Water Bottle 32 oz with Straw Lid 20.00", "SUBTOTAL 60.00", "TAX 5.49", "TOTAL 65.49"], types: "gg", store: nil, cents: nil),
        .init(name: "Marijuana, strain names", lines: ["SUMMIT CANNABIS", "16 Main St, Denver, CO 80202", "12/17/2026", "BLUE DREAM 3.5G 25.00", "BERRY GUMMIES 100MG 15.00", "SUBTOTAL 40.00", "TAX 10.70", "TOTAL 50.70"], types: "mm", store: "summit cannabis", cents: nil),
    ]

    private static func say(_ text: String) { print("TRIAL " + text); fflush(stdout) }

    private static func letters(_ d: ReceiptDraft) -> String {
        d.items.map { item in switch item.category { case .groceries: "f"; case .preparedFood: "p"; case .ammunition: "a"; case .ride: "r"; case .vape: "v"; case .nicotine: "n"; case .cigarettes: "c"; case .tobacco: "t"; case .retailMarijuana, .medicalMarijuana: "m"; case .gasoline, .diesel: "u"; default: "g" } }.joined()
    }

    private static func run() async {
        UIApplication.shared.isIdleTimerDisabled = true
        ReceiptHelper.trace = { say("   " + $0) }
        say("model available: \(ReceiptHelper.isAvailable)")
        let reader = ReceiptReader(rules: taxEngine.rules), today = TaxDate("2026-12-29")!
        for c in cases.dropFirst(UserDefaults.standard.integer(forKey: "aiTrialFrom")) {
            let boxes = c.lines.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }
            let rules = reader.read(boxes, today: today), clock = ContinuousClock.now
            let ai = await ReceiptHelper.improve(rules, reader: reader)
            let took = ContinuousClock.now - clock
            func mark(_ d: ReceiptDraft) -> String {
                let amounts = c.cents.map { $0 == d.items.map(\.cents) ? " amounts ok" : " AMOUNTS WRONG" } ?? ""
                return "\(letters(d))\(letters(d) == c.types ? " ok" : " WRONG")\(amounts) store=\(d.merchant ?? "-")"
            }
            say("\(c.name): want \(c.types) | rules \(mark(rules)) | ai \(mark(ai)) \(ai.doubts) | \(took)")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trial")
        for url in ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
            do {
                let data = try Data(contentsOf: url)
                let rules = try await TextScanner.read(data, usesModel: false), clock = ContinuousClock.now, ai = try await TextScanner.read(data)
                func sum(_ d: ReceiptDraft) -> String { "\(letters(d)) items=\(d.items.map(\.cents)) tax=\(d.taxCents ?? -1) fees=\(d.feeCents.values.sorted()) total=\(d.totalCents ?? -1) store=\(d.merchant ?? "-") \(d.doubts.count) doubts" }
                say("\(url.lastPathComponent): rules \(sum(rules)) | ai \(sum(ai)) | \(ContinuousClock.now - clock) with scan")
            } catch { say("\(url.lastPathComponent): \(error)") }
        }
        // The pictures are copies, so they don't stay on the phone.
        try? FileManager.default.removeItem(at: folder)
        say("done")
    }
}
#endif
