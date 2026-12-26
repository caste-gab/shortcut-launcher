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
    Calculation(text, locale: locale)?.formatted(locale: locale) ?? "-"
}

func expect(_ pairs: [(String, String)], _ message: String, locale: Locale = italian) {
    let wrong = pairs.filter { result($0.0, locale) != $0.1 }.map { "\($0.0) = \(result($0.0, locale)), not \($0.1)" }
    check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
}

expect([
    ("12*8", "96"), ("12 x 8", "96"), ("12×8", "96"), ("7-10", "-3"), ("7 − 10", "-3"), ("10:4", "2,5"), ("10/4", "2,5"),
    ("9÷3", "3"), ("2+3*4", "14"), ("(2+3)*4", "20"), ("8/2/2", "2"), ("10-3-2", "5"), ("3--2", "5"), ("-4+1", "-3"), ("10 mod 3", "1")
], "The four operations follow the usual order")
expect([
    ("2^10", "1024"), ("10*2^10", "10.240"), ("2**3", "8"), ("2^3^2", "512"), ("-2^2", "-4"), ("(-2)^2", "4"), ("2^-1", "0,5"), ("5²", "25"), ("2³+1", "9"), ("4^0,5", "2")
], "Powers bind tighter than the sign and group from the right")
expect([
    ("√9", "3"), ("sqrt(16)", "4"), ("sqrt 16 + 1", "5"), ("radice(16)", "4"), ("radice di 81", "9"), ("radice quadrata di 2", "1,4142135623731"),
    ("radice cubica di 27", "3"), ("∛-8", "-2"), ("cbrt(27)", "3"), ("radice(32; 5)", "2"), ("radice(-27;3)", "-3"), ("2√9", "6"),
    ("square root of 49", "7"), ("cube root of 8", "2"), ("raíz cuadrada de 25", "5"), ("raiz cubica de 64", "4"), ("√(9+16)", "5")
], "Square, cube, and other roots, also in words")
expect([
    ("20%", "0,2"), ("15% di 80", "12"), ("15% of 80", "12"), ("15% de 80", "12"), ("200+10%", "220"), ("200-10%", "180"), ("50*10%", "5"), ("100+5%+5%", "110,25")
], "Percentages work like on a calculator")
expect([
    ("sin(30)", "0,5"), ("sin 30°", "0,5"), ("cos(60)", "0,5"), ("tan(45)", "1"), ("sen(90)", "1"), ("cos(90)", "0"), ("sin(pi/2)", "1"), ("cos(π)", "-1"),
    ("sin(180)", "0"), ("asin(1)", "90"), ("arcsin(0,5)", "30"), ("acos(0)", "90"), ("atan(1)", "45"), ("2sin(30)", "1")
], "Angles are in degrees, or in radians when they contain pi")
check(
    Calculation("sin(30)", locale: italian)?.angle == .degrees && Calculation("sin(pi/2)", locale: italian)?.angle == .radians
        && Calculation("asin(1)", locale: italian)?.angle == .degrees && Calculation("2+2", locale: italian)?.angle == nil,
    "The unit of the angles is known"
)
expect([
    ("ln(e)", "1"), ("log(1000)", "3"), ("log2(8)", "3"), ("log(8;2)", "3"), ("exp(0)", "1"), ("5!", "120"), ("0!", "1"), ("3!+1", "7"),
    ("abs(-3)", "3"), ("2pi", "6,28318530717959"), ("2(3+4)", "14"), ("(1+2)(3+4)", "21"), ("pi*2", "6,28318530717959"), ("round(2,6)", "3"), ("floor(2,6)", "2"), ("ceil(2,1)", "3")
], "Logarithms, factorials, constants, and multiplications without a sign")
expect([
    ("0,1+0,2", "0,3"), ("0.1+0.2", "0,3"), ("1.000+1", "1001"), ("1.000,5+1", "1001,5"), ("1.234.567+1", "1.234.568"), ("0.125*8", "1"),
    ("1,000.5+1", "1001,5"), ("2,5*2", "5"), ("1.5*2", "3"), (",5+1", "1,5"), ("1e3+1", "1001"), ("2,5e-1*2", "0,5")
], "In Italian the comma marks the decimals, and the point also when it cannot mark the thousands")
expect([
    ("1,000+1", "1,001"), ("1.5*2", "3"), ("0,5*2", "1"), ("log(8,2)", "3"), ("log(8;2)", "3"), ("1,234.5*2", "2,469"), ("root(27,3)", "3")
], "In English the point marks the decimals, and the comma separates two values", locale: english)
expect([
    ("999999*999999", "999.998.000.001"), ("10/3", "3,33333333333333"), ("2^70", "1,18059162071741E21"), ("1/3*3", "1"), ("0*-1", "0")
], "Long results stay readable")
check(Calculation("1234,5*2", locale: italian)?.copied(locale: italian) == "2469", "The copied result has no separators of the thousands")
check(Calculation("1/4", locale: italian)?.copied(locale: italian) == "0,25", "The copied result keeps the decimals of the user")

let ordinary = [
    "", " ", "5", "-5", "3,14", "pi", "e", "x", "cal", "log", "sin", "mail", "e-mail", "c++", "a+b", "12*", "*12", "(2+3", "2+3)", "()", "2 3", "10 di 3",
    "1+", "sqrt", "radice", "radice di", "iphone 15", "windows 11", "3 porcellini", "1,2,3", "1.2.3", "covid-19", "2++", "!", "%", "5%3", "min(2)", "https://example.com/1"
]
let mistaken = ordinary.filter { Calculation($0, locale: italian) != nil }
check(mistaken.isEmpty, "Ordinary searches and unfinished calculations are not results \(mistaken)")
let impossible = ["1/0", "0/0", "√-1", "ln(0)", "ln(-1)", "tan(90)", "171!", "2,5!", "(-1)!", "10^400", "asin(2)", "5 mod 0", "radice(4;0)", "(-8)^(1/3)"]
let answered = impossible.filter { Calculation($0, locale: italian) != nil }
check(answered.isEmpty, "What has no real result shows nothing \(answered)")
check(Calculation(String(repeating: "(", count: 100_000) + "1+1", locale: italian) == nil, "A very long text is refused")
check(Calculation(String(repeating: "-", count: 180) + "1+1", locale: italian) != nil, "Many signs in a row are not a problem")
exit(failures == 0 ? 0 : 1)
