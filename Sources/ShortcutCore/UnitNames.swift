/// A unit of measure. Its value in the base unit of its kind is `amount * factor + offset`.
struct MeasureUnit: Equatable, Sendable {
    enum Kind: Sendable {
        case length, weight, temperature, angle, volume, area, speed, time, data, dataSpeed, energy, power, pressure
    }

    let kind: Kind
    /// How the unit is written in a result.
    let symbol: String
    let factor: Double
    var offset = 0.0
    /// What the user can write: lowercase, without accents, in English, Italian, and Spanish.
    let names: [String]
}

/// The units the search understands. The factors are the exact ones, where a definition exists.
/// Cups, spoons, pints, and gallons are the American ones.
extension MeasureUnit {
    static let all: [MeasureUnit] = lengths + weights + temperatures + angles + volumes + areas + speeds + times
        + data + dataSpeeds + energies + powers + pressures

    private static func unit(_ kind: Kind, _ symbol: String, _ factor: Double, _ names: String, offset: Double = 0) -> MeasureUnit {
        MeasureUnit(
            kind: kind, symbol: symbol, factor: factor, offset: offset,
            names: names.split(separator: ",").map { $0.trimmingPrefix(while: \.isWhitespace) }.map(String.init)
        )
    }

    /// Metres.
    private static let lengths: [MeasureUnit] = [
        unit(.length, "mm", 0.001, "mm, millimetro, millimetri, millimetre, millimetres, millimeter, millimeters, milimetro, milimetros"),
        unit(.length, "cm", 0.01, "cm, centimetro, centimetri, centimetre, centimetres, centimeter, centimeters, centimetros"),
        unit(.length, "dm", 0.1, "dm, decimetro, decimetri, decimetre, decimetres, decimeter, decimeters, decimetros"),
        unit(.length, "m", 1, "m, mt, metro, metri, metre, metres, meter, meters, metros"),
        unit(.length, "km", 1000, "km, chilometro, chilometri, kilometre, kilometres, kilometer, kilometers, kilometro, kilometros"),
        unit(.length, "in", 0.0254, "in, \", ″, pollice, pollici, inch, inches, pulgada, pulgadas"),
        unit(.length, "ft", 0.3048, "ft, ', ′, piede, piedi, foot, feet, pie, pies"),
        unit(.length, "yd", 0.9144, "yd, iarda, iarde, yard, yards, yarda, yardas"),
        unit(.length, "mi", 1609.344, "mi, miglio, miglia, mile, miles, milla, millas"),
        unit(.length, "nmi", 1852, "nmi, miglio nautico, miglia nautiche, nautical mile, nautical miles, milla nautica, millas nauticas")
    ]

    /// Kilograms.
    private static let weights: [MeasureUnit] = [
        unit(.weight, "mg", 1e-6, "mg, milligrammo, milligrammi, milligram, milligrams, miligramo, miligramos"),
        unit(.weight, "g", 0.001, "g, gr, grammo, grammi, gram, grams, gramo, gramos"),
        unit(.weight, "hg", 0.1, "hg, etto, etti, hectogram, hectograms, hectogramo, hectogramos"),
        unit(.weight, "kg", 1, "kg, kilo, kilos, chilo, chili, chilogrammo, chilogrammi, kilogram, kilograms, kilogramo, kilogramos"),
        unit(.weight, "q", 100, "q, quintale, quintali, quintal, quintals, quintales"),
        unit(.weight, "t", 1000, "t, tonnellata, tonnellate, tonne, tonnes, metric ton, metric tons, tonelada, toneladas"),
        unit(.weight, "oz", 0.028349523125, "oz, oncia, once, ounce, ounces, onza, onzas"),
        unit(.weight, "lb", 0.45359237, "lb, lbs, libbra, libbre, pound, pounds, libra, libras"),
        unit(.weight, "st", 6.35029318, "st, stone, stones"),
        unit(.weight, "ct", 0.0002, "ct, carato, carati, carat, carats, quilate, quilates")
    ]

    /// Kelvin.
    private static let temperatures: [MeasureUnit] = [
        unit(
            .temperature, "°C", 1,
            "c, °c, celsius, centigradi, gradi, grado, gradi celsius, gradi centigradi, degree, degrees, degrees celsius, grados, grados celsius, centigrados, grados centigrados",
            offset: 273.15
        ),
        unit(
            .temperature, "°F", 5.0 / 9, "f, °f, fahrenheit, gradi fahrenheit, degrees fahrenheit, grados fahrenheit",
            offset: 273.15 - 32 * 5.0 / 9
        ),
        unit(.temperature, "K", 1, "k, kelvin, kelvins")
    ]

