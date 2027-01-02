# TaxWidget: first-version spec

Draft, December 27, 2026

## The idea

Scan a receipt and see which governments and districts got your tax money, what each one charged, and whether the amount was right. Over time, see your totals by jurisdiction and by type of tax.

**Who it's for (assumed):** Colorado shoppers and small businesses curious or annoyed about what they pay. It isn't expense tracking or tax filing: a receipt can be tagged small business only to total its taxes separately.

## The central problem

Most receipts print one combined tax line. The breakdown usually is not on the paper, so TaxWidget has to work it out:

1. Read the store address, date, line items, tax and fee lines from the receipt.
2. Find the jurisdictions for that address: state, county, city, special districts.
3. Load the rates and exemptions in force **on the receipt date**.
4. Split the printed tax across jurisdictions and compare it with the expected tax.

Example: $100.00 of fully taxable goods in Denver, at 2026 rates.

| Recipient | Rate | Tax |
|---|---|---|
| State of Colorado | 2.90% | $2.90 |
| City and County of Denver | 5.15% | $5.15 |
| Special districts (RTD 1.00%, SCFD 0.10%) | 1.10% | $1.10 |
| **Total** | **9.15%** | **$9.15** |

Every figure is labeled **Printed** (read from the receipt) or **Calculated** (worked out by the app). If the numbers don't reconcile, the app says so rather than forcing a fit.

## What changes in 2027

