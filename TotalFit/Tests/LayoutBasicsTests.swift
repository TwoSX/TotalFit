import Testing
import TotalFit

struct LayoutBasicsTests {
    @Test func emptyTextHasNoLines() throws {
        for text in ["", "   ", "\n\t "] {
            let layout = try Fixtures.paragraph(text).layout(width: 100)
            #expect(layout.lines.isEmpty)
            #expect(layout.pass == .fit)
        }
    }

    @Test func shortTextSetsOneUnstretchedLine() throws {
        let layout = try Fixtures.paragraph("Hello world").layout(width: 300)
        let line = try #require(layout.lines.first)
        #expect(layout.lines.count == 1)
        #expect(line.isLast)
        #expect(line.text == "Hello world")
        #expect(line.wordSpacing == 0)
        #expect(line.letterSpacing == 0)
        #expect(abs(line.endX - line.naturalWidth) < 1e-9)
    }

    @Test func whitespaceCollapsesToSingleSpaces() throws {
        let layout = try Fixtures.paragraph("  one\n\ntwo\t three  ").layout(width: 500)
        #expect(layout.lines.map(\.text) == ["one two three"])
    }

    @Test(arguments: [0.0, -10, .nan, .infinity])
    func invalidWidthThrows(width: Double) throws {
        let paragraph = try Fixtures.paragraph("Hello world")
        #expect(throws: TotalFitError.self) { try paragraph.layout(width: width) }
    }

    @Test func emptyWidthListThrows() throws {
        let paragraph = try Fixtures.paragraph("Hello world")
        #expect(throws: TotalFitError.invalidWidth(0)) { try paragraph.layout(widths: []) }
    }

    @Test func invalidMeasurementThrows() {
        #expect(throws: TotalFitError.self) {
            try Paragraph("Hello world") { $0 == "world" ? -1 : 10 }
        }
        #expect(throws: TotalFitError.self) {
            try Paragraph("Hello") { _ in .nan }
        }
    }

    @Test func invalidPolicyThrows() throws {
        let paragraph = try Fixtures.paragraph("Hello world")
        for policy in [BreakPolicy(shrink: 2), BreakPolicy(stretch: -1), BreakPolicy(hangQuotes: 1.5), BreakPolicy(ideographicShrink: 0.8)] {
            #expect(throws: TotalFitError.self) { try paragraph.layout(width: 100, policy: policy) }
        }
    }

    @Test func measuresEachDistinctTextOnce() throws {
        var calls: [String: Int] = [:]
        _ = try Paragraph("the cat and the hat and the bat") { text in
            calls[text, default: 0] += 1
            return Fixtures.measure(text)
        }
        #expect(calls.values.allSatisfy { $0 == 1 })
        #expect(calls["the"] == 1)
    }

    @Test func eachLineUsesItsOwnWidthAndTheLastRepeats() throws {
        let widths = [120.0, 160, 200]
        let layout = try Fixtures.paragraph(Fixtures.english).layout(widths: widths)
        #expect(layout.lines.count > widths.count)
        for (index, line) in layout.lines.enumerated() {
            #expect(line.width == widths[min(index, widths.count - 1)])
        }
    }
}