    /// Radians.
    private static let angles: [MeasureUnit] = [
        unit(.angle, "°", .pi / 180, "°, deg, gradi, grado, degree, degrees, grados"),
        unit(.angle, "rad", 1, "rad, radiante, radianti, radian, radians, radianes")
    ]

    /// Litres.
    private static let volumes: [MeasureUnit] = [
        unit(.volume, "ml", 0.001, "ml, cc, cm3, millilitro, millilitri, millilitre, millilitres, milliliter, milliliters, mililitro, mililitros, centimetri cubi, cubic centimetres, cubic centimeters, centimetros cubicos"),
        unit(.volume, "cl", 0.01, "cl, centilitro, centilitri, centilitre, centilitres, centiliter, centiliters, centilitros"),
        unit(.volume, "dl", 0.1, "dl, decilitro, decilitri, decilitre, decilitres, deciliter, deciliters, decilitros"),
        unit(.volume, "l", 1, "l, lt, litro, litri, litre, litres, liter, liters, litros"),
        unit(.volume, "m³", 1000, "m3, mc, metro cubo, metri cubi, cubic metre, cubic metres, cubic meter, cubic meters, metro cubico, metros cubicos"),
        unit(.volume, "tsp", 0.00492892159375, "tsp, cucchiaino, cucchiaini, teaspoon, teaspoons, cucharadita, cucharaditas"),
        unit(.volume, "tbsp", 0.01478676478125, "tbsp, cucchiaio, cucchiai, tablespoon, tablespoons, cucharada, cucharadas"),
        unit(.volume, "fl oz", 0.0295735295625, "fl oz, floz, oncia liquida, once liquide, fluid ounce, fluid ounces, onza liquida, onzas liquidas"),
        unit(.volume, "cup", 0.2365882365, "cup, cups, tazza, tazze, taza, tazas"),
        unit(.volume, "pt", 0.473176473, "pt, pinta, pinte, pint, pints, pintas"),
        unit(.volume, "gal", 3.785411784, "gal, gallone, galloni, gallon, gallons, galon, galones")
    ]

    /// Square metres.
    private static let areas: [MeasureUnit] = [
        unit(.area, "cm²", 0.0001, "cm2, cmq, centimetro quadrato, centimetri quadrati, centimetri quadri, square centimetres, square centimeters, centimetros cuadrados"),
        unit(.area, "m²", 1, "m2, mq, metro quadrato, metro quadro, metri quadrati, metri quadri, square metre, square metres, square meter, square meters, sqm, metro cuadrado, metros cuadrados"),
        unit(.area, "ha", 10_000, "ha, ettaro, ettari, hectare, hectares, hectarea, hectareas"),
        unit(.area, "km²", 1e6, "km2, kmq, chilometro quadrato, chilometri quadrati, chilometri quadri, square kilometres, square kilometers, kilometro cuadrado, kilometros cuadrados"),
        unit(.area, "in²", 0.00064516, "in2, sq in, pollici quadrati, square inch, square inches, pulgadas cuadradas"),
        unit(.area, "ft²", 0.09290304, "ft2, sq ft, sqft, piede quadrato, piedi quadrati, square foot, square feet, pies cuadrados"),
        unit(.area, "yd²", 0.83612736, "yd2, sq yd, iarde quadrate, square yard, square yards, yardas cuadradas"),
        unit(.area, "ac", 4046.8564224, "ac, acro, acri, acre, acres"),
        unit(.area, "mi²", 2_589_988.110336, "mi2, sq mi, miglia quadrate, square mile, square miles, millas cuadradas")
    ]

    /// Metres per second.
    private static let speeds: [MeasureUnit] = [
        unit(.speed, "m/s", 1, "m/s, metri al secondo, metres per second, meters per second, metros por segundo"),
        unit(.speed, "km/h", 1 / 3.6, "km/h, kmh, kph, km/ora, chilometri orari, chilometri all'ora, kilometres per hour, kilometers per hour, kilometros por hora"),
        unit(.speed, "mph", 0.44704, "mph, mi/h, miglia orarie, miglia all'ora, miles per hour, millas por hora"),
        unit(.speed, "kn", 1852.0 / 3600, "kn, kt, nodo, nodi, knot, knots, nudo, nudos"),
        unit(.speed, "ft/s", 0.3048, "ft/s, fps, piedi al secondo, feet per second, pies por segundo")
    ]