| Change | Date | Detail | Source |
|---|---|---|---|
| Front Range Passenger Rail tax | **July 1, 2027** | New 0.333%. Moved from January 1; many websites still show the old date | [DOR rates][1], [DOR FAQ][2] |
| Software, including apps and software used online | January 1, 2027 | Taxed by the state and by local taxes the state collects, however it is delivered. Custom software and individually negotiated licenses stay exempt. Rules are still being written | [HB26-1223][3], [DOR guide, Oct 2026][4] |
| New fire district taxes | January 1, 2027 | Eight, including West Metro 0.75%, Evergreen 0.89%, Adams County 1.00%, Estes Valley 0.50% | [DOR rates][1] |
| Other new taxes | January 1, 2027 | Kiowa County 1.50%, Sugar City 2.00%, Yampa Valley transportation 0.50% | [DOR rates][1] |
| Larimer County | January 1, 2027 | New rate 1.35% (DOR); up from 1.05% (secondary source) | [DOR rates][1], [rate tracker][5] |
| Wheat Ridge | January 1, 2027 | City rate 3.5% to 4.5%. Voters approved it in November | [DOR rates][1] |
| Pueblo | January 1, 2027 | City rate 3.867% | [DOR rates][1] |
| Road Usage Fee on gas | July 1, 2027 | 6¢ to 7¢ a gallon. A 2026 law ([HB26-1430](https://leg.colorado.gov/bills/HB26-1430)) would have cut it to 4¢ in January, but only if voters passed a road funding initiative, which was [withdrawn](https://castlerock.org/wp-content/uploads/2026/09/November-2026-Statewide-Ballot-Measures-Finalized.pdf) | [DOR fuel rates](https://tax.colorado.gov/fuel-tax-and-fee-rates) |

Already in force:

- **Retail delivery fee:** $0.31 per delivery through June 2027, made up of six separate fees ([DOR][6]).
- **Firearms and ammunition excise tax:** 6.5%, since April 2025 ([DOR][7]). It is levied on the vendor, so it may not appear as its own line.

## A timely feature: overcharge check

Because the rail tax was delayed late, some stores may start charging it on January 1 anyway. The state says those stores should stop and refund customers. A Denver receipt taxed at about 9.48% instead of 9.15% before July 1 is a likely case, and TaxWidget can flag it.

Wording stays careful: "This looks higher than expected," never "you were overcharged." On small purchases, rounding hides a 0.333% difference, so the check only fires when the gap exceeds rounding error.

## "Why am I paying more?"

For a receipt, or for all spending over a period, show:

> You paid **X** more than **Y** years ago because of **Z**, brought about by **[reason]**.

Example: "You paid 25¢ more on this $100 purchase than in 2025 because of Larimer County's 0.25% early childhood tax, approved by voters in 2025."

How it works:

- **X** is today's tax minus the tax on the same items at the same prices under the old rates. This isolates tax changes from price changes, and the app should say so.
- **Z** is each rate that changed between the two dates, listed separately. Decreases and expired taxes show too.
- **Reason** is a short neutral statement of what authorized the change (ballot measure, bill, or council vote), what the money is for, the vote result if known, and a source link. If no source is found, the app says "reason not confirmed."

**How far back:** the goal is 2008 for every city. Users can pick any start date, so they can compare against any year or administration. A receipt starts on the year before it.

| Place | Goes back to |
|---|---|
| Denver, Fort Collins, Loveland, Colorado Springs, Wheat Ridge, Lakewood, Boulder, Longmont, Aspen, Greeley, Windsor, Aurora, Centennial, Arvada, Westminster, Thornton, Pueblo | 2008 |
| Denver Premium Outlets in Thornton | 2025 |
| Pueblo Crossing in Pueblo | 2026, because the start of its fee isn't confirmed |
| Lakewood shopping centers | 2015 (Lamar Station 2024, Cafarelli 0.4% stores 2026) |
| Centerra shopping area in Loveland | 2024, because the start of its retail sales fee isn't confirmed |

Rates through 2019 come from the state's [History of Local Sales/Use Taxes][9] (DR 1250). It lists every Colorado city and district, so it can seed statewide coverage.

**Groceries and ammunition:**
- When a receipt prints what each tax was charged on ("$12.97 @ 2.25%"), those lines decide which items are groceries. They also fill in a price that couldn't be read.
- Tax on groceries is shown on its own line, with who charged it.
- Colorado's 6.5% Firearms and Ammunition Excise Tax (its title in state law, C.R.S. 39-37) began April 1, 2025 (House Bill 24-1349, then Proposition KK). The app finds it by name, or by an amount that is 6.5% of the items.
- The state doesn't say whether sales tax applies on top of that tax, so the app goes by which amount the receipt fits.
- The seller owes that tax by law. It is only counted when the receipt shows it.
- The law, its alleged purpose and the votes on it are always shown beside every state charge (ammunition, delivery, ride, store bag and driver support), whatever year is picked. They aren't repeated under "What changed".
- A bag charge counts as a fee, not an item.
- Each tax or charge is grouped by the state's own word for it: excise tax, Specific Ownership Tax, fees, DSO funding, surcharges, charges or assessments (`ChargeKind`). The apps have no label of their own, such as "state charges". Headings for many receipts shorten this to taxes, fees, surcharges and other charges.

**Boulder and Longmont:**
- Both include Boulder County's tax, which rose from 0.65% to 1.335% since 2008. It is scheduled to fall in 2028 and 2029.
- Both cities tax groceries. The county doesn't.
- Boulder restaurant food costs 0.15% more. The state's history dates the 4.01% rate to July 2016, but it equals the regular rate plus that tax from January 2015, so the app uses 2015.
- When one county tax replaced another at the same rate (2020 and 2025), the app lists both.
- Renewals of a city tax at the same rate aren't listed.
- A Boulder mailing address can be outside the city, and a small part of Longmont is in Weld County. The app assumes the city and Boulder County.

**Aspen:**
- Total 10.35% since January 2026, up from 9.3%: state 2.9%, [Pitkin County 3.6%, city 2.7%, RFTA 0.4%, Aspen Fire 0.5%, early childhood 0.25%](https://aspen.gov/1389/State-County-and-Local-Sales-and-Use-Tax). None of it changes in January 2027.
- Groceries are taxed 6.3%: the [city](https://aspen.gov/DocumentCenter/View/14816/Exhibit-A---Chapter-2332---Sales-Tax-Changes-PDF) and the [county](https://spl.cde.state.co.us/artemis/revserials/rev914internet/rev914202601internet.pdf) don't exempt them. Residents can apply to the city for a yearly food tax refund, which the app doesn't count.
- Aspen's Tobacco and Nicotine Product Tax is 40% on everything but cigarettes, which are charged per pack ($3.80 in 2026, 10 cents more each year until $4.00 in 2028).
- Aspen's 20 cent bag charge is accepted. The Colorado Supreme Court ruled in 2018 that it is a fee, not a tax.
- "Aspen" is also a common street and store name, so the scanner only accepts it where a city name would be.
- Aspen addresses can be outside the city limits. The app assumes the city.
- Not confirmed: how stores print the tobacco taxes, vote counts for the 2007 and 2012 city measures and the 2008 RFTA measure, and the 2025 early childhood count (sources disagree).

**Wheat Ridge from 2027:**
- West Metro Fire's new 0.75% sales tax covers the city south of Clear Creek ([district map](https://www.westmetrofire.org/files/bdcab698f/district+map+12.26.pdf)). Arvada Fire serves the north, and that part doesn't pay it. The total is 9.75% in the south and 9% in the north. From July, the rail tax adds 0.333% to both.
- Voters passed Ballot Issue 7C with [61.31%, 87,375 to 55,134](https://www.westmetrofire.org/files/117e83ae5/West+Metro+Fire+Protection+District+Certified+Election+Results+-+Ballot+Issue+7C.pdf), the certified count. The board's own vote to put it on the ballot wasn't found.
- [Groceries, home energy, diapers, period products and recreational marijuana are exempt](https://tax.colorado.gov/sales-tax-rate-changes), among others.
- The app assumes the south. If the printed tax only fits the north, it picks "Wheat Ridge (north of Clear Creek)". It can also be picked by hand.
- This works through June 30, 2027, the last date the app's rates are checked for. When that date is moved forward, it works for later receipts too.
- If a store charges the wrong part's tax, the app picks the wrong part and doesn't flag it.

**Lakewood:**
- The total is [7.5%](https://www.lakewoodco.gov/Local-Government/Departments/Finance/Business-Licensing-Tax/Sales-Use-Tax) in 2026 and 8.25% from January 2027, when West Metro Fire's 0.75% starts. The city's own rate has been 3% since 2006. Voters [rejected 3.5% in November 2026](https://keatingresearch.com/local-ballot-measures/colorado-2026/).
- The council ended the city's 3% grocery tax after a citizen petition. The [city says it ended January 1, 2009](https://ngazette.com/wheat-ridge-among-few-area-cities-with-grocery-food-tax/) and credits a citizens' vote; [another report](https://completecolorado.com/2023/07/08/food-tax-repeal-voter-approval-urban-renewal-on-loveland-ballot/) says the council repealed it instead of holding one, and the city code lists council ordinances from 2008. The app says the council.
- The council [ended the cigarette exemption](https://lakewoodspeaks.org/items/541) in 2021. The ordinance took effect 30 days after publication, about April 24. The exact day isn't confirmed.
- Recreational marijuana gets the regular 3%. Voters rejected a special tax in 2021.
- [Seven centers](https://www.lakewoodco.gov/Local-Government/Departments/Finance/Business-Licensing-Tax/Public-Improvement-Fees-PIF) add a Public Improvement Fee, which is itself taxed: Belmar 2.5% (city tax drops to 1%), Colorado Mills, the Promenade and Denver West 1.4%, Cafarelli 1.4% or 0.4%, Creekside 1.5%, Lamar Station 1%. The fee on the receipt tells the app which one.
- Not covered: the 0.43% road district at Marston Park and Belleview Shores, and any Lakewood address outside West Metro Fire's boundary. Not confirmed: whether Creekside and Lamar Station charge their fee on groceries.

**Greeley, Windsor, Aurora, Centennial, Arvada, Westminster, Thornton and Pueblo:**

| City | Total in late 2026 | Changes since 2008 besides the stadium tax ending | From January 2027 |
|---|---|---|---|
| Greeley | 7.01% | +0.65% streets (2016) | No change found |
| Windsor | 6.55% Weld, 7.6% Larimer | +0.75% recreation center (2015), -0.55% and +0.25% open space (2023), plus Larimer County's changes | Weld none, Larimer 7.9% |
| Aurora | 8% Arapahoe, 8.5% Adams, 8.75% Douglas | None on general goods | No change found |
| Centennial | 6.75% | None | No change found |
| Arvada | 7.96% Jefferson, 8.21% Adams | None | No change found |
| Westminster | 9% Adams, 8.75% Jefferson | +0.4% paramedics and streets (2026) | No change found |
| Thornton | 8.5% | None | No change found |
| Pueblo | 7.6% | +0.2% police (2018) | 7.767%, for the zoo |

- **Rail tax from July 2027:** [Senate Bill 26-172](https://leg.colorado.gov/laws/session-laws/SB26-172/153/download) lists the cities in the rail district. Arvada, Centennial, Pueblo and Westminster are in it. Greeley, Windsor, Aurora, Thornton and Aspen are not. A city can still choose to join.
- **County lines:** the app assumes Weld for Windsor, Arapahoe for Aurora, Jefferson for Arvada and Adams for Westminster. If the printed tax only fits another county, it picks that one. On small receipts the amounts can be too close to tell apart.
- **Groceries:** taxed by Greeley (3.46%), Windsor, Arvada, Westminster and Thornton. Not taxed by Aurora, Centennial and Pueblo.
- **Cigarettes:** Aurora has taxed them since December 2019 and Westminster since January 2021. Centennial, Thornton and Pueblo don't. The rule for Greeley, Windsor and Arvada wasn't found, so the app says it isn't confirmed.
- **Marijuana:** Aurora adds 5% and Thornton adds 5%, medical included.
- **Shopping centers:** Denver Premium Outlets charges a 2.4% Public Improvement Fee with a 2.35% city tax. Pueblo Crossing charges 0.5%.
- **City names:** most of these are also street and store names, so the scanner accepts them only where a city name would be.
- **Rejected in November 2026:** Greeley 0.6%, Centennial 1%, three in Aurora, and Pueblo's 0.25% fire tax.
- **Dates worked out, not found:** Pueblo's police tax (January 2018), Aurora's marijuana tax at 4% (January 2018; it was between January 2017 and then) and 5% (June 17, 2020; 30 days after the May vote), and Thornton's marijuana tax (January 2017).
- **Not confirmed:** vote counts for Windsor 2014 and Thornton 2016, any special marijuana tax in the City of Pueblo, the start of Pueblo Crossing's fee, new Adams County fire district taxes at the edges of Thornton and Westminster, and the part of Thornton in Weld County.

**Tone:** the app states what changed, who approved it, and what it pays for. Decreases get the same treatment as increases. It leaves the judgment to the user.

**Known gap:** the rules treat all groceries alike. Whether candy and soft drinks were taxed differently in some years still needs checking.

## Personal and small business (December 31, 2026)

- **The tag.** Every receipt is personal or small business, set on the "Check the receipt" screen. It's stored as `isBusiness` only when true, so receipts and backups from before this count as personal, and either app opens the other's backups.
- **The filter.** "Receipts: Both, Personal or Small business" is on the home page, Month by month, What each tax cost you, Thank your politicians and the home screen widget. In the app it stays hidden until a receipt is tagged small business, and each page starts with the choice made on the page before it.
- **Images.** With Small business chosen, or on a tagged receipt, the images say "my small business" instead of "me", count "small business receipts", and add closing lines such as "I was only going to spend it on payroll."
- `ReceiptUse.swift` in the engine holds the names, the filter, the image wording and the closing lines for both apps.
- **iPhone widget settings are saved as text.** In the iOS 26.5 simulator, a choice declared as an `AppEnum` was saved but the widget got the default, so Edit Widget did nothing. It worked on 27.3. TestFlight build 0.1 (1) still has this for "Show".
- **Not split:** the estimate of what a coming change would add, on Tax changes, still uses all receipts.

## All of Colorado (December 31, 2026)

- **What was added.** 423 places: every city, town and unincorporated county area in the state's rate tables that the app didn't have, plus the parts of a city or county that pay different taxes. That brings in 324 more taxes: counties, cities, and transit, health, fire, ambulance, housing, metropolitan and local improvement districts.
- **Where it comes from.** The Department of Revenue's ten [Jurisdiction Codes & Rates](https://tax.colorado.gov/how-to-look-up-sales-use-tax-rates) tables (January 2022 to December 2026), its [changes for January 2027](https://tax.colorado.gov/sales-tax-rate-changes) and publication DR 1002. `TaxEngine/Tools/build_statewide.py` turns them into `statewide.json`, which `Statewide.swift` adds to the rules. It compares every place's total with the state's for each half-year and prints any that differ. The rows that differ are rounding in Louisville, Superior and Lone Tree, and one-off figures that look like slips in the state's tables, such as two fire districts swapped in Pitkin County. For those the app uses the rate from the half-years around them. Not confirmed: Monument's part in the transit district, which the state shows at 3% instead of 3.5% from July 2022 to June 2024.
- **History.** These places start in 2022. The cities researched by hand still go back to 2008, and only they show who approved a local increase and why. Everywhere else says "Reason not confirmed".
- **Exemption letters.** The state gives each government letters for what its sales tax leaves out. An item type with a letter is taxed or not by that list and date. "Each tax and its exemptions", on the Tax changes page, shows every tax in a place with its rate and letters. The state's own list never covers cities that collect their own tax, so those say "Contact for exemptions (W)" and their share of lettered goods counts as not confirmed.
- **Item type names** are the Department of Revenue's. Saved receipts keep their types, because only the names shown changed.
- **Trucks (H)** were taxed from January 1 to July 31, 2025.
- **Corrected:** Adams County didn't tax retail marijuana in 2025 and 2026. The app had counted its 0.75% there.
- **Scanning.** Many towns are named after common words, such as Eagle, Golden and Center, so the scanner takes a town only right before "CO" or "Colorado". Unincorporated communities that aren't in the tables have to be picked by county.
- **Not included:** lodging taxes, city marijuana, tobacco and restaurant taxes outside the cities researched by hand, and shopping center charges the app didn't already have. The edges of some fire districts aren't confirmed (West Metro in Edgewater, Morrison and Golden; Hotchkiss in Crawford; Clifton), so both versions can be picked.

## Bills, rentals and registrations (January 1, 2027)

These are in `listedCharges` in `colorado.json`. The app reads them from the receipt or the person adds them by hand, and it checks the amount where the state publishes one. Each has its law, alleged purpose and votes where records exist. They have only been tested with made-up bills.

- **Stores and rentals:** the [daily vehicle rental and congestion impact charges](https://tax.colorado.gov/motor-vehicle-daily-rental-fee), [waste tires](https://cdphe.colorado.gov/hm/wastetires), [paint](https://www.paintcare.org/fee-increase-in-colorado/) and [prepaid phone cards](https://tax.colorado.gov/prepaid-wireless-charge). Individual votes on the 2009 rental car law and the 2014 paint law are not confirmed.
- **Phone bills:** the [state and local 911, 988 and disability access surcharges](https://puc.colorado.gov/telecom-surcharges-consumer-information). Local 911 amounts differ by area, so the app doesn't check those.
- **Utility bills:** the Energy Assistance System Benefit Charge.
- **Vehicle registrations:** [ownership tax, road and bridge safety surcharges, and electric vehicle charges](https://dmv.colorado.gov/taxes-and-fees), plus the [Keep Colorado Wild Pass](https://cpw.state.co.us/keep-colorado-wild-pass).

## Tax lines and alcohol (January 1, 2027)

- **Sales tax listed by rate.** Some stores print lines such as "Tax A" and "Tax B". The app keeps the letter, rate and amount, and works out what each was charged on and who got it (`PrintedTaxes.swift`). Stores do it two ways: food's rate on everything plus the rest of the rate on other goods, or one full rate for each kind. The lines are shown only when they add up to the sales tax, and explained only when the items fit.
- **Alcohol.** The state doesn't count it as food for home consumption, so it pays the full sales tax rate. In Fort Collins in 2026 that is 8.3%, against 2.25% for groceries. The scanner goes by the name or an "Age Restricted" line, and asks the person to check when it has only that line.
- **Liquor Tax.** The state's [Liquor Tax](https://content.leg.colorado.gov/agencies/legislative-council-staff/liquor-tax) is 8¢ a gallon on beer and hard cider, 8.33¢ a liter on most wine and 60.26¢ a liter on spirits. The maker or the first Colorado business to receive it pays. Receipts don't show the volume, so the app names it without an amount and leaves it out of totals.

## How legislators got their seats (December 31, 2026)

Vote boxes say whether a legislator was elected or appointed, and how many votes they last won by (`seatRecords` in `colorado.json`). Margins come from the Secretary of State's official results, which the app covers from 2018.

## Learned from the first real receipts

- **Fees that look like taxes.** Centerra in Loveland adds a 1.25% public improvement fee and a 1% retail sales fee. They are not taxes, but they are taxed. The app shows them separately, and the city's own rate is lower there (1.75% instead of 3%).
- **The city name isn't enough.** Two Loveland addresses can have different rates, so scanning must recognize fee areas.
- **Stores use old rates.** One 2026 restaurant receipt matches the 2025 rate. The app flags this as lower than expected.
- **Use the date printed on the receipt,** not the photo's date. They were months apart on one receipt.

- **A tax no receipt shows.** Colorado's [Nicotine Products Tax](https://tax.colorado.gov/nicotine-products-tax-guide) (C.R.S. 39-28.6) is 56% of the manufacturer's list price, going to 62% on July 1, 2027. The distributor pays it, so it is inside the shelf price. The app names it, shows its law and votes, and gives the usual upper limit, but never adds a guess to a total. Products the FDA has authorized as modified risk, including [20 Zyn pouches](https://www.fda.gov/tobacco-products/ctp-newsroom/fda-authorizes-20-zyn-nicotine-pouches-be-marketed-specific-modified-risk-claim) since June 30, 2026, pay half the rate, which the app mentions but doesn't work out.
- **Cigarettes and tobacco.** The [Cigarette Tax](https://tax.colorado.gov/cigarette-tax-guide) is $2.24 a pack, going to $2.64 on July 1, 2027. The [Tobacco Products Tax](https://tax.colorado.gov/tobacco-products-tax-guide) (cigars, chew, snuff) is 56% of the list price, going to 62%. Both are hidden in the price and shown like the nicotine tax. Sales tax on cigarettes is [state, RTD and SCFD only](https://tax.colorado.gov/cigarette-retailers), except in Fort Collins, which has charged its own since June 26, 2022. Loveland's exemption follows from the state exemptions its code adopts; Longmont's from its tax return.
- **Boulder's vape tax.** Boulder adds [40% on electronic smoking devices](https://bouldercolorado.gov/tax-rates-types) at the register, on top of sales tax, but not on nicotine pouches. That is why vapes and pouches are separate item types. No local vape tax was found for the other covered cities.
- **Marijuana.** The state's [Retail Marijuana Sales Tax](https://tax.colorado.gov/marijuana-sales-tax) is 15% (10% from 2014 until July 2017, when it was raised and the regular 2.9% state sales tax ended). City, county, RTD, SCFD and Pikes Peak RTA sales taxes are added. Cities with their own extra tax: Denver 5.5%, Colorado Springs 5%, Loveland 5%, Boulder 3.5%, Longmont 3%. Fort Collins has none, and none was found for Wheat Ridge. A separate [Retail Marijuana Excise Tax](https://tax.colorado.gov/marijuana-excise-tax) of 15%, paid by the grower, is hidden in the price and shown without a guessed amount. Medical marijuana has only regular sales tax. The scanner accepts taxes up to 30% on marijuana receipts and uses the printed tax to tell which items are marijuana. Tested with made-up receipts only.
- **Rides.** Uber and Lyft receipts have no sales tax line but do carry Colorado's [ride fee](https://tax.colorado.gov/prearranged-ride-fee) (36¢ from July 2026 to June 2027). The state doesn't generally tax services. How each city treats rides isn't confirmed.
- **Crooked or misread scans.** The reader uses the receipt's own arithmetic to straighten rows and catch misread digits, and says when it corrected something.
- **No tax line.** The review screen asks for the tax right under the city and date. If the total minus the items and fees fits the rates, that amount is filled in. Otherwise one tap uses an estimate from the rates for that city and date, or records that no tax was charged. An estimate follows later edits and is labeled as one in the receipt list and on the receipt.
- **Misread tax.** If the total and the official rates agree on a tax one easily misread digit away, the scanner corrects it and says so. If a tax doesn't fit the rates and no total confirms it, the review screen shows the expected amount and asks the person to compare. A tax the total confirms is never changed or questioned there, since the store may really have charged it.
- **Apple's on-device model.** On iPhones with Apple Intelligence (iOS 26 or later) it suggests item types and the store name, and re-reads amounts when the rules can't make them add up. Item types must fit the receipt's tax, or come within 5% of it. Amounts must be printed on the receipt and add up to its total. It never supplies tax rates. Nothing leaves the phone. Other iPhones, late answers and failed checks fall back to the rules.

- **Headline amount.** Lists and totals show sales tax plus fees, with the two listed separately underneath, so a ride with no sales tax doesn't look like nothing was charged.

- **What the money is for.** Labeled "Alleged Purpose" everywhere in the app.
- **The word "fee".** The app shows it struck out and followed by "tax", except in names used by official government sources (Retail Delivery Fee, Prearranged Ride Fee, Public Improvement Fee, Retail Sales Fee). This is only for charges the government formally calls a fee. Anything it calls a tax, such as the ammunition excise tax, is shown plainly as a tax and never grouped with fees. The word is left out when a receipt has no fees. Uber's "Driver Support Organization Fee" is shown as "Driver Support Organization (DSO) Funding" on its own line. The state labor department's guidance (INFO #23B, November 14, 2025) calls it "DSO Funding" and the companies' payments "TNC Contributions", and [Senate Bill 24-075](https://leg.colorado.gov/bills/SB24-075) calls it a "per-trip amount"; none calls it a fee or a tax. It still counts in the total. Text read from a receipt stays as printed. The calculations still keep these charges apart from sales tax.

- **Home Screen widget.** It shows all time, this month or this year, picked with Edit Widget; all time is the default. A month or year with no receipts says so rather than showing $0.00. Small shows the total of sales tax plus fees; medium adds who got it. The app hands the widget totals only (no stores, dates or items) through the iPhone's keychain, because an app group would need to be registered in the Apple developer account.

- **Who voted for it.** Each change shows how it was decided. For state laws: the House and Senate totals, the governor who signed it, and how the person's own two legislators voted (picked from a list, no address). For ballot measures: the result and who put it on the ballot, where known. The person's own legislators come first, and a yes vote gets a red panel and badge; a no vote is shown plainly. If a legislator wasn't in office for a vote, or the seat is open now, the app shows who held that district then and how they voted, and says when the lines have been redrawn since. Every total links to its record. State laws also show the original sponsors (named on the bill as introduced) and whether the person's legislators sponsored it, signed on later, or neither. Ballot measures show how the council or board voted to put them on the ballot, naming anyone who voted no or was absent, from published reports. The person picks districts, so the choice carries over to whoever holds the seat. The list switches by date to the members elected in November 2026 (January 11, 2027; Senate District 26 on January 12). Senate Districts 6 and 10 show as open until replacements are added.
- **Voting records.** Each chosen district has a page: the current member, then past members since the 2023 map, then members for the old district with the same number, marked as covering a different area. Each person shows their sessions in the seat and their votes on the state tax laws in the app.
- **Seat history.** The rules file lists who held each legislative seat in 2019–2026 (`seatHistory`). It was first compiled from the Colorado Liberty Scorecard's yearly files. Its scores aren't used.
- **Backup and restore.** "Back up and restore" at the bottom of the home screen saves every receipt, with the person's city and districts, to a readable JSON file they place themselves. It has no photos and no password. Restoring adds only receipts that aren't already there, all or none, and refuses damaged files or ones from a newer version. An empty app offers "Restore a backup" too.
- **Public pages.** TaxWidget-privacy has a separate policy and app page for each version: `PRIVACY-iOS.md`, `README-iOS.md`, `PRIVACY-Android.md` and `README-Android.md`. `README.md` points to all four. The iOS app links to the repository itself, the Android app to `PRIVACY-Android.md`, so keep that name.
- **iOS privacy policy.** Public at https://github.com/Fjlehner/TaxWidget-privacy and linked from the home screen, with or without receipts. Update each version's policy whenever what that app stores or sends changes.
- **Release builds.** One version and build number for the app and both extensions, at the top of `TaxWidget/project.yml`. Raise the build number for every upload. Each part has a `PrivacyInfo.xcprivacy`: no tracking, no data collected, and saved settings (reason CA92.1) in the app only. The app declares no non-exempt encryption. Update these if the app ever goes online.
- **App ID.** `com.flehnerz.COtaxwidget` since December 30, 2026 (before that, the placeholder `com.example.taxwidget`). The widget and share sheet add `.widget` and `.share`. Version 0.1 (build 1) was uploaded to App Store Connect on December 30, 2026, so the ID is now permanent. Each upload needs a higher build number than the last.
- **Totals by month:** the home screen total can be switched from all time to any month or year that has receipts, and the receipts below follow it. "Month by month" charts a year and opens any month. Months go by the date on the receipt; receipts with no date count only in the all-time total.
- **What each tax cost you:** for all time or any month or year, each tax and charge added since 2008 with what it cost across the receipts, its law, alleged purpose and votes, most expensive first. Below come shopping center charges, what the older rates still cost (from 2008, or from 2024 at Centerra, where the records begin later), and anything that couldn't be tied to a law. The lines add up to the total. It can be shared as a set of images, signed like the thank-you images: the total first, then three taxes to a page. The set names the most expensive six taxes, or any the person picks, with who approved each. The rest are added together so the images still add up. They never show stores, dates or items; a month or year appears only as "in one month" or "in one year".
- **Upcoming changes:** the home screen lists every tax change on the next date for the person's city, which is the one on most of their receipts unless they pick another. It opens a list of the year's changes with amounts, laws, alleged purposes and votes, the sales tax on $100 after each date, and what their own receipts would cost at the later rates. From November the list moves to the next year. It covers sales tax, gas, delivery, app rides, cigarettes, tobacco and nicotine, but not income or property tax. The delivery and ride amounts for July 2027 aren't published yet; the state must do so by April 15.
- **Reminders:** off until turned on. The iPhone schedules them itself, a week before and the day before each date, at 9 AM. They use only official names, because a notification can't strike out a word.
- **Fuel receipts (both apps):** the reader finds the gallons and price per gallon that multiply to the amount paid, so labels that land on the wrong line don't matter. Gas and diesel are item types with a gallons field, which is required. Seven per-gallon charges (`fuelTaxes` in the rules) are calculated from the gallons, never printed, and count in totals, comparisons and reports. The state calls the excise tax a tax and the Environmental Response Surcharge a surcharge, so only the four official fees count as fees. The surcharge's rates before 2019, and the votes on it and on the state excise tax, are not confirmed. Rates come from the [state's table](https://tax.colorado.gov/fuel-tax-and-fee-rates); a linked state sheet shows a lower surcharge for July 2024 to June 2026, and the table is used.
- **First-run guide:** seven short pages, shown once when there are no receipts, skippable, and reopened from Your legislators. It covers the gas, delivery, app-ride and store-bag charges the legislature added since July 2022, a yearly estimate from the person's own numbers, their city's sales tax change and lost buying power since 2018 (the year Gov. Polis was elected; receipts can still be compared back to 2008), and how their legislators voted. Facts carry source links. It says plainly that it doesn't measure housing, insurance or wages.
  - **State law count (Dec 30, 2026).** The guide opens with "Since 2008, at least 20 laws" and page 2 lists them all by year (`stateLaws` in `colorado.json`, `StateLaws.swift`). It counts laws that added or raised a tax or fee on what people buy, drive or pay each month; 13 are from 2018 on. Three also needed voters: Propositions AA, EE and KK. Left out: income and property taxes, charges only on businesses, laws that only restored a tax (SB 18-088), and collection rules (HB 10-1193, HB 19-1240). Final votes are not confirmed for SB 09-108, HB 09-1342, HB 10-1191, HB 10-1192 and HB 13-1272, and the app says so.
  - **Local count.** 45 voter-approved increases and 7 by city councils in the 17 covered cities, with their counties and districts, worked out from the rates by `localIncreases(through:)`. Each measure counts once. January 1, 2027 brings the voter count to 49.
  - **HB 26-1430** (lower gas taxes and road usage fee from 2027) depended on Initiative 175, which its backers withdrew in August 2026, so the 2027 gas amounts stay as they are.
- **Inflation:** the guide's city page and each receipt's "What changed" section show how much buying power $100 has lost since the chosen year. It uses the Bureau of Labor Statistics' national index for the same calendar month in both years, names both months, and is kept apart from the tax amounts. New months must be added to the rules file.
- **Thank-you images:** a sarcastic set of pictures to share. Every shared image is 1080 × 1350 (4:5) so it fits a phone screen in a social feed; what doesn't fit goes on another numbered image, never a longer one. The first has the names, amount and closing line, and the next ones have up to three laws each. They can be shared together or one at a time. Signed "Sincerely, A Colorado Taxpaying Widget", and offered only when the person's own senator or representative voted for or sponsored the law. It shows what the receipt says they really paid, or an estimate from the guide, plus the bill and each person's record. Someone who sponsored a bill but voted against it is shown that way. It never shows the store, date or items, and the app never posts it. A general version, opened from the home screen or Your legislators, lists every state tax or fee law they backed and what those laws have cost across all receipts. It can thank one or both, and any law or the amount can be left off. It says so when voters approved a law too. Governors can be thanked the same way, one at a time, for the laws they signed since 2008: Ritter 4, Hickenlooper 4 and Polis 13 (`signedLaws`). That is the guide's 20 laws plus SB 18-088, which restored a tax. No district is needed, and the button also appears beside a law on a receipt and on the guide's vote page. A governor's images don't hint at where the person lives.

## Version 1

**In**
- Scan with the camera, import a photo or PDF, or share one to TaxWidget from another app. The share sheet opens the same check screen. The checked receipt, without its picture, waits in the iPhone's keychain until TaxWidget next opens. A shrunken copy of the file is held only while it's being read; if iOS closes the share screen early, the app finishes the job.
- Review screen to correct the store, date, items, and tax
- Tax breakdown per receipt, with Printed and Calculated labels
- Totals by jurisdiction, tax type, month, and year
- Overcharge check
- "Why am I paying more?" comparison
- Home Screen widget: tax paid this month and top recipients
- CSV export
- Colorado only

**Later**
- Android
- Emailed receipts and online orders
- Map of where your tax money goes
- Other states

## How it's built

- **iOS:** SwiftUI, SwiftData, WidgetKit, and Apple's on-device document scanning and text recognition.
- **Privacy:** receipts stay on the phone. No account and no server for receipts.
- **Tax rules are data, not code:** a dated JSON file holds each jurisdiction, rate, exemption, start date, end date, and source link. Changes like the rail tax delay ship as a data update.
- **Android:** a native Kotlin app reading the same rules file and passing the same set of test receipts. This avoids choosing a cross-platform framework now.
  - **Engine trial (Dec 30, 2026).** The Swift engine and receipt reader build for Android unchanged with Swift 6.4.4 and its Android SDK (NDK r30, arm64, Android 9 or later), and all 162 tests pass in an Android 16 emulator. Swift's libraries make the engine 55 MB installed, about 21 MB compressed. Most of that is Foundation. Pass the rules file in as data; `Bundle.module` is untested inside an app package.
  - **Bare test app (Dec 30, 2026), in `Android/`.** One plain Kotlin screen that calls the Swift engine through a small bridge (`Android/bridge`); `Android/build.sh` builds it. All tax math stays in Swift, and it packs the same `colorado.json`. It works in the emulator; the APK is 26 MB (unoptimized debug build). It has a throwaway app ID, so the real Android ID is still open.
  - **Real phone (Dec 30, 2026).** The test app also works on a Pixel 8a running GrapheneOS (Android 17): same answers as the emulator, about 25 ms per receipt, about 260 ms when the city can't be read, 63 MB installed. 30 sample runs with strict memory checking (`memtagMode="sync"`, confirmed on) had no crashes. That phone has no Google Play services by default, so choose a scanner that works without them.
  - **Scanning and look (Dec 30, 2026).** The test app now scans with the camera, a photo or a PDF, lets you check the receipt, saves it and shows the result, styled like the iPhone app. Each state charge has its law, alleged purpose and votes. Text is read by Google's ML Kit with its model packed in. The app has no internet permission, so ML Kit can't send Google its usage statistics; the Android privacy policy can say so, as long as that permission stays out. Four made-up receipts read correctly in the emulator, and the three photos also on the Pixel 8a, in 0.5 to 1.3 seconds without Google Play services. Store names are often blank, because Apple's AI fills those in on the iPhone. The wording in `Android/bridge` copies the iPhone's `ReviewView`, `ResultView` and `HomeView`; change both. Not on Android yet: history, legislators and their votes, months, upcoming changes, thank-you images, backup, the guide, the widget, sharing from other apps. A paper ammunition receipt scanned on the Pixel had the right tax but the wrong item type; the shared reader now uses the printed tax to set the type, even without a readable date or price.
  - **Same features as iOS (Dec 30, 2026).** Every screen is described in Swift (`Android/bridge/Sources/TaxBridge`, one function per iPhone view) and drawn by one Kotlin renderer (`Elements.kt`), so wording and numbers are tested on a Mac with `swift test` in `Android/bridge`. When an iPhone screen changes, change its function there too. Reminders are phone alarms, the widget stores only totals, and backups use the iPhone's file format both ways. Not matched: Apple's on-device AI for item types, and the document-scanner camera.
  - **Release build (Dec 30, 2026).** The permanent app ID is `com.flehnerz.cotaxwidget`, version 0.1 (1). `Android/build.sh assembleRelease` makes it: shrunk to 32 MB and unsigned, because the signing key isn't part of the project. Shrinking breaks Google's text reader unless `Android/app/keep.pro` protects it, and only a scan shows that, so scan a photo and a PDF with every release build. The everyday build is "TaxWidget Test" (`.enginetest`), which installs beside the real app with its own receipts. Backups move receipts between the two.
  - **Software warning (Dec 31, 2026).** On both apps, a 2026 receipt with software shows what the state's sales tax would add from January 1, 2027, with the law, alleged purpose and votes. It counts only the state's 2.9%, and says local taxes may be added. A subscription with no tax on it is taken as software unless its name points elsewhere, such as news, meals or video. This is in Android 0.1.1 (2); the iPhone gets it in build 2.

## Hard parts

1. **Finding the jurisdictions.** ZIP codes cross city and district lines. The state has an [address lookup][8], but its help page mentions no API. Version 1 would match the printed city, then ask when a district is uncertain.
2. **Home-rule cities.** Denver, Aurora, Boulder, and others run their own sales tax with their own definitions, so their rules need separate sourcing and checking.
3. **What's taxable.** Groceries are exempt from state tax but may be taxed locally. Receipt item names are cryptic, so item categories need user correction.
4. **Keeping rates current.** State-collected local rates change every January 1 and July 1. The state publishes a [spreadsheet][8] twice a year; the newest listed was still July to December 2026.

## Build order

1. Tax engine and rules file for Denver metro, Colorado Springs, and Fort Collins, tested against real receipts
2. Receipt scanning and review screen (built; camera not yet tried on an iPhone)
3. Breakdown, history, and totals (built)
4. Overcharge check (built) and widget
5. Statewide coverage, then TestFlight

Step 1 comes first because it proves the hard part. Ten to twenty real Colorado receipts would make the best test set.

## Still to confirm

- Exact rail district boundaries. The [rate tracker][5] lists 31 municipalities, including Denver, Boulder, Colorado Springs, Fort Collins, and Pueblo, plus seven Sterling Ranch metro districts
- How each home-rule city treats software from January 1
- 2027 rates for the home-rule cities
- Rules for lodging (not yet researched), and local taxes on car rentals. The state's own rental charges are covered
- Who voted for the Liquor Tax, and when its current rates began
- Marijuana: Loveland's start date, whether Wheat Ridge has a tax of its own, and how real receipts print these taxes

[1]: https://tax.colorado.gov/sales-tax-rate-changes
[2]: https://tax.colorado.gov/FRPR-tax-date-FAQs
[3]: https://leg.colorado.gov/bills/hb26-1223
[4]: https://tax.colorado.gov/sites/default/files/2026-10/SUTT_Computer_Software_Oct_2026.pdf
[5]: https://sales.tax/sales-tax-updates/january-1-2027-sales-tax-rate-changes/
[6]: https://tax.colorado.gov/retail-delivery-fee-rates
[7]: https://tax.colorado.gov/firearms-ammunition-excise-tax-general-information-leaflet
[8]: https://tax.colorado.gov/how-to-look-up-sales-use-tax-rates
[9]: https://tax.colorado.gov/sites/default/files/DR1250_2019.pdf
