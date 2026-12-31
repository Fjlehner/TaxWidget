#!/usr/bin/env python3
"""Builds statewide.json: every Colorado place that colorado.json doesn't cover by hand.

Usage: build_statewide.py <folder with the state's ten .xlsx files> <repository's TaxEngine folder>

The files are the Department of Revenue's "Jurisdiction Codes & Rates" spreadsheets, January 2022 to December 2026, from
https://tax.colorado.gov/how-to-look-up-sales-use-tax-rates. They must be named 2022-01.xlsx, 2022-07.xlsx ... 2026-07.xlsx.
Changes for 2027 are from https://tax.colorado.gov/sales-tax-rate-changes, and district names, boundaries and exemptions
from the DR 1002 publication of July 2026.
"""
import json, re, sys, unicodedata, zipfile
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict

FOLDER, ENGINE = sys.argv[1], sys.argv[2]
HALVES = [f"{y}-{m}" for y in range(2022, 2027) for m in ("01", "07")]
START = "2022-01-01"
ORDER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
NS = {"a": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
log = []


def rows(path):
    z = zipfile.ZipFile(path)
    strings = ["".join(t.text or "" for t in s.iter("{%s}t" % NS["a"])) for s in ET.fromstring(z.read("xl/sharedStrings.xml")).findall("a:si", NS)]
    for r in ET.fromstring(z.read("xl/worksheets/sheet1.xml")).iter("{%s}row" % NS["a"]):
        d = {}
        for c in r.findall("a:c", NS):
            v = c.find("a:v", NS)
            if v is not None and v.text: d[re.match("[A-Z]+", c.get("r")).group()] = (strings[int(v.text)] if c.get("t") == "s" else v.text).strip()
        if d: yield d


def letters(text): return "".join(sorted(set(re.findall("[A-Z]", text))))


TABLE = {}  # location code -> half-year index -> row
for i, half in enumerate(HALVES):
    data = list(rows(f"{FOLDER}/{half}.xlsx"))
    head, cols = data[0], sorted(data[0], key=lambda c: (len(c), c))
    pairs = [(a, b) for a, b in zip(cols, cols[1:]) if head[a].startswith("Tax Type")]
    for r in data[1:]:
        if not r.get("B"): continue
        taxes = [("County" if r[a] == "Cnty" else r[a], round(float(r[b]) * 1000)) for a, b in pairs if a in r and re.match(r"^[\d.]+$", r.get(b, ""))]
        TABLE.setdefault(r["B"], {})[i] = dict(name=r["A"], county=re.sub(r" \(.*", "", r["C"]), own=r.get("D", "").lower().startswith("self"),
                                               city=letters(r.get("E", "")), countyLetters=letters(r.get("F", "")), taxes=taxes)

# The state's rounding, or a figure for one half-year that differs from both neighbors.
def clean(series, label):
    s = list(series)
    for i in range(1, len(s) - 1):
        if s[i] != s[i - 1] and (s[i + 1] == s[i - 1] or (s[i] and s[i + 1] and s[i - 1] and abs(s[i + 1] - s[i - 1]) <= 5 and abs(s[i] - s[i - 1]) > 5)):
            log.append(f"{label}: {s[i]} in {HALVES[i]} looks like a typo, used {s[i - 1]}"); s[i] = s[i - 1]
    for i in range(len(s) - 1, 0, -1):
        if s[i] and s[i - 1] and 0 < abs(s[i] - s[i - 1]) <= 5: s[i - 1] = s[i]
    return s


def periods(series):
    return [[f"{HALVES[i]}-01", v] for i, v in enumerate(series) if v is not None and (i == 0 or v != series[i - 1])]


ALL = "ABCDEGHKLMOPQRSTVX"; NOQ = ALL.replace("Q", "")
# id: name, rates, exemptions through 2026, exemptions from 2027 (without O everywhere; None = the same)
DISTRICTS = {
    "eagle-transit": ("Eagle County Mass Transportation System", [[START, 500]], "ABCKST", "ABCKST"),
    "summit-transit": ("Summit County Mass Transportation System", [[START, 750]], "", ""),
    "summit-housing": ("Summit Combined Housing Authority", [[START, 725]], NOQ, None),
    "eagle-valley-rta": ("Eagle Valley Transportation Authority", [["2023-01-01", 500]], ALL, None),
    "gunnison-rta": ("Gunnison Valley Rural Transportation Authority", [[START, 1000]], NOQ, None),
    "rfta-600": ("Roaring Fork Transportation Authority (RFTA)", [[START, 600]], NOQ, None),
    "rfta-800": ("Roaring Fork Transportation Authority (RFTA)", [[START, 800]], NOQ, None),
    "rfta-1000": ("Roaring Fork Transportation Authority (RFTA)", [[START, 1000]], NOQ, None),
    "smart": ("San Miguel Authority for Regional Transportation (SMART)", [[START, 250], ["2025-01-01", 1070]], NOQ, None),
    "south-platte-rta": ("South Platte Valley Regional Transportation Authority", [[START, 100]], ALL, None),
    "yampa-rta": ("Yampa Valley Regional Transportation Authority", [["2027-01-01", 500]], ALL, None),
    "delta-safety": ("Delta County Public Safety Improvements", [[START, 800]], "E", "E"),
    "mesa-safety": ("Mesa County Public Safety Improvements", [[START, 370]], "ABCDEGHKLMST", "ABCDEGHKLMST"),
    "montrose-safety": ("Montrose County Public Safety Improvements", [[START, 750]], "", ""),
    "delta-health": ("Delta County Health Services District", [["2022-07-01", 800]], NOQ, NOQ.replace("K", "")),
    "la-junta-health": ("La Junta Health Services District", [[START, 1000]], NOQ, None),
    "montezuma-health": ("Montezuma County Health Services District", [[START, 400]], NOQ, None),
    "south-park-health": ("South Park Health Services District", [[START, 1000]], NOQ, None),
    "ute-pass-health": ("Ute Pass Regional Health Services District", [[START, 500], ["2025-01-01", 1500]], NOQ, None),
    "berthoud-fire": ("Berthoud Fire Protection District", [["2025-07-01", 1000]], ALL, None),
    "carbondale-fire": ("Carbondale and Rural Fire Protection District", [["2026-01-01", 1500]], ALL, None),
    "cimarron-hills-fire": ("Cimarron Hills Fire Protection District", [["2026-01-01", 1000]], ALL, None),
    "clifton-fire": ("Clifton Fire Protection District", [["2026-01-01", 1000]], ALL, None),
    "cortez-fire": ("Cortez Fire Protection District", [["2025-07-01", 540]], ALL, None),
    "eagle-river-fire": ("Eagle River Fire Protection District", [["2025-07-01", 790]], ALL, None),
    "evans-fire": ("Evans Fire Protection District", [["2026-01-01", 1000]], ALL, None),
    "frederick-firestone-fire": ("Frederick-Firestone Fire Protection District", [["2025-07-01", 500]], ALL, None),
    "la-veta-fire": ("La Veta Fire Protection District", [["2026-01-01", 500]], ALL, None),
    "lake-city-fire": ("Lake City Area Fire Protection District", [["2026-01-01", 1250]], ALL, None),
    "pueblo-rural-fire": ("Pueblo Rural Fire Protection District", [["2026-07-01", 1000]], ALL, None),
    "south-adams-fire": ("South Adams County Fire Protection District", [["2026-01-01", 500]], ALL, None),
    "upper-pine-fire": ("Upper Pine River Fire Protection District", [["2026-07-01", 1000]], ALL, None),
    "adams-fire": ("Adams County Fire Protection District", [["2027-01-01", 1000]], ALL, None),
    "basalt-fire": ("Basalt & Rural Fire Protection District", [["2027-01-01", 550]], ALL, None),
    "east-grand-fire": ("East Grand Fire Protection District", [["2027-01-01", 280]], ALL, None),
    "estes-valley-fire": ("Estes Valley Fire Protection District", [["2027-01-01", 500]], ALL, None),
    "evergreen-fire": ("Evergreen Fire Protection District", [["2027-01-01", 890]], ALL, None),
    "hotchkiss-fire": ("Hotchkiss Fire Protection District", [["2027-01-01", 400]], ALL, None),
    "snowmass-fire": ("Snowmass-Wildcat Fire Protection District", [["2027-01-01", 550]], ALL, None),
    "dove-creek-ambulance": ("Dove Creek Ambulance District", [["2025-07-01", 2000]], ALL, None),
    "arrowhead-metro": ("Arrowhead Metropolitan District", [[START, 5000]], NOQ, NOQ.replace("K", "")),
    "aspen-park-metro": ("Aspen Park Metropolitan District", [[START, 500]], ALL, None),
    "bachelor-gulch-metro": ("Bachelor Gulch Metropolitan District", [[START, 5000], ["2023-01-01", 4000], ["2024-07-01", 3200]], NOQ, NOQ.replace("K", "")),
    "buffalo-mountain-metro": ("Buffalo Mountain Metropolitan District", [[START, 4000]], NOQ, NOQ.replace("K", "")),
    "conifer-metro": ("Conifer Metropolitan District", [[START, 750]], NOQ, NOQ.replace("K", "")),
    "eagle-vail-metro": ("Eagle-Vail Metropolitan District", [[START, 1000]], NOQ, NOQ.replace("K", "")),
    "edwards-metro": ("Edwards Metropolitan District", [[START, 1000]], NOQ, NOQ.replace("K", "")),
    "mt-vernon-metro": ("Mt. Vernon Country Club Metropolitan District", [[START, 2000]], NOQ, None),
    "pueblo-west-metro": ("Pueblo West Metropolitan District", [[START, 1000], ["2023-01-01", 2000]], NOQ, None),
    "purgatory-metro": ("Purgatory Metropolitan District", [["2023-01-01", 2500]], NOQ, None),
    "red-sky-metro": ("Red Sky Ranch Metropolitan District", [[START, 5500]], ALL, None),
    "southwest-plaza-metro": ("Southwest Plaza Metropolitan District", [[START, 1500], ["2025-01-01", 2000]], ALL, None),
    "two-rivers-metro": ("Two Rivers Metropolitan District", [[START, 4000]], NOQ, None),
    "niwot-lid": ("Niwot Local Improvement District", [[START, 1000]], "AIJ", "AIJ"),
    "lincoln-station-lid": ("Lincoln Station Local Improvement District", [[START, 500]], "IJ", "IJ"),
    "gateway-lid": ("Gateway Local Improvement District", [[START, 1000]], "IJ", "IJ"),
    "whitewater-lid": ("Whitewater Local Improvement District", [[START, 1000]], "IJ", "IJ"),
    "se-jefferson-lid": ("Southeast Jefferson County Local Improvement District", [[START, 500]], "IJ", "IJ"),
    "se-jefferson-lid-city": ("Southeast Jefferson County Local Improvement District", [[START, 430]], "IJ", "IJ"),
    # The table doesn't give exemptions for Broomfield's two.
    "arista-lid": ("Arista Local Improvement District", [["2023-01-01", 200]], None, None),
    "flatiron-lid": ("Flatiron Crossing Local Improvement District", [["2023-01-01", 10]], None, None),
}
# Exemptions of the districts colorado.json already has.
KNOWN = {"rtd": (NOQ, None), "scfd": (NOQ, None), "pprta": (NOQ, None), "rfta-aspen": (NOQ, None), "aspen-fire": (ALL, None),
         "early-childhood": (ALL, None), "west-metro-fire": (ALL, None), "frpr": (ALL, None)}
FIRE = {"BERTHOUD": "berthoud-fire", "CARBONDALE": "carbondale-fire", "MARBLE": "carbondale-fire", "CIMARRON": "cimarron-hills-fire", "CLIFTON": "clifton-fire",
        "CORTEZ": "cortez-fire", "EVANS": "evans-fire", "FIRESTONE": "frederick-firestone-fire", "FREDERICK": "frederick-firestone-fire", "LA VETA": "la-veta-fire",
        "LAKE CITY": "lake-city-fire", "PUEBLO RURAL": "pueblo-rural-fire", "COMMERCE CITY": "south-adams-fire", "SOUTH ADAMS": "south-adams-fire",
        "BAYFIELD": "upper-pine-fire", "UPPER PINE": "upper-pine-fire", "ASPEN": "aspen-fire"}
METRO = {"ARROWHEAD": "arrowhead-metro", "ASPEN PARK": "aspen-park-metro", "BACHELOR": "bachelor-gulch-metro", "BMMD": "buffalo-mountain-metro", "CONIFER": "conifer-metro",
         "EAGLE-VAIL": "eagle-vail-metro", "EDWARDS": "edwards-metro", "MT VERNON": "mt-vernon-metro", "PUEBLO WEST": "pueblo-west-metro", "PURGATORY": "purgatory-metro",
         "RED SKY": "red-sky-metro", "SOUTHWEST PLAZA": "southwest-plaza-metro", "TWO RIVERS": "two-rivers-metro"}
LID = {"NIWOT": "niwot-lid", "LINCOLN STATION": "lincoln-station-lid", "GATEWAY": "gateway-lid", "WHITEWATER": "whitewater-lid", "ARISTA": "arista-lid", "FLATIRON": "flatiron-lid"}


def find(table, name, code):
    hits = [v for k, v in table.items() if k in name]
    if not hits: sys.exit(f"{code} {name}: no district")
    return hits[0]


def district(kind, rate, r, code):
    name, county = r["name"], r["county"]
    if kind == "RTD": return "rtd"
    if kind == "CD": return "scfd"
    if kind == "MHA": return "summit-housing"
    if kind == "ECD": return "early-childhood"
    if kind == "AD": return "dove-creek-ambulance"
    if kind == "MTS": return {"EAGLE": "eagle-transit", "SUMMIT": "summit-transit", "PITKIN": None}[county]  # Pitkin's is in its county rate.
    if kind == "PSI": return {"DELTA": "delta-safety", "MESA": "mesa-safety", "MONTROSE": "montrose-safety"}[county]
    if kind == "RTA":
        if county in ("EAGLE", "PITKIN", "GARFIELD"):
            return {400: "rfta-aspen", 500: "eagle-valley-rta", 600: "rfta-600", 800: "rfta-800", 1000: "rfta-1000"}[rate]
        return {"GUNNISON": "gunnison-rta", "EL PASO": "pprta", "TELLER": "pprta", "SAN MIGUEL": "smart", "DOLORES": "smart", "LOGAN": "south-platte-rta"}[county]
    if kind == "HSD":
        return {"DELTA": "delta-health", "OTERO": "la-junta-health", "MONTEZUMA": "montezuma-health"}.get(county) or ("south-park-health" if rate == 1000 else "ute-pass-health")
    if kind == "MDT": return METRO["CONIFER"] if name.startswith("CONIFER METRO") else find(METRO, name, code)
    if kind == "LID": return "se-jefferson-lid-city" if rate == 430 else "se-jefferson-lid" if county == "JEFFERSON" else "lincoln-station-lid" if county == "DOUGLAS" else find(LID, name, code)
    if kind == "FPD": return "eagle-river-fire" if county == "EAGLE" else "carbondale-fire" if code == "400209" else find(FIRE, name, code)
    sys.exit(f"{code}: unknown tax {kind}")


CITIES = set("""Alamosa,Black Hawk,Brighton,Brush,Burlington,Cañon City,Castle Pines,Central City,Cherry Hills Village,Commerce City,Cortez,Craig,Creede,Cripple Creek,
Dacono,Delta,Durango,Edgewater,Englewood,Evans,Federal Heights,Florence,Fort Lupton,Fort Morgan,Fountain,Fruita,Glendale,Glenwood Springs,Golden,Grand Junction,
Greenwood Village,Gunnison,Holyoke,Idaho Springs,La Junta,Lafayette,Lamar,Las Animas,Leadville,Littleton,Lone Tree,Louisville,Manitou Springs,Monte Vista,Montrose,
Northglenn,Ouray,Rifle,Rocky Ford,Salida,Sheridan,Steamboat Springs,Sterling,Trinidad,Victor,Walsenburg,Woodland Park,Wray,Yuma""".replace("\n", "").split(","))
RENAMED = {"CHERRY HILLS VLG": "Cherry Hills Village", "GREEN MTN FALLS": "Green Mountain Falls", "MT CRESTED BUTTE": "Mt. Crested Butte", "WILLAMSBURG": "Williamsburg",
           "CANON CITY": "Cañon City", "OHIO": "Ohio City", "ARROWHEAD METROPOLITAN DISTRICT": "Arrowhead", "EAGLE-VAIL METROPOLITAN DISTRICT": "Eagle-Vail",
           "EDWARDS METROPOLITAN DISTRICT": "Edwards", "RED SKY RANCH METROPOLITAN DISTRICT": "Red Sky Ranch", "CONIFER METROPOLITAN DISTRICT": "Conifer",
           "MT VERNON COUNTRY CLUB METROPOLITAN DISTRICT": "Mt. Vernon Country Club"}
# Covered by hand, a store group's reduced rate, or a row whose rates don't agree with the city's own.
SKIPPED = {"010006", "110059", "110124", "040017", "060031", "060049", "070003", "070040", "570001", "030057", "030142", "060084", "100001", "120003", "470030", "100040", "110004",
           "120058", "120043", "110142", "120044", "020043", "110151", "060087", "040100", "030154", "030155", "040001", "280041", "030153", "470048", "110145"}
# Areas of one city or county: code -> (the main place's id, or None if this is the main one, and what to call the area).
AREAS = {
    "100042": (None, "Arapahoe County"), "120007": ("bennett", "Adams County"), "060009": (None, "Larimer County"), "030008": ("berthoud", "Weld County"),
    "440005": (None, "Eagle County"), "570018": ("basalt", "Pitkin County"), "100037": (None, "Arapahoe County"), "110141": ("bow-mar", "Jefferson County"),
    "120008": (None, "Adams County"), "030151": ("brighton", "Weld County, no RTD"), "030157": ("brighton", "Weld County, RTD"),
    "640001": (None, "most of the city"), "640005": ("broomfield", "no RTD"), "640006": ("broomfield", "Arista"), "640007": ("broomfield", "Flatiron Crossing"),
    "040098": (None, None), "040009": ("calhan", None), "350004": (None, "Saguache County"), "230035": ("center", "Rio Grande County"),
    "400017": (None, "in the transit district"), "400018": ("crested-butte", "no transit tax"), "030039": (None, "Weld County, no RTD"), "030082": ("erie", "Weld County, RTD"),
    "070081": ("erie", "Boulder County"), "430011": (None, None), "540027": ("florissant", None), "040031": (None, "no transit tax"), "040099": ("fountain", "in the transit district"),
    "470006": (None, "no RTD"), "470007": ("franktown", "RTD"), "040038": (None, None), "430031": ("green-mountain-falls", None),
    "470028": (None, "RTD"), "470029": ("highlands-ranch", "no RTD"), "030075": (None, "Weld County"), "060086": ("johnstown", "Larimer County"),
    "100011": (None, "Arapahoe County"), "470027": ("littleton", "Douglas County"), "030150": (None, "Weld County, no RTD"), "120061": ("lochbuie", "Adams County"),
    "030159": ("lochbuie", "Weld County, RTD"), "470031": (None, "most of the city"), "470050": ("lone-tree", "Lincoln Station"),
    "040057": (None, "no transit tax"), "040103": ("monument", "in the transit district"), "040059": (None, "no transit tax"), "040102": ("palmer-lake", "in the transit district"),
    "470016": (None, "RTD"), "470046": ("parker", "no RTD"), "070067": (None, "Boulder County"), "110143": ("superior", "Jefferson County"),
    "060077": (None, "Larimer County"), "030158": ("timnath", "Weld County"), "430026": (None, "Teller County"), "040097": ("woodland-park", "El Paso County"),
    "030156": ("longmont", "Weld County"), "110060": ("lakewood", "Marston Park and Belleview Shores"), "100002": ("aurora", "Arapahoe County, no RTD"), "120062": ("aurora", "Adams County, no RTD"),
}
NAMED = {
    "440064": "Bachelor Gulch", "440065": "Two Rivers", "110150": "Conifer (Aspen Park)", "470042": "Lincoln Station (unincorporated)", "110155": "Southwest Plaza", "610025": "Buffalo Mountain (near Silverthorne)",
    "080045": "Gateway", "080044": "Whitewater",
}
# Unincorporated parts of a county, after "Weld County".
COUNTY_AREAS = {
    "030206": "", "030208": "Frederick-Firestone Fire area", "030210": "Berthoud Fire area", "060206": "", "060210": "Berthoud Fire area", "070206": "", "070210": "Berthoud Fire area",
    "120206": "RTD", "120208": "no RTD", "120209": "South Adams Fire area", "100206": "RTD", "100208": "no RTD", "470206": "RTD", "470208": "no RTD", "470049": "Ute Pass health district",
    "040206": "", "040208": "Cimarron Hills Fire area", "080206": "", "080208": "Clifton Fire area", "020206": "", "020208": "Pueblo Rural Fire area", "160206": "", "160208": "La Veta Fire area",
    "200206": "", "200208": "Upper Pine River Fire area", "480206": "", "480208": "Upper Pine River Fire area", "240206": "", "240208": "Carbondale Fire area", "320206": "", "320208": "Cortez Fire area",
    "400206": "", "400209": "Carbondale Fire area", "440206": "", "440208": "El Jebel area", "440209": "Eagle River Fire area", "570206": "", "570208": "Aspen Fire area", "570209": "Carbondale Fire area",
    "580206": "", "580208": "Dove Creek ambulance district", "630206": "", "630208": "Lake City Fire area", "430206": "", "430208": "Ute Pass health district", "500206": "in the transit district", "500209": "no transit tax",
    "110206": "", "110158": "Southeast Jefferson improvement district", "540208": "", "540206": "South Park health district", "540209": "Ute Pass health district", "540210": "both health districts",
}
RAIL = set("""arvada boulder bow-mar broomfield centennial cherry-hills-village colorado-springs columbine-valley denver edgewater englewood federal-heights fort-collins glendale greenwood-village
lafayette lakeside lakewood littleton longmont louisville loveland manitou-springs mountain-view pueblo sheridan starkville superior trinidad westminster wheat-ridge""".split())
# Districts that start in 2027, by place.
NEW = {"steamboat-springs": "yampa-rta", "hayden": "yampa-rta", "oak-creek": "yampa-rta", "yampa": "yampa-rta", "craig": "yampa-rta", "routt-county": "yampa-rta", "basalt": "basalt-fire", "basalt-pitkin": "basalt-fire",
       "eagle-county-el-jebel-area": "basalt-fire", "snowmass-village": "snowmass-fire", "winter-park": "east-grand-fire", "fraser": "east-grand-fire", "estes-park": "estes-valley-fire", "hotchkiss": "hotchkiss-fire",
       "edgewater": "west-metro-fire", "morrison": "west-metro-fire"}
# The state's list of changes for January 2027.
RATES_2027 = {"basalt": 3500, "cedaredge": 3000, "edgewater": 4000, "fruita": 3200, "mancos": 4400, "oak-creek": 5000, "palisade": 3000, "sugar-city": 2000, "sterling": 4000,
              "gunnison-county": 1500, "kiowa-county": 1500, "sedgwick-county": 4000}
LETTERS_2027 = {"cedaredge": "CDST", "eckley": "ABCDEGHKMP", "edgewater": "DMR", "fruita": "AE", "grover": "ABCDEGHKLMPQR", "gypsum": "DM", "larkspur": "ABCDEGHKLMPQR", "ophir": "ABCDEGHKMPR", "palisade": "ABCK",
                "silt": "DEHKLMQR", "sugar-city": "", "adams": "ABCDEGHKLMPRSTVX", "arapahoe": "ABCDEGHKLMPRSTV", "conejos-county": "ABCDEGHKLMPR", "costilla-county": "ABCDEGHKLMPR", "douglas": "ABCDEGHKLMPQSTV",
                "kiowa-county": "ABCE", "larimer": "ABCDEGHKRST", "sedgwick-county": "ADEH"}
STATE_COLLECTED_2027 = {"gypsum"}
# Self-collecting cities whose 2027 rate the state's list gives.
CONFIRMED_2027 = {"sterling", "northglenn"}
FOOD_RATES = {"northglenn": 3000, "timnath": 2250, "vail": 4000}


def slug(text):
    plain = unicodedata.normalize("NFD", text).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", plain).strip("-")


def titled(name):
    base = re.sub(r"\s*\(.*", "", name).strip()
    return RENAMED.get(base) or " ".join(w.capitalize() for w in base.split())


rules = json.load(open(f"{ENGINE}/Sources/TaxEngine/Resources/colorado.json"))
HAND = {j["id"] for j in rules["jurisdictions"]}
COUNTY_ID = {"BOULDER": "boulder-county", "PUEBLO": "pueblo-county", **{k.upper().replace("-", " "): k for k in ("jefferson", "el-paso", "larimer", "adams", "arapahoe", "douglas", "pitkin")}}

taxes, exemptions = {}, {}


def exempt(id, series, after):
    """Letters by half-year, then for 2027."""
    out = []
    for day, s in [(f"{HALVES[i]}-01", s) for i, s in enumerate(series) if s is not None] + ([("2027-01-01", after)] if after is not None else []):
        s = "".join(c for c in ORDER if c in s and c not in "FNUWY")
        # The table for July 2025 already has the truck exemption that began August 1.
        if day == "2025-07-01" and "H" in s and out and "H" not in out[-1][1]:
            if out[-1][1] != (early := s.replace("H", "")): out.append([day, early])
            day = "2025-08-01"
        if not out or out[-1][1] != s: out.append([day, s])
    if out: exemptions[id] = out


def district_letters(id, before, after):
    if before is None: return
    after = before.replace("O", "") if after is None else after.replace("O", "")
    # Diapers and period products became exempt August 10, 2022. The other new exemptions follow the state's lists,
    # and trucks weren't exempt in the first half of 2025.
    steps = [("2022-01-01", "STVX"), ("2022-08-10", "VX"), ("2023-01-01", "X"), ("2024-01-01", ""), ("2025-01-01", "H"), ("2025-08-01", "")]
    out = []
    for day, off in steps + [("2027-01-01", None)]:
        s = after if off is None else "".join(c for c in before if c not in off)
        if not out or out[-1][1] != s: out.append([day, s])
    exemptions[id] = out


for id, (name, rates, before, after) in DISTRICTS.items():
    taxes[id] = dict(id=id, name=name, kind="specialDistrict", rates=rates)
    district_letters(id, before, after)
for id, (before, after) in KNOWN.items(): district_letters(id, before, after)
district_letters("co", ALL, None)

# Counties
by_county = defaultdict(lambda: defaultdict(Counter)); county_letters = defaultdict(lambda: defaultdict(Counter))
for code, halves in TABLE.items():
    for i, r in halves.items():
        if code == "570018": continue
        county_letters[r["county"]][i][r["countyLetters"]] += 1
        by_county[r["county"]][i][dict(r["taxes"]).get("County", 0)] += 1
for county, halves in by_county.items():
    name = county.title() + " County"
    id = COUNTY_ID.setdefault(county, slug(name))
    rates = clean([halves[i].most_common(1)[0][0] for i in range(len(HALVES))], name)
    if county in ("BROOMFIELD", "DENVER"): continue
    if not any(rates) and id not in RATES_2027: continue
    if id not in HAND:
        taxes[id] = dict(id=id, name=name, kind="county", rates=periods([r or None for r in rates]) + ([["2027-01-01", RATES_2027[id]]] if id in RATES_2027 else []))
    exempt(id, [county_letters[county][i].most_common(1)[0][0] if rates[i] else None for i in range(len(HALVES))], LETTERS_2027.get(id))

# Cities, then places
places, city_rates = [], {}


def city_id(code, last):
    id = AREAS.get(code, (None, None))[0] or slug(titled(last["name"]))
    return "pitkin-town" if id == "pitkin" else id  # Pitkin County, across the mountains, has the plain name.


for code in sorted(TABLE, key=lambda c: (AREAS.get(c, (None, None))[0] is not None, c)):
    halves = TABLE[code]
    if max(halves) < len(HALVES) - 1 or code in SKIPPED: continue
    last = halves[max(halves)]
    if last["name"].startswith("UNINC") != (code in COUNTY_AREAS or (last["name"].startswith("UNINC") and code[2:] == "0206")): sys.exit(f"{code} {last['name']}: unknown area")
    unincorporated = last["name"].startswith("UNINC")
    county_name = last["county"].title() + " County"
    main, area = AREAS.get(code, (None, None))
    if unincorporated:
        area = COUNTY_AREAS.get(code, "")
        name = f"{county_name} (unincorporated{', ' + area if area else ''})"
        id = slug(county_name + (" " + area if area else ""))
        first = slug(county_name + (" " + COUNTY_AREAS[code[:3] + "206"] if COUNTY_AREAS.get(code[:3] + "206") else ""))
        if code.startswith("540"): first = "park-county"
        main = first if first != id else None
    elif code in NAMED: name = NAMED[code]; id = slug(name)
    else:
        base = titled(last["name"])
        if area is None and code in AREAS and main: area = county_name if code != "040009" else None
        if code == "040009": continue  # The same rates as the other Calhan row.
        name = f"{base} ({area})" if main else base
        id = slug(f"{base} {area}".replace(" County", "")) if main else slug(base)
        if id in {p["id"] for p in places}: id, name = slug(f"{base} {last['county']}"), f"{base} ({county_name})"
    # The city's own tax
    if dict(last["taxes"]).get("City"):
        cid = city_id(code, last)
        if cid not in HAND and cid not in city_rates:
            series = [dict(halves[i]["taxes"]).get("City") if i in halves else None for i in range(len(HALVES))]
            series = clean(series, name); city_rates[cid] = series
            own = last["own"] and cid not in STATE_COLLECTED_2027
            base = titled(last["name"])
            title = "City and County of Broomfield" if base == "Broomfield" else base if base == "Central City" else ("" if base.endswith(" City") and base in CITIES else "City of " if base in CITIES else "Town of ") + base
            t = dict(id=cid, name=title, kind="city", rates=periods(series) + ([["2027-01-01", RATES_2027[cid]]] if cid in RATES_2027 else []))
            if last["own"]: t["collectsOwn"] = True
            if own and cid not in CONFIRMED_2027: t["unconfirmedFrom"] = "2027-01-01"
            if cid in FOOD_RATES: t["foodRatePer100k"] = FOOD_RATES[cid]
            if cid == "telluride": t["mealsUnconfirmed"] = True
            taxes[cid] = t
            if not last["own"]: exempt(cid, [halves[i]["city"] if i in halves and series[i] else None for i in range(len(HALVES))], LETTERS_2027.get(cid))
            elif cid in STATE_COLLECTED_2027: exempt(cid, [], LETTERS_2027[cid])
    county_id = COUNTY_ID[last["county"]]
    members = ["co"] + ([county_id] if county_id in taxes or county_id in HAND else [])
    if dict(last["taxes"]).get("City"): members.append(city_id(code, last))
    elif id in RATES_2027 and id not in taxes:  # Its first tax
        taxes[id] = dict(id=id, name="Town of " + titled(last["name"]), kind="city", rates=[["2027-01-01", RATES_2027[id]]])
        exempt(id, [], LETTERS_2027.get(id)); members.append(id)
    for kind, rate in last["taxes"]:
        if kind in ("State", "County", "City"): continue
        d = district(kind, rate, last, code)
        if d and d not in members: members.append(d)
    if county_id == "eagle-county" and code == "440208" and "eagle-valley-rta" in members: sys.exit("El Jebel")
    place = dict(id=id, name=name, jurisdictions=members, _code=code)
    if main: place["partOf"] = main
    if code == "570018": place["rateOverrides"] = {"pitkin": 2600}
    if code == "430031": place["rateStarts"] = {"pprta": "2024-01-01"}
    places.append(place)

ids = {p["id"]: p for p in places}
hand_places = {p["id"]: p for p in rules["places"]}


def variant(of, id, name, district, main=None):
    base = ids.get(of) or hand_places[of]
    p = dict(id=id, name=name, jurisdictions=base["jurisdictions"] + ([district] if district else []))
    if main: p["partOf"] = main
    places.append(p); ids[id] = p


variant("jefferson-county", "evergreen", "Evergreen", "evergreen-fire")
variant("jefferson-county", "jefferson-county-west-metro-fire-area", "Jefferson County (unincorporated, West Metro Fire area)", "west-metro-fire", "jefferson-county")
variant("adams-county-rtd", "adams-county-fire-area", "Adams County (unincorporated, Adams County Fire area)", "adams-fire", "adams-county-rtd")
variant("arvada-adams", "arvada-adams-county-fire", "Arvada (Adams County Fire area)", "adams-fire", "arvada")
variant("clifton", "clifton-fire-area", "Clifton (Clifton Fire area)", "clifton-fire", "clifton")
variant("crawford", "crawford-hotchkiss-fire", "Crawford (Hotchkiss Fire area)", "hotchkiss-fire", "crawford")
variant("golden", "golden-west-metro-fire", "Golden (West Metro Fire area)", "west-metro-fire", "golden")
for town in ("edgewater", "morrison"): variant(town, town + "-other", f"{ids[town]['name']} (outside West Metro Fire)", None, town)
for id, d in NEW.items(): ids[id]["jurisdictions"].append(d)
for p in places:
    if (p.get("partOf") or p["id"]) in RAIL and "frpr" not in p["jurisdictions"]: p["jurisdictions"].append("frpr")

# How to tell the parts of a city or county apart
hand_rates = {j["id"]: j["rates"] for j in rules["jurisdictions"]}


def total(p, day):
    t = 0
    for j in p["jurisdictions"]:
        if j in p.get("rateOverrides", {}): t += p["rateOverrides"][j]; continue
        if j in hand_rates: t += sum(r["ratePer100k"] for r in hand_rates[j] if r["from"] <= day <= r.get("to", "9"))
        else: t += next((r for f, r in reversed(taxes[j]["rates"]) if f <= day), 0)
        if day < p.get("rateStarts", {}).get(j, ""): t -= 1000
    return t


def percent(r): return f"{r / 1000:.4f}".rstrip("0").rstrip(".") + "%"


notes = {}
SPECIFIC = {"edgewater": "West Metro Fire", "morrison": "West Metro Fire", "golden": "West Metro Fire", "crawford": "Hotchkiss Fire", "clifton": "Clifton Fire"}
for p in places + rules["places"]:
    if p.get("partOf") or p.get("areaNote"): continue
    parts = [q for q in places if q.get("partOf") == p["id"]]
    if not parts: continue
    base = p["name"].split(" (")[0]
    label = AREAS.get(p.get("_code"), (None, None))[1]
    p_label = label or ("Boulder County" if p["id"] == "longmont" else COUNTY_AREAS.get(p.get("_code")) or "")
    def named(q):
        inner = q["name"][q["name"].index("(") + 1:-1] if "(" in q["name"] else ""
        return re.sub(r"^unincorporated(, )?", "", inner)
    today, later = [(q, total(q, "2026-12-31")) for q in [p] + parts], [(q, total(q, "2027-01-02")) for q in [p] + parts]
    def listed(rows): return "; ".join(f"{percent(t)} {'in' if False else ''}{(named(q) if q is not p else p_label) or 'elsewhere'}".replace("  ", " ") for q, t in rows)
    text = f"The tax isn't the same in all of {base}. The printed rate shows which part a store is in. In 2026: {listed(today)}."
    if [t for _, t in later] != [t for _, t in today]: text += f" In 2027: {listed(later)}."
    if p["id"] in SPECIFIC: text += f" {SPECIFIC[p['id']]} covers only part of the area, and the app doesn't know exactly which."
    if p in places: p["areaNote"] = text; p["areaSource"] = "https://tax.colorado.gov/how-to-look-up-sales-use-tax-rates"
    else: notes[p["id"]] = text

CODES = {p["id"]: p["_code"] for p in places if "_code" in p}
for p in places: p.pop("_code", None)
clash = {p["id"] for p in places} & set(hand_places)
if clash: sys.exit(f"repeated places {clash}")
if len(ids) != len(places) or len({p["name"] for p in places}) != len(places): sys.exit(f"repeated {[n for n, c in Counter(p['name'] for p in places).items() if c > 1]} {[n for n, c in Counter(p['id'] for p in places).items() if c > 1]}")
for p in places:
    for j in p["jurisdictions"]:
        if j not in taxes and j not in HAND: sys.exit(f"{p['id']}: {j}?")
used = {j for p in places for j in p["jurisdictions"]}
if set(taxes) - used: sys.exit(f"unused {set(taxes) - used}")

LABELS = [("A", "Food for home consumption"), ("B", "Machinery and machine tools"), ("C", "Gas, electricity, etc., for residential use"), ("D", "Occasional sales for charitable organizations"), ("E", "Farm equipment"),
          ("G", "Food sold through vending machines"), ("H", "Certain medium and heavy duty vehicles, engines, motors and conversion parts purchased before 1/1/25 or 8/1/25 onward"), ("I", "Telephone and telegraph service"),
          ("J", "Gas and electricity for residential and commercial use"), ("K", "Renewable energy components"), ("L", "Beetle wood products"), ("M", "School-related sales"), ("O", "Property used in space flight"),
          ("P", "Machinery or machine tools equipment used for processing recovered materials"), ("Q", "Sales on retail and retail marijuana products"),
          ("R", "Manufactured homes, modular homes, tiny homes, or any closed panel system used to build a factory-built home"), ("S", "Diapers and incontinence products"), ("T", "Period products"),
          ("V", "Residential energy storage systems"), ("W", "Contact for exemptions"), ("X", "Decarbonizing building materials")]
out = dict(coverageFrom=START, updated="2026-12-31",
           sources={"tables": "https://tax.colorado.gov/how-to-look-up-sales-use-tax-rates", "changes": "https://tax.colorado.gov/sales-tax-rate-changes", "exemptions": "https://tax.colorado.gov/DR1002"},
           exemptionLabels=[dict(letter=a, label=b) for a, b in LABELS], exemptions=exemptions, areaNotes=notes,
           taxes=list(taxes.values()), places=sorted(places, key=lambda p: p["id"]))


def compact(value, depth=0):
    if isinstance(value, dict) and depth < 2: return "{\n" + ",\n".join(f"{json.dumps(k)}: {compact(v, depth + 1)}" for k, v in value.items()) + "\n}"
    if isinstance(value, list) and depth < 2: return "[\n" + ",\n".join(json.dumps(v, ensure_ascii=False) for v in value) + "\n]"
    return json.dumps(value, ensure_ascii=False)


open(f"{ENGINE}/Sources/TaxEngine/Resources/statewide.json", "w").write(compact(out) + "\n")
print("\n".join(log)); print(len(places), "places,", len(taxes), "taxes,", sum(1 for p in places if "partOf" not in p), "main places")
# Each place has to add up to the state's own rates in every half-year. Print those that don't, to look at by hand.
for p in places:
    for i, half in enumerate(HALVES):
        r = TABLE.get(CODES.get(p["id"]), {}).get(i)
        if r and (want := sum(rate for _, rate in r["taxes"])) != (got := total(p, half + "-15")): print(f"  {p['name']} {half}: {got}, state {want}")
