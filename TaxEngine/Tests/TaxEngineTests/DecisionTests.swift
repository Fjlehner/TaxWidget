import Testing
@testable import TaxEngine

@Test func votesMatchTheOfficialRecord() throws {
    let rules = try TaxRules.colorado()
    let law = try #require(rules.decisions?["sb21-260"]), tax = try #require(rules.decisions?["hb26-1223"])
    #expect([law.house?.yes, law.house?.no, law.senate?.yes, law.senate?.no] == [41, 24, 20, 15])
    #expect([tax.house?.yes, tax.house?.no, tax.senate?.yes, tax.senate?.no] == [36, 29, 22, 13])
    // Moved from one chamber to the other since 2021.
    #expect(law.vote(of: "monica-duran") == .yes(.house) && law.vote(of: "tammy-story") == .yes(.senate))
    #expect(law.vote(of: "rod-pelton") == .no(.house) && law.vote(of: "barbara-kirkmeyer") == .no(.senate))
    // Share a surname with someone who voted in 2021, but weren't there.
    for id in ["jamie-jackson", "ty-winter", "byron-pelton"] { #expect(law.vote(of: id) == .notInOffice) }
    #expect(tax.vote(of: "byron-pelton") == .no(.senate) && tax.vote(of: "maria-gonzalez") == .notInOffice)
    #expect(rules.decisions?["hb10-1192"]?.vote(of: "monica-duran") == nil)
}

@Test func everySeatHasItsMemberOnEachDate() throws {
    let rules = try TaxRules.colorado(), l = try #require(rules.legislature)
    func party(_ c: Legislator.Chamber, _ p: String, _ day: String) -> Int {
        l.members.filter { $0.chamber == c && $0.party == p && $0.serves(on: TaxDate(day)!) }.count
    }
    #expect(l.districts(.senate) == Array(1...35) && l.districts(.house) == Array(1...65))
    #expect([party(.senate, "D", "2027-01-10"), party(.senate, "R", "2027-01-06"), party(.house, "D", "2027-01-10"), party(.house, "R", "2027-01-10")] == [23, 12, 43, 22])
    // 24 and 11 were elected or continue; two of the 11 seats are open.
    for day in ["2027-01-11", "2027-01-12"] {
        #expect([party(.senate, "D", day), party(.senate, "R", day), party(.house, "D", day), party(.house, "R", day)] == [24, 9, 49, 16])
    }
    // Everyone serving during the 2026 vote is accounted for.
    let tax = try #require(rules.decisions?["hb26-1223"])
    #expect(l.members.filter { $0.serves(on: l.asOf) && tax.vote(of: $0.id) == .notInOffice }.map(\.id) == ["maria-gonzalez"])
}

@Test func districtsChangeHandsOnTheRightDay() throws {
    let rules = try TaxRules.colorado(), l = try #require(rules.legislature), law = try #require(rules.decisions?["sb21-260"])
    func name(_ c: Legislator.Chamber, _ d: Int, _ day: String) -> String? { l.member(c, district: d, on: TaxDate(day)!)?.name }
    #expect(name(.house, 19, "2027-01-10") == "Dan Woog" && name(.house, 19, "2027-01-11") == "Jillaire McMillan")
    #expect(name(.senate, 26, "2027-01-11") == "Jeff Bridges" && name(.senate, 26, "2027-01-12") == "Melissa Garland")
    #expect(name(.senate, 10, "2027-01-06") == "Larry Liston" && name(.senate, 10, "2027-01-07") == nil)
    #expect(name(.senate, 6, "2027-01-11") == nil && name(.senate, 22, "2027-01-11") == "Monica Duran")
    // Back in the legislature after voting on the 2021 law in the House.
    #expect(law.vote(of: "terri-carver") == .no(.house) && law.vote(of: "stephanie-vigil") == .notInOffice)
    // A saved name from an earlier version becomes its district, by chamber.
    #expect(l.district(saved: "dan-woog", .house) == 19 && l.district(saved: "19", .house) == 19)
    #expect(l.district(saved: "monica-duran", .house) == 23 && l.district(saved: "monica-duran", .senate) == 22)
    #expect(l.district(saved: "", .house) == nil && l.district(saved: "66", .house) == nil)
}

@Test func everyVoteOrLawHasADecision() throws {
    let rules = try TaxRules.colorado()
    let reasons = rules.jurisdictions.flatMap { j in j.rates.compactMap(\.reason) + j.categories.values.joined().compactMap(\.reason) }
        + (rules.deliveryFees + (rules.rideFees ?? [])).compactMap(\.reason)
    for r in reasons where r.authority.contains("voters approved") { #expect(rules.decision(for: r)?.yesHundredths != nil || rules.decision(for: r)?.kind == .voters, "\(r.title)") }
    for r in reasons where r.authority.contains("Bill") || r.authority.contains("state law") { #expect(rules.decision(for: r)?.kind == .legislature, "\(r.title)") }
}

@Test func sponsorsComeFromTheBillItself() throws {
    let rules = try TaxRules.colorado()
    let law = try #require(rules.decisions?["sb21-260"]), tax = try #require(rules.decisions?["hb26-1223"])
    // None of the 2021 law's original sponsors still serve; Ty Winter is not Faith Winter.
    #expect(Set(law.sponsors?.original ?? []) == ["stephen-fenberg", "faith-winter", "kevin-priola", "alec-garnett", "matt-gray"])
    #expect(law.sponsors?.originalNames.count == 5)
    #expect(Set(law.sponsors?.original ?? []).isDisjoint(with: try #require(rules.legislature).members.map(\.id)))
    #expect(law.sponsorship(of: "ty-winter") == Decision.Sponsorship.none && law.sponsorship(of: "jamie-jackson") == Decision.Sponsorship.none)
    #expect(law.sponsorship(of: "monica-duran") == .later && law.sponsorship(of: "dan-woog") == Decision.Sponsorship.none)
    #expect(Set(tax.sponsors?.original ?? []) == ["steven-woodrow", "andrew-boesenecker", "matt-ball", "dylan-roberts"])
    // Sponsoring a bill and voting for its final version are separate facts.
    #expect(tax.sponsorship(of: "jennifer-bacon") == .later && tax.vote(of: "jennifer-bacon") == .no(.house))
    #expect(rules.decisions?["hb10-1192"]?.sponsorship(of: "monica-duran") == nil)
}

@Test func ballotVotesNameWhoVotedNo() throws {
    let d = try #require(try TaxRules.colorado().decisions)
    #expect(d["denver-2020-2a"]?.referral?.votedNo == ["Kevin Flynn"] && d["denver-2020-2a"]?.referral?.absent == ["Chris Hinds"])
    #expect(d["colorado-springs-2015-2c"]?.referral?.votedNo == ["Helen Collins"] && d["colorado-springs-2015-2c"]?.referral?.yes == nil)
    #expect(d["larimer-2018"]?.referral == nil && d["larimer-2018"]?.placedBy != nil)
    #expect(d.values.filter { $0.placedBy == "a citizen petition" }.allSatisfy { $0.referral == nil })
}

@Test func everyVoterIsNamed() throws {
    let rules = try TaxRules.colorado(), history = try #require(rules.seatHistory), law = try #require(rules.decisions?["sb21-260"])
    #expect(law.vote(of: "kevin-priola") == .yes(.senate) && law.vote(of: "kerry-donovan") == .no(.senate))
    #expect(law.vote(of: "dominique-jackson") == .yes(.house) && law.vote(of: "faith-winter") == .yes(.senate))
    // Everyone who voted in 2021 held a seat in that chamber that year.
    for (chamber, call) in [(Legislator.Chamber.house, law.house), (.senate, law.senate)] {
        let call = try #require(call)
        for id in call.votedYes + call.votedNo { #expect(history.terms(of: id).first { $0.year == 2021 }?.chamber == chamber, "\(id)") }
    }
    // Left the House after voting for the 2026 law.
    #expect(rules.decisions?["hb26-1223"]?.vote(of: "manny-rutinel") == .yes(.house))
    #expect(rules.taxLaws.map(\.name) == ["House Bill 26-1223", "House Bill 25-1154", "House Bill 24-1349", "Senate Bill 24-075", "Senate Bill 24-184", "Senate Bill 24-123", "House Bill 21-1162", "House Bill 21-1105", "Senate Bill 21-249", "Senate Bill 21-154", "Senate Bill 21-260", "House Bill 20-1427", "House Bill 20-1293", "Senate Bill 18-088", "Senate Bill 17-267"] && rules.taxLaws.allSatisfy { $0.summary != nil })
}

@Test func everySeatHasAMemberEveryYear() throws {
    let history = try #require(try TaxRules.colorado().seatHistory)
    for year in 2019...2026 {
        let terms = history.people.flatMap(\.terms).filter { $0.year == year }
        #expect(Set(terms.filter { $0.chamber == .senate }.map(\.district)) == Set(1...35), "\(year)")
        #expect(Set(terms.filter { $0.chamber == .house }.map(\.district)) == Set(1...65), "\(year)")
    }
    // The 2019 file lists him by the Senate seat he took in 2021.
    #expect(history.terms(of: "larry-liston").last.map { [$0.year, $0.district] } == [2019, 16] && history.terms(of: "larry-liston").last?.chamber == .house)
    // Changed parties between sessions.
    #expect(history.terms(of: "kevin-priola").first?.party == "D" && history.terms(of: "kevin-priola").last?.party == "R")
}

@Test func seatRecordsSeparateCurrentPastAndOldDistricts() throws {
    let rules = try TaxRules.colorado()
    func seat(_ c: Legislator.Chamber, _ d: Int, _ day: String) throws -> SeatRecord { try #require(rules.seatRecord(c, district: d, on: TaxDate(day)!)) }
    let before = try seat(.house, 19, "2026-12-28"), after = try seat(.house, 19, "2027-01-11")
    #expect(before.current?.id == "dan-woog" && before.past.map(\.id) == ["jennifer-parenti"])
    // He held another seat before 2023, which counts in his own record only.
    #expect(before.current?.terms.map(\.year) == [2026, 2025, 2022, 2021] && before.beforeNewDistricts.map(\.id) == ["tim-geitner"])
    #expect(after.current?.name == "Jillaire McMillan" && after.current?.terms == [])
    #expect(after.past.map(\.id) == ["dan-woog", "jennifer-parenti"] && after.past.first?.terms.map(\.year) == [2026, 2025])
    // Open seat, a member who left too soon to be listed, and one who returns.
    #expect(try seat(.senate, 6, "2027-01-11").current == nil && seat(.senate, 6, "2027-01-11").past.first?.id == "cleave-simpson")
    #expect(try seat(.house, 32, "2027-01-11").past.first?.id == "maria-gonzalez")
    #expect(try seat(.house, 16, "2027-01-11").current?.terms.map(\.year) == [2024, 2023])
    #expect(try !seat(.house, 16, "2027-01-11").past.contains { $0.id == "stephanie-vigil" })
}

@Test func everyStateChargeHasItsLawAndVotes() throws {
    let rules = try TaxRules.colorado()
    let laws = [FeeCheck.deliveryID: "sb21-260", FeeCheck.rideID: "sb21-260", FeeCheck.bagID: "hb21-1162", FeeCheck.driverSupportID: "sb24-075", FeeCheck.exciseID: "hb24-1349",
                FeeCheck.vehicleRentalID: "sb09-108", FeeCheck.congestionID: "sb24-184", FeeCheck.wasteTireID: "sb24-123", FeeCheck.paintID: "sb14-029",
                FeeCheck.prepaid911ID: "hb20-1293", FeeCheck.prepaid988ID: "sb21-154", FeeCheck.prepaidTDAID: "hb25-1154",
                FeeCheck.line911ID: "hb20-1293", FeeCheck.line988ID: "sb21-154", FeeCheck.lineTDAID: "hb25-1154", FeeCheck.energyAssistanceID: "hb21-1105", FeeCheck.roadSafetyID: "sb09-108",
                FeeCheck.bridgeSafetyID: "sb09-108", FeeCheck.electricID: "hb13-1110", FeeCheck.electricRoadID: "sb21-260", FeeCheck.wildPassID: "sb21-249"]
    // These three come from laws older than the rules, so their votes aren't known.
    let older: Set = [FeeCheck.local911ID, FeeCheck.ownershipTaxID, FeeCheck.otherRegistrationID]
    #expect(Set(laws.keys).union(older) == Set(FeeCheck.names.keys))
    for id in older { #expect(rules.law(behind: id)?.reason.decision == nil && rules.law(behind: id)?.note?.contains("not confirmed") == true) }
    for (id, law) in laws {
        let reason = try #require(rules.law(behind: id)?.reason)
        #expect(reason.decision == law && (rules.decision(for: reason)?.house != nil) == !["sb09-108", "hb13-1110", "sb14-029"].contains(law))
    }
    #expect(rules.law(behind: "centerra-pif") == nil)
    let rides = try #require(rules.decisions?["sb24-075"])
    #expect(rides.vote(of: "monica-duran") == .yes(.house) && rides.sponsorship(of: "meghan-lukens") == .later && rides.sponsorship(of: "naquetta-ricks") == .later)
    #expect(rides.vote(of: "marc-snyder") == .no(.house) && rides.vote(of: "steven-woodrow") == .excused(.house) && rides.vote(of: "stephen-fenberg") == .yes(.senate))
}
