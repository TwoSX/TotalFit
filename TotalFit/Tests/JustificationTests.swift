import Testing
import TotalFit

struct JustificationTests {
    static let widths: [Double] = Array(stride(from: 140.0, through: 420, by: 20))

    @Test(arguments: Fixtures.corpora, widths)
    func justifiedLinesReachTheEndEdge(text: String, width: Double) throws {
        let layout = try Fixtures.paragraph(text).layout(width: width)
        for line in layout.lines where !line.isLast {
            // Every non-last line ends where its width and hang put the edge, less any residual.
            #expect(abs(line.endX - (line.width + line.endHang - line.residual)) < 1e-6)
            if layout.pass == .fit {
                #expect(abs(line.residual) <= 0.01)
            }
        }
    }

    @Test(arguments: Fixtures.corpora, widths)
    func layoutKeepsEveryCharacterInOrder(text: String, width: Double) throws {
        let layout = try Fixtures.paragraph(text, hyphenation: Fixtures.everyThirdLetter).layout(width: width)
        #expect(Fixtures.content(of: layout) == Fixtures.content(of: text))
        for line in layout.lines {
            #expect(line.text.first?.isWhitespace == false)
            #expect(line.text.last?.isWhitespace == false)
        }
    }

    @Test(arguments: Fixtures.corpora)
    func fragmentsAdvanceLeftToRightWithoutOverlap(text: String) throws {
        let layout = try Fixtures.paragraph(text).layout(width: 260)
        for line in layout.lines {
            for (left, right) in zip(line.fragments, line.fragments.dropFirst()) {
                #expect(left.x + left.advance <= right.x + 1e-9)
            }
        }
    }

    @Test(arguments: Fixtures.corpora)
    func lastLineKeepsNaturalSpacing(text: String) throws {
        let layout = try Fixtures.paragraph(text).layout(width: 300)
        let last = try #require(layout.lines.last)
        #expect(last.isLast)
        #expect(last.wordSpacing == 0)
        #expect(last.letterSpacing == 0)
        #expect(last.ideographicSpacing == 0)
    }

    @Test func letterSpacingCountsGraphemesNotScalars() throws {
        let text = "x👨‍👩‍👧y and a few more words to fill the first line so it must be justified here"
        let layout = try Fixtures.paragraph(text).layout(width: 150)
        let fragment = try #require(layout.lines.first?.fragments.first)
        #expect(fragment.text == "x👨‍👩‍👧y")
        #expect(abs(fragment.advance - fragment.naturalWidth - 2 * fragment.letterSpacing) < 1e-9)
        for line in layout.lines {
            for fragment in line.fragments {
                let gaps = Double(max(0, fragment.text.count - 1))
                #expect(abs(fragment.advance - fragment.naturalWidth - gaps * fragment.letterSpacing) < 1e-9)
            }
        }
    }

    @Test func strictModeKeepsWordSpacingWithinLimits() throws {
        let policy = BreakPolicy(mode: .strict)
        for width in Self.widths {
            let layout = try Fixtures.paragraph(Fixtures.english).layout(width: width, policy: policy)
            for line in layout.lines {
                // The fixture's space is 4 wide.
                #expect(line.wordSpacing <= 4 * policy.stretch + 1e-9)
                #expect(line.wordSpacing >= -4 * policy.shrink - 1e-9)
            }
        }
    }

    @Test func wordLongerThanTheLineOverflows() throws {
        let text = "a supercalifragilisticexpialidocious word"
        let layout = try Fixtures.paragraph(text).layout(width: 60)
        #expect(layout.pass == .overflow)
        #expect(layout.lines.contains { $0.residual < 0 })
        #expect(Fixtures.content(of: layout) == Fixtures.content(of: text))
    }
}
