import Foundation
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/Rome")!

@MainActor
func moment(_ text: String) -> Date {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = calendar.timeZone
    format.dateFormat = "yyyy-MM-dd HH:mm"
    return format.date(from: text)!
}

/// What was understood, as "year-month-day hour:minute|title", with a "?" when the hour was not written.
@MainActor
func read(_ text: String, at now: String) -> String {
    guard let request = ReminderRequest(text, now: moment(now), calendar: calendar) else { return "-" }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = calendar.timeZone
    format.dateFormat = "yy-MM-dd HH:mm"
    return "\(format.string(from: request.date))\(request.hasTime ? "" : "?")|\(request.title)"
}

@MainActor
func expect(at now: String = "2026-12-26 15:00", _ pairs: [(String, String)], _ message: String) {
    let wrong = pairs.filter { read($0.0, at: now) != $0.1 }.map { "\($0.0) = \(read($0.0, at: now)), not \($0.1)" }
    check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
}

// The 26th of December 2026 is a Saturday.
expect([
    ("chiamare Anna alle 18", "26-12-26 18:00|chiamare Anna"), ("Alle 18:30 chiamare Anna", "26-12-26 18:30|chiamare Anna"), ("treno alle 18.45", "26-12-26 18:45|treno"),
    ("treno alle ore 18", "26-12-26 18:00|treno"), ("riunione alle 14", "26-12-27 14:00|riunione"), ("sveglia alle 07:00", "26-12-27 07:00|sveglia"),
    ("telefonare a mezzanotte", "26-12-27 00:00|telefonare"), ("pranzo a mezzogiorno", "26-12-27 12:00|pranzo"), ("alle 18", "26-12-26 18:00|alle 18")
], "an hour is the next time the clock says it")
expect([
    ("chiamare Anna alle 6", "26-12-26 18:00|chiamare Anna"), ("tè alle 5 e mezza", "26-12-26 17:30|tè"), ("tè alle 6 e un quarto", "26-12-26 18:15|tè"), ("pranzo all’una", "26-12-27 13:00|pranzo"),
    ("corsa alle 8 di mattina", "26-12-27 08:00|corsa"), ("film alle 9 di sera", "26-12-26 21:00|film"), ("riposo alle 3 del pomeriggio", "26-12-27 15:00|riposo")
], "also as people say it")
expect(at: "2026-12-26 22:00", [("volo alle 6", "26-12-27 06:00|volo"), ("visita alle 3", "26-12-27 15:00|visita"), ("medicina alle 11", "26-12-26 23:00|medicina")], "nobody wants to be called at three in the night")
expect([
    ("domani alle 9 riunione con Luca", "26-12-27 09:00|riunione con Luca"), ("riunione dopodomani alle 15", "26-12-28 15:00|riunione"), ("domani alle 3 dentista", "26-12-27 15:00|dentista"),
    ("stasera alle 8 film", "26-12-26 20:00|film"), ("lunedì alle 10 dentista", "26-12-28 10:00|dentista"), ("dentista giovedì alle 4 e mezza", "26-12-31 16:30|dentista"), ("dentista lunedi mattina", "26-12-28 09:00?|dentista"),
    ("sabato alle 10 mercato", "27-01-02 10:00|mercato"), ("sabato alle 18 aperitivo", "26-12-26 18:00|aperitivo"), ("visita il 5 gennaio alle 9", "27-01-05 09:00|visita"), ("24 dicembre alle 20 cena", "27-12-24 20:00|cena")
], "with a day, a day of the week, or a date")
expect([
    ("pagare la bolletta domani", "26-12-27 09:00?|pagare la bolletta"), ("domani sera cena", "26-12-27 20:00?|cena"), ("compleanno di Luca 5 gennaio", "27-01-05 09:00?|compleanno di Luca"), ("stasera film", "26-12-26 20:00?|film")
], "a day alone has an hour to propose")
expect([
    ("tra 20 minuti girare la torta", "26-12-26 15:20|girare la torta"), ("torta fra 5 min", "26-12-26 15:05|torta"), ("uscire fra un’ora", "26-12-26 16:00|uscire"), ("uscire tra mezz'ora", "26-12-26 15:30|uscire"),
    ("uscire tra 2 ore", "26-12-26 17:00|uscire"), ("annaffiare tra 3 giorni", "26-12-29 15:00|annaffiare"), ("controllo tra una settimana", "27-01-02 15:00|controllo")
], "or a while from now")
expect([("ricordami di chiamare Anna alle 18", "26-12-26 18:00|chiamare Anna"), ("Ricorda di uscire tra 5 minuti", "26-12-26 15:05|uscire")], "the words that ask are not part of it")
expect([
    ("comprare 18 uova", "-"), ("correre 5 km in 20 minuti", "-"), ("oggi ho visto Anna", "-"), ("palestra ogni lunedì alle 18", "-"), ("aperto dalle 9 alle 18", "-"), ("alle 25", "-"), ("alle 18:75", "-"),
    ("idea per il menu", "-"), ("ore 18", "-"), ("", "-"), ("oggi alle 14", "-"), ("comprare 2 set di lenzuola", "-")
], "other notes are left alone")
expect([
    ("call Anna at 6pm", "26-12-26 18:00|call Anna"), ("call Anna at 6:30 pm", "26-12-26 18:30|call Anna"), ("tea at 6:30 pm", "26-12-26 18:30|tea"), ("wake up at 7 am", "26-12-27 07:00|wake up"), ("call Anna at 6", "26-12-26 18:00|call Anna"),
    ("meeting tomorrow at 3", "26-12-27 15:00|meeting"), ("Tomorrow at 9 meeting", "26-12-27 09:00|meeting"), ("lunch at noon", "26-12-27 12:00|lunch"), ("dentist on Monday at 10", "26-12-28 10:00|dentist"),
    ("visit on January 5 at 9 am", "27-01-05 09:00|visit"), ("visit 5th of January", "27-01-05 09:00?|visit"), ("movie tonight", "26-12-26 20:00?|movie"), ("cake in 20 minutes", "26-12-26 15:20|cake"),
    ("leave in half an hour", "26-12-26 15:30|leave"), ("leave in an hour", "26-12-26 16:00|leave"), ("remind me to call Anna at 18:00", "26-12-26 18:00|call Anna"), ("buy 6 eggs", "-"), ("gym every Monday at 6", "-"), ("made in Italy", "-")
], "in English")
expect([
    ("llamar a Ana a las 18", "26-12-26 18:00|llamar a Ana"), ("comida a la una", "26-12-27 13:00|comida"), ("correr a las 8 de la mañana", "26-12-27 08:00|correr"), ("cine a las 9 de la noche", "26-12-26 21:00|cine"),
    ("té a las 6 y media", "26-12-26 18:30|té"), ("reunión mañana a las 9", "26-12-27 09:00|reunión"), ("pagar mañana por la mañana", "26-12-27 09:00?|pagar"), ("pagar pasado mañana", "26-12-28 09:00?|pagar"),
    ("comida a mediodía", "26-12-27 12:00|comida"), ("dentista el lunes a las 10", "26-12-28 10:00|dentista"), ("dentista el miércoles a las 10", "26-12-30 10:00|dentista"), ("visita el 5 de enero a las 9", "27-01-05 09:00|visita"), ("pastel en 20 minutos", "26-12-26 15:20|pastel"), ("salir dentro de media hora", "26-12-26 15:30|salir"),
    ("recuérdame llamar a Ana a las 18", "26-12-26 18:00|llamar a Ana"), ("comprar 6 huevos", "-"), ("gimnasio cada lunes a las 18", "-")
], "and in Spanish")
expect(at: "2027-03-27 15:00", [("sveglia domani alle 9", "27-03-28 09:00|sveglia"), ("uscire tra 1 giorno", "27-03-28 15:00|uscire")], "the day the clocks change does not move the hour")
expect([("call Anna domani alle 9", "26-12-27 09:00|call Anna"), ("riunione Monday alle 10", "26-12-28 10:00|riunione")], "the languages can be mixed")

// Who has a Mac in English may still write in Italian.
for language in ["automatic", "en", "it", "es"] {
    UserDefaults.standard.set(language, forKey: AppLanguage.key)
    let wrong = [("bere acqua tra 1 minuto", "26-12-26 15:01|bere acqua"), ("drink water in 1 minute", "26-12-26 15:01|drink water"), ("beber agua en 1 minuto", "26-12-26 15:01|beber agua")]
        .filter { read($0.0, at: "2026-12-26 15:00") != $0.1 }
    check(wrong.isEmpty, "the three languages are understood with the app in \(language) \(wrong.map(\.0))")
}
UserDefaults.standard.removeObject(forKey: AppLanguage.key)

let start = Date()
for _ in 1...100 { _ = ReminderRequest("una nota qualsiasi, senza nessuna ora da ricordare, abbastanza lunga") }
let time = Date().timeIntervalSince(start) * 10
check(time < 5, "reading a note is quick (\((time * 100).rounded() / 100) ms)")
check(ReminderRequest(String(repeating: "alle 18 ", count: 20_000)) == nil, "a very long text is refused")
