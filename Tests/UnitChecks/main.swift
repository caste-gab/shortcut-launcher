import Foundation
import ShortcutCore

nonisolated(unsafe) var failures = 0
func check(_ condition: Bool, _ message: String) {
    print("\(condition ? "PASS" : "FAIL"): \(message)")
    if !condition { failures += 1 }
}

let italian = Locale(identifier: "it_IT")
let english = Locale(identifier: "en_US")

func result(_ text: String, _ locale: Locale = italian) -> String {
    UnitConversion(text, locale: locale)?.formatted(locale: locale) ?? "-"
}

func expect(_ pairs: [(String, String)], _ message: String, locale: Locale = italian) {
    let wrong = pairs.filter { result($0.0, locale) != $0.1 }.map { "\($0.0) = \(result($0.0, locale)), not \($0.1)" }
    check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
}

expect([
    ("10 km in miglia", "6,2137 mi"), ("26,2 miglia in km", "42,1648 km"), ("180 cm in piedi", "5,9055 ft"), ("5 in in cm", "12,7 cm"),
    ("5 pollici in cm", "12,7 cm"), ("1 miglio nautico in km", "1,852 km"), ("100 iarde in metri", "91,44 m"), ("12\" in cm", "30,48 cm"), ("6' in m", "1,8288 m")
], "Lengths")
expect([
    ("70 kg in libbre", "154,3236 lb"), ("1 lb in g", "453,5924 g"), ("8 once in grammi", "226,7962 g"), ("2 etti in g", "200 g"),
    ("1,5 t in kg", "1500 kg"), ("3 quintali in kg", "300 kg"), ("11 stone in kg", "69,8532 kg")
], "Weights")
expect([
    ("30 c in f", "86 °F"), ("100 °F in °C", "37,7778 °C"), ("-40 f in c", "-40 °C"), ("0 celsius in kelvin", "273,15 K"),
    ("30 gradi in fahrenheit", "86 °F"), ("180 gradi in radianti", "3,1416 rad"), ("350 gradi fahrenheit in gradi celsius", "176,6667 °C"), ("1 rad in gradi", "57,2958 °")
], "Temperatures, and degrees that are angles when the other unit is an angle")
expect([
    ("1 gallone in litri", "3,7854 l"), ("2 tazze in ml", "473,1765 ml"), ("33 cl in ml", "330 ml"), ("1 m3 in litri", "1000 l"), ("12 fl oz in ml", "354,8824 ml"), ("1/2 tazza in ml", "118,2941 ml")
], "Volumes")
expect([
    ("80 mq in piedi quadrati", "861,1128 ft²"), ("1 ettaro in m²", "10.000 m²"), ("5 acri in ettari", "2,0234 ha"), ("2 km^2 in ha", "200 ha")
], "Areas")
expect([
    ("100 km/h in mph", "62,1371 mph"), ("10 m/s in km/h", "36 km/h"), ("20 nodi in km/h", "37,04 km/h"), ("60 miglia orarie in km/h", "96,5606 km/h"), ("90 kmh in m/s", "25 m/s")
], "Speeds")
expect([
    ("90 minuti in ore", "1,5 h"), ("24 ore in giorni", "1 giorno"), ("2 settimane in giorni", "14 giorni"), ("1 anno in ore", "8760 h"), ("3 h in min", "180 min"), ("14 giorni in settimane", "2 settimane")
], "Times, with days that have one or more")
expect([
    ("1 tb in gb", "1000 GB"), ("1 gib in mib", "1024 MiB"), ("100 mbps in mb/s", "12,5 MB/s"), ("8 mbit in mb", "1 MB"), ("1024 kib in mib", "1 MiB")
], "Data and its speed")
expect([
    ("100 cv in kw", "73,5499 kW"), ("100 hp in kw", "74,57 kW"), ("500 kcal in kj", "2092 kJ"), ("1 kwh in kj", "3600 kJ"), ("2 bar in psi", "29,0075 psi"), ("1 atm in hpa", "1013,25 hPa")
], "Power, energy, and pressure")
expect([
    ("10km in mi", "6,2137 mi"), ("  10   KM   IN   Miglia ", "6,2137 mi"), ("10 km to miles", "6,2137 mi"), ("10 km en millas", "6,2137 mi"), ("10 km a millas", "6,2137 mi"),
    ("10 km -> mi", "6,2137 mi"), ("10 km = mi", "6,2137 mi"), ("10 km→mi", "6,2137 mi"), ("10 kilometres as miles", "6,2137 mi"), ("10 kilómetros en metros", "10.000 m"), ("2*5 km in mi", "6,2137 mi")
], "Written in three languages, with or without spaces, and with a calculation as the amount")
expect([
    ("1,5 km in m", "1500 m"), ("1.5 km in m", "1500 m"), ("1.000 m in km", "1 km"), ("1 mm in km", "0,000001 km"), ("1 g in t", "0,000001 t"), ("5 km in km", "5 km"), ("0 kg in lb", "0 lb")
], "The amount follows the format of the user, and small results are not rounded to zero")
expect([("1,500 m in km", "1.5 km"), ("2.5 lb in kg", "1.134 kg")], "In English the point marks the decimals", locale: english)

check(UnitConversion("1,5 t in g", locale: italian)?.copied(locale: italian) == "1500000", "What is copied is the number, without separators of the thousands")
check(UnitConversion("10 km in miglia", locale: italian)?.copied(locale: italian) == "6,2137", "The copied number is the one on the screen")

let ordinary = [
    "", "10 km", "km in miglia", "10 km in", "10 in miglia", "10 km in kg", "10 euro in dollari", "roma in treno", "3 porcellini in tv", "10 cose in casa",
    "treno a milano", "24 ore in tv", "5 a 4", "10 c", "100 m in salita", "12*8", "km", "1 in 5", "da 10 km a 5 km", "10 km in miglia al giorno"
]
let mistaken = ordinary.filter { UnitConversion($0, locale: italian) != nil }
check(mistaken.isEmpty, "Ordinary searches are not conversions \(mistaken)")
check(UnitConversion(String(repeating: "1", count: 100_000) + " km in mi", locale: italian) == nil, "A very long text is refused")
let repeated = UnitConversion.ambiguousNames
check(repeated.isEmpty, "No name belongs to two units of the same kind \(repeated)")
exit(failures == 0 ? 0 : 1)