    /// Seconds. A year has 365 days; months are left out because their length changes.
    private static let times: [MeasureUnit] = [
        unit(.time, "ms", 0.001, "ms, millisecondo, millisecondi, millisecond, milliseconds, milisegundo, milisegundos"),
        unit(.time, "s", 1, "s, sec, secondo, secondi, second, seconds, segundo, segundos"),
        unit(.time, "min", 60, "min, minuto, minuti, minute, minutes, minutos"),
        unit(.time, "h", 3600, "h, ora, ore, hour, hours, hora, horas"),
        unit(.time, "day", 86_400, "d, gg, giorno, giorni, day, days, dia, dias"),
        unit(.time, "week", 604_800, "settimana, settimane, week, weeks, semana, semanas"),
        unit(.time, "year", 31_536_000, "anno, anni, year, years, ano, anos")
    ]

    /// Bytes. The names with an i, such as mib, count by 1024.
    private static let data: [MeasureUnit] = [
        unit(.data, "bit", 0.125, "bit, bits"),
        unit(.data, "B", 1, "b, byte, bytes"),
        unit(.data, "kB", 1e3, "kb, kilobyte, kilobytes"),
        unit(.data, "MB", 1e6, "mb, mega, megabyte, megabytes"),
        unit(.data, "GB", 1e9, "gb, giga, gigabyte, gigabytes"),
        unit(.data, "TB", 1e12, "tb, tera, terabyte, terabytes"),
        unit(.data, "PB", 1e15, "pb, petabyte, petabytes"),
        unit(.data, "KiB", 1024, "kib, kibibyte, kibibytes"),
        unit(.data, "MiB", 1_048_576, "mib, mebibyte, mebibytes"),
        unit(.data, "GiB", 1_073_741_824, "gib, gibibyte, gibibytes"),
        unit(.data, "TiB", 1_099_511_627_776, "tib, tebibyte, tebibytes"),
        unit(.data, "kbit", 125, "kbit, kilobit, kilobits"),
        unit(.data, "Mbit", 125_000, "mbit, megabit, megabits"),
        unit(.data, "Gbit", 125_000_000, "gbit, gigabit, gigabits")
    ]

    /// Bytes per second.
    private static let dataSpeeds: [MeasureUnit] = [
        unit(.dataSpeed, "kbps", 125, "kbps, kbit/s"),
        unit(.dataSpeed, "Mbps", 125_000, "mbps, mbit/s, mega al secondo"),
        unit(.dataSpeed, "Gbps", 125_000_000, "gbps, gbit/s"),
        unit(.dataSpeed, "kB/s", 1e3, "kb/s"),
        unit(.dataSpeed, "MB/s", 1e6, "mb/s"),
        unit(.dataSpeed, "GB/s", 1e9, "gb/s")
    ]

    /// Joules.
    private static let energies: [MeasureUnit] = [
        unit(.energy, "J", 1, "j, joule, joules, julio, julios"),
        unit(.energy, "kJ", 1000, "kj, kilojoule, kilojoules, kilojulio, kilojulios"),
        unit(.energy, "cal", 4.184, "cal"),
        unit(.energy, "kcal", 4184, "kcal, caloria, calorie, calorias, calories, chilocalorie, kilocalories, kilocalorias"),
        unit(.energy, "Wh", 3600, "wh, wattora, watt hour, watt hours"),
        unit(.energy, "kWh", 3.6e6, "kwh, kilowattora, chilowattora, kilowatt hour, kilowatt hours, kilovatio hora, kilovatios hora"),
        unit(.energy, "BTU", 1055.05585262, "btu")
    ]

    /// Watts.
    private static let powers: [MeasureUnit] = [
        unit(.power, "W", 1, "w, watt, watts, vatio, vatios"),
        unit(.power, "kW", 1000, "kw, kilowatt, chilowatt, kilowatts, kilovatio, kilovatios"),
        unit(.power, "CV", 735.49875, "cv, ps, cavallo, cavalli, cavalli vapore, caballo, caballos, caballos de vapor"),
        unit(.power, "hp", 745.69987158227022, "hp, horsepower")
    ]

    /// Pascals.
    private static let pressures: [MeasureUnit] = [
        unit(.pressure, "Pa", 1, "pa, pascal, pascals"),
        unit(.pressure, "hPa", 100, "hpa, ettopascal, hectopascal, hectopascals"),
        unit(.pressure, "kPa", 1000, "kpa, kilopascal, kilopascals"),
        unit(.pressure, "mbar", 100, "mbar, millibar, millibars, milibar, milibares"),
        unit(.pressure, "bar", 100_000, "bar, bars, bares"),
        unit(.pressure, "atm", 101_325, "atm, atmosfera, atmosfere, atmosphere, atmospheres, atmosferas"),
        unit(.pressure, "psi", 6894.757293168, "psi"),
        unit(.pressure, "mmHg", 133.322387415, "mmhg, torr")
    ]
}
