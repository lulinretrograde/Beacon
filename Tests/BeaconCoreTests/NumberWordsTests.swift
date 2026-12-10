import Testing
@testable import BeaconCore

struct NumberWordsTests {
    private func check(_ pairs: [(String, String)], _ location: SourceLocation = #_sourceLocation) {
        for (spoken, written) in pairs { #expect(NumberWords.digits(in: spoken) == written, sourceLocation: location) }
    }

    @Test func english() {
        check([
            ("Can you write down three things?", "Can you write down 3 things?"),
            ("We need two hundred and fifty euros.", "We need 250 euros."),
            ("It has twenty-five rooms and twelve doors.", "It has 25 rooms and 12 doors."),
            ("That is five hundred thousand people.", "That is 500,000 people."),
            ("It costs one thousand two hundred dollars.", "It costs 1200 dollars."),
            ("It was in nineteen eighty four, not twenty twenty six.", "It was in 1984, not 2026."),
            ("Pi is three point one four.", "Pi is 3.14."),
            ("The file has 5 hundred lines.", "The file has 500 lines."),
            ("We meet on the twenty third of December.", "We meet on the 23rd of December."),
            ("My five-year-old is here.", "My 5-year-old is here."),
            ("One, two, three, go.", "1, 2, 3, go."),
            ("There are two million of them.", "There are 2 million of them."),
            ("Two, three and four are fine.", "2, 3 and 4 are fine."),
            ("It is at zero percent.", "It is at 0 percent."),
        ])
    }

    @Test func englishWordsThatStay() {
        for text in ["No one knows that.", "This is the one I want.", "One of them is here.", "One day we will go.",
                     "About two thirds are done.", "Give me one or two days.", "The two of us went home.",
                     "First we eat, second we sleep.", "Hundreds of people came and went.", "A hundred times no."] {
            #expect(NumberWords.digits(in: text) == text)
        }
        check([("See page one and version one.", "See page 1 and version 1."), ("About one hundred people came.", "About 100 people came."),
               ("It takes a twenty second break.", "It takes a 20 second break.")])
    }

    @Test func german() {
        check([
            ("Ich brauche drei Äpfel und zwölf Eier.", "Ich brauche 3 Äpfel und 12 Eier."),
            ("Das kostet zweihundertfünfzig Euro.", "Das kostet 250 Euro."),
            ("Das kostet zwei hundert fünfzig Euro.", "Das kostet 250 Euro."),
            ("Es war neunzehnhundertvierundachtzig in Berlin.", "Es war 1984 in Berlin."),
            ("Wir haben fünfundzwanzigtausend Besucher gezählt.", "Wir haben 25.000 Besucher gezählt."),
            ("Im Jahr zweitausendsechsundzwanzig wird es besser.", "Im Jahr 2026 wird es besser."),
            ("Das sind drei Komma fünf Prozent.", "Das sind 3,5 Prozent."),
            ("Wir treffen uns am dreiundzwanzigsten Dezember.", "Wir treffen uns am 23. Dezember."),
            ("Wir sehen uns in acht Tagen um elf Uhr.", "Wir sehen uns in 8 Tagen um 11 Uhr."),
            ("Hundert Leute waren da.", "100 Leute waren da."),
            ("Es gibt zwei Millionen davon.", "Es gibt 2 Millionen davon."),
        ])
    }

    @Test func germanWordsThatStay() {
        for text in ["Ich habe eine Frage und ein Problem.", "Das dauert ein bis zwei Tage.", "Etwa zwei Drittel sind fertig.",
                     "Nimm dich in Acht vor dem Hund.", "Ich habe null Ahnung davon.", "Wir sollten darauf achten.",
                     "Hunderte Menschen waren da.", "Das war in den achtziger Jahren.", "Tausend Dank für alles!"] {
            #expect(NumberWords.digits(in: text) == text)
        }
    }

    @Test func otherLanguagesAreLeftAlone() {
        let text = "Ik heb acht appels en elf peren gekocht in de winkel."
        #expect(NumberWords.digits(in: text) == text)
    }

    @Test func liveNumbersWaitUntilTheyAreComplete() {
        func run(_ text: String) -> (steps: [String], text: String) {
            let parts = text.split(separator: " ").enumerated().map {
                LiveWord(String($1), start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.3)
            }
            var live = LiveTranscript(), steps: [String] = []
            for n in 1...parts.count {
                steps.append(live.update(Array(parts[..<n]), audioEnd: parts[n - 1].end + 0.1, fillers: .standard, digits: true))
            }
            steps.append(live.update(parts, audioEnd: parts.last!.end + 0.1, fillers: .standard, digits: true, final: true))
            return (steps, live.text)
        }
        let r = run("We need two hundred and fifty euros for three people.")
        #expect(r.text == "We need 250 euros for 3 people.")
        #expect(!r.steps.contains(" 2") && !r.steps.contains(" 200"))
        #expect(run("No one took two thirds of it, only twenty five.").text == "No one took two thirds of it, only 25.")
        #expect(run("Wir treffen uns am dreiundzwanzigsten Dezember um acht.").text == "Wir treffen uns am 23. Dezember um 8.")
    }
}
