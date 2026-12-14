import Foundation
import Testing
@testable import TotalFit

/// The breaker answers a line's metrics from per-node sums and skips starts it can prove
/// useless; neither shortcut may change what it finds.
struct SearchShortcutTests {
    static let paragraphs: [Paragraph] = Fixtures.corpora.flatMap { text in
        [Hyphenation.none, Fixtures.everyThirdLetter].map { try! Fixtures.paragraph(text, hyphenation: $0) }
    }

    @Test(arguments: paragraphs)
    func lineMetricsMatchTheirPieces(paragraph: Paragraph) {
        for start in 0..<(paragraph.nodes.count - 1) {
            for end in (start + 1)..<min(paragraph.nodes.count, start + 40) {
                let first = paragraph.nodes[start]
                let last = paragraph.nodes[end]
                guard first.startUnit <= last.endUnit else { continue }
                var natural = 0.0
                var letterGaps = 0
                var spaces = 0
                var ideographicGaps = 0
                for unit in first.startUnit...last.endUnit {
                    if unit > first.startUnit {
                        switch paragraph.junctions[unit] {
                        case .space:
                            natural += paragraph.spaceWidth
                            spaces += 1
                        case .ideographic:
                            ideographicGaps += 1
                        case nil:
                            break
                        }
                    }
                    let piece = paragraph.pieceMetrics(
                        unit: unit,
                        from: unit == first.startUnit ? first.startPiece : 0,
                        to: unit == last.endUnit ? last.endPiece : nil,
                        hyphenated: unit == last.endUnit && last.addsHyphen
                    )
                    natural += piece.width
                    letterGaps += piece.gaps
                }
                let metrics = paragraph.metrics(from: start, to: end)
                #expect(abs(metrics.natural - natural) < 1e-9, "\(start)→\(end)")
                #expect(metrics.letterGaps == letterGaps && metrics.spaces == spaces, "\(start)→\(end)")
                #expect(metrics.ideographicGaps == ideographicGaps, "\(start)→\(end)")
            }
        }
    }

    @Test(arguments: [BreakPolicy.standard, BreakPolicy(mode: .strict), BreakPolicy(hangIdeographicPunctuation: 1)])
    func pruningFindsTheSameBreaks(policy: BreakPolicy) {
        for paragraph in Self.paragraphs {
            for width in stride(from: 40.0, through: 420, by: 19) {
                for widths in [[width], [width + 50, width]] {
                    var exhaustive = LineBreaker(paragraph: paragraph, policy: policy, widths: widths)
                    exhaustive.prunes = false
                    let expected = exhaustive.layout(strategy: .totalFit)
                    let layout = LineBreaker(paragraph: paragraph, policy: policy, widths: widths).layout(strategy: .totalFit)
                    #expect(layout.pass == expected.pass, "\(widths)")
                    #expect(abs(layout.demerits - expected.demerits) <= 1e-9 * max(1, expected.demerits), "\(widths)")
                }
            }
        }
    }
}
