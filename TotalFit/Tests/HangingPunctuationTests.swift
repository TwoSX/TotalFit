import Testing
import TotalFit

struct HangingPunctuationTests {
    @Test(arguments: [0.0, 0.5, 1.0])
    func trailingPunctuationHangsByTheGivenFraction(fraction: Double) throws {
        let policy = BreakPolicy(hangPunctuation: fraction)
        let paragraph = try Fixtures.paragraph(Fixtures.english)
        var sawPunctuation = false
        for width in stride(from: 140.0, through: 400, by: 10) {
            let layout = try paragraph.layout(width: width, policy: policy)
            for line in layout.lines where !line.isHyphenated {
                let endsInMark = line.text.last.map { ".,".contains($0) } ?? false
                #expect(line.endHang == (endsInMark ? 3 * fraction : 0))
                sawPunctuation = sawPunctuation || endsInMark
            }
        }
        #expect(sawPunctuation)
    }

    @Test func openingQuoteHangsPastTheStartEdge() throws {
        let text = "“Quoted words open this paragraph and keep going long enough to need several lines."
        let layout = try Fixtures.paragraph(text).layout(width: 120, policy: BreakPolicy(hangQuotes: 1))
        let first = try #require(layout.lines.first)
        #expect(first.startHang == 7)
        #expect(first.fragments.first?.x == -7)
    }
}
