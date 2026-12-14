import Testing
import TotalFit

struct TotalFitVersusFirstFitTests {
    static let widths: [Double] = Array(stride(from: 120.0, through: 420, by: 15))

    /// The total-fit search considers every set of breaks, first fit's included, so it can
    /// never land in a worse pass, nor cost more within the same pass.
    @Test(arguments: Fixtures.corpora, widths)
    func totalFitNeverCostsMoreThanFirstFit(text: String, width: Double) throws {
        let paragraph = try Fixtures.paragraph(text, hyphenation: Fixtures.everyThirdLetter)
        let total = try paragraph.layout(width: width, strategy: .totalFit)
        let first = try paragraph.layout(width: width, strategy: .firstFit)
        #expect(total.pass <= first.pass)
        if total.pass == first.pass {
            #expect(total.demerits <= first.demerits * (1 + 1e-9))
        }
    }

    @Test func totalFitEvensOutSpacing() throws {
        let paragraph = try Fixtures.paragraph(Fixtures.english)
        var totalWorst = 0.0
        var firstWorst = 0.0
        for width in Self.widths {
            let total = try paragraph.layout(width: width, strategy: .totalFit)
            let first = try paragraph.layout(width: width, strategy: .firstFit)
            totalWorst += total.lines.map(\.wordSpacing).max() ?? 0
            firstWorst += first.lines.map(\.wordSpacing).max() ?? 0
        }
        #expect(totalWorst < firstWorst)
    }
}
