#if DEBUG
import Foundation
import ReceiptReader
import SwiftData
import TaxEngine

/// Made-up receipts for screenshots: launch with -samples YES, or -firstRun YES for none. They live in memory, so saved receipts aren't touched.
enum SampleReceipts {
    static var isFirstRun: Bool { UserDefaults.standard.bool(forKey: "firstRun") }
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "samples") || isFirstRun }

    /// -aiReview YES opens the review screen as Apple's model would leave it. The simulator may not have the model.
    static var review: ReceiptDraft? {
        // -taxReview YES opens it with a misread tax, and no total to show that.
        if isOn, UserDefaults.standard.bool(forKey: "taxReview") {
            var draft = ReceiptDraft()
            (draft.merchant, draft.placeID, draft.date, draft.taxCents) = ("Vape shop", "loveland", TaxDate("2026-12-20"), 190)
            draft.items = [.init(name: "Vape", cents: 2299, category: .vape)]
            return draft
        }
        // -beerReview YES opens it with beer and food, and the tax listed by rate.
        if isOn, UserDefaults.standard.bool(forKey: "beerReview") {
            let rows = ["CORNER GROCERY", "PEAK CANS 6PK 8.00 T", "Age Restricted: 21", "CRUNCHY SNACK 6.49 B", "TAX 0.81", "BALANCE 15.30", "FT. COLLINS CO 80524", "2.250% Tax A 0.33", "6.050% Tax B 0.48", "TOTAL TAX 0.81", "11/14/2026"]
            return ReceiptReader(rules: taxEngine.rules).read(rows.enumerated().map { TextBox($0.element, x: 0.1, y: Double($0.offset) * 0.03, width: 0.8, height: 0.02) }, today: TaxDate("2027-01-01")!)
        }
        // -noTax YES opens it with no tax, city or date found. -noTaxTotal adds a total, in cents.
        if isOn, UserDefaults.standard.bool(forKey: "noTax") {
            var draft = ReceiptDraft()
            draft.items = [.init(name: "ENERGY DRINK", cents: 450, category: .general), .init(name: "SODA 20 OZ", cents: 250, category: .general), .init(name: "CANDY", cents: 300, category: .general)]
            let total = UserDefaults.standard.integer(forKey: "noTaxTotal")
            (draft.merchant, draft.totalCents, draft.doubts) = ("Corner store", total > 0 ? total : nil, [.noTax, .noPlace, .noDate])
            return draft
        }
        guard isOn, UserDefaults.standard.bool(forKey: "aiReview") else { return nil }
        var draft = ReceiptDraft()
        (draft.merchant, draft.placeID, draft.date) = ("Corner Market", "denver", TaxDate("2026-12-01"))
        draft.items = [.init(name: "CHIX THIGH", cents: 899, category: .groceries), .init(name: "TIDE PODS", cents: 1399, category: .general)]
        (draft.taxCents, draft.totalCents, draft.doubts) = (128, 2426, [.amountsFromAI, .typesFromAI])
        return draft
    }

    @MainActor static func container() throws -> ModelContainer {
        // -editTest YES keeps one wrong receipt in a file of its own, to check that edits outlast the app.
        if UserDefaults.standard.bool(forKey: "editTest") {
            let container = try ModelContainer(for: SavedReceipt.self, configurations: ModelConfiguration(url: .temporaryDirectory.appending(path: "edit-test.store")))
            if try container.mainContext.fetchCount(FetchDescriptor<SavedReceipt>()) == 0 {
                var wrong = try form("Test shop", "loveland", "2026-12-20", .general, 22_99)
                (wrong.taxCents, wrong.totalCents) = (190, nil)
                container.mainContext.insert(SavedReceipt(form: wrong))
                try container.mainContext.save()
            }
            return container
        }
        let container = try ModelContainer(for: SavedReceipt.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        if isFirstRun { return container }
        for (offset, form) in try forms().enumerated() {
            let saved = SavedReceipt(form: form)
            saved.addedAt = .now.addingTimeInterval(Double(offset))
            container.mainContext.insert(saved)
        }
        return container
    }

    private static func forms() throws -> [ReceiptForm] {
        // -months YES adds receipts spread over two years.
        if UserDefaults.standard.bool(forKey: "months") {
            return try [("2025-11-08", 80), ("2026-02-14", 140), ("2026-05-02", 60), ("2026-05-20", 210), ("2026-09-12", 95), ("2026-11-27", 320), ("2026-12-19", 180)]
                .map { try form("Store", "fort-collins", $0.0, .general, $0.1 * 100) }
        }
        // -foodAndAmmo YES adds receipts with grocery and ammunition tax.
        if UserDefaults.standard.bool(forKey: "foodAndAmmo") {
            var ammo = try form("Ranch store", "fort-collins", "2026-12-20", .ammunition, 100_00)
            ammo.feeCents[FeeCheck.exciseID] = 650; ammo.taxCents = 884; ammo.totalCents = 115_34
            // As saved before the app knew about the ammunition tax.
            var missed = ammo
            missed.merchant = "Older receipt"; missed.items[0].category = .general; missed.feeCents = [:]
            return [try form("Grocery store", "fort-collins", "2026-12-21", .groceries, 80_00), ammo, missed]
        }
        // -beer YES adds a receipt with beer and food, and the tax listed by rate.
        if UserDefaults.standard.bool(forKey: "beer") {
            var mixed = try form("Grocery store", "fort-collins", "2026-11-14", .alcohol, 8_00)
            mixed.items.append(.init(name: "Snacks", cents: 6_49, category: .groceries))
            (mixed.taxCents, mixed.totalCents, mixed.printedTaxes) = (81, 15_30, [.init(letter: "A", ratePer100k: 2250, cents: 33), .init(letter: "B", ratePer100k: 6050, cents: 48)])
            return [mixed]
        }
        // -software YES adds a subscription, which the state taxes from 2027.
        if UserDefaults.standard.bool(forKey: "software") {
            var app = try form("Online service", "fort-collins", "2026-12-05", .downloadedSoftware, 20_00)
            (app.taxCents, app.totalCents) = (0, 20_00)
            return [app]
        }
        // -fuel YES adds gas and diesel, and one with no gallons yet.
        if UserDefaults.standard.bool(forKey: "fuel") {
            func fuel(_ category: ItemCategory, _ cents: Int, _ gallons: Int?, on date: String) -> ReceiptForm {
                var f = ReceiptForm()
                (f.merchant, f.placeID, f.date, f.taxCents, f.totalCents) = ("Gas station", "loveland", TaxDate(date), 0, cents)
                f.items = [.init(name: category.title, cents: cents, category: category, gallonThousandths: gallons)]
                return f
            }
            return [fuel(.gasoline, 44_99, 12_500, on: "2026-10-16"), fuel(.diesel, 83_98, 20_000, on: "2026-12-05"), fuel(.gasoline, 40_00, nil, on: "2026-12-12")]
        }
        // -vapes YES adds vapes in two cities, one with its own tax on them.
        if UserDefaults.standard.bool(forKey: "vapes") {
            return [try form("Vape shop", "loveland", "2026-12-20", .vape, 20_00), try form("Boulder vape shop", "boulder", "2026-12-21", .vape, 20_00)]
        }
        // -tobacco YES adds cigarettes in two cities, only one of which taxes them, and cigars.
        if UserDefaults.standard.bool(forKey: "tobacco") {
            return [try form("Smoke shop", "loveland", "2026-12-20", .cigarettes, 10_00), try form("Gas station", "fort-collins", "2026-12-21", .cigarettes, 10_00),
                    try form("Cigar shop", "loveland", "2026-12-22", .tobacco, 20_00)]
        }
        // -marijuana YES adds recreational and medical marijuana. The receipts are made up.
        if UserDefaults.standard.bool(forKey: "marijuana") {
            return [try form("Recreational store", "denver", "2026-12-20", .retailMarijuana, 40_00), try form("Recreational store", "loveland", "2026-12-21", .retailMarijuana, 40_00),
                    try form("Medical store", "boulder", "2026-12-22", .medicalMarijuana, 40_00)]
        }
        // -aspen YES adds a receipt of each kind Aspen taxes differently.
        if UserDefaults.standard.bool(forKey: "aspen") {
            return [try form("Ski shop", "aspen", "2026-12-20", .general, 100_00), try form("Grocery store", "aspen", "2026-12-21", .groceries, 80_00),
                    try form("Smoke shop", "aspen", "2026-12-22", .vape, 20_00), try form("Corner store", "aspen", "2026-12-23", .cigarettes, 12_00)]
        }
        // -lakewood YES adds a receipt of each kind Lakewood taxes differently.
        if UserDefaults.standard.bool(forKey: "lakewood") {
            var mall = try form("Belmar store", "lakewood-belmar", "2026-12-22", .general, 75_00)
            mall.feeCents["lakewood-belmar-pif"] = 188; mall.totalCents = 75_00 + mall.taxAndFeeCents
            return [try form("Shoe store", "lakewood", "2027-01-02", .general, 100_00), try form("Grocery store", "lakewood", "2026-12-20", .groceries, 80_00),
                    try form("Corner store", "lakewood", "2026-12-21", .cigarettes, 12_00), mall]
        }
        // -wheatRidge YES adds a 2027 receipt from each part of the city.
        if UserDefaults.standard.bool(forKey: "wheatRidge") {
            return [try form("South store", "wheat-ridge", "2027-01-02", .general, 100_00), try form("North store", "wheat-ridge-north", "2027-01-02", .general, 100_00)]
        }
        // -stateCharges YES adds a delivery, a ride and store bags.
        if UserDefaults.standard.bool(forKey: "stateCharges") {
            var ride = ReceiptForm()
            ride.merchant = "App ride"; ride.placeID = "fort-collins"; ride.date = TaxDate("2026-12-20"); ride.taxCents = 0
            ride.items = [.init(name: "Trip", cents: 15_00, category: .ride)]
            ride.feeCents = [FeeCheck.rideID: 36, FeeCheck.driverSupportID: 7]; ride.totalCents = 15_43
            var bags = try form("Grocery store", "fort-collins", "2026-12-21", .groceries, 80_00)
            bags.feeCents[FeeCheck.bagID] = 20; bags.totalCents = 80_00 + bags.taxAndFeeCents
            return [try form("Online order", "fort-collins", "2026-12-19", .general, 45_00, delivered: true), ride, bags]
        }
        // -listedCharges YES adds a rental car, tires, paint and a prepaid phone card.
        if UserDefaults.standard.bool(forKey: "listedCharges") {
            return try [("Car rental", "2026-12-20", 120_00, [FeeCheck.vehicleRentalID: 732, FeeCheck.congestionID: 939]), ("Tire shop", "2026-12-21", 400_00, [FeeCheck.wasteTireID: 800]),
                        ("Paint store", "2026-12-22", 40_00, [FeeCheck.paintID: 115]), ("Corner store", "2026-12-23", 25_00, [FeeCheck.prepaid911ID: 223, FeeCheck.prepaid988ID: 30, FeeCheck.prepaidTDAID: 8])].map {
                var f = try form($0.0, "fort-collins", $0.1, .general, $0.2)
                f.feeCents = $0.3; f.taxCents = f.feeCents[FeeCheck.paintID] == nil ? f.taxCents : 342; f.totalCents = $0.2 + f.taxAndFeeCents
                return f
            }
        }
        // -bills YES adds a phone bill, a utility bill and a vehicle registration.
        if UserDefaults.standard.bool(forKey: "bills") {
            var phone = try form("Phone bill", "fort-collins", "2026-12-20", .general, 80_00), utility = phone, car = ReceiptForm()
            phone.feeCents = [FeeCheck.line911ID: 32, FeeCheck.line988ID: 60, FeeCheck.lineTDAID: 16, FeeCheck.local911ID: 340]; phone.totalCents = 80_00 + phone.taxAndFeeCents
            utility.merchant = "Utility bill"; utility.date = TaxDate("2026-12-21"); utility.taxCents = 0
            utility.items = [.init(name: "Electric and gas service", cents: 150_00, category: .homeEnergy)]
            utility.feeCents = [FeeCheck.energyAssistanceID: 172]; utility.totalCents = 151_72
            car.merchant = "Vehicle registration"; car.placeID = "fort-collins"; car.date = TaxDate("2026-12-22"); car.taxCents = 0
            car.feeCents = [FeeCheck.ownershipTaxID: 210_00, FeeCheck.roadSafetyID: 19_30, FeeCheck.bridgeSafetyID: 18_00, FeeCheck.electricID: 63_05, FeeCheck.electricRoadID: 26_00, FeeCheck.wildPassID: 29_00, FeeCheck.otherRegistrationID: 41_78]
            car.totalCents = car.taxAndFeeCents
            return [phone, utility, car]
        }
        // -business YES tags half of the usual receipts small business.
        let isMixed = UserDefaults.standard.bool(forKey: "business")
        return try [form("Restaurant", "fort-collins", "2026-11-14", .preparedFood, 64_00),
             form("Shoe store", "colorado-springs", "2026-11-28", .general, 120_00),
             form("Online order", "wheat-ridge", "2026-12-04", .general, 45_00, delivered: true),
             form("Furniture store", "denver", "2026-12-05", .general, 899_00, delivered: true)].enumerated().map { i, form in
                 var form = form
                 if isMixed && i >= 2 { form.isBusiness = true }
                 return form
             }
    }

    /// The tax and delivery amounts are the ones the rules expect, so nothing here is typed in by hand.
    private static func form(_ name: String, _ place: String, _ date: String, _ category: ItemCategory, _ cents: Int, delivered: Bool = false) throws -> ReceiptForm {
        var form = ReceiptForm()
        form.merchant = name; form.placeID = place; form.date = TaxDate(date); form.isDelivery = delivered; form.taxCents = 0
        form.items = [.init(name: name, cents: cents, category: category)]
        let expected = try taxEngine.breakdown(of: form.receipt!)
        form.taxCents = expected.expectedLowCents
        for fee in expected.fees { form.feeCents[fee.id] = fee.expectedCents }
        form.totalCents = cents + form.taxAndFeeCents
        return form
    }
}
#endif
