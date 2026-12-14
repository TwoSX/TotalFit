import Foundation
import Testing
import TotalFit

struct HyphenationTests {
    @Test func generatedHyphenEndsTheLine() throws {
        let text = "extraordinary typography demonstrates considerable craftsmanship throughout"
        let layout = try Fixtures.paragraph(text, hyphenation: Fixtures.everyThirdLetter).layout(width: 110)
        let hyphenated = layout.lines.filter(\.isHyphenated)
        #expect(!hyphenated.isEmpty)
        for line in hyphenated {
            #expect(line.text.hasSuffix("-"))
            #expect(line.fragments.last?.text.hasSuffix("-") == true)
        }
        #expect(Fixtures.content(of: layout) == Fixtures.content(of: text))
    }

    @Test func existingHyphenBreaksWithoutAddingOne() throws {
        let text = "state-of-the-art well-known self-evident"
        let layout = try Fixtures.paragraph(text).layout(width: 60)
        #expect(layout.lines.allSatisfy { !$0.isHyphenated })
        #expect(layout.lines.contains { $0.text.hasSuffix("-") })
        #expect(layout.lines.map(\.text).joined().filter { $0 == "-" }.count == 5)
    }

    @Test func softHyphensAreBreakPointsAndNeverDrawn() throws {
        let text = "in\u{00AD}com\u{00AD}pre\u{00AD}hen\u{00AD}si\u{00AD}bil\u{00AD}i\u{00AD}ties abound"
        let layout = try Fixtures.paragraph(text).layout(width: 50)
        #expect(layout.lines.contains { $0.isHyphenated })
        #expect(layout.lines.allSatisfy { !$0.text.contains("\u{00AD}") })
    }

    @Test func noHyphenationKeepsWordsWhole() throws {
        let layout = try Fixtures.paragraph(Fixtures.english).layout(width: 120)
        #expect(layout.lines.allSatisfy { !$0.isHyphenated })
    }

    @Test func consecutiveHyphensCostMore() throws {
        let paragraph = try Fixtures.paragraph(Fixtures.english, hyphenation: Fixtures.everyThirdLetter)
        for width in stride(from: 100.0, through: 300, by: 10) {
            let layout = try paragraph.layout(width: width)
            for (upper, lower) in zip(layout.lines, layout.lines.dropFirst()) where upper.isHyphenated && lower.isHyphenated {
                #expect(lower.demerits >= 250)
            }
        }
    }

    @Test(arguments: ["en_US", "es_ES", "de_DE"])
    func systemHyphenationBreaksLongWords(identifier: String) throws {
        let locale = Locale(identifier: identifier)
        try #require(Hyphenation.isSystemHyphenationAvailable(for: locale))
        let word = switch identifier {
        case "es_ES": "extraordinariamente"
        case "de_DE": "Donaudampfschifffahrt"
        default: "internationalization"
        }
        let points = Hyphenation.system(locale: locale).points(in: word)
        #expect(!points.isEmpty)
        #expect(points.allSatisfy { $0 >= 2 && word.count - $0 >= 3 })
        #expect(points == points.sorted())
    }

    @Test func systemHyphenationRespectsMinimumWordLength() {
        let hyphenation = Hyphenation.system(locale: Locale(identifier: "en_US"), minimumWordLength: 30)
        #expect(hyphenation.points(in: "internationalization").isEmpty)
    }
}
